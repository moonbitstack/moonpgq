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
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for i = 0; i < s.length(); i = i + 1 {
    let ch = s[i]
    if ch == '"' {
      buf.write_string("\\\"")
    } else if ch == '\\' {
      buf.write_string("\\\\")
    } else if ch == '\n' {
      buf.write_string("\\n")
    } else {
      buf.write_char(ch.to_int().unsafe_to_char())
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn value_to_json(v : @moonpgq.Value) -> String {
  match v {
    @moonpgq.Value::Nil => "null"
    @moonpgq.Value::Bool(b) => if b { "true" } else { "false" }
    @moonpgq.Value::Int(n) => n.to_string()
    @moonpgq.Value::Double(d) => @moonpgq.format_double(d)
    @moonpgq.Value::Text(s) => json_escape(s)
    @moonpgq.Value::List(items) =>
      "[" + items.map(value_to_json).join(",") + "]"
    other => json_escape(other.to_text())
  }
}

///|
fn props_to_json(props : Array[(String, Array[@moonpgq.Value])]) -> String {
  let parts : Array[String] = []
  for p in props {
    let vals = "[" + p.1.map(value_to_json).join(",") + "]"
    parts.push(json_escape(p.0) + ":" + vals)
  }
  "{" + parts.join(",") + "}"
}

///|
/// Serialise any `&@moonpgq.Graph` to GraphSON 3.0 JSON.
pub fn to_graphson(g : &@moonpgq.Graph) -> String {
  let vs : Array[String] = []
  g
  .vertices()
  .each(fn(v) {
    let props = props_to_json(g.vertex_properties(v.id()))
    vs.push(
      "{\"id\":" +
      value_to_json(v.id()) +
      ",\"label\":" +
      json_escape(v.label()) +
      ",\"properties\":" +
      props +
      "}",
    )
  })
  let es : Array[String] = []
  g
  .edges()
  .each(fn(e) {
    let props = props_to_json(g.edge_properties(e.id()))
    es.push(
      "{\"id\":" +
      value_to_json(e.id()) +
      ",\"label\":" +
      json_escape(e.label()) +
      ",\"outV\":" +
      value_to_json(e.out_id()) +
      ",\"inV\":" +
      value_to_json(e.in_id()) +
      ",\"properties\":" +
      props +
      "}",
    )
  })
  "{\"@type\":\"tinker:graph\",\"@value\":{\"vertices\":[" +
  vs.join(",") +
  "],\"edges\":[" +
  es.join(",") +
  "]}}"
}
