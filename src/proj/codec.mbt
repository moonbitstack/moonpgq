// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0
// Self-contained JSON codecs for GraphSON 3.0, property-graph JSON, and tabular loading.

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
    } else if ch == '\r' {
      buf.write_string("\\r")
    } else if ch == '\t' {
      buf.write_string("\\t")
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

///|
/// Serialise any `&@moonpgq.Graph` to compact property-graph JSON.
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
priv enum JVal {
  JNull
  JBool(Bool)
  JNum(Double, Bool)
  JStr(String)
  JArr(Array[JVal])
  JObj(Array[(String, JVal)])
}

///|
fn parse_json(src : String) -> JVal? {
  let pos : Ref[Int32] = { val: 0, }
  let n = src.length()
  fn skip_ws() -> Unit {
    while pos.val < n {
      let c = src[pos.val]
      if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
        pos.val += 1
      } else {
        break
      }
    }
  }

  fn parse_str() -> String? {
    skip_ws()
    if pos.val >= n || src[pos.val] != '"' {
      return None
    }
    pos.val += 1
    let buf = StringBuilder()
    while pos.val < n {
      let c = src[pos.val]
      if c == '"' {
        pos.val += 1
        return Some(buf.to_string())
      }
      if c == '\\' && pos.val + 1 < n {
        pos.val += 1
        let esc = src[pos.val]
        pos.val += 1
        match esc {
          '"' => buf.write_char('"')
          '\\' => buf.write_char('\\')
          'n' => buf.write_char('\n')
          'r' => buf.write_char('\r')
          't' => buf.write_char('\t')
          _ => buf.write_char(esc.to_int().unsafe_to_char())
        }
      } else {
        buf.write_char(c.to_int().unsafe_to_char())
        pos.val += 1
      }
    }
    None
  }

  fn parse_num() -> JVal? {
    let mut neg = false
    if pos.val < n && src[pos.val] == '-' {
      neg = true
      pos.val += 1
    }
    let mut int_v = 0.0
    let mut digits = 0
    while pos.val < n && src[pos.val] >= '0' && src[pos.val] <= '9' {
      int_v = int_v * 10.0 + (src[pos.val].to_int() - '0'.to_int()).to_double()
      pos.val += 1
      digits += 1
    }
    if digits == 0 {
      return None
    }
    let mut is_float = false
    if pos.val < n && src[pos.val] == '.' {
      is_float = true
      pos.val += 1
      let mut div = 1.0
      while pos.val < n && src[pos.val] >= '0' && src[pos.val] <= '9' {
        div *= 10.0
        int_v += (src[pos.val].to_int() - '0'.to_int()).to_double() / div
        pos.val += 1
      }
    }
    if pos.val < n && (src[pos.val] == 'e' || src[pos.val] == 'E') {
      is_float = true
      pos.val += 1
      let mut eneg = false
      if pos.val < n && (src[pos.val] == '+' || src[pos.val] == '-') {
        eneg = src[pos.val] == '-'
        pos.val += 1
      }
      let mut ev = 0
      while pos.val < n && src[pos.val] >= '0' && src[pos.val] <= '9' {
        ev = ev * 10 + (src[pos.val].to_int() - '0'.to_int())
        pos.val += 1
      }
      let mut scale = 1.0
      for _k = 0; _k < ev; _k = _k + 1 {
        scale *= 10.0
      }
      if eneg {
        int_v /= scale
      } else {
        int_v *= scale
      }
    }
    Some(JNum(if neg { -int_v } else { int_v }, is_float))
  }

  fn parse_val() -> JVal? {
    skip_ws()
    if pos.val >= n {
      return None
    }
    let c = src[pos.val]
    if c == '"' {
      return parse_str().map(fn(s) { JStr(s) })
    }
    if c == '{' {
      pos.val += 1
      let entries : Array[(String, JVal)] = []
      skip_ws()
      if pos.val < n && src[pos.val] == '}' {
        pos.val += 1
        return Some(JObj(entries))
      }
      while true {
        let k = match parse_str() {
          Some(s) => s
          None => return None
        }
        skip_ws()
        if pos.val >= n || src[pos.val] != ':' {
          return None
        }
        pos.val += 1
        let v = match parse_val() {
          Some(x) => x
          None => return None
        }
        entries.push((k, v))
        skip_ws()
        if pos.val < n && src[pos.val] == ',' {
          pos.val += 1
          continue
        }
        if pos.val < n && src[pos.val] == '}' {
          pos.val += 1
          return Some(JObj(entries))
        }
        return None
      }
      return None
    }
    if c == '[' {
      pos.val += 1
      let items : Array[JVal] = []
      skip_ws()
      if pos.val < n && src[pos.val] == ']' {
        pos.val += 1
        return Some(JArr(items))
      }
      while true {
        let v = match parse_val() {
          Some(x) => x
          None => return None
        }
        items.push(v)
        skip_ws()
        if pos.val < n && src[pos.val] == ',' {
          pos.val += 1
          continue
        }
        if pos.val < n && src[pos.val] == ']' {
          pos.val += 1
          return Some(JArr(items))
        }
        return None
      }
      return None
    }
    if c == 't' && pos.val + 4 <= n {
      pos.val += 4
      return Some(JBool(true))
    }
    if c == 'f' && pos.val + 5 <= n {
      pos.val += 5
      return Some(JBool(false))
    }
    if c == 'n' && pos.val + 4 <= n {
      pos.val += 4
      return Some(JNull)
    }
    parse_num()
  }

  parse_val()
}

///|
fn j_get(obj : Array[(String, JVal)], key : String) -> JVal? {
  for entry in obj {
    if entry.0 == key {
      return Some(entry.1)
    }
  }
  None
}

///|
fn j_to_value(jv : JVal) -> @moonpgq.Value {
  match jv {
    JNull => @moonpgq.Value::Nil
    JBool(b) => @moonpgq.Value::Bool(b)
    JNum(d, is_f) =>
      if is_f {
        @moonpgq.Value::Double(d)
      } else {
        @moonpgq.Value::Int(d.to_int64())
      }
    JStr(s) => @moonpgq.Value::Text(s)
    JArr(items) => @moonpgq.Value::List(items.map(j_to_value))
    JObj(entries) =>
      @moonpgq.Value::Dict(
        entries.map(fn(e) { (@moonpgq.Value::Text(e.0), j_to_value(e.1)) }),
      )
  }
}

///|
/// Deserialises GraphSON 3.0 JSON into any mutable `&@moonpgq.Graph`.
pub fn from_graphson(text : StringView, g : &@moonpgq.Graph) -> Bool {
  let root = match parse_json(text.to_owned()) {
    Some(JObj(entries)) => entries
    _ => return false
  }
  let body = match j_get(root, "@value") {
    Some(JObj(inner)) => inner
    _ => root
  }
  match j_get(body, "vertices") {
    Some(JArr(vs)) =>
      for v in vs {
        match v {
          JObj(vo) => {
            let id = j_get(vo, "id").map(j_to_value)
            let label = match j_get(vo, "label") {
              Some(JStr(s)) => s
              _ => ""
            }
            let added = g.add_vertex(label, id)
            match j_get(vo, "properties") {
              Some(JObj(po)) =>
                for entry in po {
                  match entry.1 {
                    JArr(vals) =>
                      for pv in vals {
                        g.append_property(
                          @moonpgq.Element::Vertex(added),
                          entry.0,
                          j_to_value(pv),
                        )
                      }
                    other =>
                      g.put_property(
                        @moonpgq.Element::Vertex(added),
                        entry.0,
                        j_to_value(other),
                      )
                  }
                }
              _ => ()
            }
          }
          _ => ()
        }
      }
    _ => return false
  }
  match j_get(body, "edges") {
    Some(JArr(es)) =>
      for e in es {
        match e {
          JObj(eo) => {
            let id = j_get(eo, "id").map(j_to_value)
            let label = match j_get(eo, "label") {
              Some(JStr(s)) => s
              _ => ""
            }
            let out_v = match j_get(eo, "outV") {
              Some(x) => j_to_value(x)
              None => continue
            }
            let in_v = match j_get(eo, "inV") {
              Some(x) => j_to_value(x)
              None => continue
            }
            let added = g.add_edge(out_v, label, in_v, id)
            match j_get(eo, "properties") {
              Some(JObj(po)) =>
                for entry in po {
                  match entry.1 {
                    JArr(vals) =>
                      for pv in vals {
                        g.append_property(
                          @moonpgq.Element::Edge(added),
                          entry.0,
                          j_to_value(pv),
                        )
                      }
                    other =>
                      g.put_property(
                        @moonpgq.Element::Edge(added),
                        entry.0,
                        j_to_value(other),
                      )
                  }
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
/// Vertex tuple: `(id, label, properties)`. Edge tuple: `(src, label, dst, properties)`.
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
