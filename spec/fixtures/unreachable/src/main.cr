class Thing
  def used : Int32
    1
  end

  def unused : Int32
    2
  end

  def extra : Int32
    3
  end
end

Thing.new.used

{% if flag?(:extra_check) %}
  Thing.new.extra
{% end %}
