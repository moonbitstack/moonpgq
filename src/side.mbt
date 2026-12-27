// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn step_order(
  ctx : Ctx,
  input : Array[Traverser],
  scope : Scope,
  comparators : Array[Comparator],
) -> Array[Traverser] {
  if comparators.any(fn(comparator) { comparator.order == Order::Shuffle }) {
    return input.rev_iter().to_array()
  }
  if scope == Scope::Local {
    let out : Array[Traverser] = []
    for traverser in input {
      match traverser.value {
        List(items) => {
          let sorted = items.copy()
          sorted.sort_by(fn(left, right) {
            compare_by(ctx, comparators, left, right)
          })
          out.push(advance(traverser, Value::List(sorted)))
        }
        _ => out.push(traverser)
      }
    }
    return out
  }
  let comparators = if comparators.is_empty() {
    [Comparator::of(By::identity())]
  } else {
    comparators
  }
  let out = input.copy()
  out.sort_by(fn(left, right) {
    compare_by(ctx, comparators, left.value, right.value)
  })
  out
}

///|
fn compare_by(
  ctx : Ctx,
  comparators : Array[Comparator],
  left : Value,
  right : Value,
) -> Int32 {
  for comparator in comparators {
    let left_key = try_read_by(ctx, comparator.by, left)
    let right_key = try_read_by(ctx, comparator.by, right)
    let order = left_key.compare(right_key)
    if order != 0 {
      return if comparator.order == Order::Desc { -order } else { order }
    }
  }
  0
}

///|
fn try_read_by(ctx : Ctx, by : By, value : Value) -> Value {
  read_by(ctx, by, value) catch {
    _ => Value::Nil
  }
}

///|
fn index_of_value(values : Array[Value], want : Value) -> Int32 {
  for index in 0..<values.length() {
    if values[index].equals(want) {
      return index
    }
  }
  -1
}

///|
fn step_group(
  ctx : Ctx,
  input : Array[Traverser],
  key : String?,
  comparators : Array[Comparator],
) -> Array[Traverser] raise Refused {
  let key_by = comparators
    .get(0)
    .map(fn(comparator) { comparator.by })
    .unwrap_or(By::identity())
  let value_by = comparators.get(1).map(fn(comparator) { comparator.by })
  let keys : Array[Value] = []
  let groups : Array[Array[Traverser]] = []
  for traverser in input {
    let group_key = read_by(ctx, key_by, traverser.value)
    match array_find(keys, fn(existing) { existing.equals(group_key) }) {
      Some(_) => groups[index_of_value(keys, group_key)].push(traverser)
      None => {
        keys.push(group_key)
        groups.push([traverser])
      }
    }
  }
  let entries : Array[(Value, Value)] = []
  for index in 0..<keys.length() {
    let items = groups[index]
    let value = match value_by {
      None => Value::List(items.map(fn(item) { item.value }))
      Some(by) =>
        match by.traversal {
          Some(traversal) => {
            let results = run_steps(ctx, items, traversal, 0)
            if is_reducing(traversal) {
              match results {
                [first, ..] => first.value
                _ => Value::List([])
              }
            } else {
              Value::List(results.map(fn(result) { result.value }))
            }
          }
          None =>
            Value::List(
              items.map(fn(item) raise Refused { read_by(ctx, by, item.value) }),
            )
        }
    }
    entries.push((keys[index], value))
  }
  let grouped = Value::Dict(entries)
  match key {
    Some(name) => {
      ctx.effects.push((name, [grouped]))
      []
    }
    None => [start_traverser(grouped)]
  }
}

///|
fn is_reducing(traversal : Traversal) -> Bool {
  match traversal.steps.get(traversal.steps.length() - 1) {
    Some(Count(_))
    | Some(Sum(_, _))
    | Some(Mean(_, _))
    | Some(Max(_, _))
    | Some(Min(_, _))
    | Some(Fold(_))
    | Some(Group(_, _))
    | Some(GroupCount(_, _)) => true
    _ => false
  }
}

///|
fn step_group_count(
  ctx : Ctx,
  input : Array[Traverser],
  key : String?,
  by : By?,
) -> Array[Traverser] raise Refused {
  let keys : Array[Value] = []
  let counts : Array[Int64] = []
  for traverser in input {
    let mapped = match by {
      Some(by) => read_by(ctx, by, traverser.value)
      None => traverser.value
    }
    match array_find(keys, fn(existing) { existing.equals(mapped) }) {
      Some(_) => {
        let index = index_of_value(keys, mapped)
        counts[index] = counts[index] + 1L
      }
      None => {
        keys.push(mapped)
        counts.push(1L)
      }
    }
  }
  let entries : Array[(Value, Value)] = []
  for index in 0..<keys.length() {
    entries.push((keys[index], Value::Int(counts[index])))
  }
  let counted = Value::Dict(entries)
  match key {
    Some(name) => {
      ctx.effects.push((name, [counted]))
      []
    }
    None => [start_traverser(counted)]
  }
}

///|
fn step_collect(
  ctx : Ctx,
  input : Array[Traverser],
  key : String,
  scope : Scope,
  by : By?,
) -> Array[Traverser] raise Refused {
  for traverser in input {
    match scope {
      Scope::Global => {
        let value = match by {
          Some(by) => read_by(ctx, by, traverser.value)
          None => traverser.value
        }
        ctx.push_effect(key, value)
      }
      Scope::Local =>
        match (traverser.value, by) {
          (List(items), Some(by)) =>
            for item in items {
              ctx.push_effect(key, read_by(ctx, by, item))
            }
          (List(items), None) =>
            for item in items {
              ctx.push_effect(key, item)
            }
          (value, Some(by)) => ctx.push_effect(key, read_by(ctx, by, value))
          (value, None) => ctx.push_effect(key, value)
        }
    }
  }
  input
}
