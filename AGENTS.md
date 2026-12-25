# heucristic

A best-effort Crystal language server that does no type inference. See [README.md](README.md) for what it does, the trade-offs, shims and install.

Speed comes first, then honesty. A fast wrong answer and a slow right answer are both failures. Never guess a type to fill a gap. Types come only from what the source states: annotations, declared ivars, and assignments whose right-hand side is syntactically evident (a literal, `Const.new`, `[] of T`, `.as(T)`, an annotated variable). The result of a method call is never evident.

## Definition of done

```sh
crystal spec
crystal tool format
bin/ameba
```

All three must pass, with zero ameba failures. Never disable a lint rule. If a rule conflicts with the principles below, raise it with the user. Build ameba with `shards build ameba` on a fresh clone.

After a change that deletes or renames code, run each of these separately, because each program ends in `exit` and everything after the first one in a run is reported as dead:

```sh
crystal tool unreachable src/heucristic.cr
crystal tool unreachable spec/**/*_spec.cr
crystal tool unreachable tools/shims_check.cr
crystal tool unreachable tools/probe.cr
crystal tool unreachable tools/score.cr
```

A method is dead when every run that compiles it reports it. It always exits 0. A method you touched in the output is dead code you left behind, so delete it.

A bug fix ships with a regression spec verified to fail against the bug.

After a resolver or check change, compare a build of `main` with your build on the projects below. On each:

- `bin/score <p> --check` prints `0 findings`, apart from known real defects, and meets the 25ms budget.
- `bin/score <p>` resolved does not fall, unless every call that stopped resolving was a wrong answer.
- `bin/score <p> --verify 100 --main <main>` reports `disagree: 0`.
- `bin/score <p> --types --main <main>` lists no new `X`.
- `bin/score <p> --features` reports 0 `EMPTY hovers`, 0 `CRASHES` and 0 `NO TARGET`, and `--features --verify N` reports no `FAIL`.
- This repo's own `--check` stays at 0. Declare ivars (see Invariants) or it regresses.

| Project | `--main` | Notes |
|---|---|---|
| this repo | `src/heucristic.cr` | |
| [pylon](https://github.com/DanielGilchrist/pylon) | `src/pylon.cr` | |
| [shoo](https://github.com/DanielGilchrist/shoo) | `src/main.cr` | |
| [tanda_cli](https://github.com/DanielGilchrist/tanda_cli) | `src/main.cr` | |
| [shrimp](https://github.com/DanielGilchrist/shrimp) | `src/shrimp_sdl.cr` | Pass `--define sdl` to every `bin/score` run |
| [yarn_on](https://github.com/DanielGilchrist/yarn_on) | `src/yarn_on.cr` | Lucky app, heavy on macros. `--verify` takes a few minutes |
| [kebab](https://github.com/DanielGilchrist/kebab) | none | Library, no main target, so skip `--verify` |
| [lavinmq](https://github.com/cloudamqp/lavinmq) | `src/lavinmq.cr` | Large and mostly unannotated. `--check` reports a few findings that are real defects in methods nothing calls |

Clone each one outside `/tmp` (macOS purges it) and run `shards install` in it. lavinmq needs `shards install --ignore-crystal-version --skip-postinstall --skip-executables`.

Don't automatically clone and run against these repos, ask the human first. `AGENTS.local.md` should be created once decided to instruct future runs on benchmarking against repos.

## Tools

```sh
shards build heucristic probe score shims-check --release
script/build-semantic                                # bin/heucristic-semantic, needs llvm-config
script/build-compiler-types                          # bin/compiler-types, for score --types, needs llvm-config
bin/probe <file.cr> <line>:<col> [action]           # real binary over stdio, 1-based; actions in tools/probe/action.cr
bin/shims-check                                      # orphans, redundant and now-declared generated shims must all be zero
bin/shims-check --verify                             # compiles tools/shims_check/probes.cr without running it, mismatches and widened must be zero
bin/score <project> [flags]
```

Rebuild before `bin/probe`, it does not rebuild the server. Anything the probe shows must also have a spec in `spec/heucristic/server/` using `LspClient.in_process`.

`bin/score` flags:

- no flag: resolve every call under the project's `src/` and bucket unknowns by reason, with an example site each.
- `--check`: run the checks and the performance budget. Exits 2 on findings, 3 if any file takes over 25ms to re-check with warm caches.
- `--why`: with `--check`, say why each skipped call was not checkable.
- `--only <suffix>`: restrict the sweep and timing to one file, for profiling with `sample`.
- `--at src/file.cr:LINE`: for every call on the line, print the receiver, argument types with `Precision`, candidate defs with verdicts, and the findings within 40 lines. Use it to debug a false positive.
- `--verify N --main src/x.cr`: re-check N random resolved calls against `crystal tool implementations` from the project root. The wrong bucket, where we disagree with the compiler, must stay empty. The sample is the same every run, so pass `--seed N` to check different calls.
- `--types --main src/x.cr`: compare the type of every call under `src/` and every instance variable with what the compiler infers, in one compiler run. `X` lines are wrong answers and exit 2, `+` lines are instance variables typed too widely. `bin/compiler-types` does the compiling, so rebuild it after changing `tools/compiler_types/`.
- `--define <flag>`: a compile-time flag, repeatable.
- `--features`: hover and definition at every identifier position (calls, locals, ivars, constants, block parameters, def names, requires), bucketed by kind. Lists empty hovers, crashes, positions the cursor can't find and positions with no definition. Exits 2 on any of the first three.
- `--features --verify N [--main src/x.cr]`: also checks N answered definitions per kind against the source, and calls against the compiler when `--main` is given. Exits 2 on a failure.
- `--specs` adds `spec/` to `--features`. `--no-macros` skips the semantic helper.

## Architecture

The pipeline is: parse one file, extract its declarations into a per-file index, look names up across indexes on request, answer or say unknown. Everything is under `src/heucristic/`.

- `protocol/`: `Framing`, `Decoder`, `Encoder`, `Transport` (serialises writers). Types come from the `lsprotocol` shard.
- `document/`: `Text` converts between LSP UTF-16 positions, byte offsets and the compiler's `Point`. `Region` is an inclusive range of points, the compiler's end location included. `Edit`, `Store`.
- `syntax/`: `Syntax.parse` quarantines `Crystal::Parser`. `Cursor.find` returns `Target | NoTarget`, where `Target` is `OnDef | OnCall | OnPath | OnVar | OnInstanceVar | OnLiteral | OnAutocast | OnRequire`. A literal is a target only when no inner target matched and the point is in its `LiteralExtent`: `whole` for scalars and autocastable literals (a heredoc is its opener and its body), `delimiters` for containers (brackets, `of`, a range's operator, a proc's arrow). Inside `{{ }}`, `{% %}` and macro bodies `MacroCode` yields only paths, so calls, variables and literals there give no target. `OnAutocast` is a number or symbol literal with the `Placement` (`Free`, `Declared`, `InstanceVar`, `Local`, `Argument`, `Constructed`) that `Placements` read from its parent, because the compiler converts it to the type it lands on. `TypeReader` turns a restriction into a `Syntax::Type`. `AssignTargets` gives the targets of a multiple assignment and the value each one gets, splats included. Use it over `MultiAssign#targets`, except in the instance variable checks: the compiler does not count `*@a` as assigning `@a`.
- `index/`: `Collector` records one file's `Def`, `Namespace`, `Mixin`, `InstanceVar`, `Alias` and `Constant` entries. `Workspace` holds the lookups. `each_named` finds one owner's defs of a name through `NamedDefs`, use it over filtering `named`, which holds every `initialize` in the workspace. `Loader` indexes in parallel (`indexWorkers`, default 2, because more threads queue on the GC's allocation lock), project files first: it sends `ProjectIndexed` once they are in, then `Finished` with everything. `MacroText` picks the `{% if flag?/compare_versions %}` branch to index, flags from the host build and versions from the detected Crystal. `Shims` and `EmbeddedShims` handle shims.
- `resolve/`: `Types` resolves a `Syntax::Type` to a `Resolution` (`TypeRef | UnionRef | MetaRef | TypeVar | ProgramRef | Unknown`). `Ancestors`, `Methods`, `Receiver` (types a call from what is written), `Flow` and `Narrowing` (the compiler's `filters.cr` rules), `Unify`, `Render`, `Precision`, `Autocasts` (the type an `OnAutocast` literal converts to: its own type if some accepted type admits it, the one accepted type that needs the conversion, otherwise `Unknown`).
- `check/`: `Suite` runs every rule over a file's `Sites` and returns warnings with a `Check::Rule` code. `Calls` checks calls. `Settled` proves the def set is closed. Other files hold one rule family each (`Cases`, `Returns`, `InstanceVars`, `Generics`, `Paths`, `Controls`, `Abstracts`).
- `Check::MacroUses` says whether an unsaved file could declare something through a macro, and only then are its checks held back until the helper has run. A macro call counts when the macro declares something, or when a declaration is written in its arguments. One that only pastes its block does not count.
- `untyped/`: `Survey` resolves every call in a project's `src/` and groups the unknown ones by their `Unknown#fix` (`MissingReturn | UndeclaredInstanceVar | NoFix`) into a `Report`. A rewrapped `Unknown` keeps its fix through `copy_with`. Unknowns are equal by reason and detail alone, so overloads that all lack a return type stay one unknown instead of disagreeing. `Inline` reports the same calls for one file as `Check::Rule::Untyped` findings, which the server publishes when the `untyped` init option is on.
- `cli/`: the kebab commands. `Main` runs the server with no arguments or `--stdio`, otherwise dispatches to `Serve` or `Untyped`.
- `server/`: `Loop` is the message loop, `Session` holds all state, `Published` merges syntax, check and compiler diagnostics per URI, `Compiler` runs `crystal build --no-codegen` on save, `Macros` runs the semantic helper, `ResolverCaches` invalidates the type caches, `WatchedFiles` registers a `**/*.cr` watcher with the client and re-indexes files changed on disk that the editor does not have open. `WatchQueue` holds those changes until the initial index is installed, so the loader's older snapshot never overwrites them.
- A finding carries its fix as a `Check::Remedy` (`NoRemedy | AddBranches | ImplementDef | Respell`), and `Server::Fixes` turns it into an `Insertion` or a `Replacement`. `Respell` offers the closest name in `Server::Reachable`, which also feeds completion, so a fix never suggests what completion would not. A code action request checks the file again, so a fix always matches the current text, and offers nothing while it does not parse. New branches and methods are left empty so the compiler still reports what they lack. The return type action types every value the method returns (`Resolve::ReturnedValues`), and offers nothing if one is unknown or the type would not resolve when written there.
- An inlay hint is `Receiver#variable` at the variable's own position, the lookup hover uses, so the two never disagree. `Syntax::LocalTargets` finds the variables. `InlaySetting` says whether hints are on and whether the client can be asked to refresh them, which happens when the index or the macros change.
- `Syntax::LocalUses` groups the uses of a local by the variable they bind to, following the parser: a def starts afresh, a class or module body shares the file's, a block or proc parameter shadows, and a variable first assigned in a block belongs to that block. References, rename and highlight all use it. Renaming a parameter also renames it in the calls that pass it by name.
- Go to implementation (`Server::Implementations`) lists the overriding defs of a def, what a call can reach, or the concrete types below a type. Go to type definition (`Server::TypeDefinitions`) lists the declarations of each type a value can be, leaving out `Nil` unless it is the only one.
- `Def#origin` says how a def came to be: written, or declared by an accessor, a record field, an enum member, a delegate or a C function. The ones that are not written carry the span of the argument that declares them, not of a def name. `Server::RenameFamily` follows it, so renaming any of `@size`, `size`, `size=`, `size?` and the `getter` argument renames all of them, and an enum member goes with its `red?` and the symbols `Resolve::Autocasts` converts to it (`Server::MemberSymbols`).
- `Resolve::OwnedBy` rules out a call before its arguments are typed, when nothing its receiver can reach owns one of the methods searched for. It follows the same levels, subtypes, includers and extended modules as `Methods`, so a new way for a call to reach a method has to be added to both.
- `Server::VariableMentions` remembers where a name of an instance variable is written, because a rename asks once per variable, accessor and check. It drops everything when `Workspace#sites_revision` moves, so anything that changes the stored `Sites` must bump it.
- `Server::Search` holds what one rename has already looked up: the files that mention a name, a file's unfolded tree, the paths in its macro code and what each call reaches. `References#remembering` makes one per rename and drops it afterwards, so nothing in it outlives an edit. Scan the project's text through it, not with `Workspace#each_sites` and `includes?`.
- Names in macro code are followed as far as the text says. `Syntax::Unfolded` blanks the tags of a `{% if %}`, `{% for %}` or `{% verbatim %}` in place and parses every branch, so locals, instance variables and types in all of them are renamed, and references and highlight list them. `Syntax::MacroPaths` adds the types in `{{ }}`, tags and macro bodies. Methods in macro code are never edited, because a branch cannot be typed. `Syntax::MacroWords` finds every other place the name is written there, for the warning.
- Some standard macros take names that stand for something else, and a rename follows them. `Syntax::FieldMacro` covers `def_equals`, `def_hash` and `def_equals_and_hash`, whose arguments are methods of the instance (`Methods#readers`). `Syntax::EnumCall` covers `Perm.flags(Read)` and `Perm[Read]`, whose arguments are members of the enum (`Types#locate_at`). A bare name given to one of the project's own macros is only reported.
- When one call reaches defs in and out of the family being renamed (`A | B`), the others join it (`References#reached_with`), so the call still compiles. One of them outside the project refuses the rename.
- `Server::Clashes` refuses a new name that is taken. For a local it applies the edit in memory (`Preview`), parses it again and refuses unless the new name binds the same uses. For a method, variable or type it looks the name up, then checks that no edited call would now read a local and that no use of a type would reach a nearer one or be hidden by it (`References#hidden_by`, over `Types#candidates` in lookup order). A reader and its setter are renamed together however they are written, because `a.size += 1` calls both.
- A rename never edits a call whose receiver is unknown, or a symbol whose type is, or a named argument another overload may take. `responds_to?`, a proc pointer and a delegate naming the method are left alone too. `Renaming::Plan#unsure` holds those places and `Unsure` words the `window/showMessage` warning that lists them.
- `Server::Renaming` turns a target into `RenameSpot`s, each with the form its name takes there (`RenameSpot::Form`), or a `Refused` for constructors, operators, `self`, delegated methods, C functions, macro-generated defs and anything declared outside the project. A method is renamed with every def it overrides or that overrides it, and an instance variable in every class that shares it through its ancestry. `Index::PathUse` records every segment of a path, so a module is found wherever a path goes through it.
- Signature help parses the text being typed with a placeholder argument at the cursor (`Signatures`) and finds the innermost call whose arguments hold it (`Syntax::OpenCall`). It never updates the index, and it forgets the file's memos afterwards because they hold nodes of the throwaway tree.
- `tools/`: `probe`, `score`, `shims_check`, `semantic` (the helper binary) and `compiler_types` (the compiler side of `score --types`).
- `fibers.cr`: every fiber goes through `Fibers`.

### Invariants

- A type's identity is `Index::Identity = Public | FilePrivate`. Never compare types by name, a file-private type shares its name with others.
- The semantic helper is a separate process that links the compiler. The server never links the compiler and never runs it on the hover or definition path. A failed helper pass keeps the previous results.
- Crystal's version is detected once into `CrystalVersion::Known | Unknown` on the workspace and passed as data. Do not read `Crystal::VERSION` at the point of use.
- `Receiver` memoises a call result per node (`Memos`). Memos are grouped by the file being served: checks, hover, definition and completion call `Receiver#focus(path)` first, and only the last `Memos::KEPT_FILES` files keep theirs. Keeping every file's memos cost 32 to 66 MB and made a full check pass no faster. Entries are keyed by `object_id` and hold their node, because some nodes are built on the fly and a collected one's address is reused. An entry is stored only when the frame has no locals and nothing visiting (`Frame#untracked?`), the depth limit was not hit, and the result is not a cycle or too-deep `Unknown`. It is reused only when the stored `Context` matches the current one (`Context#same_as?`). Break any of these and answers depend on what was hovered first.
- `Types` memoises what an alias resolves to, but only when nothing is being followed, inherited or descended into. A result found part way through a cycle is partial, so storing it would make answers depend on lookup order. `Methods#levels` hands out its cached array, so never mutate it.
- An instance variable is typed with only the variables already being typed on its stack (`OpenVariables.kept`), never the methods that led to it. A type worked out without cutting a cycle is kept until the outermost variable is done, because a chain of variables that each read the next one twice otherwise doubles the work at every step. One query types at most `OpenVariables::LIMIT` variables and is `Unknown` past that. A new place that stops at a variable or an includer already being typed must go through `OpenVariables#cut?`.
- `Resolve::Proven` is a `Receiver` that narrows a declared union return type to what the body can return, and a parameter declared as a union to what its callers pass (`Resolve::Passed`), because the compiler types a method by its arguments. A parameter keeps its declared type when nothing calls the method, when one argument or receiver is unknown, or when the standard library could call it. `Check::Cases` asks it too before it reports a type a `case` leaves out. `Check::Calls` asks it before it reports a member of a union as missing a method. Hover and definition keep the declared type. It also counts what subclasses override only when the receiver is `Precision::Exact` or the method is abstract, because the compiler types a call that returns `Store` by the class its body builds. A body it cannot type leaves the declared type, less any member that a parameter accepts and the argument passed for it cannot be (`Hash#fetch` style defaults).
- Locals are scoped by `Context#scope_body`: a def, an accessor's block, or the file. A class or module body shares the file's locals both ways, as the compiler does, so `Flow` walks through one like any other statement. An accessor call outside a def is a scope of its own, arguments and block included: `SourceParser` parses it with no variables, so `getter a = 1` never turns a later `a` into a variable, and no walker enters one (`Syntax::Declaring`). `record A, a : Int32` names no local either. `BodyFacts`, `LocalAssignments` and `Closures` never descend into a def. A branch of a macro `{% if %}` inside that scope has its own facts (`MacroBranch`), and one around it changes nothing, so the same name in two branches never mixes.
- `Collector` indexes a block's declarations by what the macro does with the block. `BlockUse::Spliced` means it lands at the call unchanged, `Wrapped` inside another type, and `Rewritten` anything else: under a macro branch, inside another call's block, or after the macro sets a local. A name in a `Rewritten` block is never reported as undefined.
- Checks skip what the compiler never types or types only per use: an implicit call or `self` in a module nothing includes and that does not extend itself, a method of an abstract class nothing extends, a name missing from a module that extends itself when another type extends it too, a receiver typed as plain `Class`, and names inside a constant nothing uses.
- A written `self` is narrowed by a type test on it, as a local is. A call with no receiver never is, because the compiler looks that up on the type itself.
- A call to a setter that `property` or `setter` writes is typed by the value assigned. One written as a def is typed by its return type.
- The semantic helper passes absolute paths in `CRYSTAL_PATH` because it runs from the project root. A generated def that yields with a scope is written as `with uninitialized ::NoReturn yield`, so the scope of its block is `Unknown`. A generated macro is written with only what its body ends in (`Header.leaving`), and with an empty body when that cannot be read. It exports the top-level methods and macros a macro defines, and a `self.new` a macro writes is kept only for a module, because a class gets its own from `initialize`.
- `InstanceVarTypes` types an instance variable by the compiler's rules: a declaration anywhere in the ancestry wins, otherwise every assignment is a guess and the type is their union. A parameter's restriction (`Origin::Parameter`) is a guess, not a declaration. `Nil` joins the union unless an assignment at type level or in an `initialize` sets it (`InstanceVar#never_nil?`), and a class variable needs one at type level. A parameter with no usable restriction is typed by its default, a parameter reassigned before the assignment and any other local are ignored, `uninitialized` counts as an assignment, and `Builtins::INSTANCE_VARS` holds the variables the compiler declares itself. The table in `spec/heucristic/resolve/instance_var_types_spec.cr` holds what `crystal run` prints.
- The semantic helper declares each instance and class variable a macro creates, with the type the compiler gave it. It leaves out an instance variable of a module, because the compiler copies it to each type that includes the module, and there a declaration in a superclass wins. `Generated.merge` drops one the source declares or sets at type level, because the index already types it. A generated def keeps its body only when it just reads an instance variable, so a getter is typed by the variable. It lists the modules of every project and shard type, and of any other type a macro includes into.
- `Types#resolve` finds a name the way the compiler does: the type itself, what it inherits and includes, then the namespace around it. `Types#resolve_lexically` skips the ancestry and is only for finding the ancestry itself (superclasses and `include` targets), so never use it for a restriction. A superclass is looked up from where the class is written (`ClassNamespace#declared_in`), so `class Chrome::Driver < Driver` never looks inside `Chrome`. An `include` is looked up from the type itself.
- The compiler types a method of an abstract class once for each concrete subclass, so a call on self that the class does not answer reaches each subclass's own method before a top-level one (`Methods#answered_below`).
- A union written as a value (`Int32 | Int64`, an alias of one, `typeof(a, b)`) is one class, `MetaRef` of a `UnionRef`, and its methods are those of `Union`. A value that is one class or another (`q ? Int32 : Int64`) is a `UnionRef` of `MetaRef`s. An overload takes the first only when it admits every member.
- `UnionRef.join` merges tuples of one size and named tuples with the same keys (`TupleMerge`), as the compiler does. Never build a union of tuples around it.
- A macro that ends in `return`, `next` or `break` ends the branch that calls it (`Receiver#macro_leaves?`). The expansion of the call decides when there is one, otherwise `MacroDef#tails`, which has one `MacroTail` for each way the macro's body can end. Every one of them has to leave, and an `if` counts as one for each branch. `MacroExpansion#ending` is `Leaves` when the helper followed the macros the expansion ends in and all of them leave.
- The helper names the file each generated type or top-level def is private to by its line (`MacroOutput#private_lines`), and `Index::GeneratedPrivacy` gives the collector those identities. Never match them by name, because several files can each have a private type of the same name.
- The helper expands macro calls in method bodies, in the blocks of a class body and at the top level of each project file.
- `Check::Paths` leaves out a path whose first name is found nearer without the rest, when a namespace further out holds all of it. The compiler may have resolved it before the nearer one was declared. It also leaves out the parameters of an abstract method, which the compiler never resolves.
- A file that no program requires (`Compiled#only_loose?`) can reach any def in the workspace, because nothing says which program will load it. When the loose files write the same method themselves, only theirs counts (`Methods#redefined_beside?`), so scripts that each have their own `Foo` stay apart.
- Method lookup passes an abstract def when a later level has a def with a body, as the compiler does. A module's own lookup keeps its abstract def, and `Receiver#implementations` adds what its includers define. Definition leaves out an abstract def that something it lists implements (`Resolve::Implemented`), as `crystal tool implementations` does. Hover, references and rename keep it. A call on a value typed as a module returns the union of what each concrete includer returns, because the compiler never dispatches on the module itself. A generic module is typed by its own def.
- A class method called on a value (`shape.class.make`, `kind : Shape.class`) reaches what subclasses override. One called on a written name or on `self` does not (`ClassReach`).
- A local that a proc or a kept block captures and that is assigned again is the union of every value assigned to it, and nothing narrows it (`Closures`), as the compiler does. An assignment that reads the variable is typed again until the union stops growing, up to `WIDENING_PASSES`. A def keeps its block when its body names the block parameter, even only to pass it on (`Def#captures_block`).
- A proc literal is typed by its body and every `return` in it, blocks inside included, as the compiler does (`Receiver#proc_value`, `ProcReturns`). A nested proc keeps its own. `Context#inside_proc` enters the literal and its def, without which a parameter of the proc is not found.
- `Flow` follows an assignment wherever it sits: in an argument, an array, a condition, a `when`, a `select` branch. When only some paths assign, it adds one `Flow::Merged` holding the steps of each path. Never leave a node that can hold an assignment without a step. `CaseTests` turns the `when`s of a `case` into steps: a type, `.is_a?`, `.nil?` and `.responds_to?` narrow the branch and everything after it, and an element of a tuple subject narrows its own branch only. A `case` with no subject narrows like an `if` and `elsif` chain.
- A loop or block that assigns a variable adds one `Flow::Looped`. `Receiver#loop_head` walks the body as flow and repeats until the type at the top (what came in, the end of the body, each `next`) stops growing. After a `while` the variable is what came in or the end of the body, narrowed by the failed condition, plus each `break`. After `while true` it is the breaks alone, and a block adds its `next`s. The table in `spec/heucristic/resolve/loop_types_spec.cr` holds what the compiler says.
- A `Binding` that seeds a variable is anchored to the loop whose top its value holds at (`Binding::AtLoop`), and a read follows only the steps since then. A read uses the innermost loop around it. A block parameter is anchored to its block, so an outer variable of the same name never replaces it. The value an assignment starts from is anchored to that assignment (`Binding::AtStep`), so a read inside it never follows the earlier ones again, which took twice as long for each one. An unanchored one starts again from the top of the method. A loop typed with nothing seeded is memoised per file (`Memos#loops`). `LoopPasses` reuses a nested loop's result while its inputs are the same and stops after `LIMIT` passes, because interdependent variables in nested loops otherwise take exponential time.
- A call on a class reaches the body of every abstract class that defines the method, the receiver included, as well as the concrete ones (`Methods#dispatched_subclasses`). An abstract class nothing extends does not count. An abstract def never adds its return type.
- An overload takes a generic argument only when each of its type arguments fits the restriction's own (`Methods#admits_arguments?`), so `f(x : Array(Int32))` never takes an `Array(String)`. A symbol does not become an enum member there. `Admission::Check` and `Admission::Assignment` leave the arguments out, because a finding must be certain and `[field]` is typed by what the caller passes for `field`. An alias that contains itself stays a name inside its own expansion, so it is taken as a possible match.
- `OverloadOrder` ranks two defs by `old_restriction_of?` in the compiler's `restrictions.cr` and sorts them as `add_def` does, in the order they are written, so it answers only for defs of one file whose parameter types are all known. The grid in `spec/heucristic/resolve/overload_grid_spec.cr` holds what the compiler picks for each pair. A def whose splat has a restriction needs at least one value for it (`Def#needs_splat?`).
- A free variable is bound through the ancestry of the argument (`Types#arguments_as`), by the first member of a union that fits it, and by the first value of a `*x : T`, as the compiler does.
- `self` in a parameter is the type of the receiver, not of the type that declares the method (`Methods#parameter_scope`). In a call to `super` it is the type above, so `lookup_super` passes no receiver.
- A call with no receiver reaches the methods of a module the program includes, and never those of another type that includes the same module (`Methods#inherited_methods`).
- A class that includes a module does not get the module's `self.` methods, except that `new` is searched there when the class has no `initialize` of its own, as the compiler does. `Methods#each_found` applies this to every lookup that walks `levels`, so never walk them with `Workspace#each_named` when a class method could be found. `Methods#class_levels` holds the levels that do count.
- A protected method is judged by the type that defines it, not by the receiver (`Methods#protected_from?`), as the compiler does: a caller may make the call when it or one of its ancestors shares that type's top namespace. A caller other types extend or include is refused only when all of them are.
- Completion offers only what a call could reach: no method from a file the program does not load (`Methods#own?`), no private or refused protected method, `initialize` only on `self`, and `new` with the parameters of each `initialize`. A method is labelled with the type hover gives it, or `(unknown)`, which cannot be read as a type.
- `Methods#overloads` splits what a call reaches into the overloads that accept the declared type (`accepting`) and the ones only a subtype of an argument reaches (`narrower`). A call's type is the union of both and definition lists both, as the compiler does: `f(x)` with `x : Object?` reaches `f(x : String)` as well as `f(x : _)`. Never type a call from `accepting` alone. A def is replaced by a later one in the same file that the order ranks the same (`OverloadOrder#replaces?`). Among overloads that take every argument only the first in the compiler's order is reached (`Resolve::OverloadOrder`), and a named argument rules out an overload only when no part of its type could fit (`Methods#names_fit?`). For `new` each level's own `self.new` counts, and `initialize` counts only at the nearest level that declares one. The search is skipped when nothing is below any argument's type, because running it on every call made a full check 15 to 30% slower.
- `is_a?` against a module narrows to the topmost types that are both (`Methods#shared_descendants`), as the compiler does. It is `Unknown` when one of them is generic or has an unresolved ancestor.
- `is_a?` against an applied generic compares its arguments exactly (`Unions#containment`), as the compiler does. `Containment::Unclear` keeps the type on both sides, because an argument is missing or unknown.
- `Crate.new(1)` is `Crate(Int32)`: a constructor binds its type's variables from the arguments and block (`Receiver#applied`). A type variable never leaves the type or def that declares it, a call elsewhere that would return one is `Unknown` (`Receiver#without_foreign_vars`).
- A `self.new` with no return type is typed as its own type only when its body ends in `new`, `self.new` or `super` (`Index::Construction`) and every constructor that call can reach by its arguments' count and names does the same, is an `initialize`, or is annotated with that type. Anything else is `Unknown`.
- A type, alias or constant declared in a macro's block is indexed under the module around the call, because the macro may live in another file. The file records it as a `BlockMember` with the macro's name, `MacroDef#block_use` says whether that macro puts its block inside a type (`Wrapped`), `MacroDef#passes_to` names the calls it gives its block to, and `Workspace#wrapping_macro` joins the two on lookup. `Types#misplaced` then answers `Unknown` wherever the type would become a value, and `self` directly in such a block is `Unknown` too. A type also declared outside any such block (`Workspace#declared_apart?`) is that type everywhere but in the files holding the blocks, because one scope cannot hold a type and a constant of the same name. `locate` still finds it, so definition and references work, and completion offers it only inside the block.
- `Receiver#restricted_type` binds call arguments only when the return type can depend on them (`Syntax::ArgumentDependence`). A new kind of type variable has to be handled there, or calls returning it resolve unbound.
- Build `Check::Settled` fresh for each check. Every edit drops the receiver's node memos. When an edit changes a file's declarations, `ResolverCaches#invalidate` also clears the type and method caches. A cache that survives a change gives a stale answer.
- A "type A cannot be B" rule fires only when no member of the resolved type fits (`Check::Fit`). A call is typed by the method's body, so a declared return type is an upper bound. The exception is a value with `Precision::Exact` (ivar or class var read, literal, `Const.new` typed as one type).
- An ivar assigned from a call result must be declared with a type in this repo's source. The compiler infers it, heucristic does not, and our own resolution regresses.
- Never test node classes with `any?(A | B)`. A union of classes as a pattern matches everything. Use a block with `is_a?`.
- Never give a visitor overload an alias-typed union restriction. The alias silently swallows other overloads. Inline the union.
- A union of AST node classes is only checked when written inline as a parameter restriction, an `is_a?` argument or a `case` pattern. An alias of one checks nothing anywhere, and a return type, ivar, record field or local typed with one is `Crystal::ASTNode` to the reader. Return a record or a single class instead. Cover inlined lists with the behavioural table in `spec/support/literal_snippets.cr`.
- Update this section in the same change that changes the shape.

## Comments

You never add a comment. Not a doc comment, not a "why" comment, nothing. Only humans write comments, and only to explain why. If code needs a comment saying what it does, rewrite the code. Comments in examples below are teaching notes.

## Principles

### Unknown is a value

The server gives up instead of guessing, and that refusal is a type, not `nil` and not an exception. Never widen an `Unknown` into `Object` or a heuristic. A name-based guess is a feature to add explicitly and label as a guess.

```crystal
# Bad: nil conflates "no annotation" with "not looked up yet"
def type_of(node : Node) : TypeRef?

# Good
def type_of(node : Node) : Resolution # TypeRef | Unknown(reason)
```

### Parse, don't validate

Convert raw data into a typed value once, at the boundary (AST, LSP JSON, `CRYSTAL_PATH`, `shard.yml`, files from disk). Past the boundary nothing re-checks it. A failed parse returns a value the caller must handle, never a default that happens to type-check.

A type restriction is parsed into a type once, so no caller ever reads it as a string:

```crystal
# Bad: the restriction stays a string, so every caller parses it again, and this one misses `Int32 | Nil`
def nilable?(restriction : String) : Bool
  restriction.ends_with?("?")
end

# Good: parsed once, and the compiler makes every caller handle every kind of type
class Named
  getter name : String

  def initialize(@name : String)
  end
end

class Nilable
  getter inner : Type

  def initialize(@inner : Type)
  end
end

class UnionType
  getter members : Array(Type)

  def initialize(@members : Array(Type))
  end
end

alias Type = Named | Nilable | UnionType

def nilable?(type : Type) : Bool
  case type
  in Named     then type.name == "Nil"
  in Nilable   then true
  in UnionType then type.members.any? { |member| nilable?(member) }
  end
end
```

Output from another program is parsed into a value that says whether parsing worked:

```crystal
# Bad: an unparseable version silently becomes a guessed one, and callers can't tell
VERSION  = /\A(\d+)\.(\d+)\.(\d+)\z/
FALLBACK = SemanticVersion.new(1, 22, 2)

def detect_version(raw : String) : SemanticVersion
  match = VERSION.match(raw.strip)
  return FALLBACK unless match

  SemanticVersion.new(match[1].to_i, match[2].to_i, match[3].to_i)
end

# Good: no exceptions, and the failure is a value every caller has to handle
record Unknown, reason : String

VERSION = /\A(\d+)\.(\d+)\.(\d+)\z/

def detect_version(raw : String) : SemanticVersion | Unknown
  match = VERSION.match(raw.strip)
  return Unknown.new("unparseable Crystal version #{raw.inspect}") unless match

  SemanticVersion.new(match[1].to_i, match[2].to_i, match[3].to_i)
end

case version = detect_version(output)
in SemanticVersion then index_with(version)
in Unknown         then skip_version_checks(version.reason)
end
```

Editor JSON is decoded once into a `JSON::Serializable` type, so handlers never touch raw JSON:

```crystal
# Bad: every handler digs through raw JSON, and a missing or wrong field crashes the server
def hover(request : JSON::Any) : String
  line = request["position"]["line"].as_i
  "hover at #{line}"
end

# Good: the shape is a type, and a malformed request is a value
struct Position
  include JSON::Serializable

  getter line : Int32
  getter character : Int32
end

struct HoverParams
  include JSON::Serializable

  getter position : Position
end

record Malformed, error : JSON::ParseException

def decode(body : String) : HoverParams | Malformed
  HoverParams.from_json(body)
rescue error : JSON::ParseException
  Malformed.new(error)
end

case params = decode(body)
in HoverParams then "hover at #{params.position.line}"
in Malformed   then "malformed request: #{params.error.message}"
end
```

### Make invalid states unrepresentable

If a field only means something in some states, or two fields can contradict, use a type per state. No sentinel values: an empty string, `0` or `-1` for "none", and no `|| ""` or `|| 0` defaults when reading an optional value. Model the absent case as its own type in a union (`Index::TopLevel`, `Builtins::NoSuperclass`). Model awkward real states too: a file that failed to parse and a require that resolved to nothing are ordinary entries.

```crystal
# Bad
record Def, name : String, return_type : Syntax::Type?, class_method : Bool, receiver : String?

# Good
record InstanceDef, name : String, signature : Signature
record ClassDef, name : String, receiver : Syntax::Type, signature : Signature
alias Def = InstanceDef | ClassDef
```

### Errors are values

An exception isn't part of a method's signature, so the compiler can't make a caller handle it. In a fiber, an unhandled exception kills the fiber and nothing else notices. Return a failure as a value instead, so it's in the signature and every caller has to deal with it. The only allowed `raise` is an assertion for a bug in our own logic.

```crystal
# Bad: the signature says String, but it can also raise, and nothing makes the caller handle that
class NotFound < Exception
end

def resolve(required : String) : String
  tried = SEARCH_PATHS.map { |dir| File.join(dir, "#{required}.cr") }.to_a
  found = tried.find { |path| File.exists?(path) }
  raise NotFound.new("can't find #{required}") unless found

  found
end

# Good: the failure is in the signature, so every caller has to handle it
record NotFound, required : String, tried : Array(String)

def resolve(required : String) : String | NotFound
  tried = SEARCH_PATHS.map { |dir| File.join(dir, "#{required}.cr") }.to_a
  tried.find { |path| File.exists?(path) } || NotFound.new(required, tried)
end

case found = resolve("server")
in String   then require_file(found)
in NotFound then report_missing(found.required, found.tried)
end
```

A rescue is only for an API we don't control that has no non-raising form, like `Crystal::Parser` or `JSON.parse`. Code we control never raises for an expected failure: return a value instead.

Put the raising call alone in its own method, with the rescue only wrapping that exact call, so a reader knows exactly which line can fail.

```crystal
# Bad: three lines share the rescue, so it's unclear which one can raise
def parse(source : String, path : String) : Crystal::ASTNode | SyntaxError
  parser = Crystal::Parser.new(source)
  parser.filename = path
  parser.parse
rescue error : Crystal::SyntaxException
  SyntaxError.new(error)
end

# Good: `run` holds only the call that raises
record SyntaxError, error : Crystal::SyntaxException

def parse(source : String, path : String) : Crystal::ASTNode | SyntaxError
  parser = Crystal::Parser.new(source)
  parser.filename = path
  run(parser)
end

def run(parser : Crystal::Parser) : Crystal::ASTNode | SyntaxError
  parser.parse
rescue error : Crystal::SyntaxException
  SyntaxError.new(error)
end
```

Never write a bare `rescue` or `rescue Exception`. A blanket rescue catches our own bugs along with the failure it was meant for, and hides them. Always name the specific class the call documents. The one exception is `Fibers.detach`, which catches everything so a spawned fiber's failure is reported instead of lost. Use a nil-returning stdlib variant (`File.info?`) only where the reason does not matter. `Hash#[]?` and `Channel#receive?` are fine.

### Assertions are a last resort

`.not_nil!`, `.as` casts and `raise "unreachable"` stop the compiler checking. Don't use them. If you must, leave a comment saying why, and verify the why. Pointer casts at a `lib` boundary are fine without one. `.as` on our own types is banned. Before doing so, you should first see if you can re-model the solution to avoid the raise entirely (see "parse, don't validate" above).

Prefer, in order: flow narrowing, restructuring so the case cannot arise, exhaustive `case ... in`. The last resort is raising with a message naming the broken invariant, for corrupt internal state only. Input from outside the process (editor JSON, source text, the filesystem) is parsed, never asserted.

A missing value is usually a real case, not an impossible one. Make it a value the caller handles:

```crystal
# Bad: hovering a name that isn't indexed yet crashes the server
def definition(index : Hash(String, Def), name : String) : Def
  index[name]?.not_nil!
end

# Good: the missing case is in the signature
record NotIndexed, name : String

def definition(index : Hash(String, Def), name : String) : Def | NotIndexed
  index[name]? || NotIndexed.new(name)
end

case found = definition(index, name)
in Def        then show(found)
in NotIndexed then say_not_indexed(found.name)
end
```

A cast usually means the type was thrown away earlier. Keep it instead:

```crystal
# Bad: the hash forgets which key holds which type, so reading it needs a cast that crashes if someone stored "8080"
options = {} of String => String | Int32 | Bool
options["port"] = 8080
port = options["port"].as(Int32)

# Good: each field keeps its type, so there's nothing to cast and storing "8080" doesn't compile
record Options, port : Int32, verbose : Bool

options = Options.new(port: 8080, verbose: false)
port = options.port
```

### Exhaustive `case ... in`

Match enums and unions with `in`, never `when`, so a new variant is a compile error everywhere. Consume a union with `case ... in`, never a chain of `is_a?` checks. A chain of `is_a?` compiles fine when a new variant is added, and the new variant silently falls through to whatever the last branch does.

Assign the value first, then `case value`. The compiler does not check `case (value = call)` for missing variants, and a missing one crashes at runtime.

```crystal
# Bad: add `Macro` to `Declaration` and this still compiles, labelling every macro "constant"
def label(declaration : Declaration) : String
  if declaration.is_a?(Def)
    "def #{declaration.name}"
  elsif declaration.is_a?(Alias)
    "alias #{declaration.name}"
  else
    "constant #{declaration.name}"
  end
end

# Good: add `Macro` to `Declaration` and this stops compiling until it handles it
alias Declaration = Def | Alias | Constant

def label(declaration : Declaration) : String
  case declaration
  in Def      then "def #{declaration.name}"
  in Alias    then "alias #{declaration.name}"
  in Constant then "constant #{declaration.name}"
  end
end
```

A lone `is_a?` is only for a site where one variant matters and the rest are genuinely the same case. Prefer `.private?` over spelling `Visibility::Private`, and symbol autocasting over enum constants. Give the owning type predicates so most callers never touch the union.

Crystal has no sealed classes and abstract structs cannot be exhaustively cased, so model a closed set as an `alias` of a union. Use an abstract struct only for method dispatch.

### Structs for values, classes for mutable state

Immutable values are structs, and `record` when there is no behaviour beyond the fields. Anything mutated in place is a class. A struct with mutable ivars is copied when passed, so the caller never sees the change.

A struct is stack allocated and free per AST node. A class instance per node is GC churn, so hoist it out of the loop. Mutable heap state is long-lived and owned in one place. Constant lists are tuple literals, not arrays.

The struct rule is for short-lived values, where a heap allocation is waste. A value that lives for the session and is stored in several collections is the opposite case: every collection holds its own copy of a struct, so a large one multiplies. Index entries (`Def`, the namespaces, `Constant`, `InstanceVar`, `Alias`, `MacroDef`, `Sites`, `CallSite`, `PathSite`) are `Index.shared_record`, an immutable class with value equality and the same API as `record`, so every table shares one object. Making `Def` and its siblings shared took about 80 MB of live heap off a workspace with the stdlib. Measure before moving a type either way. `copy_with` on a shared record allocates, so keep it on cold paths such as indexing.

### No primitives where a type belongs

A `Bool`, `Int`, `String`, `Hash` or `Tuple` carries its meaning only in the author's head. When one stands for a concept, give the concept a type: an enum, a `record` or a union. Then the compiler checks every use and a reader sees what the value means.

A `Bool` that picks behaviour becomes an enum, so the call site says which behaviour it wants:

```crystal
# Bad: a reader of the call has no idea what `true` means
admits?("Int32", "Unknown", true)

def admits?(restriction : String, argument : String, lenient : Bool) : Bool
  argument == restriction || (lenient && argument == "Unknown")
end

# Good
admits?("Int32", "Unknown", :check)

enum Admission
  Overload
  Check
end

def admits?(restriction : String, argument : String, admission : Admission) : Bool
  case admission
  in .overload? then argument == restriction
  in .check?    then argument == restriction || argument == "Unknown"
  end
end
```

Two `Bool`s that only make sense together become one enum. Two Bools give four combinations, and here only three are real:

```crystal
# Bad: `locate("Foo", false, true)` compiles, but searching constants without ancestors means nothing
def locate(name : String, with_ancestors : Bool, constants : Bool) : String
  if constants
    "#{name} anywhere, constants included"
  elsif with_ancestors
    "#{name} in the current namespace and its ancestors"
  else
    "#{name} in the current namespace"
  end
end

# Good: only the three real lookups exist
enum Lookup
  Lexical
  Inherited
  Any
end

def locate(name : String, lookup : Lookup) : String
  case lookup
  in .lexical?   then "#{name} in the current namespace"
  in .inherited? then "#{name} in the current namespace and its ancestors"
  in .any?       then "#{name} anywhere, constants included"
  end
end
```

A key built by joining strings becomes a `record`, so it can't be misspelled or mixed up with another string:

```crystal
# Bad: "src/a.cr:3" and "src/a.cr :3" are different keys, and any string fits
seen = Set(String).new
seen << "#{path}:#{line}"

# Good
record Locus, path : String, line : Int32

seen = Set(Locus).new
seen << Locus.new(path, line)
```

A type name is never a string. Parse it once into `Syntax::Type` (see Parse, don't validate). A type's identity is `Index::Identity`, never its name. A tuple is fine as a multiple return destructured on the spot, but one passed through several methods needs a `record`.

### One module per level

Every file opens with a bare `module Heucristic` and nests one `module` or `class` per segment. Never `module Heucristic::Protocol`, never reference `Heucristic::` inside the app, never `include Heucristic`. Specs and tools sit outside and use `Heucristic::...`.

### No redundant names

A type never repeats its namespace: `Server::Loop`, not `Server::Server`. The file is named after the type.

### One type per file

One top-level type per file, named after it. Split other types into their own file and `require` them. Two exceptions: a sealed union with its variants in a file named after the union (`Resolution`), and a type nested in and scoped to its owner (`Unknown::Reason`).

### Member order inside a type

Nested constants, aliases, records and enums. Then `def self.x`, `initialize`, public instance methods, `protected`, `private`. Nothing interleaved. Private helpers go at the bottom of the private section, not beside their caller. A new public method goes above the first `protected` or `private` def.

### Performance is measured

- Hover and definition on an indexed workspace answer from memory with no parsing and no I/O.
- Every interactive request has a budget and a spec that fails when it is exceeded.
- Hot paths get allocation budgets with `allocations { }` from `spec/support/allocation.cr`, which counts every GC allocation one call makes. Prefer `assert_constant_allocation(small, large) { |input| ... }`, which asserts that allocations don't increase with larger inputs. Use `eq(0)` to assert no allocations are introduced. Never measure with `GC.stats.total_bytes` as Boehm counts it in blocks of up to 4 KB, so one call reads as 0 or 4096.
- Indexing a file depends only on that file. Keep a spec that indexes it with and without the rest of the workspace and compares.
- Give collections `initial_capacity:` when the size is known.
- A speed claim needs a number from a real run.

## Concurrency

- The document store is the single source of truth for open buffers and has one writer. `didChange` applies the edit and records the client's version synchronously, and never waits on analysis.
- Requests and edits are handled in order on the loop fiber, so a request always answers for the text current when it arrived. Never return `ContentModified` for an edit still queued: LSP 3.17 says a server should not. If request handling ever moves off the loop fiber, snapshot the version first.
- Background indexing runs on its own `Fiber::ExecutionContext` and publishes whole immutable index values.
- An unhandled exception in a fiber does not stop the process. Spawn every fiber through `Fibers`, never a bare `spawn`.
- Block variables are shared across fibers spawned in a loop. Pass per-worker state as method parameters, and make the loop body a single method call.

## Testing

- Specs run on in-memory source strings. `index/`, `resolve/` and flow code never touch the filesystem or the protocol.
- Every narrowing rule has a spec with the smallest snippet that exercises it, expecting what `crystal build` says. When in doubt run the compiler and cite the result in the spec name.
- Test fault tolerance with truncated and mid-edit sources: a cursor after `x.`, a missing `end`, an unterminated string. Each must still yield the declarations around the damage.
- After changing behaviour, list the defects a plausible edit to that code could introduce: a flipped comparison, a dropped guard, an off-by-one, a swapped `case` arm, the wrong accessor, a forgotten variant, a stale cache entry. Apply each in a scratch worktree, never the working tree, and run the compiler and the specs that cover the code. Each defect must fail to compile or fail a spec. Prefer a compile error: when a defect survives, first ask what type would make it unrepresentable (see Make invalid states unrepresentable), and add a spec only when no type change is practical, saying why. A defect that cannot change behaviour is fine once you say why. Report each defect and what caught it.
- Never `sleep` to wait on async work. Use channel-based `await` helpers, and be careful with timeouts on "never arrives" assertions.
- A slow spec usually means the app is slow. Measure with `crystal spec --junit_output <dir>` or `sample <pid>` before working around it in the spec.
- A spec that must index the whole stdlib to hit a bound is a design smell. Split the decision ("is this over the bound?") into an object that takes the bound as a query argument, and test it at a scale of three. Do not add a parameter only specs pass.
