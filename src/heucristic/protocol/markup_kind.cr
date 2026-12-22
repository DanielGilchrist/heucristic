require "lsprotocol"

enum LSProtocol::MarkupKind
  def to_json(builder : JSON::Builder) : Nil
    builder.string(to_s.downcase)
  end
end
