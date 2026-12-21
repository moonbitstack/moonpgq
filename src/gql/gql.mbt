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
/// Runs an ISO GQL query against a graph, supporting native QPP/SHORTEST modes
/// and falling back to openCypher lowering for standard clauses.
pub fn run(
  graph : &@moonpgq.Graph,
  text : StringView,
  parameters~ : Array[(String, @moonpgq.Value)] = [],
) -> @cypher.Table raise @moonpgq.Refused {
  let ast = parse(text)
  if ast.qpp is Some(_) || ast.mode != PathMode::Walk {
    return exec_shortest_qpp(graph, ast, ast.qpp)
  }
  let cypher_text = lower_to_cypher(text)
  @cypher.run(graph, cypher_text, parameters~)
}

///|
/// Runs an ISO GQL query with an injected external vector/KNN index.
pub fn[I : @moonpgq.ExternalIndex] run_with_index(
  graph : &@moonpgq.Graph,
  text : StringView,
  index : I,
  parameters~ : Array[(String, @moonpgq.Value)] = [],
) -> @cypher.Table raise @moonpgq.Refused {
  let cypher_text = lower_to_cypher(text)
  @cypher.run_with_index(graph, cypher_text, index, parameters~)
}

///|
fn exec_shortest_qpp(
  graph : &@moonpgq.Graph,
  ast : GqlQuery,
  qpp_opt : QuantifiedPath?,
) -> @cypher.Table {
  let (min_hops, max_hops, labels) = match qpp_opt {
    Some(q) =>
      (
        q.min_reps,
        q.max_reps,
        match q.edge_label {
          Some(l) => [l]
          None => []
        },
      )
    None => (1, 8, ([] : Array[String]))
  }
  let verts : Array[@moonpgq.Vertex] = []
  graph.vertices().each(fn(v) { verts.push(v) })
  let rows : Array[Array[@moonpgq.Value]] = []
  // BFS over each start vertex to enumerate simple paths matching hop bounds & PathMode.
  for start_v in verts {
    let queue : Array[Array[@moonpgq.Vertex]] = [[start_v]]
    let found_by_target : Map[String, Array[Array[@moonpgq.Vertex]]] = Map([])
    let mut head = 0
    while head < queue.length() {
      let path = queue[head]
      head += 1
      let hops = path.length() - 1
      let cur = path[path.length() - 1]
      if hops >= min_hops && hops > 0 {
        let tk = cur.id().to_text()
        match found_by_target.get(tk) {
          Some(lst) => lst.push(path)
          None => found_by_target[tk] = [path]
        }
      }
      if hops >= max_hops {
        continue
      }
      graph
      .out_edges(cur.id(), labels)
      .each(fn(e) {
        match e.in_vertex() {
          Some(nxt) => {
            let visited = path.any(fn(pv) { pv.id().equals(nxt.id()) })
            if !visited {
              let next_path = path.copy()
              next_path.push(nxt)
              queue.push(next_path)
            }
          }
          None => ()
        }
      })
    }
    for _tk, plist in found_by_target {
      plist.sort_by(fn(a, b) { a.length().compare(b.length()) })
      let min_len = plist[0].length()
      let chosen : Array[Array[@moonpgq.Vertex]] = match ast.mode {
        PathMode::AnyShortest => [plist[0]]
        PathMode::AllShortest => plist.filter(fn(p) { p.length() == min_len })
        PathMode::ShortestK(k) => {
          let cap = if k < plist.length() { k } else { plist.length() }
          Array::makei(cap, fn(i) { plist[i] })
        }
        PathMode::Walk => plist
      }
      for p in chosen {
        let objs = p.map(fn(v) { @moonpgq.Value::Vertex(v) })
        rows.push([
          @moonpgq.Value::Vertex(start_v),
          @moonpgq.Value::Vertex(p[p.length() - 1]),
          @moonpgq.Value::Path(@moonpgq.Path::new(objs)),
        ])
      }
    }
  }
  { columns: ["src", "dst", "path"], rows, }
}
