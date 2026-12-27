// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Static property value types for ISO/IEC 39075:2024 GQL `GRAPH TYPE` schemas.
#derive(Eq)
pub(all) enum ValueType {
  Int // Member `Int` of `ValueType`.
  Float // Member `Float` of `ValueType`.
  Bool // Member `Bool` of `ValueType`.
  String // Member `String` of `ValueType`.
  Any // Member `Any` of `ValueType`.
}

///|
/// Property constraint inside a vertex or edge type specification.
#derive(Eq)
pub(all) struct PropSpec {
  name : String // Member `name` of `PropSpec`.
  val_type : ValueType // Member `val_type` of `PropSpec`.
  not_null : Bool // Member `not_null` of `PropSpec`.
  unique : Bool // Member `unique` of `PropSpec`.
}

///|
/// Vertex type specification inside a `GRAPH TYPE`.
#derive(Eq)
pub(all) struct VertexTypeSpec {
  label : String // Member `label` of `VertexTypeSpec`.
  props : Array[PropSpec] // Member `props` of `VertexTypeSpec`.
}

///|
/// Directed edge type specification `(src_label)-[label]->(dst_label)`.
#derive(Eq)
pub(all) struct EdgeTypeSpec {
  label : String // Member `label` of `EdgeTypeSpec`.
  src_label : String // Member `src_label` of `EdgeTypeSpec`.
  dst_label : String // Member `dst_label` of `EdgeTypeSpec`.
  props : Array[PropSpec] // Member `props` of `EdgeTypeSpec`.
}

///|
/// ISO/IEC 39075:2024 GQL `GRAPH TYPE` definition (`OPEN` or `CLOSED`).
#derive(Eq)
pub(all) struct GraphType {
  name : String // Member `name` of `GraphType`.
  closed : Bool // Member `closed` of `GraphType`.
  vertices : Array[VertexTypeSpec] // Member `vertices` of `GraphType`.
  edges : Array[EdgeTypeSpec] // Member `edges` of `GraphType`.
}

///|
/// Method `new` on `GraphType`.
pub fn GraphType::new(name : String, closed~ : Bool = true) -> GraphType {
  { name, closed, vertices: [], edges: [], }
}

///|
/// Method `add_vertex` on `GraphType`.
pub fn GraphType::add_vertex(
  self : GraphType,
  label : String,
  props : Array[PropSpec],
) -> Unit {
  self.vertices.push({ label, props, })
}

///|
/// Method `add_edge` on `GraphType`.
pub fn GraphType::add_edge(
  self : GraphType,
  label : String,
  src_label : String,
  dst_label : String,
  props~ : Array[PropSpec] = [],
) -> Unit {
  self.edges.push({ label, src_label, dst_label, props, })
}

///|
fn matches_value_type(val : @moonpgq.Value, ty : ValueType) -> Bool {
  match ty {
    ValueType::Any => true
    ValueType::Int => val is @moonpgq.Value::Int(_)
    ValueType::Float =>
      val is @moonpgq.Value::Double(_) || val is @moonpgq.Value::Int(_)
    ValueType::Bool => val is @moonpgq.Value::Bool(_)
    ValueType::String => val is @moonpgq.Value::Text(_)
  }
}

///|
fn find_vertex_spec(schema : GraphType, label : String) -> VertexTypeSpec? {
  for v in schema.vertices {
    if v.label == label {
      return Some(v)
    }
  }
  None
}

///|
fn find_edge_spec(schema : GraphType, label : String) -> EdgeTypeSpec? {
  for e in schema.edges {
    if e.label == label {
      return Some(e)
    }
  }
  None
}

///|
/// Validates a property map against `PropSpec` declarations.
fn check_props(
  context : String,
  props : Array[(String, Array[@moonpgq.Value])],
  specs : Array[PropSpec],
  closed : Bool,
) -> Unit raise @moonpgq.Refused {
  for spec in specs {
    let val = @moonpgq.find_property(props, spec.name)
      .bind(fn(xs) { xs.get(0) })
      .unwrap_or(@moonpgq.Value::Nil)
    if val is @moonpgq.Value::Nil {
      if spec.not_null {
        raise @moonpgq.Refused::Mismatch(
          context,
          "NULL for " + spec.name,
          "NOT NULL",
        )
      }
    } else if !matches_value_type(val, spec.val_type) {
      raise @moonpgq.Refused::Mismatch(
        context,
        val.to_text(),
        "property " + spec.name + " type mismatch",
      )
    }
  }
  if closed {
    for entry in props {
      if !specs.any(fn(s) { s.name == entry.0 }) {
        raise @moonpgq.Refused::Mismatch(
          context,
          entry.0,
          "a declared property in CLOSED graph type",
        )
      }
    }
  }
}

///|
/// Validates an entire graph against a `GraphType` schema, including `UNIQUE` keys
/// and endpoint label closure.
pub fn validate_graph(
  graph : &@moonpgq.Graph,
  schema : GraphType,
) -> Unit raise @moonpgq.Refused {
  let unique_seen : Map[String, Bool] = Map([])
  let mut err : @moonpgq.Refused? = None
  graph
  .vertices()
  .each(fn(v) {
    if err is Some(_) {
      return
    }
    match find_vertex_spec(schema, v.label()) {
      None =>
        if schema.closed {
          err = Some(
            @moonpgq.Refused::Mismatch(
              "GRAPH TYPE " + schema.name,
              v.label(),
              "a declared vertex label",
            ),
          )
        }
      Some(spec) => {
        check_props(
          "vertex:" + v.label(),
          v.properties(),
          spec.props,
          schema.closed,
        ) catch {
          e => {
            err = Some(e)
            return
          }
        }
        for ps in spec.props {
          if ps.unique {
            match v.property(ps.name) {
              Some(val) if !(val is @moonpgq.Value::Nil) => {
                let uk = v.label() + "." + ps.name + "=" + val.to_text()
                if unique_seen.contains(uk) {
                  err = Some(
                    @moonpgq.Refused::Mismatch(
                      "UNIQUE " + v.label() + "." + ps.name,
                      val.to_text(),
                      "a unique value",
                    ),
                  )
                  return
                }
                unique_seen[uk] = true
              }
              _ => ()
            }
          }
        }
      }
    }
  })
  if err is Some(e) {
    raise e
  }
  graph
  .edges()
  .each(fn(e) {
    if err is Some(_) {
      return
    }
    match find_edge_spec(schema, e.label()) {
      None =>
        if schema.closed {
          err = Some(
            @moonpgq.Refused::Mismatch(
              "GRAPH TYPE " + schema.name,
              e.label(),
              "a declared edge label",
            ),
          )
        }
      Some(spec) => {
        match (e.out_vertex(), e.in_vertex()) {
          (Some(sv), Some(dv)) =>
            if sv.label() != spec.src_label || dv.label() != spec.dst_label {
              err = Some(
                @moonpgq.Refused::Mismatch(
                  "edge:" + e.label(),
                  sv.label() + "->" + dv.label(),
                  spec.src_label + "->" + spec.dst_label,
                ),
              )
              return
            }
          _ => ()
        }
        check_props(
          "edge:" + e.label(),
          e.properties(),
          spec.props,
          schema.closed,
        ) catch {
          ex => err = Some(ex)
        }
      }
    }
  })
  if err is Some(e) {
    raise e
  }
}

///|
/// Checks a proposed vertex insertion against `schema`.
pub fn check_vertex_write(
  schema : GraphType,
  label : String,
  props : Array[(String, Array[@moonpgq.Value])],
) -> Unit raise @moonpgq.Refused {
  match find_vertex_spec(schema, label) {
    None =>
      if schema.closed {
        raise @moonpgq.Refused::Mismatch(
          "GRAPH TYPE " + schema.name,
          label,
          "a declared vertex label",
        )
      }
    Some(spec) =>
      check_props("vertex:" + label, props, spec.props, schema.closed)
  }
}

///|
/// Checks a proposed edge insertion against `schema`.
pub fn check_edge_write(
  schema : GraphType,
  label : String,
  src_label : String,
  dst_label : String,
  props : Array[(String, Array[@moonpgq.Value])],
) -> Unit raise @moonpgq.Refused {
  match find_edge_spec(schema, label) {
    None =>
      if schema.closed {
        raise @moonpgq.Refused::Mismatch(
          "GRAPH TYPE " + schema.name,
          label,
          "a declared edge label",
        )
      }
    Some(spec) => {
      if src_label != spec.src_label || dst_label != spec.dst_label {
        raise @moonpgq.Refused::Mismatch(
          "edge:" + label,
          src_label + "->" + dst_label,
          spec.src_label + "->" + spec.dst_label,
        )
      }
      check_props("edge:" + label, props, spec.props, schema.closed)
    }
  }
}
