require "../../spec_helper"
require "../../support/renamed"

private def everywhere(source : String, old : String, name : String, ways : Array(String)) : Nil
  ways.each do |way|
    source.should contain(way.delete('‸'))
    marked = source.sub(way.delete('‸'), way)
    {way => renamed(marked, name)}.should eq({way => source.gsub(old, name)})
  end
end

describe Heucristic::Server::Loop, "rename in macro code" do
  it "renames a local in every branch" do
    source = <<-'CR'
      def f(count : Int32) : Int32
        {% if flag?(:never) %}
          count += 1
        {% elsif flag?(:nor_this) %}
          count += 2
        {% else %}
          {% for n in [1, 2] %}
            count += {{ n }}
          {% end %}
        {% end %}
        {% begin %}
          puts "#{count}"
        {% end %}
        count
      end
      CR
    everywhere(source, "count", "total", ["f(‸count", "‸count += 1", "  ‸count\nend"])
  end

  {
    "f({% if flag?(:a) %} x {% else %} x + 1 {% end %})",
    "y = {% if flag?(:a) %} x {% else %} 1 {% end %}",
    "{% for n in [1] %} y = x.as({{ n }}) {% end %}",
    "{% verbatim do %} x {% end %}",
    "é = 1; {% if flag?(:a) %} é + x {% end %}",
  }.each do |line|
    it "renames a local in `#{line}`" do
      renamed("x = 1\n#{line}\nx‸", "zed").should eq("zed = 1\n#{line.gsub(/\bx\b/, "zed")}\nzed")
    end
  end

  it "refuses a local's new name that only a branch uses" do
    source = "x = 1\n{% if flag?(:a) %}\n  y = 2\n  x + y\n{% end %}\nx‸"
    renamed(source, "y").should eq("y already means something else here")
  end

  it "renames a type in macro expressions, macros and every branch" do
    source = <<-CR
      module Outer
        class Item
          CODE = 1
        end

        macro listed
          {{ Item.name }}
        end

        {% for name in Item.constants %}
          puts {{ name.stringify }}, Item.new
        {% end %}

        {% if flag?(:never) %}
          Item.new
        {% else %}
          Item::CODE
        {% end %}
      end

      puts {{ Outer::Item }}
      {% puts Outer::Item::CODE %}
      CR
    ways = ["class ‸Item", "{{ ‸Item", "Outer::‸Item }}", "Outer::‸Item::CODE"]
    everywhere(source, "Item", "Entry", ways)
  end

  it "leaves another type of the same name in macro code alone" do
    source = "class Item\nend\nmodule M\n  class Item\n  end\n  {{ Item }}\nend\n{{ Item }}"
    renamed(source.sub("class Item", "class ‸Item"), "Entry").should eq(
      "class Entry\nend\nmodule M\n  class Item\n  end\n  {{ Item }}\nend\n{{ Entry }}"
    )
  end

  it "renames an instance variable in every branch" do
    source = <<-CR
      class A
        @size = 1

        def f : Nil
          {% if flag?(:never) %}
            @size += 1
          {% else %}
            {% for n in [1] %} @size += {{ n }} {% end %}
          {% end %}
        end
      end
      CR
    everywhere(source, "@size", "@width", ["‸@size = 1"])
  end
end
