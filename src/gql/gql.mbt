///|
fn starts_with_ci(s : String, pos : Int32, kw : String) -> Bool {
  let n = kw.length()
  if pos + n > s.length() {
    return false
  }
  for i = 0; i < n; i = i + 1 {
    let c1 = s[pos + i]
    let c2 = kw[i]
    let lc1 = if c1 >= 'A' && c1 <= 'Z' {
      (c1.to_int() + 32).unsafe_to_char()
    } else {
      c1.to_int().unsafe_to_char()
    }
    let lc2 = if c2 >= 'A' && c2 <= 'Z' {
      (c2.to_int() + 32).unsafe_to_char()
    } else {
      c2.to_int().unsafe_to_char()
    }
    if lc1 != lc2 {
      return false
    }
  }
  let prev_ok = if pos == 0 {
    true
  } else {
    let p = s[pos - 1]
    p == ' ' || p == '\n' || p == '\t' || p == ';'
  }
  let next_ok = if pos + n >= s.length() {
    true
  } else {
    let nx = s[pos + n]
    nx == ' ' || nx == '\n' || nx == '\t' || nx == '('
  }
  prev_ok && next_ok
}

///|
/// Lower an ISO/IEC 39075 GQL query subset (`INSERT`, `FILTER`, `MATCH`, `SET`,
/// `REMOVE`, `DELETE`, `DETACH DELETE`, `RETURN`, `ORDER BY`, `SKIP`, `LIMIT`)
/// to openCypher.
pub fn lower_to_cypher(gql : StringView) -> String {
  let src = gql.to_owned()
  let buf = StringBuilder()
  let mut i = 0
  let mut in_quote = false
  let mut quote_ch : UInt16 = '\''.to_int().to_uint16()
  while i < src.length() {
    let ch = src[i]
    if in_quote {
      buf.write_char(ch.to_int().unsafe_to_char())
      if ch == quote_ch {
        in_quote = false
      }
      i += 1
      continue
    }
    if ch == '\'' || ch == '"' {
      in_quote = true
      quote_ch = ch
      buf.write_char(ch.to_int().unsafe_to_char())
      i += 1
      continue
    }
    if starts_with_ci(src, i, "INSERT") {
      buf.write_string("CREATE")
      i += 6
      continue
    }
    if starts_with_ci(src, i, "FILTER") {
      buf.write_string("WHERE")
      i += 6
      continue
    }
    buf.write_char(ch.to_int().unsafe_to_char())
    i += 1
  }
  buf.to_string()
}

///|
/// Runs an ISO GQL query against a graph by lowering it to openCypher.
pub fn run(
  graph : &@moonpgq.Graph,
  text : StringView,
  parameters~ : Array[(String, @moonpgq.Value)] = [],
) -> @cypher.Table raise @moonpgq.Refused {
  let cypher_text = lower_to_cypher(text)
  @cypher.run(graph, cypher_text, parameters~)
}
