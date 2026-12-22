module Shown
  def shown : String
    to_s
  end
end

{% for name in %w[Char Symbol] %}
  struct {{ name.id }}
    include Shown
  end
{% end %}
