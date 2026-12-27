// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn step_add_vertex(
  ctx : Ctx,
  input : Array[Traverser],
  label : String,
  properties : Array[(String, Value)],
) -> Array[Traverser] {
  let created = ctx.graph.add_vertex(label, None)
  for property in properties {
    ctx.graph.put_property(Element::Vertex(created), property.0, property.1)
  }
  let value = Value::Vertex(created)
  if input.is_empty() {
    [start_traverser(value)]
  } else {
    input.map(fn(traverser) { advance(traverser, value) })
  }
}

///|
fn step_add_edge(
  ctx : Ctx,
  input : Array[Traverser],
  label : String,
  properties : Array[(String, Value)],
  from : By?,
  to : By?,
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    let current = match traverser.value {
      Vertex(vertex) => vertex
      _ =>
        match
          traverser.path
          .rev_iter()
          .find_first(fn(value) {
            match value {
              Vertex(_) => true
              _ => false
            }
          }) {
          Some(Vertex(vertex)) => vertex
          _ =>
            raise Refused::Mismatch(
              "addE()",
              traverser.value.to_text(),
              "a vertex",
            )
        }
    }
    let from_vertex = resolve_endpoint(ctx, from, traverser, current)
    let to_vertex = resolve_endpoint(ctx, to, traverser, current)
    let edge = ctx.graph.add_edge(from_vertex.id(), label, to_vertex.id(), None)
    for property in properties {
      ctx.graph.put_property(Element::Edge(edge), property.0, property.1)
    }
    out.push(advance(traverser, Value::Edge(edge)))
  }
  out
}

///|
fn resolve_endpoint(
  ctx : Ctx,
  endpoint : By?,
  traverser : Traverser,
  fallback : Vertex,
) -> Vertex raise Refused {
  match endpoint {
    None => fallback
    Some(by) =>
      match by.key {
        Some(name) =>
          match lookup_label(traverser, name, Pop::Last) {
            Some(Vertex(vertex)) => vertex
            _ => raise Refused::Mismatch("addE()", name, "a labelled vertex")
          }
        None =>
          match by.traversal {
            Some(traversal) =>
              match run_on(ctx, traversal, traverser) {
                [first, ..] =>
                  match first.value {
                    Vertex(vertex) => vertex
                    _ =>
                      raise Refused::Mismatch(
                        "addE()",
                        first.value.to_text(),
                        "a vertex",
                      )
                  }
                _ =>
                  raise Refused::Mismatch("addE()", "no vertex", "one vertex")
              }
            None => fallback
          }
      }
  }
}

///|
fn step_property(
  ctx : Ctx,
  input : Array[Traverser],
  key : String,
  value : Value,
  cardinality : Cardinality,
) -> Array[Traverser] raise Refused {
  for traverser in input {
    let element = require_element("property()", traverser.value)
    match cardinality {
      Single => ctx.graph.put_property(element, key, value)
      List | Set => ctx.graph.append_property(element, key, value)
    }
  }
  input
}

///|
fn step_drop(ctx : Ctx, input : Array[Traverser]) -> Array[Traverser] {
  for traverser in input {
    match traverser.value {
      Vertex(vertex) => ctx.graph.drop_vertex(vertex.id())
      Edge(edge) => ctx.graph.drop_edge(edge.id())
      _ => ()
    }
  }
  []
}

///|
fn step_inject(
  values : Array[Value],
  input : Array[Traverser],
) -> Array[Traverser] {
  let out : Array[Traverser] = values.map(start_traverser)
  out.append(input)
  out
}

///|
fn step_side_effect(
  ctx : Ctx,
  input : Array[Traverser],
  inner : Traversal,
) -> Array[Traverser] raise Refused {
  for traverser in input {
    run_on(ctx, inner, traverser) |> ignore
  }
  input
}

///|
fn step_cap(ctx : Ctx, keys : Array[String]) -> Array[Traverser] {
  if keys.length() == 1 {
    let collected = ctx.effect(keys[0])
    let single = match collected {
      [only] =>
        match only {
          Dict(_) => Some(only)
          _ => None
        }
      _ => None
    }
    let value = match single {
      Some(value) => value
      None => Value::List(collected)
    }
    return [start_traverser(value)]
  }
  let entries : Array[(Value, Value)] = keys.map(fn(key) {
    (Value::Text(key), Value::List(ctx.effect(key)))
  })
  [start_traverser(Value::Dict(entries))]
}

///|
fn step_project(
  ctx : Ctx,
  input : Array[Traverser],
  keys : Array[String],
  bys : Array[By],
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    let entries : Array[(Value, Value)] = []
    for index in 0..<keys.length() {
      let mapped = if bys.is_empty() {
        traverser.value
      } else {
        read_by_at(ctx, bys, index, traverser.value)
      }
      entries.push((Value::Text(keys[index]), mapped))
    }
    out.push(advance(traverser, Value::Dict(entries)))
  }
  out
}

///|
fn step_map(
  ctx : Ctx,
  input : Array[Traverser],
  inner : Traversal,
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    match run_on(ctx, inner, traverser) {
      [first, ..] => out.push(first)
      _ => ()
    }
  }
  out
}

///|
fn step_flat_map(
  ctx : Ctx,
  input : Array[Traverser],
  inner : Traversal,
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    for result in run_on(ctx, inner, traverser) {
      out.push(result)
    }
  }
  out
}

///|
fn step_local(
  ctx : Ctx,
  input : Array[Traverser],
  inner : Traversal,
) -> Array[Traverser] raise Refused {
  step_flat_map(ctx, input, inner)
}
