// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A vertex of a property graph.
///
/// The element is a handle: it carries the graph it belongs to and its id, and
/// asks the graph for label and properties. A traversal can therefore move
/// elements through steps without copying them, and a write through one step is
/// visible to the next.
pub struct Vertex {
  graph : &Graph
  id : Value
  label : String
}

///|
/// Creates a vertex handle for a graph and an id.
pub fn Vertex::new(graph : &Graph, id : Value, label : String) -> Vertex {
  { graph, id, label, }
}

///|
/// The vertex id.
pub fn Vertex::id(self : Vertex) -> Value {
  self.id
}

///|
/// The vertex label.
pub fn Vertex::label(self : Vertex) -> String {
  self.label
}

///|
/// The graph this vertex belongs to.
pub fn Vertex::graph(self : Vertex) -> &Graph {
  self.graph
}

///|
/// Every property, in insertion order, with all values of a multi-valued key.
pub fn Vertex::properties(self : Vertex) -> Array[(String, Array[Value])] {
  self.graph.vertex_properties(self.id)
}

///|
/// Every value of a property key.
pub fn Vertex::values(self : Vertex, key : String) -> Array[Value] {
  find_property(self.properties(), key).unwrap_or([])
}

///|
/// The first value of a property, or `None` when it is absent.
pub fn Vertex::property(self : Vertex, key : String) -> Value? {
  self.values(key).get(0)
}

///|
/// True when both vertices belong to the same graph and have the same id.
pub fn Vertex::equals(self : Vertex, other : Vertex) -> Bool {
  self.graph.uid() == other.graph.uid() && self.id.equals(other.id)
}

///|
/// The vertex id rendered as text.
pub fn Vertex::key(self : Vertex) -> String {
  self.id.to_text()
}

///|
/// Renders the vertex as `v[id]`.
pub fn Vertex::to_text(self : Vertex) -> String {
  "v[" + self.id.to_text() + "]"
}

///|
pub impl Show for Vertex with fn to_string(self) {
  self.to_text()
}

///|
/// An edge of a property graph, with the ids of the vertices at its ends.
pub struct Edge {
  graph : &Graph
  id : Value
  label : String
  out_v : Value
  in_v : Value
}

///|
/// Creates an edge handle for a graph and an id.
pub fn Edge::new(
  graph : &Graph,
  id : Value,
  label : String,
  out_v : Value,
  in_v : Value,
) -> Edge {
  { graph, id, label, out_v, in_v, }
}

///|
/// The edge id.
pub fn Edge::id(self : Edge) -> Value {
  self.id
}

///|
/// The edge label.
pub fn Edge::label(self : Edge) -> String {
  self.label
}

///|
/// The graph this edge belongs to.
pub fn Edge::graph(self : Edge) -> &Graph {
  self.graph
}

///|
/// The id of the vertex the edge starts at.
pub fn Edge::out_id(self : Edge) -> Value {
  self.out_v
}

///|
/// The id of the vertex the edge ends at.
pub fn Edge::in_id(self : Edge) -> Value {
  self.in_v
}

///|
/// The vertex at the out end, if it exists.
pub fn Edge::out_vertex(self : Edge) -> Vertex? {
  self.graph.vertex(self.out_v)
}

///|
/// The vertex at the in end, if it exists.
pub fn Edge::in_vertex(self : Edge) -> Vertex? {
  self.graph.vertex(self.in_v)
}

///|
/// Every property in insertion order, with all values of a multi-valued key.
pub fn Edge::properties(self : Edge) -> Array[(String, Array[Value])] {
  self.graph.edge_properties(self.id)
}

///|
/// Every value of a property key.
pub fn Edge::values(self : Edge, key : String) -> Array[Value] {
  find_property(self.properties(), key).unwrap_or([])
}

///|
/// The first value of a property, or `None` when it is absent.
pub fn Edge::property(self : Edge, key : String) -> Value? {
  self.values(key).get(0)
}

///|
/// True when both edges belong to the same graph and have the same id.
pub fn Edge::equals(self : Edge, other : Edge) -> Bool {
  self.graph.uid() == other.graph.uid() && self.id.equals(other.id)
}

///|
/// The edge id rendered as text.
pub fn Edge::key(self : Edge) -> String {
  self.id.to_text()
}

///|
/// Renders the edge as `e[id]`.
pub fn Edge::to_text(self : Edge) -> String {
  "e[" + self.id.to_text() + "]"
}

///|
pub impl Show for Edge with fn to_string(self) {
  self.to_text()
}

///|
/// A vertex or an edge, for the steps that accept either.
pub(all) enum Element {
  /// A vertex element.
  Vertex(Vertex)
  /// An edge element.
  Edge(Edge)
}

///|
/// The element id.
pub fn Element::id(self : Element) -> Value {
  match self {
    Vertex(vertex) => vertex.id()
    Edge(edge) => edge.id()
  }
}

///|
/// The element label.
pub fn Element::label(self : Element) -> String {
  match self {
    Vertex(vertex) => vertex.label()
    Edge(edge) => edge.label()
  }
}

///|
/// Every property of the element in insertion order.
pub fn Element::properties(self : Element) -> Array[(String, Array[Value])] {
  match self {
    Vertex(vertex) => vertex.properties()
    Edge(edge) => edge.properties()
  }
}

///|
/// The first value of a property key, if any.
pub fn Element::property(self : Element, key : String) -> Value? {
  match self {
    Vertex(vertex) => vertex.property(key)
    Edge(edge) => edge.property(key)
  }
}

///|
/// Renders the element the way results display it.
pub fn Element::to_text(self : Element) -> String {
  match self {
    Vertex(vertex) => vertex.to_text()
    Edge(edge) => edge.to_text()
  }
}

///|
/// Wraps the element back into a `Value`.
pub fn Element::to_value(self : Element) -> Value {
  match self {
    Vertex(vertex) => Value::Vertex(vertex)
    Edge(edge) => Value::Edge(edge)
  }
}

///|
/// The id rendered as text.
pub fn Element::key(self : Element) -> String {
  match self {
    Vertex(vertex) => "v:" + vertex.key()
    Edge(edge) => "e:" + edge.key()
  }
}

///|
/// One property of an element: the key and one of its values.
pub struct Property {
  key : String
  value : Value
}

///|
/// Creates a property key and value pair.
pub fn Property::new(key : String, value : Value) -> Property {
  { key, value, }
}

///|
/// The property key.
pub fn Property::key(self : Property) -> String {
  self.key
}

///|
/// The property value.
pub fn Property::value(self : Property) -> Value {
  self.value
}

///|
/// Renders the property as `p[key->value]`.
pub fn Property::to_text(self : Property) -> String {
  "p[" + self.key + "->" + self.value.to_text() + "]"
}

///|
pub impl Show for Property with fn to_string(self) {
  self.to_text()
}

///|
/// The walk a traverser took, one value per step that changed it.
pub struct Path {
  objects : Array[Value]
}

///|
/// Creates a path from its objects.
pub fn Path::new(objects : Array[Value]) -> Path {
  { objects, }
}

///|
/// The path objects, from first to last.
pub fn Path::objects(self : Path) -> Array[Value] {
  self.objects
}

///|
/// The object at an index, if the path is that long.
pub fn Path::at(self : Path, index : Int32) -> Value? {
  self.objects.get(index)
}

///|
/// How many objects the path holds.
pub fn Path::size(self : Path) -> Int32 {
  self.objects.length()
}

///|
/// Renders the path as `path[...]`.
pub fn Path::to_text(self : Path) -> String {
  "path[" + self.objects.map(fn(object) { object.to_text() }).join(", ") + "]"
}

///|
pub impl Show for Path with fn to_string(self) {
  self.to_text()
}

///|
/// The element inside the value, if the value is a vertex or edge.
pub fn Value::element(self : Value) -> Element? {
  match self {
    Vertex(vertex) => Some(Element::Vertex(vertex))
    Edge(edge) => Some(Element::Edge(edge))
    _ => None
  }
}

///|
/// The first item a test accepts, or nothing. Arrays have `search_by` for the
/// index; steps that want the item itself read better with this.
fn[T] array_find(items : Array[T], accept : (T) -> Bool) -> T? {
  for item in items {
    if accept(item) {
      return Some(item)
    }
  }
  None
}

///|
/// Every value stored under a property key, or nothing when the key is absent.
pub fn find_property(
  properties : Array[(String, Array[Value])],
  key : String,
) -> Array[Value]? {
  array_find(properties, fn(entry) { entry.0 == key }).map(fn(entry) { entry.1 })
}
