module Spec::Methods
  def fail(msg, file = __FILE__, line = __LINE__) : NoReturn
  end

  def pending!(msg = "Cannot run example", file = __FILE__, line = __LINE__) : NoReturn
  end

  def describe(description = nil, file = __FILE__, line = __LINE__, end_line = __END_LINE__, focus : Bool = false, tags : String | Enumerable(String) | Nil = nil, &block) : Nil
  end

  def context(description = nil, file = __FILE__, line = __LINE__, end_line = __END_LINE__, focus : Bool = false, tags : String | Enumerable(String) | Nil = nil, &block) : Nil
  end

  def it(description = "assert", file = __FILE__, line = __LINE__, end_line = __END_LINE__, focus : Bool = false, tags : String | Enumerable(String) | Nil = nil, &block) : Array(Spec::Example | Spec::ExampleGroup)
  end

  def pending(description = "assert", file = __FILE__, line = __LINE__, end_line = __END_LINE__, focus : Bool = false, tags : String | Enumerable(String) | Nil = nil, &block) : Array(Spec::Example | Spec::ExampleGroup)
  end

  def pending(description = "assert", file = __FILE__, line = __LINE__, end_line = __END_LINE__, focus : Bool = false, tags : String | Enumerable(String) | Nil = nil) : Array(Spec::Example | Spec::ExampleGroup)
  end
end

module Spec::Expectations
  def eq(value : T) : Spec::EqualExpectation(T) forall T
  end

  def be(value : T) : Spec::BeExpectation(T) forall T
  end

  def be_true : Spec::EqualExpectation(Bool)
  end

  def be_false : Spec::EqualExpectation(Bool)
  end

  def be_truthy : Spec::BeTruthyExpectation
  end

  def be_falsey : Spec::BeFalseyExpectation
  end

  def be_nil : Spec::BeNilExpectation
  end

  def be_close(expected : T, delta : D) : Spec::CloseExpectation(T, D) forall T, D
  end

  def be : Spec::Be.class
  end

  def match(value : T) : Spec::MatchExpectation(T) forall T
  end

  def contain(expected : T) : Spec::ContainExpectation(T) forall T
  end

  def start_with(expected : T) : Spec::StartWithExpectation(T) forall T
  end

  def end_with(expected : T) : Spec::EndWithExpectation(T) forall T
  end

  def be_empty : Spec::BeEmptyExpectation
  end
end

module Spec::Expectations
  def expect_raises(klass : T.class, message : String | Regex | Nil = nil, file = __FILE__, line = __LINE__, &) : T forall T
  end
end

module Spec::ObjectExtensions
  def should(expectation, failure_message : String? = nil, *, file = __FILE__, line = __LINE__) : self
  end

  def should_not(expectation : BeAExpectation(T), failure_message : String? = nil, *, file = __FILE__, line = __LINE__) : self forall T
  end

  def should_not(expectation : BeNilExpectation, failure_message : String? = nil, *, file = __FILE__, line = __LINE__) : self
  end

  def should_not(expectation, failure_message : String? = nil, *, file = __FILE__, line = __LINE__) : self
  end
end

struct Spec::Be(T)
  def self.<(other : U) : Spec::Be(U) forall U
  end

  def self.<=(other : U) : Spec::Be(U) forall U
  end

  def self.>(other : U) : Spec::Be(U) forall U
  end

  def self.>=(other : U) : Spec::Be(U) forall U
  end
end
