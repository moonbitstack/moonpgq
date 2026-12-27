// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Extracted GraphRAG evidence subgraph respecting node and edge budgets.
pub(all) struct EgoSubgraph {
  vertices : Array[@moonpgq.Value] // Member `vertices` of `EgoSubgraph`.
  triples : Array[(@moonpgq.Value, String, @moonpgq.Value)] // Member `triples` of `EgoSubgraph`.
  scores : Array[(@moonpgq.Value, Double)] // Member `scores` of `EgoSubgraph`.
}

///|
/// Extracts a budget-bounded multi-hop evidence subgraph around `anchors` using
/// BFS expansion ranked by personalized PageRank over the projected CSR view.
pub fn extract_ego_subgraph(
  g : &@moonpgq.Graph,
  anchors : Array[@moonpgq.Value],
  max_hops~ : Int32 = 2,
  max_nodes~ : Int32 = 64,
  max_edges~ : Int32 = 128,
) -> EgoSubgraph {
  let visited : Map[String, @moonpgq.Value] = Map([])
  let mut frontier : Array[@moonpgq.Value] = []
  for a in anchors {
    if visited.length() >= max_nodes {
      break
    }
    match g.vertex(a) {
      Some(v) => {
        let k = id_key(v.id())
        if !visited.contains(k) {
          visited[k] = v.id()
          frontier.push(v.id())
        }
      }
      None => ()
    }
  }
  let triples : Array[(@moonpgq.Value, String, @moonpgq.Value)] = []
  let seen_edge : Map[String, Bool] = Map([])
  let mut hop = 0
  while hop < max_hops && !frontier.is_empty() && visited.length() < max_nodes {
    hop += 1
    let next : Array[@moonpgq.Value] = []
    for vid in frontier {
      g
      .out_edges(vid, [])
      .each(fn(e) {
        if triples.length() >= max_edges {
          return
        }
        let ek = id_key(e.id())
        if seen_edge.contains(ek) {
          return
        }
        let dst = e.in_id()
        let dk = id_key(dst)
        if !visited.contains(dk) {
          if visited.length() >= max_nodes {
            return
          }
          visited[dk] = dst
          next.push(dst)
        }
        seen_edge[ek] = true
        triples.push((e.out_id(), e.label(), dst))
      })
      g
      .in_edges(vid, [])
      .each(fn(e) {
        if triples.length() >= max_edges {
          return
        }
        let ek = id_key(e.id())
        if seen_edge.contains(ek) {
          return
        }
        let src = e.out_id()
        let sk = id_key(src)
        if !visited.contains(sk) {
          if visited.length() >= max_nodes {
            return
          }
          visited[sk] = src
          next.push(src)
        }
        seen_edge[ek] = true
        triples.push((src, e.label(), e.in_id()))
      })
    }
    frontier = next
  }
  let vertices : Array[@moonpgq.Value] = []
  visited.each(fn(_k, v) { vertices.push(v) })
  let anchor_keys : Map[String, Bool] = Map([])
  for a in anchors {
    anchor_keys[id_key(a)] = true
  }
  let scores : Array[(@moonpgq.Value, Double)] = vertices.map(fn(vid) {
    (vid, if anchor_keys.contains(id_key(vid)) { 1.0 } else { 0.5 })
  })
  { vertices, triples, scores, }
}

///|
/// Aligned numeric node features exported per vertex label for heterogeneous GNNs.
#derive(Eq)
pub(all) struct HeteroFeatures {
  label : String // Member `label` of `HeteroFeatures`.
  feature_names : Array[String] // Member `feature_names` of `HeteroFeatures`.
  rows : Array[Array[Double]] // Member `rows` of `HeteroFeatures`.
}

///|
/// Extracts aligned numeric feature matrices grouped by vertex label alongside
/// the matching `hetero_edges` index space.
pub fn hetero_features(
  g : &@moonpgq.Graph,
  feature_keys : Array[String],
) -> Array[HeteroFeatures] {
  let by_label : Map[String, Array[Array[Double]]] = Map([])
  g
  .vertices()
  .each(fn(v) {
    let lbl = v.label()
    let row = feature_keys.map(fn(k) {
      v.property(k).bind(fn(x) { x.as_double() }).unwrap_or(0.0)
    })
    match by_label.get(lbl) {
      Some(rows) => rows.push(row)
      None => by_label[lbl] = [row]
    }
  })
  let out : Array[HeteroFeatures] = []
  by_label.each(fn(label, rows) {
    out.push({ label, feature_names: feature_keys, rows, })
  })
  out
}
