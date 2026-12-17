// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn canonical_part(response : String) -> String {
  let start = response.find("\"canonical\":").unwrap() + 12
  let tail = response[start:].to_owned()
  let end = tail.find(",\"plan\":").unwrap()
  tail[:end].to_owned()
}

///|
test "the three dialects agree on every workbench scenario" {
  let expected = {
    "atlas-crew": "[[\"vertex:ada\",\"edge:e1\",\"vertex:atlas\"],[\"vertex:bo\",\"edge:e2\",\"vertex:atlas\"]]",
    "bo-projects": "[[\"vertex:bo\",\"edge:e2\",\"vertex:atlas\"],[\"vertex:bo\",\"edge:e3\",\"vertex:beacon\"]]",
    "cy-peers": "[[\"vertex:cy\",\"vertex:bo\"],[\"vertex:cy\",\"vertex:dee\"]]",
    "atlas-crew-size": "[[\"vertex:atlas\",\"int:2\"]]",
  }
  for scenario in scenarios() {
    for dialect in ["gremlin", "cypher", "gql"] {
      let query = match dialect {
        "gremlin" => scenario.gremlin
        "cypher" => scenario.cypher
        _ => scenario.gql
      }
      let response = run_json(dialect, query)
      assert_eq(response.contains("\"ok\":true"), true)
      assert_eq(canonical_part(response), expected[scenario.id])
    }
  }
}

///|
test "a malformed query reports an error instead of throwing" {
  let response = run_json("cypher", "MATCH (")
  assert_eq(response.contains("\"ok\":false"), true)
  assert_eq(response.contains("\"error\":\"parse error"), true)
}

///|
test "the demo graph carries seven vertices and eight edges" {
  let graph = demo_graph()
  assert_eq(graph.vertex_count(), 7)
  assert_eq(graph.edge_count(), 8)
  let body = graph_json(graph)
  assert_eq(body.contains("\"name\":\"Greenwood Studio\""), true)
  assert_eq(body.contains("\"id\":\"atlas\""), true)
  assert_eq(body.contains("\"out\":\"ada\""), true)
}
