require "./file"
require "./macro_site"
require "./macro_expansion"
require "./sites"
require "../check/compiler_error"
require "./macro_target"
require "./exclusions"
require "../check/lint_outcome"
require "../check/unreachable_outcome"

module Heucristic
  module Index
    record Started, total : Int32
    record Advanced, done : Int32, total : Int32
    record ProjectIndexed, files : Array(File), shims : Array(File), sites : Array(Sites)
    record Finished,
      files : Array(File),
      shims : Array(File),
      sites : Array(Sites),
      elapsed : Time::Span
    record MacrosStarted, target : MacroTarget
    record MacrosExpanded,
      target : MacroTarget,
      source : String,
      sites : Array(MacroSite),
      private_lines : Hash(Int32, String),
      files : Array(String),
      expansions : Array(MacroExpansion),
      elapsed : Time::Span,
      excluded : Exclusions
    record MacrosFailed, target : MacroTarget, reason : String, trace : String
    record MacrosUnavailable, target : MacroTarget, reason : String
    record CompilerStarted
    record CompilerFinished, errors : Array(Check::CompilerError), elapsed : Time::Span
    record CompilerFailed, reason : String
    record CompilerUnavailable, reason : String
    record LintFinished, uri : String, generation : Int32, outcome : Check::LintOutcome
    record UnreachableFinished,
      generation : Int32,
      root : String,
      outcome : Check::UnreachableOutcome

    alias Event = Started | Advanced | ProjectIndexed | Finished |
                  MacrosStarted | MacrosExpanded | MacrosFailed | MacrosUnavailable |
                  CompilerStarted | CompilerFinished | CompilerFailed | CompilerUnavailable |
                  LintFinished | UnreachableFinished
  end
end
