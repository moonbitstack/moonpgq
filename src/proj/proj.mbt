// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Compact CSR projection of a property graph into `moongraph`.
pub(all) struct Projection {
  csr : @moongraph.Csr[@moonpgq.Value, Double] // Member `csr` of `Projection`.
  vertex_ids : Array[@moonpgq.Value] // Member `vertex_ids` of `Projection`.
  id_to_node : Map[String, Int32] // Member `id_to_node` of `Projection`.
}

///|
fn id_key(v : @moonpgq.Value) -> String {
  match v {
    @moonpgq.Value::Text(s) => "s:" + s
    @moonpgq.Value::Int(n) => "i:" + n.to_string()
    _ => "x:" + v.to_text()
  }
}

///|
fn contains_str(arr : Array[String], s : String) -> Bool {
  arr.is_empty() || arr.any(fn(x) { x == s })
}

///|
/// Projects any `&@moonpgq.Graph` into a compact read-only `@moongraph.Csr`,
/// optionally filtering by vertex/edge labels and extracting numeric edge weights.
pub fn project(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
  weight_prop~ : String = "",
) -> Projection {
  let mg : @moongraph.Graph[@moonpgq.Value, Double] = @moongraph.Graph::new(
    directed=g.directed(),
  )
  let vertex_ids : Array[@moonpgq.Value] = []
  let id_to_node : Map[String, Int32] = Map([])
  g
  .vertices()
  .each(fn(v) {
    if contains_str(vertex_labels, v.label()) {
      let vid = v.id()
      let idx = mg.add_node(vid)
      vertex_ids.push(vid)
      id_to_node[id_key(vid)] = idx
    }
  })
  g
  .edges()
  .each(fn(e) {
    if contains_str(edge_labels, e.label()) {
      match
        (id_to_node.get(id_key(e.out_id())), id_to_node.get(id_key(e.in_id()))) {
        (Some(u), Some(v)) => {
          let w = if weight_prop != "" {
            e.property(weight_prop).bind(fn(x) { x.as_double() }).unwrap_or(1.0)
          } else {
            1.0
          }
          let _ = mg.add_edge(u, v, w)
        }
        _ => ()
      }
    }
  })
  { csr: @moongraph.Csr::from(mg), vertex_ids, id_to_node, }
}

///|
/// Runs PageRank on the projected CSR graph via `@moongraph/centrality`.
pub fn pagerank(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
  damping~ : Double = 0.85,
  iterations~ : Int32 = 50,
) -> Array[(@moonpgq.Value, Double)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  let scores = @centrality.pagerank(proj.csr, damping~, iterations~)
  Array::makei(proj.vertex_ids.length(), fn(i) {
    let sc = if i < scores.score.length() { scores.score[i] } else { 0.0 }
    (proj.vertex_ids[i], sc)
  })
}

///|
/// Runs exact Brandes betweenness centrality on the projected CSR graph.
pub fn betweenness(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
) -> Array[(@moonpgq.Value, Double)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  let scores = @centrality.betweenness_centrality(proj.csr)
  Array::makei(proj.vertex_ids.length(), fn(i) {
    let sc = if i < scores.score.length() { scores.score[i] } else { 0.0 }
    (proj.vertex_ids[i], sc)
  })
}

///|
/// Finds the shortest path (optionally weighted via `weight_prop`) using `@moongraph/path`.
pub fn shortest_path(
  g : &@moonpgq.Graph,
  from_id : @moonpgq.Value,
  to_id : @moonpgq.Value,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
  weight_prop~ : String = "",
) -> Array[@moonpgq.Value]? {
  let proj = project(g, vertex_labels~, edge_labels~, weight_prop~)
  match
    (proj.id_to_node.get(id_key(from_id)), proj.id_to_node.get(id_key(to_id))) {
    (Some(u), Some(v)) => {
      let res = if weight_prop != "" {
        @path.shortest(proj.csr, u, v, weight=proj.csr.weights(fn(w) { w })) catch {
          _ => return None
        }
      } else {
        @path.shortest(proj.csr, u, v) catch {
          _ => return None
        }
      }
      res.map(fn(nodes) { nodes.map(fn(idx) { proj.vertex_ids[idx] }) })
    }
    _ => None
  }
}

///|
/// Weakly Connected Components delegated to `@moongraph/component.weak_components`.
pub fn wcc(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
) -> Array[(@moonpgq.Value, Int32)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  if proj.vertex_ids.is_empty() {
    return []
  }
  let comps = @component.weak_components(proj.csr)
  Array::makei(proj.vertex_ids.length(), fn(i) {
    (proj.vertex_ids[i], comps.label[i])
  })
}

///|
/// Louvain community detection delegated to `@moongraph/community.louvain`.
pub fn louvain(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
  resolution~ : Double = 1.0,
  max_iter~ : Int32 = 20,
) -> Array[(@moonpgq.Value, Int32)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  if proj.vertex_ids.is_empty() {
    return []
  }
  let part = @community.louvain(proj.csr, resolution~, rounds=max_iter)
  Array::makei(proj.vertex_ids.length(), fn(i) {
    (proj.vertex_ids[i], part.label[i])
  })
}

///|
/// Leiden community detection delegated to `@moongraph/community.leiden`.
pub fn leiden(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
  resolution~ : Double = 1.0,
  rounds~ : Int32 = 20,
) -> Array[(@moonpgq.Value, Int32)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  if proj.vertex_ids.is_empty() {
    return []
  }
  let part = @community.leiden(proj.csr, resolution~, rounds~)
  Array::makei(proj.vertex_ids.length(), fn(i) {
    (proj.vertex_ids[i], part.label[i])
  })
}

///|
/// Returns the vertex ids belonging to the `k`-core via `@moongraph/struct.k_core`.
pub fn k_core(
  g : &@moonpgq.Graph,
  k : Int32,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
) -> Array[@moonpgq.Value] {
  let proj = project(g, vertex_labels~, edge_labels~)
  if proj.vertex_ids.is_empty() {
    return []
  }
  @gstruct.k_core(proj.csr, k).map(fn(idx) { proj.vertex_ids[idx] })
}

///|
/// Heterogeneous edge-index table `(src_label, edge_label, dst_label)` for GNN ingestion.
#derive(Eq)
pub(all) struct HeteroEdgeTable {
  src_label : String // Member `src_label` of `HeteroEdgeTable`.
  edge_label : String // Member `edge_label` of `HeteroEdgeTable`.
  dst_label : String // Member `dst_label` of `HeteroEdgeTable`.
  src_idx : Array[Int32] // Member `src_idx` of `HeteroEdgeTable`.
  dst_idx : Array[Int32] // Member `dst_idx` of `HeteroEdgeTable`.
}

///|
/// Extracts typed COO edge-index tables grouped by `(src_label, edge_label, dst_label)`.
pub fn hetero_edges(g : &@moonpgq.Graph) -> Array[HeteroEdgeTable] {
  let label_index : Map[String, Map[String, Int32]] = Map([])
  g
  .vertices()
  .each(fn(v) {
    let lbl = v.label()
    let m = match label_index.get(lbl) {
      Some(existing) => existing
      None => {
        let fresh : Map[String, Int32] = Map([])
        label_index[lbl] = fresh
        fresh
      }
    }
    let id_s = id_key(v.id())
    if !m.contains(id_s) {
      m[id_s] = m.length()
    }
  })
  let tables : Array[HeteroEdgeTable] = []
  g
  .edges()
  .each(fn(e) {
    match (g.vertex(e.out_id()), g.vertex(e.in_id())) {
      (Some(sv), Some(dv)) => {
        let sl = sv.label()
        let dl = dv.label()
        let el = e.label()
        let si = label_index.get(sl).unwrap().get(id_key(sv.id())).unwrap()
        let di = label_index.get(dl).unwrap().get(id_key(dv.id())).unwrap()
        let mut found = false
        for tbl in tables {
          if tbl.src_label == sl && tbl.edge_label == el && tbl.dst_label == dl {
            tbl.src_idx.push(si)
            tbl.dst_idx.push(di)
            found = true
            break
          }
        }
        if !found {
          tables.push({
            src_label: sl,
            edge_label: el,
            dst_label: dl,
            src_idx: [si],
            dst_idx: [di],
          })
        }
      }
      _ => ()
    }
  })
  tables
}
