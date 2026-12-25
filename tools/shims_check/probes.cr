require "json"
require "yaml"
require "log"
require "colorize"
require "spec"
require "compiler/crystal/syntax"
require "benchmark"
require "http/client"
require "http/server"
require "http/web_socket"
require "option_parser"
require "openssl"
require "socket"
require "sync/shared"
require "uri"
require "xml"
require "compress/deflate"
require "compress/gzip"
require "compress/zip"
require "compress/zlib"
require "http/formdata"
require "uuid"
require "uuid/yaml"
require "bit_array"
require "complex"
require "big"
require "csv"
require "pretty_print"

macro probe(expression)
end

record Point, x : Int32 do
  include JSON::Serializable
  include YAML::Serializable
end

enum Colour
  Red
  Green
end

struct Version
  include Comparable(Version)

  def initialize(@number : Int32) : Nil
  end

  def <=>(other : Version) : Int32
    @number <=> other.@number
  end
end

class Array(T)
  def __probe_protected : Nil
    probe to_lookup_hash { |item| item }
    probe to_unsafe_slice
    probe to_unsafe_slice(0, 1)
  end
end

class Visitor < Crystal::Visitor
  def visit(node : Crystal::ASTNode) : Bool
    true
  end
end

one = 1
two = 2
letter = 'a'
ints = [1, 2, 3]
strings = ["a", "b"]
words : Array(String) = ["a", "b"]
set : Set(Int32) = Set(Int32).new
hash = {"a" => 1}
deque : Deque(Int32) = Deque(Int32).new
bytes : Slice(UInt8) = Slice(UInt8).new(2)
tuple = {1, "a"}
pair = {1, 2}
range = 1..3
iterator : Iterator(Int32) = ints.each
io = IO::Memory.new
file_descriptor : IO::FileDescriptor = STDIN
version = Version.new(1)
pointer : Pointer(Int32) = Pointer(Int32).malloc(1)
metadata : Log::Metadata = Log::Metadata.build({a: 1})
mutex : Sync::Mutex = Sync::Mutex.new
info : File::Info = File.info(".")
location : Crystal::Location = Crystal::Location.new("a.cr", 1, 1)
node : Crystal::ASTNode = Crystal::Nop.new
nilable_cast : Crystal::NilableCast = Crystal::NilableCast.new(Crystal::Nop.new, Crystal::Nop.new)
parser : Crystal::Parser = Crystal::Parser.new("1")
maybe : Int32? = nil
nothing = nil
colour = Colour::Red

probe Array.new(2, &.to_s)
probe(ints[0..1] = 5)
probe(ints[0..1] = [5])
probe(ints[0, 1] = [5])
probe(ints[0, 1] = 5)
probe ints.[]=(5, index: 0, count: 1)
probe ints.[]=([5], index: 0, count: 1)
probe ints <=> [1]
words.__probe_protected
probe ints.index(1, 0)
probe ints.map_with_index { |value, index| value + index }
probe ints.product(strings)

probe "a".colorize(Colorize::ColorANSI::Red)
probe "a".colorize(:red)
probe "a".colorize(1_u8)
probe "a".colorize(1_u8, 2_u8, 3_u8)

probe version <= Version.new(2)
probe version == Version.new(2)
probe version >= Version.new(2)
probe version.clamp(Version.new(0), Version.new(2))
probe version.clamp(Version.new(0)..Version.new(2))
probe 1_i64.clamp(1, 2)
probe 1_i64.clamp(1..2.5)
probe 1_i64.clamp(nil, 2)
probe 1_i64.clamp(1..)
probe 1.step(to: 5, by: 1)
probe 1_u8.step(to: 5, by: 1)
probe 1.step(to: 5, by: 0.5)
probe Time.utc.step(by: 1.second)
probe :a <=> :b
probe 1.day <=> 2.days
probe Path["a"] <=> Path["b"]
probe Path["a"].each_part { |part| part }
probe "a".char_index_to_byte_index(0)
probe "a".char_at(0) { 1 }
probe "a"["a"]?
probe "a"['a']?
probe Bytes.new(3).map { |byte| byte.to_s }
probe Bytes.new(3).map_with_index { |byte, index| {byte, index} }
probe (1..5).each
probe (1..5).each.first
probe (1..5).reverse_each
probe (1..5).cycle
probe (1..5).covers?(2)
probe (1..5) === 2
probe (1..5).sample
probe (1..5).sample(2)
probe ('a'..'c').sample
probe [1].each_cons(2)
probe [1].each_cons(2).first
probe [1].each_with_object("a")
probe [1].slice_after { |item| item == 1 }
probe [1].slice_after(1)
probe [1].slice_before { |item| item == 1 }
probe [1].slice_before(1)
probe [1].slice_when { |left, right| left == right }
probe [1].chunk_while { |left, right| left == right }
probe [{"a", 1}].each_cons(2)
probe YAML.build { |yaml| yaml.scalar("a") }
probe YAML.build(STDOUT) { |yaml| yaml.scalar("a") }
probe Deque.new([1])
probe Deque.new(3) { |index| index.to_s }
probe TCPSocket.open("a", 1) { |socket| socket.gets }
probe UNIXSocket.pair { |left, right| left.gets }
probe read_line
probe PrettyPrint.format("a", STDOUT, 1)
probe PrettyPrint.format(STDOUT, 1) { |printer| printer.text("a") }
probe IO::Memory.new.each_line
probe IO::Memory.new.each_char
probe IO::Memory.new.each_byte
probe IO::Memory.new.seek(0)
probe IO::Memory.new.read_at(0, 1) { |io| io.gets }
probe File.new("a").seek(0)
probe File.new("a").seek(0) { 1 }
probe File.each_line("a") { |line| line }
probe ENV.each { |key, value| key }
probe Dir.open("a") { |dir| dir.path }
probe CSV.each_row("a") { |row| row }
probe 'a' <=> 'b'
probe 'a' === 1
probe 'a'.printable?
probe 'a'.step(to: 'c')
probe 'a'.step(to: 'c') { |char| char }
probe 'a'.upcase { |char| char }
probe 'a'.downcase { 1 }
probe 'a'.titlecase { |char| char }
probe Benchmark.memory { 1 }
probe Math.isqrt(4_i64)
probe Math.hypot(1, 2)
probe Math.ldexp(1, 2)
probe Math.scalbn(1, 2)
probe Math.ilogb(1)
probe Math.frexp(1)
probe Math.copysign(1.0_f32, 1.0_f32)
probe Math.copysign(1, 1)
probe Math.lgamma(1.0_f32)
probe Math.fma(1, 1, 1)
probe Math.sin(1)
probe Math.cos(1)
probe Math.tan(1)
probe Math.asin(1)
probe Math.acos(1)
probe Math.atan(1)
probe Math.sinh(1)
probe Math.cosh(1)
probe Math.tanh(1)
probe Math.asinh(1)
probe Math.acosh(1)
probe Math.atanh(1)
probe Math.exp(1)
probe Math.exp2(1)
probe Math.expm1(1)
probe Math.log10(1)
probe Math.log1p(1)
probe Math.cbrt(1)
probe Math.erf(1)
probe Math.erfc(1)
probe Math.logb(1)
probe Math.besselj0(1)
probe Math.besselj1(1)
probe Math.bessely0(1)
probe 1 // 1.5
probe 1_u8 // 1.5
probe 1_i64.abs2
probe 1.5_f32.abs2
probe 1234.significant(2)
probe 1.5_f32.significant(2)
probe 7_u8.tdiv(2)
probe 7_i64.tdivmod(2)
probe 7_i64.remainder(2)
probe 7_u8.bit(1)
probe 7_i64.lcm(2)
probe 1 <=> BigInt.new(1)
probe 1.5 <=> BigInt.new(1)
probe 1.5 <=> BigFloat.new(1)
probe BigInt.new(1) <=> BigInt.new(1)
probe BigInt.new(1) <=> 1

probe node.accept(Visitor.new)
probe node.at(location)
probe node.at(Crystal::Nop.new)
probe location.column_number
probe location.filename
probe location.line_number
probe nilable_cast.to
probe parser.parse

probe deque << 1
probe deque.push(1)
probe deque.shift?

probe Dir.each_child(".", &.size)

probe colour == Colour::Green
probe colour == 1

probe set.chunks(&.even?)
probe set.compact_map { |value| value.to_s if value > 0 }
probe set.each_cons(2, &.size)
probe set.each_slice(2, &.size)
probe set.each_with_index(1_i64) { |_, index| index }
probe set.each { |value| value }
probe set.find(0) { |value| value > 1 }
probe set.flat_map { |value| [value.to_s] }
probe set.group_by(&.even?)
probe set.in_groups_of(2, 0, &.size)
probe set.in_groups_of(2, "x")
probe set.join(io, ",") { |value, output| output << value }
probe set.join(",") { |value| value + 1 }
probe set.join(",", io) { |value, output| output << value }
probe set.reduce? { |memo, value| memo + value }
probe set.reduce { |memo, value| memo + value }
probe set.reduce("") { |memo, value| memo + value.to_s }
probe set.reject { |value| value > 1 }
probe set.reject(String)
probe set.select { |value| value > 1 }
probe set.skip(1)
probe set.sum
probe set.sum(&.to_f)
probe set.to_h { |value| {value, value.to_s} }
probe set.zip?(strings) { |values| values }
probe set.zip(strings) { |values| values }

probe info.directory?
probe info.file?

probe File.open("/dev/null", &.size)
probe File.write("/dev/null", "x")

probe Hash(String, Int32).new(0, 8)
probe Hash(String, Int32).new(8) { |_, key| key.size }
probe Hash.zip(strings, ints)
probe hash["a"]?
probe hash["a"]
probe hash.dig?("a")
probe hash.dig("a")
probe hash.each_key
probe hash.each_key { |key| key }
probe hash.each_value
probe hash.each_value { |value| value }
probe hash.each
probe hash.reject! { |_, value| value > 1 }

probe deque[0]?
probe deque[0]
probe ints.bsearch_index { |value, _| value > 1 }
probe ints.bsearch { |value| value > 1 }
probe ints.combinations(2)
probe deque.dig?(0)
probe deque.dig(0)
probe ints.each_combination(2)
probe deque.each_index
probe deque.each_index(start: 0, count: 1) { |index| index }
probe ints.each_permutation(2)
probe ints.each_repeated_combination(2)
probe deque.each { |value| value }
probe deque.each(start: 0, count: 1) { |value| value }
probe deque.each(within: 0..1) { |value| value }
probe ints.find!(0) { |value| value > 1 }
probe ints.index!(1, 0)
probe ints.index!(0) { |value| value > 1 }
probe ints.index(0) { |value| value > 1 }
probe deque.reverse_each
probe ints.rindex!(2) { |value| value > 1 }
probe ints.rindex!(1, 2)
probe ints.rindex(2) { |value| value > 1 }
probe ints.rindex(1, 2)
probe ints.sample(Random.new)
probe deque.size
probe ints.unsafe_fetch(0)

probe one === letter
probe ~1

probe file_descriptor.noecho(&.fd)

probe io.flush
probe io.read_bytes(Int32, IO::ByteFormat::LittleEndian)

probe set.each_slice(2)
probe set.each_with_index(1_i64)

probe Iterator(Int32).empty
probe Iterator.of { 1 }
probe Iterator.of(1)
probe Iterator.stop
probe iterator.accumulate
probe iterator.accumulate { |memo, value| memo + value }
probe iterator.accumulate("") { |memo, value| memo + value.to_s }
probe iterator.accumulate(0.5)
probe iterator.chain(strings.each)
probe iterator.chunk_while { |left, right| left < right }
probe iterator.chunk(&.even?)
probe iterator.compact_map { |value| value.to_s if value > 1 }
probe iterator.cons(2)
probe iterator.cycle
probe iterator.cycle(2)
probe iterator.each_slice(2)
probe iterator.each
probe iterator.first(2)
probe iterator.flat_map { |value| [value.to_s] }
probe iterator.map(&.to_s)
probe iterator.next
probe iterator.reject { |value| value > 1 }
probe iterator.reject(1)
probe iterator.select { |value| value > 1 }
probe iterator.select(1)
probe iterator.select(Int32)
probe iterator.skip_while { |value| value < 2 }
probe iterator.skip(1)
probe iterator.slice_after(1)
probe iterator.slice_after { |value| value > 1 }
probe iterator.slice_before(1)
probe iterator.slice_before { |value| value > 1 }
probe iterator.slice_when { |left, right| left > right }
probe iterator.slice(2)
probe iterator.step(2)
probe iterator.stop
probe iterator.take_while { |value| value < 2 }
probe iterator.tap { |value| value }
probe iterator.uniq
probe iterator.uniq(&.even?)
probe iterator.with_index(1_i64) { |_, index| index }
probe iterator.with_index(1_i64)

probe JSON.build { |json| json.object { json.field("a") { 1 } } }
probe JSON.build(io, &.number(1))

probe gets
probe spawn { 1 }

probe metadata.each { |entry| entry }

probe Log.setup { |configuration| configuration }
probe Log.setup(:info)

probe Math.max(1, 2.5)
probe Math.min(1, 2.5)

probe 1.5.round(1, 10, mode: :to_zero)

probe nothing == nil
probe nothing == one
probe maybe.try(&.to_s)
probe nothing.try { |value| value }
probe one != two
probe io == io
probe io === io
probe 1.tap { |value| value }
probe 1.try(&.to_s)
probe io == IO::Memory.new
probe io == 1
probe io != io
probe version == 1
probe one == two

probe pointer[0]

probe range.map(&.to_s)

probe Point.from_json(%({"a": {"x": 1}}), root: "a")
probe Point.from_json(%({"x": 1}))
probe Point.from_yaml("x: 1")

probe bytes.index(1_u8, 0)

probe be_close(1.0, 0.1)
probe pending!
probe describe("a") { 1 }
probe context("a") { 1 }
probe it("a") { 1 }
probe pending("a") { 1 }
probe pending("a")
probe be < 1
probe be <= 1_i64
probe be > "a"
probe be >= 1.5
probe be_empty
probe be_false
probe be_falsey
probe be_nil
probe be_true
probe be_truthy
probe be
probe be(1)
probe contain(1)
probe end_with("a")
probe eq(1)
probe match(/a/)
probe start_with("a")
probe fail("x", "a.cr", 1)

probe String.build { |builder| builder << 1 }
probe "a".each_byte
probe "a".each_byte { |byte| byte }
probe "a".rindex('a', 0)
probe "a b".split(&.size)
probe "a b".split(' ', &.size)
probe "a b".split(" ", &.size)
probe "1".to_i?(10, true, true, true, true, true)
probe "1".to_i(10, true, true, true, true, true)

probe mutex.synchronize { 1 }

probe tuple[0]?
probe tuple[0]
probe pair <=> pair
probe pair <=> {1, 2, 3}
probe pair == pair
probe pair == {1}
probe pair == 1
probe pair === pair
probe pair === {1}
probe tuple.at(0)
probe tuple.clone
probe tuple.map(&.to_s)
probe tuple.reverse_each { |value| value }
probe tuple.size
probe tuple.to_a(&.to_s)
probe tuple.unsafe_fetch(0)

probe io.dup
probe 1.dup

JSON.build do |json|
  probe json.object { 1 }
  json.object do
    probe json.field("a") { 1 }
  end
end

named = {a: 1, b: "x"}
counts = {a: 1, b: 2}
shared : Sync::Shared(Int32) = Sync::Shared(Int32).new(1)
atomic : Atomic(Int32) = Atomic(Int32).new(1)
params : URI::Params = URI::Params.new
uri : URI = URI.new("http", "localhost")
socket : TCPSocket = TCPSocket.allocate
time : Time = Time.utc
options : OpenSSL::SSL::Options = OpenSSL::SSL::Options::NO_SSL_V2
context : OpenSSL::SSL::Context::Client = OpenSSL::SSL::Context::Client.new
parser_options : OptionParser = OptionParser.new
lexer : Crystal::Lexer = Crystal::Lexer.new("1")
call : Crystal::Call = Crystal::Call.new(nil, "a")

probe expect_raises(ArgumentError) { raise ArgumentError.new }
probe 1.should_not(Spec::BeAExpectation(String).new)
probe 1.should_not(Spec::BeNilExpectation.new)
probe maybe.should_not(Spec::BeNilExpectation.new)
probe maybe.should_not(eq(2))
probe 1.should_not(eq(2))
probe Benchmark.ips(calculation: 1.seconds, warmup: 1.seconds, interactive: false, &.report("a") { })
probe Benchmark.ips(calculation: 1, warmup: 1, interactive: false, &.report("a") { })
probe 3.times
probe shared.shared(&.to_s)
probe shared.lock(&.to_s)
probe named.merge({c: 1})
probe named.merge(c: 1)
probe named.keys
probe named.values
probe counts.values.sum
probe counts.keys
probe named.each_with_index { |_key, _value, index| index }
probe named.empty?
probe Slice(UInt8).new(2)
probe Slice.new(2, &.itself)
probe Slice.new(2, 1_u8)
probe Tuple.new(1, "a")
probe HTTP::Client.new(uri, &.port)
probe HTTP::Client.new("localhost", &.port)
probe(params["a"] = "b")
probe params.to_s
URI::Params.build do |builder|
  probe builder.add("a", "b")
  probe builder.add("a", ["b"])
end
probe 1.not_nil!
probe 1.itself
probe ints.cycle
probe ints.cycle(2)
probe atomic.swap(2)
probe "a".index("a")
probe "a".each_line
probe "a".each_char
probe(socket.keepalive = true)
probe socket.close
probe(socket.tcp_keepalive_idle = 1)
probe(socket.tcp_keepalive_interval = 1)
probe(socket.tcp_keepalive_count = 1)
probe node.transform(Crystal::Transformer.new)
probe node.name_location
probe call.name_size
probe Crystal::Path.global("A")
probe(lexer.filename = "a")
probe(parser.wants_doc = true)
probe parser_options.on("-a", "x") { }
probe parser_options.on("-a", "--aa", "x") { }
probe parser_options.invalid_option { }
probe hash.fetch("a", "x")
probe hash.fetch("a", &.size)
probe context.add_options(options)
probe context.remove_options(options)
probe deque.clear
probe deque.shift
probe deque.shift { "x" }
probe File.tempfile("a", "b")
probe File.tempfile("b")
probe File.tempfile("a", "b", &.size)
probe File.tempfile("b", &.size)
probe time.shift(days: 1)
probe 1.5 ** one
probe Colour.each { 1 }
probe 1.should(eq(1))
probe maybe.should(eq(2))
probe 1.upto(3)
probe 1.upto(3_i64)
probe 3.downto(1)
probe 3.downto(1_i64)
probe tuple + pair
probe tuple.reverse
probe Math.pw2ceil(3)
probe Math.pw2ceil(3_u8)
probe lexer.next_token
probe Crystal::Lexer.new("1").next_token
probe lexer.next_string_token(Crystal::Token::DelimiterState.default)
probe Crystal::Location.new("a", 1, 1).original_filename
probe(ENV["A"] = "b")
probe File.tempname("a", "b")
probe File.tempname("a")
probe Dir.glob("a") { |path| path }
probe Dir.glob(["a"]) { |path| path }
probe Dir.glob("a", match_hidden: true) { |path| path }
probe Dir.glob(["a"], match_hidden: true) { |path| path }

probe [1, [2, ["a"]]].flatten
probe [[1], [2]].flatten
probe({a: 1, b: "x"}.to_h)
probe({a: 1, b: "x"}.fetch(:a, 'c'))
hash.delete("a") { |key| probe key.itself }
mixed = {"a" => 1, 2 => 3}
mixed.fetch("a") { |key| probe key.itself }
mixed.delete("a") { |key| probe key.itself }
probe hash.delete("a") { 1 }
probe one.unsafe_as(UInt32)
probe one =~ /a/
probe one.hash
probe Time.parse_iso8601("2020-01-01")
probe Pointer(Int32).null
probe pointer + 1
probe pointer - 1
probe(pointer[0] = 1)
probe JSON::Any.new("a") == JSON::Any.new("b")
probe JSON::Any.new("a") == "a"
Compress::Gzip::Writer.open(io) { |gzip| probe gzip.itself }
probe Compress::Gzip::Writer.open(io) { 1 }
Compress::Gzip::Writer.open("/dev/null") { |gzip| probe gzip.itself }
probe Compress::Gzip::Writer.open("/dev/null") { 1 }
Compress::Gzip::Reader.open(io) { |gzip| probe gzip.itself }
probe Compress::Gzip::Reader.open(io) { 1 }
Compress::Gzip::Reader.open("a") { |gzip| probe gzip.itself }
probe Compress::Gzip::Reader.open("a") { 1 }
HTTP::Headers.new.each do |name, values|
  probe name.itself
  probe values.itself
end
probe HTTP::Headers.new.each { 1 }
HTTP::Cookies.new.each { |cookie| probe cookie.itself }
probe HTTP::Cookies.new.each { 1 }
probe URI::Params.new.fetch("a", nil)
URI::Params.new.fetch("a") { |name| probe name.itself }
probe URI::Params.new.fetch("a") { 1 }
URI::Params.new.each do |name, value|
  probe name.itself
  probe value.itself
end
probe URI::Params.new.each { 1 }
XML.build { |xml| probe xml.itself }
probe XML.build { 1 }
XML.build_fragment { |xml| probe xml.itself }
probe XML.build_fragment { 1 }

def probe_xml(node : XML::Node, xml : XML::Builder) : Nil
  probe node.xpath("a")
  probe node.xpath_bool("a")
  probe node.xpath_float("a")
  probe node.xpath_node("a")
  probe node.xpath_nodes("a")
  probe node.xpath_string("a")
  probe xml.element("a", b: 1)
  probe xml.element("a", b: 1) { 1 }
  probe xml.element("a", {b: 1}) { 1 }
  probe xml.element(nil, "a", nil, b: 1) { 1 }
  probe xml.element(nil, "a", nil, {b: 1}) { 1 }
  probe xml.attributes(b: 1)
end

XML.build { |xml| XML.parse("<a/>").first_element_child.try { |node| probe_xml(node, xml) } }

def probe_declared(indexable : Indexable(Int32), enumerable : Enumerable(Int32), io : IO, maybe : Int32?, bytes : Bytes) : Nil
  probe indexable.each { |value| value }
  probe indexable.index(1, 0)
  probe indexable.size
  probe indexable.unsafe_fetch(0)
  probe indexable.each
  probe enumerable.each { |value| value }
  probe io.read(bytes)
  probe io.close
  probe maybe.not_nil!("x")
end

probe_declared([1, 2], Set{1}, IO::Memory.new, 1, Bytes.new(1))

def probe_more : Nil
  io = uninitialized IO::Memory
  file = uninitialized File
  bytes = uninitialized Bytes
  numbers = uninitialized Pointer(Int32)
  uri = uninitialized URI
  params = uninitialized URI::Params
  options = uninitialized OptionParser
  socket = uninitialized TCPSocket
  cipher = uninitialized OpenSSL::Cipher
  response = uninitialized HTTP::Server::Response
  client = uninitialized HTTP::Client
  request = uninitialized HTTP::Request
  log = uninitialized Log
  probe Compress::Deflate::Writer.open(io) { 1 }
  probe Compress::Deflate::Reader.open(io) { 1 }
  probe Compress::Zlib::Writer.open(io) { 1 }
  probe Compress::Zlib::Writer.open("a") { 1 }
  probe Compress::Zlib::Reader.open(io) { 1 }
  probe Compress::Zip::Writer.open(io) { 1 }
  probe Compress::Zip::Writer.open("a") { 1 }
  probe Compress::Zip::Reader.open(io) { 1 }
  probe Compress::Zip::Reader.open("a") { 1 }
  probe Compress::Zip::File.open(io) { 1 }
  probe Compress::Zip::File.open("a") { 1 }
  probe Dir.cd("a") { 1 }
  probe client.exec(request) { 1 }
  probe client.exec("GET", "/") { 1 }
  probe HTTP::Client.exec("GET", "/") { 1 }
  probe HTTP::FormData.build(io) { 1 }
  probe HTTP::FormData.build(response) { 1 }
  probe io.rewind
  probe file.rewind
  probe JSON::PullParser.new("{}").read_object { 1 }
  probe JSON::PullParser.new("[]").read_array { 1 }
  probe JSON::Builder.new(io).document { 1 }
  probe YAML::PullParser.new("a").read_stream { 1 }
  probe YAML::PullParser.new("a").read_document { 1 }
  probe YAML::PullParser.new("a").read_sequence { 1 }
  probe YAML::PullParser.new("a").read_mapping { 1 }
  probe YAML::Builder.new(io).scalar("a")
  probe Log.with_context(a: 1) { 1 }
  probe Log.with_context({a: 1}) { 1 }
  probe log.with_context(a: 1) { 1 }
  probe log.with_context({a: 1}) { 1 }
  probe Log.setup_from_env
  probe({a: 1, b: "x"}.size)
  probe cipher.update("a")
  probe cipher.random_iv
  probe cipher.random_key
  probe OptionParser.new { 1 }
  probe options.unknown_args { 1 }
  probe options.missing_option { 1 }
  probe numbers.copy_from(numbers, 1)
  probe numbers.copy_to(numbers, 1)
  probe numbers.move_from(numbers, 1)
  probe Pointer(Int32).malloc(1)
  probe bytes.to_a
  probe socket.fd
  probe socket.close_read
  probe uri.host = "a"
  probe uri.query_params = params
  probe params.add("a", "b")
  probe Process.run(["a"]) { 1 }
  probe Process.run("a", "b") { 1 }
  probe Process.run("a") { 1 }
  probe UUID.new("a")
  probe UUID.new(bytes)
  probe UUID.new(UUID.random)
  probe UUID.v7
end

probe_more

class ProbedError < Exception
  def initialize(name : String) : Nil
    probe super(name)
  end

  def initialize(name : String, error : IndexError) : Nil
    probe super(name, error)
  end

  def initialize(error : KeyError) : Nil
    probe super(cause: error)
  end
end

ProbedError.new("a")
ProbedError.new("a", IndexError.new)
ProbedError.new(KeyError.new)

private def probe_equality(
  json : JSON::Any,
  yaml : YAML::Any,
  value : Log::Metadata::Value,
  metadata : Log::Metadata,
  static : StaticArray(Int32, 1),
  work : Proc(Int32),
) : Nil
  probe 1 == json
  probe "a" == json
  probe [1] == json
  probe({"a" => 1} == json)
  probe yaml == yaml
  probe yaml == 1
  probe 1 == yaml
  probe Time.utc == yaml
  probe "a" == yaml
  probe [1] == yaml
  probe({"a" => 1} == yaml)
  probe metadata == 1
  probe "a" == value
  probe 1 == value
  probe (1..2) == (1..2)
  probe Deque{1} == Deque{1}
  probe({a: 1} == {a: 2})
  probe({a: 1} == {b: 2})
  probe static == static
  probe static == 1
  probe XML.parse("<a/>") == XML.parse("<a/>")
  probe Path["a"] == Path["b"]
  probe work == work
  probe BitArray.new(1) == BitArray.new(1)
  probe Complex.new(1, 2) == Complex.new(1, 2)
  probe Complex.new(1, 2) == 1
  probe Complex.new(1, 2) == "a"
  probe 1 == Complex.new(1, 2)
end

probe_equality(
  JSON::Any.new("a"), YAML::Any.new("a"), Log::Metadata::Value.new(1), Log::Metadata.empty,
  StaticArray[1], -> { 1 }
)
