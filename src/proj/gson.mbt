// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
/// Serialises any `&@moonpgq.Graph` to GraphSON 3.0 JSON.
pub fn to_graphson(g : &@moonpgq.Graph) -> String {
  let vs : Array[String] = []
  g
  .vertices()
  .each(fn(v) {
    vs.push(
      "{\"id\":" +
      value_to_json(v.id()) +
      ",\"label\":" +
      json_escape(v.label()) +
      ",\"properties\":" +
      props_to_json(g.vertex_properties(v.id())) +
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
      ",\"label\":" +
      json_escape(e.label()) +
      ",\"outV\":" +
      value_to_json(e.out_id()) +
      ",\"inV\":" +
      value_to_json(e.in_id()) +
      ",\"properties\":" +
      props_to_json(g.edge_properties(e.id())) +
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
