// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Method `uid` on `Store`.
pub impl @pgq.Graph for Store with fn uid(self) {
  self.uid
}

///|
/// Method `directed` on `Store`.
pub impl @pgq.Graph for Store with fn directed(self) {
  self.graph.directed()
}

///|
/// Method `vertex_count` on `Store`.
pub impl @pgq.Graph for Store with fn vertex_count(self) {
  self.vertices.iter().filter(fn(record) { record is Some(_) }).count()
}

///|
/// Method `edge_count` on `Store`.
pub impl @pgq.Graph for Store with fn edge_count(self) {
  self.edges.iter().filter(fn(record) { record is Some(_) }).count()
}

///|
/// Method `vertex` on `Store`.
pub impl @pgq.Graph for Store with fn vertex(self, id) {
  match self.vertex_record(id) {
    Some(record) => Some(self.element_of_vertex(record))
    None => None
  }
}

///|
/// Method `edge` on `Store`.
pub impl @pgq.Graph for Store with fn edge(self, id) {
  match self.edge_record(id) {
    Some(record) => Some(self.element_of_edge(record))
    None => None
  }
}

///|
/// Method `vertices` on `Store`.
pub impl @pgq.Graph for Store with fn vertices(self) {
  let out : Array[@pgq.Vertex] = []
  for record in self.vertices {
    match record {
      Some(record) => out.push(self.element_of_vertex(record))
      None => ()
    }
  }
  out.iter()
}

///|
/// Method `edges` on `Store`.
pub impl @pgq.Graph for Store with fn edges(self) {
  let out : Array[@pgq.Edge] = []
  for record in self.edges {
    match record {
      Some(record) => out.push(self.element_of_edge(record))
      None => ()
    }
  }
  out.iter()
}

///|
/// O(1) hash secondary-index lookup for vertices carrying `label`.
pub impl @pgq.Graph for Store with fn vertices_with_label(self, label) {
  let out : Array[@pgq.Vertex] = []
  for slot in self.indexes.slots_for_label(label) {
    match self.vertices.get(slot) {
      Some(Some(record)) => out.push(self.element_of_vertex(record))
      _ => ()
    }
  }
  out.iter()
}

///|
/// O(1) hash secondary-index lookup for vertices where `key == value`.
pub impl @pgq.Graph for Store with fn vertices_with_property(self, key, value) {
  let out : Array[@pgq.Vertex] = []
  for slot in self.indexes.slots_for_prop(key, value) {
    match self.vertices.get(slot) {
      Some(Some(record)) => out.push(self.element_of_vertex(record))
      _ => ()
    }
  }
  out.iter()
}

///|
/// Method `out_edges` on `Store`.
pub impl @pgq.Graph for Store with fn out_edges(self, id, labels) {
  let store = self
  match self.dense_of(id) {
    None => Iter::empty()
    Some(node) =>
      self.graph
      .incident(node)
      .iter()
      .filter(fn(edge_number) {
        let (from, to) = store.graph.endpoints(edge_number)
        let reaches = if store.graph.directed() {
          from == node
        } else {
          from == node || to == node
        }
        if !reaches {
          return false
        }
        let slot = store.graph.edge_data(edge_number)
        match store.edges.get(slot) {
          Some(Some(record)) => label_matches(labels, record.label)
          _ => false
        }
      })
      .map(fn(edge_number) {
        let slot = store.graph.edge_data(edge_number)
        let record = store.edges[slot].unwrap()
        store.element_of_edge(record)
      })
  }
}

///|
/// Method `in_edges` on `Store`.
pub impl @pgq.Graph for Store with fn in_edges(self, id, labels) {
  let store = self
  match self.dense_of(id) {
    None => Iter::empty()
    Some(node) => {
      let incident = if self.graph.directed() {
        self.graph.in_incident(node)
      } else {
        self.graph.incident(node)
      }
      incident
      .iter()
      .filter(fn(edge_number) {
        let (from, to) = store.graph.endpoints(edge_number)
        let reaches = if store.graph.directed() {
          to == node
        } else {
          from == node || to == node
        }
        if !reaches {
          return false
        }
        let slot = store.graph.edge_data(edge_number)
        match store.edges.get(slot) {
          Some(Some(record)) => label_matches(labels, record.label)
          _ => false
        }
      })
      .map(fn(edge_number) {
        let slot = store.graph.edge_data(edge_number)
        let record = store.edges[slot].unwrap()
        store.element_of_edge(record)
      })
    }
  }
}

///|
/// Method `vertex_properties` on `Store`.
pub impl @pgq.Graph for Store with fn vertex_properties(self, id) {
  match self.vertex_record(id) {
    Some(record) => record.properties
    None => []
  }
}

///|
/// Method `edge_properties` on `Store`.
pub impl @pgq.Graph for Store with fn edge_properties(self, id) {
  match self.edge_record(id) {
    Some(record) => record.properties
    None => []
  }
}

///|
/// Method `add_vertex` on `Store`.
pub impl @pgq.Graph for Store with fn add_vertex(self, label, id) {
  let chosen = match id {
    Some(id) => id
    None => self.fresh_id(true)
  }
  let record : VertexRecord = { id: chosen, label, properties: [], }
  let slot = self.vertices.length()
  self.vertices.push(Some(record))
  self.vertex_slots[id_key(chosen)] = slot
  self.indexes.add_label(label, slot)
  let node = self.graph.add_node(slot)
  self.slot_to_dense.push(Some(node))
  self.element_of_vertex(record)
}

///|
/// Method `add_edge` on `Store`.
pub impl @pgq.Graph for Store with fn add_edge(self, out_v, label, in_v, id) {
  let chosen = match id {
    Some(id) => id
    None => self.fresh_id(false)
  }
  let from = self.dense_of(out_v)
  let to = self.dense_of(in_v)
  let record : EdgeRecord = { id: chosen, label, out_v, in_v, properties: [], }
  let slot = self.edges.length()
  self.edges.push(Some(record))
  self.edge_slots[id_key(chosen)] = slot
  match (from, to) {
    (Some(from), Some(to)) => {
      let number = self.graph.add_edge(from, to, slot)
      ignore(number)
    }
    _ => ()
  }
  self.element_of_edge(record)
}

///|
/// Method `put_property` on `Store`.
pub impl @pgq.Graph for Store with fn put_property(self, element, key, value) {
  match element {
    @pgq.Vertex(vertex) =>
      self.update_vertex_props(vertex.id(), fn(props) {
        put_entry(props, key, [value])
      })
    @pgq.Edge(edge) =>
      self.update_edge_props(edge.id(), fn(props) {
        put_entry(props, key, [value])
      })
  }
}

///|
/// Method `append_property` on `Store`.
pub impl @pgq.Graph for Store with fn append_property(self, element, key, value) {
  match element {
    @pgq.Vertex(vertex) =>
      self.update_vertex_props(vertex.id(), fn(props) {
        let existing = @pgq.find_property(props, key).unwrap_or([])
        put_entry(props, key, existing + [value])
      })
    @pgq.Edge(edge) =>
      self.update_edge_props(edge.id(), fn(props) {
        let existing = @pgq.find_property(props, key).unwrap_or([])
        put_entry(props, key, existing + [value])
      })
  }
}

///|
/// Method `drop_property` on `Store`.
pub impl @pgq.Graph for Store with fn drop_property(self, element, key) {
  match element {
    @pgq.Vertex(vertex) =>
      self.update_vertex_props(vertex.id(), fn(props) { drop_entry(props, key) })
    @pgq.Edge(edge) =>
      self.update_edge_props(edge.id(), fn(props) { drop_entry(props, key) })
  }
}

///|
/// Method `put_property_cardinality` on `Store`.
pub impl @pgq.Graph for Store with fn put_property_cardinality(
  self,
  element,
  key,
  value,
  card,
) {
  match card {
    @pgq.Cardinality::Single =>
      @pgq.Graph::put_property(self, element, key, value)
    @pgq.Cardinality::List =>
      @pgq.Graph::append_property(self, element, key, value)
    @pgq.Cardinality::Set => {
      let existing = match element {
        @pgq.Vertex(v) =>
          @pgq.find_property(@pgq.Graph::vertex_properties(self, v.id()), key).unwrap_or([],
          )
        @pgq.Edge(e) =>
          @pgq.find_property(@pgq.Graph::edge_properties(self, e.id()), key).unwrap_or([],
          )
      }
      let target_txt = value.to_text()
      if !existing.any(fn(item) { item.to_text() == target_txt }) {
        @pgq.Graph::append_property(self, element, key, value)
      }
    }
  }
}

///|
/// Method `drop_vertex` on `Store`.
pub impl @pgq.Graph for Store with fn drop_vertex(self, id) {
  match self.slot_of_vertex(id) {
    None => ()
    Some(slot) => {
      match self.vertices.get(slot) {
        Some(Some(record)) => {
          self.indexes.remove_label(record.label, slot)
          self.indexes.replace_props(slot, record.properties, [])
        }
        _ => ()
      }
      self.vertices[slot] = None
      self.vertex_slots.remove(id_key(id))
      match self.dense_of(id) {
        Some(node) => self.graph.remove_node(node)
        None => ()
      }
      if slot < self.slot_to_dense.length() {
        self.slot_to_dense[slot] = None
      }
      self.rebuild_dense()
      self.prune_edges()
    }
  }
}

///|
/// Method `drop_edge` on `Store`.
pub impl @pgq.Graph for Store with fn drop_edge(self, id) {
  match self.slot_of_edge(id) {
    None => ()
    Some(slot) => {
      self.edges[slot] = None
      self.edge_slots.remove(id_key(id))
      self.graph
      .edges()
      .each(fn(number) {
        if self.graph.edge_data(number) == slot {
          self.graph.remove_edge(number)
        }
      })
    }
  }
}

///|
/// Method `clear` on `Store`.
pub impl @pgq.Graph for Store with fn clear(self) {
  self.graph.clear()
  self.vertices.clear()
  self.edges.clear()
  self.vertex_slots.clear()
  self.edge_slots.clear()
  self.indexes.clear()
  self.slot_to_dense.clear()
  self.meta_props.clear()
}

///|
pub extend Store with @pgq.Graph::{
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
