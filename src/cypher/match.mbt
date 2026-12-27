// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
const MAX_UNBOUNDED_HOPS : Int32 = 8

///|
fn Session::match_rows(
  self : Session,
  rows : Array[Row],
  parts : Array[PatternPart],
  optional : Bool,
  filter : Expr?,
) -> Array[Row] raise @pgq.Refused {
  match_clause(self, rows, parts, optional, filter)
}

///|
fn match_clause(
  session : Session,
  rows : Array[Row],
  parts : Array[PatternPart],
  optional : Bool,
  filter : Expr?,
) -> Array[Row] raise @pgq.Refused {
  match (filter, session.ext_index, parts) {
    (
      Some(
        Call(
          "ext_knn",
          [Variable(vname), Literal(@pgq.Value::Text(idx_name)), q_expr, k_expr],
          _,
        ),
      ),
      Some(idx),
      [part],
    ) if !optional && part.rels.is_empty() => {
      let out : Array[Row] = []
      for row in rows {
        session.budget.tick()
        let q_vec = match session.eval(row, q_expr) {
          @pgq.Value::List(items) => items.filter_map(number_of)
          _ => []
        }
        let k = match session.eval(row, k_expr) {
          @pgq.Value::Int(n) => n.to_int()
          _ => 10
        }
        for hit in idx.search(idx_name, q_vec, k) {
          match session.graph.vertex(hit.0) {
            Some(v) =>
              if vertex_fits(session, row, v, part.nodes[0]) {
                out.push(row.put(vname, @pgq.Value::Vertex(v)))
                session.budget.check_rows(out.length().to_int64())
              }
            None => ()
          }
        }
      }
      return out
    }
    _ => ()
  }
  match (filter, parts) {
    (
      Some(Binary("=", Property(Variable(lv), lk), Property(Variable(rv), rk))),
      [p1, p2],
    ) if !optional => {
      let out : Array[Row] = []
      for row in rows {
        session.budget.tick()
        let left_rows = match_part(session, row, p1)
        let right_rows = match_part(session, row, p2)
        if left_rows.is_empty() || right_rows.is_empty() {
          continue
        }
        let has_lv = left_rows[0].has(lv)
        let (build_var, build_key, probe_var, probe_key, build_rows, probe_rows) = if has_lv {
          (lv, lk, rv, rk, left_rows, right_rows)
        } else {
          (rv, rk, lv, lk, right_rows, left_rows)
        }
        let table : Map[String, Array[Row]] = Map([])
        for br in build_rows {
          match br.get(build_var) {
            Some(bv) => {
              let k_str = read_property(bv, build_key).to_text()
              match table.get(k_str) {
                Some(bucket) => bucket.push(br)
                None => table[k_str] = [br]
              }
            }
            None => ()
          }
        }
        for pr in probe_rows {
          session.budget.tick()
          match pr.get(probe_var) {
            Some(pv) => {
              let k_str = read_property(pv, probe_key).to_text()
              match table.get(k_str) {
                Some(bucket) =>
                  for br in bucket {
                    let mut merged = br
                    for b in pr.bindings {
                      merged = merged.put(b.0, b.1)
                    }
                    out.push(merged)
                    session.budget.check_rows(out.length().to_int64())
                  }
                None => ()
              }
            }
            None => ()
          }
        }
      }
      return out
    }
    _ => ()
  }
  let out : Array[Row] = []
  for row in rows {
    session.budget.tick()
    let matched = match_parts(session, row, parts)
    let candidates = if matched.is_empty() && optional {
      [bind_missing(session, row, parts)]
    } else {
      matched
    }
    for candidate in candidates {
      match filter {
        Some(expr) =>
          if is_true(session.eval(candidate, expr)) {
            out.push(candidate)
            session.budget.check_rows(out.length().to_int64())
          }
        None => {
          out.push(candidate)
          session.budget.check_rows(out.length().to_int64())
        }
      }
    }
  }
  out
}

///|
fn match_parts(
  session : Session,
  row : Row,
  parts : Array[PatternPart],
) -> Array[Row] raise @pgq.Refused {
  let mut current : Array[Row] = [row]
  for part in parts {
    let next : Array[Row] = []
    for candidate in current {
      for result in match_part(session, candidate, part) {
        next.push(result)
      }
    }
    current = next
  }
  current
}

///|
fn match_part(
  session : Session,
  row : Row,
  part : PatternPart,
) -> Array[Row] raise @pgq.Refused {
  let mut frontier : Array[(Row, @pgq.Value, Array[@pgq.Value])] = []
  for entry in bind_node(session, row, part.nodes[0]) {
    frontier.push((entry.0, entry.1, [entry.1]))
  }
  for index in 0..<part.rels.length() {
    let next : Array[(Row, @pgq.Value, Array[@pgq.Value])] = []
    for entry in frontier {
      for
        walked in walk(
          session,
          entry.0,
          entry.1,
          part.rels[index],
          part.nodes[index + 1],
        ) {
        next.push((walked.0, walked.1, entry.2 + walked.2))
      }
    }
    frontier = next
  }
  let out : Array[Row] = []
  for entry in frontier {
    let bound = match part.path_variable {
      Some(name) => entry.0.put(name, @pgq.Value::Path(@pgq.Path::new(entry.2)))
      None => entry.0
    }
    out.push(bound)
  }
  out
}

///|
fn bind_node(
  session : Session,
  row : Row,
  node : NodePattern,
) -> Array[(Row, @pgq.Value)] {
  match node.variable {
    Some(name) =>
      if row.has(name) {
        return match row.get(name) {
          Some(@pgq.Value::Vertex(vertex)) =>
            if vertex_fits(session, row, vertex, node) {
              [(row, @pgq.Value::Vertex(vertex))]
            } else {
              []
            }
          _ => []
        }
      }
    None => ()
  }
  let out : Array[(Row, @pgq.Value)] = []
  for vertex in candidates(session.graph, node.labels) {
    if vertex_fits(session, row, vertex, node) {
      let value = @pgq.Value::Vertex(vertex)
      let bound = match node.variable {
        Some(name) => row.put(name, value)
        None => row
      }
      out.push((bound, value))
    }
  }
  out
}

///|
fn candidates(
  graph : &@pgq.Graph,
  labels : Array[String],
) -> Array[@pgq.Vertex] {
  if labels.is_empty() {
    return graph.vertices().to_array()
  }
  graph.vertices_with_label(labels[0]).to_array()
}

///|
fn vertex_fits(
  session : Session,
  row : Row,
  vertex : @pgq.Vertex,
  node : NodePattern,
) -> Bool {
  for label in node.labels {
    if vertex.label() != label {
      return false
    }
  }
  for property in node.properties {
    let want = session.eval(row, property.1)
    let actual = vertex.property(property.0).unwrap_or(@pgq.Value::Nil)
    if !actual.equals(want) {
      return false
    }
  }
  true
}

///|
fn walk(
  session : Session,
  row : Row,
  from : @pgq.Value,
  rel : RelPattern,
  target : NodePattern,
) -> Array[(Row, @pgq.Value, Array[@pgq.Value])] raise @pgq.Refused {
  let vertex = match from {
    @pgq.Value::Vertex(vertex) => vertex
    _ => return []
  }
  let max_hops = if rel.max_hops <= 0 || rel.max_hops == 64 {
    MAX_UNBOUNDED_HOPS
  } else {
    rel.max_hops
  }
  let out : Array[(Row, @pgq.Value, Array[@pgq.Value])] = []
  let mut paths : Array[Array[@pgq.Value]] = [[]]
  let mut frontier : Array[@pgq.Vertex] = [vertex]
  let mut hop = 1
  while hop <= max_hops && !frontier.is_empty() {
    session.budget.check_hops(hop)
    let next_paths : Array[Array[@pgq.Value]] = []
    let next_frontier : Array[@pgq.Vertex] = []
    for index in 0..<frontier.length() {
      let here = frontier[index]
      let base = paths[index]
      for edge in edges_at(session.graph, here.id(), rel.direction) {
        session.budget.tick()
        if !rel_fits(session, row, edge, rel) {
          continue
        }
        let reached = match reach(edge, here, rel.direction) {
          Some(v) => v
          None => continue
        }
        let path = base + [@pgq.Value::Edge(edge)]
        let bound_match = match target.variable {
          Some(name) =>
            match row.get(name) {
              Some(bound) => id_of(bound).equals(reached.id())
              None => true
            }
          None => true
        }
        if hop >= rel.min_hops &&
          bound_match &&
          vertex_fits(session, row, reached, target) {
          let value = @pgq.Value::Vertex(reached)
          let mut bound = row
          match rel.variable {
            Some(name) =>
              bound = bound.put(
                name,
                if rel.min_hops == 1 && max_hops == 1 {
                  @pgq.Value::Edge(edge)
                } else {
                  @pgq.Value::List(path)
                },
              )
            None => ()
          }
          match target.variable {
            Some(name) => bound = bound.put(name, value)
            None => ()
          }
          out.push((bound, value, path + [value]))
        }
        if hop < max_hops {
          next_paths.push(path)
          next_frontier.push(reached)
        }
      }
    }
    paths = next_paths
    frontier = next_frontier
    hop = hop + 1
  }
  out
}
