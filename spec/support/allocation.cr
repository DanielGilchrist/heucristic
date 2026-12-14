module Allocations
  @[ThreadLocal]
  @@counting = false
  @@counted = 0

  def self.record : Nil
    @@counted += 1 if @@counting
  end

  def self.count(& : -> _) : Int32
    @@counted = 0
    @@counting = true
    yield
    @@counting = false
    @@counted
  end
end

module GC
  def self.malloc(size : LibC::SizeT) : Void*
    Allocations.record
    previous_def
  end

  def self.malloc_atomic(size : LibC::SizeT) : Void*
    Allocations.record
    previous_def
  end

  def self.realloc(ptr : Void*, size : LibC::SizeT) : Void*
    Allocations.record
    previous_def
  end
end

def allocations(& : -> _) : Int32
  Allocations.count { yield }
end

def assert_constant_allocation(small : T, large : T, & : T -> _) : Nil forall T
  allocations { yield large }.should eq(allocations { yield small })
end
