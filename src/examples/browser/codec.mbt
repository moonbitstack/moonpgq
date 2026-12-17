// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// JSON encoding for the page. Values travel as tagged objects so the browser
/// can tell a vertex from a string without parsing display text.
fn json_text(text : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for i in 0..<text.length() {
    let code = text[i].to_int()
    if code == '"'.to_int() {
      buf.write_string("\\\"")
    } else if code == '\\'.to_int() {
      buf.write_string("\\\\")
    } else if code == '\n'.to_int() {
      buf.write_string("\\n")
    } else if code == '\r'.to_int() {
      buf.write_string("\\r")
    } else if code == '\t'.to_int() {
      buf.write_string("\\t")
    } else if code < 0x20 {
      let hex = "0123456789abcdef"
      buf.write_string("\\u00")
      buf.write_char(hex[(code >> 4) & 15].to_int().unsafe_to_char())
      buf.write_char(hex[code & 15].to_int().unsafe_to_char())
    } else {
      buf.write_char(code.unsafe_to_char())
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn props_json(props : Array[(String, Array[@pgq.Value])]) -> String {
  let parts = props.map(fn(prop) {
    json_text(prop.0) + ":[" + prop.1.map(value_json).join(",") + "]"
  })
  "{" + parts.join(",") + "}"
}

///|
fn vertex_json(vertex : @pgq.Vertex) -> String {
  "{\"type\":\"vertex\",\"id\":" +
  json_text(vertex.id().to_text()) +
  ",\"label\":" +
  json_text(vertex.label()) +
  ",\"properties\":" +
  props_json(vertex.properties()) +
  ",\"text\":" +
  json_text(vertex.to_text()) +
  "}"
}

///|
fn edge_json(edge : @pgq.Edge) -> String {
  "{\"type\":\"edge\",\"id\":" +
  json_text(edge.id().to_text()) +
  ",\"label\":" +
  json_text(edge.label()) +
  ",\"out\":" +
  json_text(edge.out_id().to_text()) +
  ",\"in\":" +
  json_text(edge.in_id().to_text()) +
  ",\"properties\":" +
  props_json(edge.properties()) +
  ",\"text\":" +
  json_text(edge.to_text()) +
  "}"
}

///|
fn value_json(value : @pgq.Value) -> String {
  match value {
    Nil => "{\"type\":\"null\",\"value\":null}"
    Bool(flag) =>
      if flag {
        "{\"type\":\"bool\",\"value\":true,\"text\":\"true\"}"
      } else {
        "{\"type\":\"bool\",\"value\":false,\"text\":\"false\"}"
      }
    Int(number) =>
      "{\"type\":\"int\",\"value\":" +
      number.to_string() +
      ",\"text\":" +
      json_text(number.to_string()) +
      "}"
    Double(number) =>
      "{\"type\":\"double\",\"value\":" +
      @pgq.format_double(number) +
      ",\"text\":" +
      json_text(@pgq.format_double(number)) +
      "}"
    Text(text) => "{\"type\":\"text\",\"value\":" + json_text(text) + "}"
    List(items) =>
      "{\"type\":\"list\",\"items\":[" +
      items.map(value_json).join(",") +
      "],\"text\":" +
      json_text(value.to_text()) +
      "}"
    Dict(entries) =>
      "{\"type\":\"map\",\"entries\":[" +
      entries
      .map(fn(entry) {
        "{\"key\":" +
        value_json(entry.0) +
        ",\"value\":" +
        value_json(entry.1) +
        "}"
      })
      .join(",") +
      "],\"text\":" +
      json_text(value.to_text()) +
      "}"
    Entry(key, val) =>
      "{\"type\":\"entry\",\"key\":" +
      value_json(key) +
      ",\"value\":" +
      value_json(val) +
      ",\"text\":" +
      json_text(value.to_text()) +
      "}"
    Vertex(vertex) => vertex_json(vertex)
    Edge(edge) => edge_json(edge)
    Path(path) =>
      "{\"type\":\"path\",\"objects\":[" +
      path.objects().map(value_json).join(",") +
      "],\"text\":" +
      json_text(path.to_text()) +
      "}"
    Property(prop) =>
      "{\"type\":\"property\",\"key\":" +
      json_text(prop.key()) +
      ",\"value\":" +
      value_json(prop.value()) +
      ",\"text\":" +
      json_text(prop.to_text()) +
      "}"
  }
}

///|
/// The comparison form of a value: elements reduce to their identity, so two
/// dialects agree when they bind the same vertices, edges and literals.
fn canonical(value : @pgq.Value) -> String {
  match value {
    Nil => "null"
    Bool(flag) => if flag { "bool:true" } else { "bool:false" }
    Int(number) => "int:" + number.to_string()
    Double(number) => "double:" + @pgq.format_double(number)
    Text(text) => "text:" + text
    List(items) => "list:[" + items.map(canonical).join(",") + "]"
    Dict(entries) =>
      "map:{" +
      entries
      .map(fn(entry) { canonical(entry.0) + "=" + canonical(entry.1) })
      .join(",") +
      "}"
    Entry(key, val) => "entry:(" + canonical(key) + "=" + canonical(val) + ")"
    Vertex(vertex) => "vertex:" + vertex.id().to_text()
    Edge(edge) => "edge:" + edge.id().to_text()
    Path(path) => "path:[" + path.objects().map(canonical).join(",") + "]"
    Property(prop) => "property:" + prop.key() + "=" + canonical(prop.value())
  }
}

///|
fn answer_rows_json(answer : Answer) -> String {
  "[" +
  answer.rows
  .map(fn(row) { "[" + row.map(value_json).join(",") + "]" })
  .join(",") +
  "]"
}

///|
fn answer_canonical_json(answer : Answer) -> String {
  "[" +
  answer.rows
  .map(fn(row) { "[" + row.map(canonical).map(json_text).join(",") + "]" })
  .join(",") +
  "]"
}
