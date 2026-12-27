// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn props_to_flat_json(props : Array[(String, Array[@moonpgq.Value])]) -> String {
  let parts : Array[String] = []
  for p in props {
    let v = if p.1.length() == 1 {
      value_to_json(p.1[0])
    } else {
      "[" + p.1.map(value_to_json).join(",") + "]"
    }
    parts.push(json_escape(p.0) + ":" + v)
  }
  "{" + parts.join(",") + "}"
}

///|
/// Serialises any `&@moonpgq.Graph` to compact property-graph JSON.
pub fn to_pg_json(g : &@moonpgq.Graph) -> String {
  let vs : Array[String] = []
  g
  .vertices()
  .each(fn(v) {
    vs.push(
      "{\"id\":" +
      value_to_json(v.id()) +
      ",\"labels\":[" +
      json_escape(v.label()) +
      "],\"properties\":" +
      props_to_flat_json(g.vertex_properties(v.id())) +
      "}",
    )
  })
  let es : Array[String] = []
  g
  .edges()
  .each(fn(e) {
    es.push(
      "{\"id\":" +
      value_to_json(e.id()) +
      ",\"from\":" +
      value_to_json(e.out_id()) +
      ",\"to\":" +
      value_to_json(e.in_id()) +
      ",\"labels\":[" +
      json_escape(e.label()) +
      "],\"properties\":" +
      props_to_flat_json(g.edge_properties(e.id())) +
      "}",
    )
  })
  "{\"nodes\":[" + vs.join(",") + "],\"edges\":[" + es.join(",") + "]}"
}

///|
/// Deserialises compact property-graph JSON (`{"nodes": [...], "edges": [...]}`).
pub fn from_pg_json(text : StringView, g : &@moonpgq.Graph) -> Bool {
  let root = match parse_json(text.to_owned()) {
    Some(JObj(entries)) => entries
    _ => return false
  }
  match j_get(root, "nodes") {
    Some(JArr(vs)) =>
      for v in vs {
        match v {
          JObj(vo) => {
            let id = j_get(vo, "id").map(j_to_value)
            let label = match j_get(vo, "labels") {
              Some(JArr([JStr(s), ..])) => s
              _ =>
                match j_get(vo, "label") {
                  Some(JStr(s)) => s
                  _ => ""
                }
            }
            let added = g.add_vertex(label, id)
            match j_get(vo, "properties") {
              Some(JObj(po)) =>
                for entry in po {
                  g.put_property(
                    @moonpgq.Element::Vertex(added),
                    entry.0,
                    j_to_value(entry.1),
                  )
                }
              _ => ()
            }
          }
          _ => ()
        }
      }
    _ => return false
  }
  match j_get(root, "edges") {
    Some(JArr(es)) =>
      for e in es {
        match e {
          JObj(eo) => {
            let id = j_get(eo, "id").map(j_to_value)
            let label = match j_get(eo, "labels") {
              Some(JArr([JStr(s), ..])) => s
              _ =>
                match j_get(eo, "label") {
                  Some(JStr(s)) => s
                  _ => ""
                }
            }
            let from_v = match j_get(eo, "from") {
              Some(x) => j_to_value(x)
              None => continue
            }
            let to_v = match j_get(eo, "to") {
              Some(x) => j_to_value(x)
              None => continue
            }
            let added = g.add_edge(from_v, label, to_v, id)
            match j_get(eo, "properties") {
              Some(JObj(po)) =>
                for entry in po {
                  g.put_property(
                    @moonpgq.Element::Edge(added),
                    entry.0,
                    j_to_value(entry.1),
                  )
                }
              _ => ()
            }
          }
          _ => ()
        }
      }
    _ => ()
  }
  true
}

///|
/// Bulk-loads vertex and edge tables into any mutable `&@moonpgq.Graph`.
pub fn load_tables(
  g : &@moonpgq.Graph,
  vertices : Array[(@moonpgq.Value, String, Array[(String, @moonpgq.Value)])],
  edges : Array[
    (@moonpgq.Value, String, @moonpgq.Value, Array[(String, @moonpgq.Value)]),
  ],
) -> Unit {
  for v in vertices {
    let added = g.add_vertex(v.1, Some(v.0))
    for p in v.2 {
      g.put_property(@moonpgq.Element::Vertex(added), p.0, p.1)
    }
  }
  for e in edges {
    let added = g.add_edge(e.0, e.1, e.2, None)
    for p in e.3 {
      g.put_property(@moonpgq.Element::Edge(added), p.0, p.1)
    }
  }
}
