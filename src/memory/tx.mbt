// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Undo-log entry recorded by `Tx` for atomic rollback on failure.
enum UndoOp {
  DropVertex(@pgq.Value)
  DropEdge(@pgq.Value)
  RestoreVertex(VertexRecord)
  RestoreEdge(EdgeRecord)
  RestoreProps(@pgq.Element, String, Array[@pgq.Value]?)
  RestoreClear(Array[VertexRecord], Array[EdgeRecord])
}

///|
/// Transaction wrapper over `Store` providing atomic commit/rollback via an undo log.
pub struct Tx {
  store : Store
  undo : Array[UndoOp]
  mut active : Bool
}

///|
/// Opens a new write transaction over `store`.
pub fn begin_tx(store : Store) -> Tx {
  { store, undo: [], active: true, }
}

///|
/// Commits the transaction, discarding its undo log.
pub fn Tx::commit(self : Tx) -> Unit {
  self.undo.clear()
  self.active = false
}

///|
/// Rolls back every write recorded in this transaction in reverse order.
pub fn Tx::rollback(self : Tx) -> Unit {
  if !self.active {
    return
  }
  while !self.undo.is_empty() {
    match self.undo.pop() {
      Some(DropVertex(id)) => @pgq.Graph::drop_vertex(self.store, id)
      Some(DropEdge(id)) => @pgq.Graph::drop_edge(self.store, id)
      Some(RestoreVertex(rec)) => {
        let v = @pgq.Graph::add_vertex(self.store, rec.label, Some(rec.id))
        for entry in rec.properties {
          for val in entry.1 {
            @pgq.Graph::append_property(
              self.store,
              @pgq.Element::Vertex(v),
              entry.0,
              val,
            )
          }
        }
      }
      Some(RestoreEdge(rec)) => {
        let e = @pgq.Graph::add_edge(
          self.store,
          rec.out_v,
          rec.label,
          rec.in_v,
          Some(rec.id),
        )
        for entry in rec.properties {
          for val in entry.1 {
            @pgq.Graph::append_property(
              self.store,
              @pgq.Element::Edge(e),
              entry.0,
              val,
            )
          }
        }
      }
      Some(RestoreProps(el, key, prev)) =>
        match prev {
          None => @pgq.Graph::drop_property(self.store, el, key)
          Some(vals) => {
            @pgq.Graph::drop_property(self.store, el, key)
            for v in vals {
              @pgq.Graph::append_property(self.store, el, key, v)
            }
          }
        }
      Some(RestoreClear(vs, es)) => {
        @pgq.Graph::clear(self.store)
        for rec in vs {
          let v = @pgq.Graph::add_vertex(self.store, rec.label, Some(rec.id))
          for entry in rec.properties {
            for val in entry.1 {
              @pgq.Graph::append_property(
                self.store,
                @pgq.Element::Vertex(v),
                entry.0,
                val,
              )
            }
          }
        }
        for rec in es {
          let e = @pgq.Graph::add_edge(
            self.store,
            rec.out_v,
            rec.label,
            rec.in_v,
            Some(rec.id),
          )
          for entry in rec.properties {
            for val in entry.1 {
              @pgq.Graph::append_property(
                self.store,
                @pgq.Element::Edge(e),
                entry.0,
                val,
              )
            }
          }
        }
      }
      None => ()
    }
  }
  self.active = false
}

///|
/// Runs `f` inside a transaction, committing on success and rolling back on any raised error.
pub fn[T] with_tx(
  store : Store,
  f : (Tx) -> T raise @pgq.Refused,
) -> T raise @pgq.Refused {
  let tx = begin_tx(store)
  let val = {
    errdefer tx.rollback()
    f(tx)
  }
  tx.commit()
  val
}

///|
/// Method `uid` on `Tx`.
pub impl @pgq.Graph for Tx with fn uid(self) {
  self.store.uid
}

///|
/// Method `directed` on `Tx`.
pub impl @pgq.Graph for Tx with fn directed(self) {
  self.store.graph.directed()
}

///|
/// Method `vertex_count` on `Tx`.
pub impl @pgq.Graph for Tx with fn vertex_count(self) {
  @pgq.Graph::vertex_count(self.store)
}

///|
/// Method `edge_count` on `Tx`.
pub impl @pgq.Graph for Tx with fn edge_count(self) {
  @pgq.Graph::edge_count(self.store)
}

///|
/// Method `vertex` on `Tx`.
pub impl @pgq.Graph for Tx with fn vertex(self, id) {
  @pgq.Graph::vertex(self.store, id)
}

///|
/// Method `edge` on `Tx`.
pub impl @pgq.Graph for Tx with fn edge(self, id) {
  @pgq.Graph::edge(self.store, id)
}

///|
/// Method `vertices` on `Tx`.
pub impl @pgq.Graph for Tx with fn vertices(self) {
  @pgq.Graph::vertices(self.store)
}

///|
/// Method `edges` on `Tx`.
pub impl @pgq.Graph for Tx with fn edges(self) {
  @pgq.Graph::edges(self.store)
}

///|
/// Method `vertices_with_label` on `Tx`.
pub impl @pgq.Graph for Tx with fn vertices_with_label(self, label) {
  @pgq.Graph::vertices_with_label(self.store, label)
}

///|
/// Method `vertices_with_property` on `Tx`.
pub impl @pgq.Graph for Tx with fn vertices_with_property(self, key, value) {
  @pgq.Graph::vertices_with_property(self.store, key, value)
}

///|
/// Method `out_edges` on `Tx`.
pub impl @pgq.Graph for Tx with fn out_edges(self, id, labels) {
  @pgq.Graph::out_edges(self.store, id, labels)
}

///|
/// Method `in_edges` on `Tx`.
pub impl @pgq.Graph for Tx with fn in_edges(self, id, labels) {
  @pgq.Graph::in_edges(self.store, id, labels)
}

///|
/// Method `vertex_properties` on `Tx`.
pub impl @pgq.Graph for Tx with fn vertex_properties(self, id) {
  @pgq.Graph::vertex_properties(self.store, id)
}

///|
/// Method `edge_properties` on `Tx`.
pub impl @pgq.Graph for Tx with fn edge_properties(self, id) {
  @pgq.Graph::edge_properties(self.store, id)
}

///|
/// Method `add_vertex` on `Tx`.
pub impl @pgq.Graph for Tx with fn add_vertex(self, label, id) {
  let v = @pgq.Graph::add_vertex(self.store, label, id)
  self.undo.push(DropVertex(v.id()))
  v
}

///|
/// Method `add_edge` on `Tx`.
pub impl @pgq.Graph for Tx with fn add_edge(self, out_v, label, in_v, id) {
  let e = @pgq.Graph::add_edge(self.store, out_v, label, in_v, id)
  self.undo.push(DropEdge(e.id()))
  e
}

///|
fn Tx::record_prop_undo(
  self : Tx,
  element : @pgq.Element,
  key : String,
) -> Unit {
  let props = match element {
    @pgq.Vertex(v) => @pgq.Graph::vertex_properties(self.store, v.id())
    @pgq.Edge(e) => @pgq.Graph::edge_properties(self.store, e.id())
  }
  let prev = @pgq.find_property(props, key).map(fn(xs) { xs.copy() })
  self.undo.push(RestoreProps(element, key, prev))
}

///|
/// Method `put_property` on `Tx`.
pub impl @pgq.Graph for Tx with fn put_property(self, element, key, value) {
  self.record_prop_undo(element, key)
  @pgq.Graph::put_property(self.store, element, key, value)
}

///|
/// Method `append_property` on `Tx`.
pub impl @pgq.Graph for Tx with fn append_property(self, element, key, value) {
  self.record_prop_undo(element, key)
  @pgq.Graph::append_property(self.store, element, key, value)
}

///|
/// Method `drop_property` on `Tx`.
pub impl @pgq.Graph for Tx with fn drop_property(self, element, key) {
  self.record_prop_undo(element, key)
  @pgq.Graph::drop_property(self.store, element, key)
}

///|
/// Method `put_property_cardinality` on `Tx`.
pub impl @pgq.Graph for Tx with fn put_property_cardinality(
  self,
  element,
  key,
  value,
  card,
) {
  self.record_prop_undo(element, key)
  @pgq.Graph::put_property_cardinality(self.store, element, key, value, card)
}

///|
/// Method `drop_vertex` on `Tx`.
pub impl @pgq.Graph for Tx with fn drop_vertex(self, id) {
  match self.store.vertex_record(id) {
    Some(rec) => {
      for slot in self.store.edges {
        match slot {
          Some(er) =>
            if er.out_v.equals(id) || er.in_v.equals(id) {
              self.undo.push(RestoreEdge(er))
            }
          None => ()
        }
      }
      self.undo.push(RestoreVertex(rec))
    }
    None => ()
  }
  @pgq.Graph::drop_vertex(self.store, id)
}

///|
/// Method `drop_edge` on `Tx`.
pub impl @pgq.Graph for Tx with fn drop_edge(self, id) {
  match self.store.edge_record(id) {
    Some(rec) => self.undo.push(RestoreEdge(rec))
    None => ()
  }
  @pgq.Graph::drop_edge(self.store, id)
}

///|
/// Method `clear` on `Tx`.
pub impl @pgq.Graph for Tx with fn clear(self) {
  let vs : Array[VertexRecord] = []
  for r in self.store.vertices {
    match r {
      Some(rec) => vs.push(rec)
      None => ()
    }
  }
  let es : Array[EdgeRecord] = []
  for r in self.store.edges {
    match r {
      Some(rec) => es.push(rec)
      None => ()
    }
  }
  self.undo.push(RestoreClear(vs, es))
  @pgq.Graph::clear(self.store)
}

///|
pub extend Tx with @pgq.Graph::{
  uid,
  directed,
  vertex_count,
  edge_count,
  vertex,
  edge,
  vertices,
  edges,
  vertices_with_label,
  vertices_with_property,
  out_edges,
  in_edges,
  vertex_properties,
  edge_properties,
  add_vertex,
  add_edge,
  put_property,
  append_property,
  drop_property,
  put_property_cardinality,
  drop_vertex,
  drop_edge,
  clear,
}
