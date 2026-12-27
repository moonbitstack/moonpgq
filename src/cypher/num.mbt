// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn arith(
  left : @pgq.Value,
  right : @pgq.Value,
  operator : String,
) -> @pgq.Value {
  let a = number_of(left)
  let b = number_of(right)
  match (a, b) {
    (Some(a), Some(b)) => {
      let both_int = left is @pgq.Value::Int(_) && right is @pgq.Value::Int(_)
      match operator {
        "+" =>
          if both_int {
            @pgq.Value::Int(a.to_int64() + b.to_int64())
          } else {
            @pgq.Value::Double(a + b)
          }
        "-" =>
          if both_int {
            @pgq.Value::Int(a.to_int64() - b.to_int64())
          } else {
            @pgq.Value::Double(a - b)
          }
        "*" =>
          if both_int {
            @pgq.Value::Int(a.to_int64() * b.to_int64())
          } else {
            @pgq.Value::Double(a * b)
          }
        "/" =>
          if both_int && b != 0.0 {
            @pgq.Value::Int(a.to_int64() / b.to_int64())
          } else if b == 0.0 {
            @pgq.Value::Nil
          } else {
            @pgq.Value::Double(a / b)
          }
        "%" =>
          if b == 0.0 {
            @pgq.Value::Nil
          } else if both_int {
            @pgq.Value::Int(a.to_int64() % b.to_int64())
          } else {
            @pgq.Value::Double(a % b)
          }
        "^" => @pgq.Value::Double(pow(a, b))
        _ => @pgq.Value::Nil
      }
    }
    _ => @pgq.Value::Nil
  }
}

///|
fn pow(base : Double, exponent : Double) -> Double {
  let mut whole = exponent.to_int()
  let mut result = 1.0
  let mut factor = base
  let mut negative = false
  if whole < 0 {
    negative = true
    whole = -whole
  }
  while whole > 0 {
    if whole % 2 == 1 {
      result = result * factor
    }
    factor = factor * factor
    whole = whole / 2
  }
  if negative {
    1.0 / result
  } else {
    result
  }
}

///|
fn round_half_up(value : Double) -> Double {
  if value < 0.0 {
    -floor_of(-value + 0.5)
  } else {
    floor_of(value + 0.5)
  }
}

///|
fn floor_of(value : Double) -> Double {
  let whole = value.to_int()
  let truncated = whole.to_double()
  if truncated > value {
    truncated - 1.0
  } else {
    truncated
  }
}

///|
fn ceil_of(value : Double) -> Double {
  let whole = value.to_int()
  let truncated = whole.to_double()
  if truncated < value {
    truncated + 1.0
  } else {
    truncated
  }
}

///|
fn parse_integer(text : String) -> Int64 {
  let mut total = 0L
  let mut negative = false
  for index in 0..<text.length() {
    let ch = text.get_char(index).unwrap_or(' ')
    if ch == '-' && index == 0 {
      negative = true
    } else if ch >= '0' && ch <= '9' {
      total = total * 10L + (ch.to_int().to_int64() - '0'.to_int().to_int64())
    }
  }
  if negative {
    -total
  } else {
    total
  }
}
