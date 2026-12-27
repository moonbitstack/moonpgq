// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn apply_set_items(
  session : Session,
  rows : Array[Row],
  items : Array[(String, String, Expr)],
) -> Unit {
  for row in rows {
    for item in items {
      let (var_name, prop_key, val_expr) = item
      let val = session.eval(row, val_expr)
      for b in row.bindings {
        if b.0 == var_name {
          match @pgq.element_of(b.1) {
            Some(elem) => session.graph.put_property(elem, prop_key, val)
            None => ()
          }
        }
      }
    }
  }
}

///|
fn apply_delete(
  session : Session,
  rows : Array[Row],
  exprs : Array[Expr],
  detach : Bool,
) -> Unit {
  for row in rows {
    for expr in exprs {
      let val = session.eval(row, expr)
      match @pgq.element_of(val) {
        Some(@pgq.Element::Edge(e)) => session.graph.drop_edge(e.id())
        Some(@pgq.Element::Vertex(v)) => {
          if detach {
            let out_ids : Array[@pgq.Value] = []
            session.graph
            .out_edges(v.id(), [])
            .each(fn(e) { out_ids.push(e.id()) })
            for eid in out_ids {
              session.graph.drop_edge(eid)
            }
            let in_ids : Array[@pgq.Value] = []
            session.graph
            .in_edges(v.id(), [])
            .each(fn(e) { in_ids.push(e.id()) })
            for eid in in_ids {
              session.graph.drop_edge(eid)
            }
          }
          session.graph.drop_vertex(v.id())
        }
        None => ()
      }
    }
  }
}

///|
fn apply_remove(
  session : Session,
  rows : Array[Row],
  items : Array[(String, String)],
) -> Unit {
  for row in rows {
    for item in items {
      let (var_name, prop_key) = item
      for b in row.bindings {
        if b.0 == var_name {
          match @pgq.element_of(b.1) {
            Some(elem) => session.graph.drop_property(elem, prop_key)
            None => ()
          }
        }
      }
    }
  }
}

///|
fn apply_merge(
  session : Session,
  rows : Array[Row],
  parts : Array[PatternPart],
  on_create : Array[(String, String, Expr)],
  on_match : Array[(String, String, Expr)],
) -> Array[Row] raise @pgq.Refused {
  let next : Array[Row] = []
  for row in rows {
    let matched = match_clause(session, [row], parts, false, None)
    if matched.is_empty() {
      let created = create_rows(session, [row], parts)
      if !on_create.is_empty() {
        apply_set_items(session, created, on_create)
      }
      for c in created {
        next.push(c)
      }
    } else {
      if !on_match.is_empty() {
        apply_set_items(session, matched, on_match)
      }
      for m in matched {
        next.push(m)
      }
    }
  }
  next
}

///|
fn apply_foreach(
  session : Session,
  rows : Array[Row],
  var_name : String,
  list_expr : Expr,
  body : Array[Clause],
) -> Unit raise @pgq.Refused {
  for row in rows {
    match session.eval(row, list_expr) {
      @pgq.Value::List(items) =>
        for item in items {
          let _ = eval_clauses(session, [row.put(var_name, item)], body)
        }
      _ => ()
    }
  }
}

///|
fn create_rows(
  session : Session,
  rows : Array[Row],
  parts : Array[PatternPart],
) -> Array[Row] {
  let out : Array[Row] = []
  for row in rows {
    let mut current = row
    for part in parts {
      current = create_part(session, current, part)
    }
    out.push(current)
  }
  out
}

///|
fn create_part(session : Session, row : Row, part : PatternPart) -> Row {
  let mut current = row
  let mut previous : @pgq.Value? = None
  for index in 0..<part.nodes.length() {
    let node = part.nodes[index]
    let value = match node.variable {
      Some(name) =>
        match current.get(name) {
          Some(existing) => existing
          None => {
            let created = create_node(session, current, node)
            current = current.put(name, created)
            created
          }
        }
      None => create_node(session, current, node)
    }
    match previous {
      Some(from) => {
        let rel = part.rels[index - 1]
        let label = if rel.types.is_empty() { "" } else { rel.types[0] }
        let edge = session.graph.add_edge(
          id_of(from),
          label,
          id_of(value),
          None,
        )
        for property in rel.properties {
          session.graph.put_property(
            @pgq.Element::Edge(edge),
            property.0,
            session.eval(current, property.1),
          )
        }
        let edge_value = @pgq.Value::Edge(edge)
        match rel.variable {
          Some(name) => current = current.put(name, edge_value)
          None => ()
        }
      }
      None => ()
    }
    previous = Some(value)
  }
  current
}

///|
fn id_of(value : @pgq.Value) -> @pgq.Value {
  match value {
    @pgq.Value::Vertex(vertex) => vertex.id()
    @pgq.Value::Edge(edge) => edge.id()
    _ => @pgq.Value::Nil
  }
}

///|
fn create_node(session : Session, row : Row, node : NodePattern) -> @pgq.Value {
  let label = if node.labels.is_empty() { "" } else { node.labels[0] }
  let vertex = session.graph.add_vertex(label, None)
  for property in node.properties {
    session.graph.put_property(
      @pgq.Element::Vertex(vertex),
      property.0,
      session.eval(row, property.1),
    )
  }
  @pgq.Value::Vertex(vertex)
}

///|
fn edges_at(
  graph : &@pgq.Graph,
  id : @pgq.Value,
  direction : Direction,
) -> Array[@pgq.Edge] {
  let out : Array[@pgq.Edge] = []
  if direction == Direction::Out || direction == Direction::Both {
    graph.out_edges(id, []).each(fn(edge) { out.push(edge) })
  }
  if direction == Direction::In || direction == Direction::Both {
    graph.in_edges(id, []).each(fn(edge) { out.push(edge) })
  }
  out
}

///|
fn reach(
  edge : @pgq.Edge,
  from : @pgq.Vertex,
  direction : Direction,
) -> @pgq.Vertex? {
  if direction == Direction::Out {
    return edge.in_vertex()
  }
  if direction == Direction::In {
    return edge.out_vertex()
  }
  if edge.out_id().equals(from.id()) {
    edge.in_vertex()
  } else {
    edge.out_vertex()
  }
}

///|
fn rel_fits(
  session : Session,
  row : Row,
  edge : @pgq.Edge,
  rel : RelPattern,
) -> Bool {
  if !rel.types.is_empty() && !rel.types.contains(edge.label()) {
    return false
  }
  for property in rel.properties {
    let want = session.eval(row, property.1)
    let actual = edge.property(property.0).unwrap_or(@pgq.Value::Nil)
    if !actual.equals(want) {
      return false
    }
  }
  true
}

///|
fn bind_missing(
  _session : Session,
  row : Row,
  parts : Array[PatternPart],
) -> Row {
  let mut out = row
  for part in parts {
    for node in part.nodes {
      match node.variable {
        Some(name) => if !out.has(name) { out = out.put(name, @pgq.Value::Nil) }
        None => ()
      }
    }
    for rel in part.rels {
      match rel.variable {
        Some(name) => if !out.has(name) { out = out.put(name, @pgq.Value::Nil) }
        None => ()
      }
    }
  }
  out
}
