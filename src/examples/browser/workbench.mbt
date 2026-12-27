// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A result table normalised across the three languages: columns by name and
/// rows of graph values.
priv struct Answer {
  columns : Array[String]
  rows : Array[Array[@pgq.Value]]
}

///|
/// One question the workbench asks, with an equivalent query in each dialect.
priv struct Scenario {
  id : String
  title : String
  question : String
  gremlin : String
  cypher : String
  gql : String
}

///|
/// What one query run produced: its answer and the plan the parser saw.
priv struct Executed {
  answer : Answer
  plan : Array[String]
}

///|
fn scenarios() -> Array[Scenario] {
  [
    {
      id: "atlas-crew",
      title: "The Atlas crew",
      question: "Who works on Atlas, and through which edge?",
      gremlin: "g.V()\n" +
      "  .hasLabel('project')\n" +
      "  .has('name', 'atlas')\n" +
      "  .as('pr')\n" +
      "  .inE('works_on')\n" +
      "  .as('e')\n" +
      "  .outV()\n" +
      "  .as('p')\n" +
      "  .order()\n" +
      "  .by('name')\n" +
      "  .select('p', 'e', 'pr')",
      cypher: "MATCH (p:person)-[e:works_on]->(pr:project {name: 'atlas'})\n" +
      "RETURN p, e, pr\n" +
      "ORDER BY p.name",
      gql: "MATCH (p:person)-[e:works_on]->(pr:project)\n" +
      "FILTER pr.name = 'atlas'\n" +
      "RETURN p, e, pr\n" +
      "ORDER BY p.name",
    },
    {
      id: "bo-projects",
      title: "What Bo is building",
      question: "Which projects does Bo work on, oldest first?",
      gremlin: "g.V()\n" +
      "  .has('name', 'bo')\n" +
      "  .as('p')\n" +
      "  .outE('works_on')\n" +
      "  .as('e')\n" +
      "  .inV()\n" +
      "  .as('pr')\n" +
      "  .order()\n" +
      "  .by('year')\n" +
      "  .select('p', 'e', 'pr')",
      cypher: "MATCH (p:person {name: 'bo'})-[e:works_on]->(pr:project)\n" +
      "RETURN p, e, pr\n" +
      "ORDER BY pr.year",
      gql: "MATCH (p:person)-[e:works_on]->(pr:project)\n" +
      "FILTER p.name = 'bo'\n" +
      "RETURN p, e, pr\n" +
      "ORDER BY pr.year",
    },
    {
      id: "cy-peers",
      title: "Cy's collaborators",
      question: "Which people share a project with Cy?",
      gremlin: "g.V()\n" +
      "  .has('name', 'cy')\n" +
      "  .as('p')\n" +
      "  .out('works_on')\n" +
      "  .in('works_on')\n" +
      "  .as('peer')\n" +
      "  .where('p', neq('peer'))\n" +
      "  .dedup()\n" +
      "  .order()\n" +
      "  .by('name')\n" +
      "  .select('p', 'peer')",
      cypher: "MATCH (p:person {name: 'cy'})-[:works_on]->(:project)<-[:works_on]-(peer:person)\n" +
      "WHERE peer <> p\n" +
      "RETURN DISTINCT p, peer\n" +
      "ORDER BY peer.name",
      gql: "MATCH (p:person)-[:works_on]->(:project)<-[:works_on]-(peer:person)\n" +
      "FILTER p.name = 'cy' AND peer <> p\n" +
      "RETURN DISTINCT p, peer\n" +
      "ORDER BY peer.name",
    },
    {
      id: "atlas-crew-size",
      title: "How large is the Atlas crew?",
      question: "Count the people who work on Atlas, next to the project.",
      gremlin: "g.V()\n" +
      "  .hasLabel('project')\n" +
      "  .has('name', 'atlas')\n" +
      "  .project('pr', 'crew')\n" +
      "  .by()\n" +
      "  .by(__.in('works_on').count())",
      cypher: "MATCH (pr:project {name: 'atlas'})<-[:works_on]-(p:person)\n" +
      "RETURN pr, count(p) AS crew",
      gql: "MATCH (pr:project)<-[:works_on]-(p:person)\n" +
      "FILTER pr.name = 'atlas'\n" +
      "RETURN pr, count(p) AS crew",
    },
  ]
}

///|
/// The built-in property graph: a four-person studio and its three projects.
fn demo_graph() -> @memory.Store {
  let graph = @memory.Store::new()
  let ada = graph.add(@pgq.Value::Text("ada"), "person", [
    ("name", @pgq.Value::Text("ada")),
    ("role", @pgq.Value::Text("engineer")),
    ("city", @pgq.Value::Text("london")),
  ])
  let bo = graph.add(@pgq.Value::Text("bo"), "person", [
    ("name", @pgq.Value::Text("bo")),
    ("role", @pgq.Value::Text("engineer")),
    ("city", @pgq.Value::Text("berlin")),
  ])
  let cy = graph.add(@pgq.Value::Text("cy"), "person", [
    ("name", @pgq.Value::Text("cy")),
    ("role", @pgq.Value::Text("designer")),
    ("city", @pgq.Value::Text("london")),
  ])
  let dee = graph.add(@pgq.Value::Text("dee"), "person", [
    ("name", @pgq.Value::Text("dee")),
    ("role", @pgq.Value::Text("writer")),
    ("city", @pgq.Value::Text("dublin")),
  ])
  let atlas = graph.add(@pgq.Value::Text("atlas"), "project", [
    ("name", @pgq.Value::Text("atlas")),
    ("year", @pgq.Value::Int(2024L)),
    ("status", @pgq.Value::Text("active")),
  ])
  let beacon = graph.add(@pgq.Value::Text("beacon"), "project", [
    ("name", @pgq.Value::Text("beacon")),
    ("year", @pgq.Value::Int(2025L)),
    ("status", @pgq.Value::Text("active")),
  ])
  let canopy = graph.add(@pgq.Value::Text("canopy"), "project", [
    ("name", @pgq.Value::Text("canopy")),
    ("year", @pgq.Value::Int(2023L)),
    ("status", @pgq.Value::Text("archived")),
  ])
  let connect = fn(
    id : String,
    label : String,
    from : @pgq.Vertex,
    to : @pgq.Vertex,
    since : Int64,
  ) {
    graph.connect(@pgq.Value::Text(id), label, from.id(), to.id(), [
      ("since", @pgq.Value::Int(since)),
    ])
    |> ignore
  }
  connect("e1", "works_on", ada, atlas, 2023L)
  connect("e2", "works_on", bo, atlas, 2024L)
  connect("e3", "works_on", bo, beacon, 2025L)
  connect("e4", "works_on", cy, beacon, 2024L)
  connect("e5", "works_on", cy, canopy, 2023L)
  connect("e6", "works_on", dee, canopy, 2024L)
  connect("e7", "reviews", ada, canopy, 2024L)
  connect("e8", "reviews", dee, atlas, 2025L)
  graph
}

///|
fn graph_json(graph : &@pgq.Graph) -> String {
  let vertices : Array[String] = []
  graph.vertices().each(fn(vertex) { vertices.push(vertex_json(vertex)) })
  let edges : Array[String] = []
  graph.edges().each(fn(edge) { edges.push(edge_json(edge)) })
  "{\"name\":\"Greenwood Studio\",\"vertices\":[" +
  vertices.join(",") +
  "],\"edges\":[" +
  edges.join(",") +
  "]}"
}

///|
fn scenarios_json() -> String {
  let items = scenarios().map(fn(scenario) {
    "{\"id\":" +
    json_text(scenario.id) +
    ",\"title\":" +
    json_text(scenario.title) +
    ",\"question\":" +
    json_text(scenario.question) +
    ",\"queries\":{\"gremlin\":" +
    json_text(scenario.gremlin) +
    ",\"cypher\":" +
    json_text(scenario.cypher) +
    ",\"gql\":" +
    json_text(scenario.gql) +
    "}}"
  })
  "[" + items.join(",") + "]"
}

///|
fn dict_value(
  entries : Array[(@pgq.Value, @pgq.Value)],
  key : String,
) -> @pgq.Value {
  for entry in entries {
    if entry.0.to_text() == key {
      return entry.1
    }
  }
  @pgq.Value::Nil
}

///|
fn gremlin_answer(outcome : @pgq.Outcome) -> Answer {
  let values = outcome.values
  if values.is_empty() {
    return { columns: [], rows: [], }
  }
  match values[0] {
    @pgq.Value::Dict(entries) => {
      let columns = entries.map(fn(entry) { entry.0.to_text() })
      let rows : Array[Array[@pgq.Value]] = []
      for value in values {
        match value {
          @pgq.Value::Dict(es) =>
            rows.push(columns.map(fn(column) { dict_value(es, column) }))
          _ => rows.push([value])
        }
      }
      { columns, rows, }
    }
    _ => { columns: ["value"], rows: values.map(fn(value) { [value] }), }
  }
}

///|
fn item_text(item : @cypher.Item) -> String {
  if item.name.is_empty() {
    item.expr.to_text()
  } else if item.expr.to_text() == item.name {
    item.name
  } else {
    item.expr.to_text() + " AS " + item.name
  }
}

///|
fn sort_text(item : @cypher.SortItem) -> String {
  if item.descending {
    item.expr.to_text() + " DESC"
  } else {
    item.expr.to_text()
  }
}

///|
fn expr_opt_text(expr : @cypher.Expr?) -> String {
  match expr {
    Some(value) => " " + value.to_text()
    None => ""
  }
}

///|

///|
fn filter_text(expr : @cypher.Expr?) -> String {
  match expr {
    Some(value) => " WHERE " + value.to_text()
    None => ""
  }
}

///|
fn props_text(props : Array[(String, @cypher.Expr)]) -> String {
  if props.is_empty() {
    ""
  } else {
    " {" +
    props.map(fn(prop) { prop.0 + ": " + prop.1.to_text() }).join(", ") +
    "}"
  }
}

///|
fn node_text(node : @cypher.NodePattern) -> String {
  let buf = StringBuilder()
  buf.write_string("(")
  match node.variable {
    Some(name) => buf.write_string(name)
    None => ()
  }
  for label in node.labels {
    buf.write_string(":" + label)
  }
  buf.write_string(props_text(node.properties))
  buf.write_string(")")
  buf.to_string()
}

///|
fn rel_text(rel : @cypher.RelPattern) -> String {
  let buf = StringBuilder()
  match rel.direction {
    @cypher.Direction::Out => buf.write_string("-[")
    @cypher.Direction::In => buf.write_string("<-[")
    @cypher.Direction::Both => buf.write_string("-[")
  }
  match rel.variable {
    Some(name) => buf.write_string(name)
    None => ()
  }
  if rel.types.length() > 0 {
    if rel.variable is Some(_) {
      buf.write_string(":")
    }
    buf.write_string(rel.types.join("|"))
  }
  if rel.min_hops != 1 || rel.max_hops != 1 {
    buf.write_string(
      "*" + rel.min_hops.to_string() + ".." + rel.max_hops.to_string(),
    )
  }
  buf.write_string(props_text(rel.properties))
  match rel.direction {
    @cypher.Direction::Out => buf.write_string("]->")
    @cypher.Direction::In => buf.write_string("]-")
    @cypher.Direction::Both => buf.write_string("]-")
  }
  buf.to_string()
}

///|
fn part_text(part : @cypher.PatternPart) -> String {
  let buf = StringBuilder()
  match part.path_variable {
    Some(name) => buf.write_string(name + " = ")
    None => ()
  }
  for index in 0..<part.nodes.length() {
    buf.write_string(node_text(part.nodes[index]))
    if index < part.rels.length() {
      buf.write_string(rel_text(part.rels[index]))
    }
  }
  buf.to_string()
}

///|
fn parts_text(parts : Array[@cypher.PatternPart]) -> String {
  parts.map(part_text).join(", ")
}

///|
fn clause_text(clause : @cypher.Clause) -> String {
  match clause {
    Match(parts, optional, filter) =>
      (if optional { "OPTIONAL MATCH " } else { "MATCH " }) +
      parts_text(parts) +
      filter_text(filter)
    Where(expr) => "WHERE " + expr.to_text()
    With(items, distinct, sort, skip, limit, filter) =>
      "WITH " +
      (if distinct { "DISTINCT " } else { "" }) +
      items.map(item_text).join(", ") +
      (if sort.length() > 0 {
        " ORDER BY " + sort.map(sort_text).join(", ")
      } else {
        ""
      }) +
      expr_opt_text(skip) +
      expr_opt_text(limit) +
      filter_text(filter)
    Unwind(expr, name) => "UNWIND " + expr.to_text() + " AS " + name
    Return(items, distinct, sort, skip, limit) =>
      "RETURN " +
      (if distinct { "DISTINCT " } else { "" }) +
      items.map(item_text).join(", ") +
      (if sort.length() > 0 {
        " ORDER BY " + sort.map(sort_text).join(", ")
      } else {
        ""
      }) +
      expr_opt_text(skip) +
      expr_opt_text(limit)
    Create(parts) => "CREATE " + parts_text(parts)
    Merge(parts) => "MERGE " + parts_text(parts)
    MergeExt(parts, on_create, on_match) => {
      let oc = if on_create.length() > 0 {
        " ON CREATE SET " +
        on_create
        .map(fn(a) { a.0 + "." + a.1 + " = " + a.2.to_text() })
        .join(", ")
      } else {
        ""
      }
      let om = if on_match.length() > 0 {
        " ON MATCH SET " +
        on_match
        .map(fn(a) { a.0 + "." + a.1 + " = " + a.2.to_text() })
        .join(", ")
      } else {
        ""
      }
      "MERGE " + parts_text(parts) + oc + om
    }
    CallSub(inner) => "CALL { " + inner.map(clause_text).join(" ") + " }"
    Set(assignments) =>
      "SET " +
      assignments
      .map(fn(assignment) {
        assignment.0 + "." + assignment.1 + " = " + assignment.2.to_text()
      })
      .join(", ")
    Delete(exprs, detach) =>
      (if detach { "DETACH DELETE " } else { "DELETE " }) +
      exprs.map(fn(expr) { expr.to_text() }).join(", ")
    Remove(removes) =>
      "REMOVE " + removes.map(fn(item) { item.0 + "." + item.1 }).join(", ")
    Foreach(v, src, body) =>
      "FOREACH (" +
      v +
      " IN " +
      src.to_text() +
      " | " +
      body.map(clause_text).join(" ") +
      ")"
    Union(rhs, all) =>
      (if all { "UNION ALL " } else { "UNION " }) +
      rhs.map(clause_text).join(" ")
  }
}

///|
fn cypher_plan(query : @cypher.Query) -> Array[String] {
  query.clauses.map(clause_text)
}

///|
fn execute_dialect(
  graph : &@pgq.Graph,
  dialect : String,
  query : String,
) -> Executed raise @pgq.Refused {
  match dialect {
    "gremlin" => {
      let plan = @gremlin.plan(query)
      let outcome = @pgq.run(graph, plan)
      let answer = gremlin_answer(outcome)
      let steps = plan.steps.map(fn(step) { step.to_text() })
      { answer, plan: steps, }
    }
    "cypher" => {
      let parsed = @cypher.parse(query)
      let answer = {
        columns: @cypher.execute(graph, parsed).columns,
        rows: @cypher.execute(graph, parsed).rows,
      }
      { answer, plan: cypher_plan(parsed), }
    }
    "gql" => {
      let lowered = @gql.lower_to_cypher(query)
      let parsed = @cypher.parse(lowered)
      let table = @gql.run(graph, query)
      {
        answer: { columns: table.columns, rows: table.rows, },
        plan: cypher_plan(parsed),
      }
    }
    _ => raise @pgq.Refused::Unsupported(dialect, "gremlin, cypher or gql")
  }
}

///|
fn failure_json(dialect : String, message : String) -> String {
  "{\"ok\":false,\"dialect\":" +
  json_text(dialect) +
  ",\"error\":" +
  json_text(message) +
  ",\"columns\":[],\"rows\":[],\"canonical\":[],\"plan\":[]}"
}

///|
fn run_json(dialect : String, query : String) -> String {
  let graph = demo_graph()
  let outcome = Ok(execute_dialect(graph, dialect, query)) catch {
    error => Err(error)
  }
  match outcome {
    Ok(executed) =>
      "{\"ok\":true,\"dialect\":" +
      json_text(dialect) +
      ",\"error\":null,\"columns\":[" +
      executed.answer.columns.map(json_text).join(",") +
      "],\"rows\":" +
      answer_rows_json(executed.answer) +
      ",\"canonical\":" +
      answer_canonical_json(executed.answer) +
      ",\"plan\":[" +
      executed.plan.map(json_text).join(",") +
      "]}"
    Err(error) => failure_json(dialect, error.to_text())
  }
}

///|
#export_name("graph")
pub fn exported_graph() -> String {
  graph_json(demo_graph())
}

///|
#export_name("scenarios")
pub fn exported_scenarios() -> String {
  scenarios_json()
}

///|
#export_name("run")
pub fn exported_run(dialect : String, query : String) -> String {
  run_json(dialect, query)
}
