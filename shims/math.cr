module Math
  def min(value1 : T, value2 : U) : T | U forall T, U
  end

  def max(value1 : T, value2 : U) : T | U forall T, U
  end
end

module Math
  def pw2ceil(v : Int::Primitive) : typeof(v)
  end
end

module Math
  def sin(value) : Float64
  end

  def cos(value) : Float64
  end

  def tan(value) : Float64
  end

  def asin(value) : Float64
  end

  def acos(value) : Float64
  end

  def atan(value) : Float64
  end

  def sinh(value) : Float64
  end

  def cosh(value) : Float64
  end

  def tanh(value) : Float64
  end

  def asinh(value) : Float64
  end

  def acosh(value) : Float64
  end

  def atanh(value) : Float64
  end

  def exp(value) : Float64
  end

  def exp2(value) : Float64
  end

  def expm1(value) : Float64
  end

  def log10(value) : Float64
  end

  def log1p(value) : Float64
  end

  def cbrt(value) : Float64
  end

  def erf(value) : Float64
  end

  def erfc(value) : Float64
  end

  def logb(value) : Float64
  end

  def besselj0(value) : Float64
  end

  def besselj1(value) : Float64
  end

  def bessely0(value) : Float64
  end

  def hypot(value1, value2) : Float64
  end

  def ldexp(value, exp) : Float64
  end

  def scalbn(value, exp) : Float64
  end

  def ilogb(value) : Int32
  end

  def frexp(value) : {Float64, Int32}
  end

  def copysign(value1 : Float32, value2 : Float32) : Float32
  end

  def copysign(value1, value2) : Float64
  end

  def fma(value1, value2, value3) : Float64
  end

  def lgamma(value : Float32) : Float32
  end

  def isqrt(value : Int::Primitive) : typeof(value)
  end
end
