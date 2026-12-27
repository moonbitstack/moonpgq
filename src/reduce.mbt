// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn step_count(
  _ctx : Ctx,
  input : Array[Traverser],
  scope : Scope,
) -> Array[Traverser] {
  if scope == Scope::Global {
    let mut total = 0L
    for tr in input {
      total = total + tr.bulk
    }
    return [start_traverser(Value::Int(total))]
  }
  let out : Array[Traverser] = []
  for traverser in input {
    let count = match traverser.value {
      List(items) => items.length()
      Dict(entries) => entries.length()
      Text(text) => text.length()
      _ => 1
    }
    out.push(advance(traverser, Value::Int(count.to_int64())))
  }
  out
}

///|
fn numbers_of(
  ctx : Ctx,
  traversers : Array[Traverser],
  bys : Array[By],
) -> Array[Double] raise Refused {
  let out : Array[Double] = []
  for traverser in traversers {
    let value = if bys.is_empty() {
      traverser.value
    } else {
      read_by_at(ctx, bys, 0, traverser.value)
    }
    match value.as_double() {
      Some(number) => out.push(number)
      None => ()
    }
  }
  out
}

///|
fn mapped_values(
  ctx : Ctx,
  input : Array[Traverser],
  bys : Array[By],
) -> Array[Value] raise Refused {
  let out : Array[Value] = []
  for traverser in input {
    out.push(
      if bys.is_empty() {
        traverser.value
      } else {
        read_by_at(ctx, bys, 0, traverser.value)
      },
    )
  }
  out
}

///|
fn step_sum(
  ctx : Ctx,
  input : Array[Traverser],
  scope : Scope,
  bys : Array[By],
) -> Array[Traverser] raise Refused {
  if scope == Scope::Global {
    let values = mapped_values(ctx, input, bys)
    let mut int_total = 0L
    let mut double_total = 0.0
    let mut any_double = false
    let mut counted = 0
    for value in values {
      match value {
        Int(number) => {
          int_total = int_total + number
          double_total = double_total + number.to_double()
          counted = counted + 1
        }
        Double(number) => {
          any_double = true
          double_total = double_total + number
          counted = counted + 1
        }
        _ => ()
      }
    }
    if counted == 0 {
      return []
    }
    return [
      start_traverser(
        if any_double {
          Value::Double(double_total)
        } else {
          Value::Int(int_total)
        },
      ),
    ]
  }
  let out : Array[Traverser] = []
  for traverser in input {
    match traverser.value {
      List(items) => {
        let total = items
          .filter_map(fn(item) { item.as_double() })
          .fold(init=0.0, fn(a, b) { a + b })
        out.push(advance(traverser, Value::Double(total)))
      }
      _ => out.push(traverser)
    }
  }
  out
}

///|
fn step_mean(
  ctx : Ctx,
  input : Array[Traverser],
  scope : Scope,
  bys : Array[By],
) -> Array[Traverser] raise Refused {
  if scope == Scope::Global {
    let numbers = numbers_of(ctx, input, bys)
    if numbers.is_empty() {
      return []
    }
    let total = numbers.fold(init=0.0, fn(a, b) { a + b })
    return [
      start_traverser(Value::Double(total / numbers.length().to_double())),
    ]
  }
  let out : Array[Traverser] = []
  for traverser in input {
    match traverser.value {
      List(items) => {
        let numbers = items.filter_map(fn(item) { item.as_double() })
        let value = if numbers.is_empty() {
          Value::Nil
        } else {
          let total = numbers.fold(init=0.0, fn(a, b) { a + b })
          Value::Double(total / numbers.length().to_double())
        }
        out.push(advance(traverser, value))
      }
      _ => out.push(traverser)
    }
  }
  out
}

///|
fn step_extreme(
  ctx : Ctx,
  input : Array[Traverser],
  scope : Scope,
  bys : Array[By],
  want_max : Bool,
) -> Array[Traverser] raise Refused {
  if scope == Scope::Global {
    let mut best : Value? = None
    for traverser in input {
      let value = if bys.is_empty() {
        traverser.value
      } else {
        read_by_at(ctx, bys, 0, traverser.value)
      }
      guard value != Value::Nil else { continue }
      best = match best {
        None => Some(value)
        Some(current) =>
          if want_max {
            if value.compare(current) > 0 {
              Some(value)
            } else {
              Some(current)
            }
          } else if value.compare(current) < 0 {
            Some(value)
          } else {
            Some(current)
          }
      }
    }
    return match best {
      Some(value) => [start_traverser(value)]
      None => []
    }
  }
  let out : Array[Traverser] = []
  for traverser in input {
    match traverser.value {
      List(items) => {
        let mut best : Value? = None
        for item in items {
          guard item != Value::Nil else { continue }
          best = match best {
            None => Some(item)
            Some(current) =>
              if want_max {
                if item.compare(current) > 0 {
                  Some(item)
                } else {
                  Some(current)
                }
              } else if item.compare(current) < 0 {
                Some(item)
              } else {
                Some(current)
              }
          }
        }
        out.push(advance(traverser, best.unwrap_or(Value::Nil)))
      }
      _ => out.push(traverser)
    }
  }
  out
}

///|
fn step_fold(input : Array[Traverser], scope : Scope) -> Array[Traverser] {
  if scope == Scope::Global {
    return [
      start_traverser(Value::List(input.map(fn(traverser) { traverser.value }))),
    ]
  }
  input.map(fn(traverser) { advance(traverser, Value::List([traverser.value])) })
}
