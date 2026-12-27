// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One vertex as the store keeps it: its id, its label and its properties.
pub(all) struct VertexRecord {
  id : @pgq.Value // Member `id` of `VertexRecord`.
  label : String // Member `label` of `VertexRecord`.
  properties : Array[(String, Array[@pgq.Value])] // Member `properties` of `VertexRecord`.
}

///|
/// One edge as the store keeps it.
pub(all) struct EdgeRecord {
  id : @pgq.Value // Member `id` of `EdgeRecord`.
  label : String // Member `label` of `EdgeRecord`.
  out_v : @pgq.Value // Member `out_v` of `EdgeRecord`.
  in_v : @pgq.Value // Member `in_v` of `EdgeRecord`.
  properties : Array[(String, Array[@pgq.Value])] // Member `properties` of `EdgeRecord`.
}

///|
/// A property graph in memory backed by `@moongraph` topology and secondary indexes.
pub struct Store {
  graph : @moongraph.Graph[Int32, Int32]
  uid : UInt64
  vertices : Array[VertexRecord?]
  edges : Array[EdgeRecord?]
  vertex_slots : Map[String, Int32]
  edge_slots : Map[String, Int32]
  indexes : Indexes
  mut slot_to_dense : Array[Int32?]
  mut next_vertex_id : Int64
  mut next_edge_id : Int64
  multi_valued : Bool
  meta_props : Map[String, Array[(String, @pgq.Value)]]
}

///|
let next_uid : Ref[UInt64] = Ref(1UL)

///|
/// Method `new` on `Store`.
pub fn Store::new() -> Store {
  Store::open()
}

///|
/// Method `open` on `Store`.
pub fn Store::open(
  directed~ : Bool = true,
  multi_valued~ : Bool = false,
) -> Store {
  let uid = next_uid.val
  next_uid.val = uid + 1UL
  {
    graph: @moongraph.Graph::new(directed~),
    uid,
    vertices: [],
    edges: [],
    vertex_slots: Map([]),
    edge_slots: Map([]),
    indexes: Indexes::new(),
    slot_to_dense: [],
    next_vertex_id: 1L,
    next_edge_id: 1L,
    multi_valued,
    meta_props: Map([]),
  }
}

///|
fn id_key(id : @pgq.Value) -> String {
  match id {
    Text(text) => "s:" + text
    Int(number) => "i:" + number.to_string()
    Double(number) => "d:" + @pgq.format_double(number)
    _ => "x:" + id.to_text()
  }
}

///|
fn Store::slot_of_vertex(self : Store, id : @pgq.Value) -> Int32? {
  self.vertex_slots.get(id_key(id))
}

///|
fn Store::slot_of_edge(self : Store, id : @pgq.Value) -> Int32? {
  self.edge_slots.get(id_key(id))
}

///|
fn Store::vertex_record(self : Store, id : @pgq.Value) -> VertexRecord? {
  match self.slot_of_vertex(id) {
    Some(slot) =>
      match self.vertices.get(slot) {
        Some(Some(record)) => Some(record)
        _ => None
      }
    None => None
  }
}

///|
fn Store::edge_record(self : Store, id : @pgq.Value) -> EdgeRecord? {
  match self.slot_of_edge(id) {
    Some(slot) =>
      match self.edges.get(slot) {
        Some(Some(record)) => Some(record)
        _ => None
      }
    None => None
  }
}

///|
fn Store::dense_of(self : Store, id : @pgq.Value) -> Int32? {
  match self.slot_of_vertex(id) {
    None => None
    Some(slot) =>
      match self.slot_to_dense.get(slot) {
        Some(Some(node)) => Some(node)
        _ => None
      }
  }
}

///|
fn Store::element_of_vertex(self : Store, record : VertexRecord) -> @pgq.Vertex {
  @pgq.Vertex::new(self, record.id, record.label)
}

///|
fn Store::element_of_edge(self : Store, record : EdgeRecord) -> @pgq.Edge {
  @pgq.Edge::new(self, record.id, record.label, record.out_v, record.in_v)
}

///|
fn label_matches(labels : Array[String], label : String) -> Bool {
  labels.is_empty() || labels.contains(label)
}

///|
fn Store::rebuild_dense(self : Store) -> Unit {
  let dense : Array[Int32?] = Array::make(self.vertices.length(), None)
  self.graph
  .nodes()
  .each(fn(node) {
    let slot = self.graph.node_data(node)
    if slot >= 0 && slot < dense.length() {
      dense[slot] = Some(node)
    }
  })
  self.slot_to_dense = dense
}

///|
fn Store::fresh_id(self : Store, for_vertex : Bool) -> @pgq.Value {
  let mut candidate = if for_vertex {
    self.next_vertex_id
  } else {
    self.next_edge_id
  }
  while true {
    let value = @pgq.Value::Int(candidate)
    if self.slot_of_vertex(value) is None && self.slot_of_edge(value) is None {
      if for_vertex {
        self.next_vertex_id = candidate + 1L
      } else {
        self.next_edge_id = candidate + 1L
      }
      return value
    }
    candidate = candidate + 1L
  }
  @pgq.Value::Nil
}

///|
fn put_entry(
  properties : Array[(String, Array[@pgq.Value])],
  key : String,
  values : Array[@pgq.Value],
) -> Array[(String, Array[@pgq.Value])] {
  let out : Array[(String, Array[@pgq.Value])] = []
  let mut replaced = false
  for entry in properties {
    if entry.0 == key {
      out.push((key, values))
      replaced = true
    } else {
      out.push(entry)
    }
  }
  if !replaced {
    out.push((key, values))
  }
  out
}

///|
fn drop_entry(
  properties : Array[(String, Array[@pgq.Value])],
  key : String,
) -> Array[(String, Array[@pgq.Value])] {
  properties.filter(fn(entry) { entry.0 != key })
}

///|
fn Store::update_vertex_props(
  self : Store,
  id : @pgq.Value,
  transform : (Array[(String, Array[@pgq.Value])]) -> Array[
    (String, Array[@pgq.Value]),
  ],
) -> Unit {
  match self.vertex_slots.get(id_key(id)) {
    Some(slot) =>
      match self.vertices.get(slot) {
        Some(Some(record)) => {
          let next_props = transform(record.properties)
          self.indexes.replace_props(slot, record.properties, next_props)
          self.vertices[slot] = Some({
            id: record.id,
            label: record.label,
            properties: next_props,
          })
        }
        _ => ()
      }
    None => ()
  }
}

///|
fn Store::update_edge_props(
  self : Store,
  id : @pgq.Value,
  transform : (Array[(String, Array[@pgq.Value])]) -> Array[
    (String, Array[@pgq.Value]),
  ],
) -> Unit {
  match self.edge_slots.get(id_key(id)) {
    Some(slot) =>
      match self.edges.get(slot) {
        Some(Some(record)) =>
          self.edges[slot] = Some({
            id: record.id,
            label: record.label,
            out_v: record.out_v,
            in_v: record.in_v,
            properties: transform(record.properties),
          })
        _ => ()
      }
    None => ()
  }
}

///|
fn Store::prune_edges(self : Store) -> Unit {
  for slot in 0..<self.edges.length() {
    match self.edges[slot] {
      Some(record) =>
        if self.slot_of_vertex(record.out_v) is None ||
          self.slot_of_vertex(record.in_v) is None {
          self.edges[slot] = None
          self.edge_slots.remove(id_key(record.id))
        }
      None => ()
    }
  }
}

///|
/// Method `put_meta_property` on `Store`.
pub fn Store::put_meta_property(
  self : Store,
  vertex_id : @pgq.Value,
  prop_key : String,
  meta_key : String,
  val : @pgq.Value,
) -> Unit {
  let mk = id_key(vertex_id) + "#" + prop_key
  let existing = self.meta_props.get(mk).unwrap_or([])
  let out : Array[(String, @pgq.Value)] = []
  let mut replaced = false
  for entry in existing {
    if entry.0 == meta_key {
      out.push((meta_key, val))
      replaced = true
    } else {
      out.push(entry)
    }
  }
  if !replaced {
    out.push((meta_key, val))
  }
  self.meta_props[mk] = out
}

///|
/// Method `meta_properties` on `Store`.
pub fn Store::meta_properties(
  self : Store,
  vertex_id : @pgq.Value,
  prop_key : String,
) -> Array[(String, @pgq.Value)] {
  self.meta_props.get(id_key(vertex_id) + "#" + prop_key).unwrap_or([])
}

///|
/// Method `add` on `Store`.
pub fn Store::add(
  self : Store,
  id : @pgq.Value,
  label : String,
  properties : Array[(String, @pgq.Value)],
) -> @pgq.Vertex {
  let vertex = @pgq.Graph::add_vertex(self, label, Some(id))
  for property in properties {
    @pgq.Graph::put_property(
      self,
      @pgq.Element::Vertex(vertex),
      property.0,
      property.1,
    )
  }
  vertex
}

///|
/// Method `connect` on `Store`.
pub fn Store::connect(
  self : Store,
  id : @pgq.Value,
  label : String,
  out_v : @pgq.Value,
  in_v : @pgq.Value,
  properties : Array[(String, @pgq.Value)],
) -> @pgq.Edge {
  let edge = @pgq.Graph::add_edge(self, out_v, label, in_v, Some(id))
  for property in properties {
    @pgq.Graph::put_property(
      self,
      @pgq.Element::Edge(edge),
      property.0,
      property.1,
    )
  }
  edge
}

///|
/// Method `add_property` on `Store`.
pub fn Store::add_property(
  self : Store,
  element : @pgq.Element,
  key : String,
  value : @pgq.Value,
) -> Unit {
  @pgq.Graph::append_property(self, element, key, value)
}
