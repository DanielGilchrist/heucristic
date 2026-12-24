class Log
  def self.setup(*, builder : Log::Builder = Log.builder, & : Log::Configuration -> U) : U forall U
  end

  def self.setup(level : Log::Severity = Log::Severity::Info, backend : Log::Backend = IOBackend.new, *, builder : Log::Builder = Log.builder) : Nil
  end
end

class Log
  def self.with_context(**kwargs, & : -> U) : U forall U
  end

  def self.with_context(values, & : -> U) : U forall U
  end

  def with_context(**kwargs, & : -> U) : U forall U
  end

  def with_context(values, & : -> U) : U forall U
  end

  def self.setup_from_env(*, builder : Log::Builder = Log.builder, default_level : Log::Severity = Log::Severity::Info, default_sources : String = "*", log_level_env : String = "LOG_LEVEL", backend : Log::Backend = Log::IOBackend.new) : Nil
  end
end
