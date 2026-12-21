module Heucristic
  module Index
    macro shared_record(__name name, *properties)
      class {{ name.id }}
        {% for property in properties %}
          {% if !property.value.nil? || property.value.stringify == "nil" %}
            getter {{ property.var.id }} : {{ property.type }} = {{ property.value }}
          {% else %}
            getter {{ property.var.id }} : {{ property.type }}
          {% end %}
        {% end %}

        def initialize({{ properties.map { |field| "@#{field.id}".id }.splat }})
        end

        {{ yield }}

        def copy_with(
          {% for field in properties %}
            {{ field.var.id }} _{{ field.var.id }} = @{{ field.var.id }},
          {% end %}
        )
          self.class.new({{ properties.map { |field| "_#{field.var.id}".id }.splat }})
        end

        def_equals_and_hash {{ properties.map(&.var.id).splat }}
      end
    end
  end
end
