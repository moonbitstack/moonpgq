///|
/// A property graph projected into a `moongraph` topology with its vertex ids.
pub(all) struct Projection {
  /// The projected `moongraph` topology.
  graph : @moongraph.Graph[@moonpgq.Value, String]
  /// The original vertex id for each projected node index.
  vertex_ids : Array[@moonpgq.Value]
  /// Maps a rendered vertex id to its projected node index.
  id_to_node : Map[String, Int32]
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
/// Project any `&@moonpgq.Graph` into a `moongraph.Graph` topology,
/// optionally filtering by vertex labels and edge labels.
pub fn project(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
) -> Projection {
  let mg : @moongraph.Graph[@moonpgq.Value, String] = @moongraph.Graph::new(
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
          let _ = mg.add_edge(u, v, e.label())
        }
        _ => ()
      }
    }
  })
  { graph: mg, vertex_ids, id_to_node, }
}

///|
/// Runs PageRank on the projected graph and returns a score per vertex id.
pub fn pagerank(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
  damping~ : Double = 0.85,
  iterations~ : Int32 = 50,
) -> Array[(@moonpgq.Value, Double)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  let scores = @centrality.pagerank(proj.graph, damping~, iterations~)
  let out : Array[(@moonpgq.Value, Double)] = []
  for i = 0; i < proj.vertex_ids.length(); i = i + 1 {
    let sc = if i < scores.score.length() { scores.score[i] } else { 0.0 }
    out.push((proj.vertex_ids[i], sc))
  }
  out
}

///|
/// Finds the shortest path between two vertex ids and returns the visited ids.
pub fn shortest_path(
  g : &@moonpgq.Graph,
  from_id : @moonpgq.Value,
  to_id : @moonpgq.Value,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
) -> Array[@moonpgq.Value]? {
  let proj = project(g, vertex_labels~, edge_labels~)
  match
    (proj.id_to_node.get(id_key(from_id)), proj.id_to_node.get(id_key(to_id))) {
    (Some(u), Some(v)) => {
      let res = @path.shortest(proj.graph, u, v) catch { _ => return None }
      match res {
        None => None
        Some(nodes) =>
          Some(nodes.map(fn(idx) { proj.vertex_ids[idx.to_int()] }))
      }
    }
    _ => None
  }
}

///|
/// Weakly Connected Components via Union-Find over the projected graph.
pub fn wcc(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
) -> Array[(@moonpgq.Value, Int32)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  let n = proj.vertex_ids.length()
  let parent = Array::makei(n, fn(i) { i })
  fn find(x : Int32) -> Int32 {
    let mut r = x
    while parent[r] != r {
      r = parent[r]
    }
    let mut c = x
    while parent[c] != r {
      let nxt = parent[c]
      parent[c] = r
      c = nxt
    }
    r
  }

  g
  .edges()
  .each(fn(e) {
    if contains_str(edge_labels, e.label()) {
      match
        (
          proj.id_to_node.get(id_key(e.out_id())),
          proj.id_to_node.get(id_key(e.in_id())),
        ) {
        (Some(u), Some(v)) => {
          let ru = find(u)
          let rv = find(v)
          if ru != rv {
            if ru < rv {
              parent[rv] = ru
            } else {
              parent[ru] = rv
            }
          }
        }
        _ => ()
      }
    }
  })
  Array::makei(n, fn(i) { (proj.vertex_ids[i], find(i)) })
}

///|
/// Louvain community detection (phase-1 modularity maximization) on the projected graph.
pub fn louvain(
  g : &@moonpgq.Graph,
  vertex_labels~ : Array[String] = [],
  edge_labels~ : Array[String] = [],
  resolution~ : Double = 1.0,
  max_iter~ : Int32 = 20,
) -> Array[(@moonpgq.Value, Int32)] {
  let proj = project(g, vertex_labels~, edge_labels~)
  let n = proj.vertex_ids.length()
  if n == 0 {
    return []
  }
  let adj : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let mut two_m = 0.0
  g
  .edges()
  .each(fn(e) {
    if contains_str(edge_labels, e.label()) {
      match
        (
          proj.id_to_node.get(id_key(e.out_id())),
          proj.id_to_node.get(id_key(e.in_id())),
        ) {
        (Some(u), Some(v)) => {
          adj[u].push(v)
          if u != v {
            adj[v].push(u)
          }
          two_m += 2.0
        }
        _ => ()
      }
    }
  })
  let comm = Array::makei(n, fn(i) { i })
  if two_m <= 0.0 {
    return Array::makei(n, fn(i) { (proj.vertex_ids[i], comm[i]) })
  }
  let deg = Array::makei(n, fn(i) { adj[i].length().to_double() })
  let tot = deg.copy()
  for _it = 0; _it < max_iter; _it = _it + 1 {
    let mut moved = false
    for u = 0; u < n; u = u + 1 {
      let cu = comm[u]
      let ku = deg[u]
      tot[cu] -= ku
      let weights : Map[Int32, Double] = Map([])
      for v in adj[u] {
        let cv = comm[v]
        weights[cv] = weights.get(cv).unwrap_or(0.0) + 1.0
      }
      let mut best_c = cu
      let mut best_gain = 0.0
      weights.each(fn(c, k_in) {
        let gain = k_in - resolution * ku * tot[c] / two_m
        if gain > best_gain + 1.0e-12 ||
          ((gain - best_gain).abs() <= 1.0e-12 && c < best_c) {
          best_gain = gain
          best_c = c
        }
      })
      comm[u] = best_c
      tot[best_c] += ku
      if best_c != cu {
        moved = true
      }
    }
    if !moved {
      break
    }
  }
  Array::makei(n, fn(i) { (proj.vertex_ids[i], comm[i]) })
}

///|
/// Heterogeneous edge-index table `(src_label, edge_label, dst_label)` for GNN ingestion.
#derive(Eq)
pub(all) struct HeteroEdgeTable {
  /// Source vertex label.
  src_label : String
  /// Edge relationship label.
  edge_label : String
  /// Destination vertex label.
  dst_label : String
  /// Local source vertex indices per edge.
  src_idx : Array[Int32]
  /// Local destination vertex indices per edge.
  dst_idx : Array[Int32]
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
