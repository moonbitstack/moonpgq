// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Native BFS executor for ISO/IEC 39075:2024 GQL quantified path patterns
/// supporting `WALK`, `TRAIL`, `SIMPLE`, `ACYCLIC`, and `ANY`/`ALL`/`SHORTEST k [GROUPS]`.
fn exec_qpp_rows(
  graph : &@moonpgq.Graph,
  mode : PathMode,
  match_mode : MatchMode,
  qpp : Qpp,
  budget : @moonpgq.Budget,
) -> Array[LinearRow] raise @moonpgq.Refused {
  let out : Array[LinearRow] = []
  let max_h = if qpp.max_hops > 0 { qpp.max_hops } else { 6 }
  let verts = graph.vertices().to_array()
  for start in verts {
    budget.tick()
    let mut frontier : Array[
      (@moonpgq.Vertex, Array[@moonpgq.Value], Array[String], Array[String]),
    ] = [(start, [@moonpgq.Value::Vertex(start)], [start.id().key()], [])]
    let found_by_dst : Map[String, Array[(Int32, Array[@moonpgq.Value])]] = Map([],
    )
    let mut hop = 0
    while !frontier.is_empty() && hop < max_h {
      hop += 1
      budget.check_hops(hop)
      let next : Array[
        (@moonpgq.Vertex, Array[@moonpgq.Value], Array[String], Array[String]),
      ] = []
      for state in frontier {
        let (cur, elems, seen_v, seen_e) = state
        let labels = match qpp.rel_label {
          Some(l) => [l]
          None => []
        }
        let edges = graph.out_edges(cur.id(), labels).to_array()
        for e in edges {
          budget.tick()
          let eid = e.id().key()
          if (
              match_mode == MatchMode::DifferentEdges ||
              match_mode == MatchMode::Simple ||
              match_mode == MatchMode::Acyclic
            ) &&
            seen_e.contains(eid) {
            continue
          }
          match e.in_vertex() {
            Some(nxt) => {
              let nid = nxt.id().key()
              let is_repeat_v = seen_v.contains(nid)
              if match_mode == MatchMode::Acyclic && is_repeat_v {
                continue
              }
              if match_mode == MatchMode::Simple &&
                is_repeat_v &&
                nid != start.id().key() {
                continue
              }
              let ne = elems +
                [@moonpgq.Value::Edge(e), @moonpgq.Value::Vertex(nxt)]
              let nv = seen_v + [nid]
              let nedges = seen_e + [eid]
              if hop >= qpp.min_hops {
                let bucket = match found_by_dst.get(nid) {
                  Some(b) => b
                  None => {
                    let b : Array[(Int32, Array[@moonpgq.Value])] = []
                    found_by_dst[nid] = b
                    b
                  }
                }
                bucket.push((hop, ne))
              }
              next.push((nxt, ne, nv, nedges))
              budget.check_traversers(next.length().to_int64())
            }
            None => ()
          }
        }
      }
      frontier = next
    }
    found_by_dst.each(fn(_dst_key, paths) {
      paths.sort_by(fn(a, b) { a.0.compare(b.0) })
      let min_len = if paths.is_empty() { 0 } else { paths[0].0 }
      let selected : Array[Array[@moonpgq.Value]] = match mode {
        PathMode::Walk => paths.map(fn(p) { p.1 })
        PathMode::AnyShortest =>
          if paths.is_empty() {
            []
          } else {
            [paths[0].1]
          }
        PathMode::AllShortest =>
          paths.filter(fn(p) { p.0 == min_len }).map(fn(p) { p.1 })
        PathMode::ShortestK(k) => {
          let take = if k < paths.length() { k } else { paths.length() }
          let acc : Array[Array[@moonpgq.Value]] = []
          for i = 0; i < take; i = i + 1 {
            acc.push(paths[i].1)
          }
          acc
        }
        PathMode::ShortestKGroups(k) => {
          let acc : Array[Array[@moonpgq.Value]] = []
          let mut distinct_lens = 0
          let mut last_len = -1
          for p in paths {
            if p.0 != last_len {
              distinct_lens += 1
              last_len = p.0
              if distinct_lens > k {
                break
              }
            }
            acc.push(p.1)
          }
          acc
        }
      }
      for sp in selected {
        let dst_val = sp[sp.length() - 1]
        let r = LinearRow::new()
          .put(qpp.src_var, @moonpgq.Value::Vertex(start))
          .put(qpp.dst_var, dst_val)
          .put("path", @moonpgq.Value::Path(@moonpgq.Path::new(sp)))
        let r = match qpp.rel_var {
          Some(rv) => {
            let es = sp.filter(fn(x) { x is @moonpgq.Value::Edge(_) })
            r.put(rv, @moonpgq.Value::List(es))
          }
          None => r
        }
        out.push(r)
      }
    })
  }
  out
}
