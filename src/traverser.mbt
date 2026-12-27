// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One value on its way through the traversal, with bulk multiplicity, the labels
/// it collected, and the walk it took.
pub(all) struct Traverser {
  value : Value // Member `value` of `Traverser`.
  path : Array[Value] // Member `path` of `Traverser`.
  labels : Array[(String, Int32, Value)] // Member `labels` of `Traverser`.
  loops : Int32 // Member `loops` of `Traverser`.
  bulk : Int64 // Member `bulk` of `Traverser`.
}

///|
/// Method `value` on `Traverser`.
pub fn Traverser::value(self : Traverser) -> Value {
  self.value
}

///|
/// Method `bulk` on `Traverser`.
pub fn Traverser::bulk(self : Traverser) -> Int64 {
  self.bulk
}

///|
fn start_traverser(value : Value) -> Traverser {
  { value, path: [value], labels: [], loops: 0, bulk: 1L, }
}

///|
/// A step that produced a new value extends the walk.
fn advance(traverser : Traverser, value : Value) -> Traverser {
  {
    value,
    path: traverser.path + [value],
    labels: traverser.labels,
    loops: traverser.loops,
    bulk: traverser.bulk,
  }
}

///|
fn relabel(traverser : Traverser, name : String) -> Traverser {
  let at = traverser.path.length() - 1
  {
    value: traverser.value,
    path: traverser.path,
    labels: traverser.labels + [(name, at, traverser.value)],
    loops: traverser.loops,
    bulk: traverser.bulk,
  }
}

///|
/// Coalesces traversers positioned at the same value with identical labels and
/// loop count by summing their `bulk` multiplicities.
pub fn merge_bulk(input : Array[Traverser]) -> Array[Traverser] {
  if input.length() <= 1 {
    return input
  }
  let buckets : Map[String, Int32] = Map([])
  let out : Array[Traverser] = []
  for tr in input {
    let mut k = tr.value.key() + "#" + tr.loops.to_string()
    if !tr.labels.is_empty() {
      let buf = StringBuilder()
      buf.write_string(k)
      for entry in tr.labels {
        buf.write_string("|")
        buf.write_string(entry.0)
        buf.write_string("=")
        buf.write_string(entry.2.key())
      }
      k = buf.to_string()
    }
    match buckets.get(k) {
      Some(idx) => {
        let cur = out[idx]
        out[idx] = {
          value: cur.value,
          path: cur.path,
          labels: cur.labels,
          loops: cur.loops,
          bulk: cur.bulk + tr.bulk,
        }
      }
      None => {
        buckets[k] = out.length()
        out.push(tr)
      }
    }
  }
  out
}

///|
/// Expands bulked traversers back to individual unit-bulk copies for steps
/// requiring per-element ordering or path sensitivity.
fn expand_bulk(input : Array[Traverser]) -> Array[Traverser] {
  let mut any_bulked = false
  for tr in input {
    if tr.bulk > 1L {
      any_bulked = true
      break
    }
  }
  if !any_bulked {
    return input
  }
  let out : Array[Traverser] = []
  for tr in input {
    let unit : Traverser = {
      value: tr.value,
      path: tr.path,
      labels: tr.labels,
      loops: tr.loops,
      bulk: 1L,
    }
    for _i = 0L; _i < tr.bulk; _i = _i + 1L {
      out.push(unit)
    }
  }
  out
}

///|
/// The state one query runs in: the graph, side effects, sack, and budget.
pub struct Ctx {
  graph : &Graph
  effects : Array[(String, Array[Value])]
  mut sack : Value
  budget : Budget
}

///|
fn Ctx::new(graph : &Graph, limits~ : Limits = Limits::default()) -> Ctx {
  { graph, effects: [], sack: Value::Nil, budget: Budget::new(limits~), }
}

///|
fn Ctx::push_effect(self : Ctx, key : String, value : Value) -> Unit {
  match array_find(self.effects, fn(entry) { entry.0 == key }) {
    Some(entry) => entry.1.push(value)
    None => self.effects.push((key, [value]))
  }
}

///|
fn Ctx::effect(self : Ctx, key : String) -> Array[Value] {
  array_find(self.effects, fn(entry) { entry.0 == key })
  .map(fn(entry) { entry.1 })
  .unwrap_or([])
}

///|
/// What a query returns: the results and the side effects that were not capped.
pub(all) struct Outcome {
  values : Array[Value] // Member `values` of `Outcome`.
  side_effects : Array[(String, Value)] // Member `side_effects` of `Outcome`.
}

///|
/// The value bound to a label by `as()`, honouring how many of them to take.
fn lookup_label(traverser : Traverser, name : String, pop : Pop) -> Value? {
  let matches = traverser.labels.filter(fn(entry) { entry.0 == name })
  match pop {
    Pop::First => matches.get(0).map(fn(entry) { entry.2 })
    Pop::Last | Pop::Mixed =>
      matches.get(matches.length() - 1).map(fn(entry) { entry.2 })
    Pop::All =>
      if matches.is_empty() {
        None
      } else {
        Some(Value::List(matches.map(fn(entry) { entry.2 })))
      }
  }
}

///|
fn read_by(ctx : Ctx, by : By, value : Value) -> Value raise Refused {
  match by.key {
    Some(key) =>
      match value.element() {
        Some(element) => element.property(key).unwrap_or(Value::Nil)
        None => Value::Nil
      }
    None =>
      match by.token {
        Some(token) => read_token(token, value)
        None =>
          match by.column {
            Some(column) =>
              match value {
                Dict(entries) =>
                  if column == Column::Keys {
                    Value::List(entries.map(fn(entry) { entry.0 }))
                  } else {
                    Value::List(entries.map(fn(entry) { entry.1 }))
                  }
                _ => value
              }
            None =>
              match by.traversal {
                Some(traversal) =>
                  match run_steps(ctx, [start_traverser(value)], traversal, 0) {
                    [first, ..] => first.value
                    _ => Value::Nil
                  }
                None => value
              }
          }
      }
  }
}

///|
fn read_token(token : Token, value : Value) -> Value {
  match token {
    Token::Id =>
      match value {
        Vertex(vertex) => vertex.id()
        Edge(edge) => edge.id()
        _ => Value::Nil
      }
    Token::Label =>
      match value {
        Vertex(vertex) => Value::Text(vertex.label())
        Edge(edge) => Value::Text(edge.label())
        _ => Value::Nil
      }
    Token::Key =>
      match value {
        Property(property) => Value::Text(property.key())
        _ => Value::Nil
      }
    Token::Value =>
      match value {
        Property(property) => property.value()
        _ => Value::Nil
      }
  }
}

///|
fn read_by_at(
  ctx : Ctx,
  bys : Array[By],
  index : Int32,
  value : Value,
) -> Value raise Refused {
  if bys.is_empty() {
    value
  } else {
    read_by(ctx, bys[index % bys.length()], value)
  }
}

///|
fn require_element(step : String, value : Value) -> Element raise Refused {
  match value.element() {
    Some(element) => element
    None =>
      raise Refused::Mismatch(step, value.to_text(), "a vertex or an edge")
  }
}

///|
fn require_vertex(step : String, value : Value) -> Vertex raise Refused {
  match value {
    Vertex(vertex) => vertex
    _ => raise Refused::Mismatch(step, value.to_text(), "a vertex")
  }
}

///|
fn require_edge(step : String, value : Value) -> Edge raise Refused {
  match value {
    Edge(edge) => edge
    _ => raise Refused::Mismatch(step, value.to_text(), "an edge")
  }
}
