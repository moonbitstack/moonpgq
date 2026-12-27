// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "gremlin optimizer passes and bulk merge" {
  let raw = @pgq.Traversal::of([
    @pgq.Step::Identity,
    @pgq.Step::Vertices([]),
    @pgq.Step::HasId([@pgq.Value::Int(1L)]),
    @pgq.Step::OutEdges(["knows"]),
    @pgq.Step::InVertex,
    @pgq.Step::HasNot(["deleted"]),
    @pgq.Step::HasLabel(["person"]),
    @pgq.Step::Limit(10L, @pgq.Scope::Global),
    @pgq.Step::Limit(3L, @pgq.Scope::Global),
  ])
  let opt = @pgq.optimize(raw)
  assert_eq(opt.steps[0].to_text(), "V(1)")
  assert_eq(opt.steps[1].to_text(), "out(knows)")
  assert_eq(opt.steps[2].to_text(), "hasLabel(person)")
  assert_eq(opt.steps[3].to_text(), "hasNot(deleted)")
  assert_eq(opt.steps[4].to_text(), "limit(3)")
  let store = @memory.Store::new()
  let a = store.add(@pgq.Value::Int(1L), "person", [])
  let t1 : @pgq.Traverser = {
    value: @pgq.Value::Vertex(a),
    path: [@pgq.Value::Vertex(a)],
    labels: [],
    loops: 0,
    bulk: 2L,
  }
  let t2 : @pgq.Traverser = {
    value: @pgq.Value::Vertex(a),
    path: [@pgq.Value::Vertex(a)],
    labels: [],
    loops: 0,
    bulk: 5L,
  }
  let merged = @pgq.merge_bulk([t1, t2])
  assert_eq(merged.length(), 1)
  assert_eq(merged[0].bulk(), 7L)
  let _ = @gremlin.out(labels=["knows"])
  let _ = @gremlin.gt(@pgq.Value::Int(10L))
}

///|
test "limits budget aborts runaway query with Exceeded" {
  let store = @memory.Store::new()
  let n = 6
  for i = 0; i < n; i = i + 1 {
    let _ = store.add(@pgq.Value::Int(i.to_int64()), "N", [])
  }
  for i = 0; i < n; i = i + 1 {
    for j = 0; j < n; j = j + 1 {
      if i != j {
        let _ = store.add_edge(
          @pgq.Value::Int(i.to_int64()),
          "E",
          @pgq.Value::Int(j.to_int64()),
          None,
        )
      }
    }
  }
  let lim = @pgq.Limits::resolve(max_steps=50L)
  let exceeded = try {
    let _ = @cypher.run_with_limits(
      store, "MATCH (a:N)-[:E*1..6]->(b:N) RETURN a, b", lim,
    )
    false
  } catch {
    @pgq.Refused::Exceeded("steps", _, _) => true
    _ => false
  }
  assert_true(exceeded)
  let e : @pgq.Refused = @pgq.Refused::Exceeded("steps", 51L, 50L)
  assert_true(e.error_class().to_string() == "Exceeded")
}

///|
test "wcoj leapfrog join triangles and multi-pattern planner" {
  let store = @memory.Store::new()
  let a = store.add(@pgq.Value::Int(1L), "Person", [])
  let b = store.add(@pgq.Value::Int(2L), "Person", [])
  let c = store.add(@pgq.Value::Int(3L), "Person", [])
  let _ = store.add(@pgq.Value::Int(4L), "Rare", [])
  let _ = store.connect(@pgq.Value::Int(10L), "KNOWS", a.id(), b.id(), [])
  let _ = store.connect(@pgq.Value::Int(11L), "KNOWS", b.id(), c.id(), [])
  let _ = store.connect(@pgq.Value::Int(12L), "KNOWS", c.id(), a.id(), [])
  let tris = @pgq.leapfrog_triangles(store, edge_label="KNOWS")
  assert_eq(tris.length(), 3)
  assert_true(@pgq.has_triangle_cycle([("a", "b"), ("b", "c"), ("c", "a")]))
  assert_true(!@pgq.has_triangle_cycle([("a", "b"), ("b", "c")]))
  let plan = @pgq.plan_multi_pattern(
    store,
    [
      {
        variable: "p",
        label: Some("Person"),
        has_eq_filter: false,
        has_range_filter: false,
        uses_external_index: false,
      },
      {
        variable: "r",
        label: Some("Rare"),
        has_eq_filter: false,
        has_range_filter: false,
        uses_external_index: false,
      },
    ],
    [("a", "b"), ("b", "c"), ("c", "a")],
  )
  assert_eq(plan.op, "LeapfrogWcoj")
  assert_true(plan.format().contains("r:Rare"))
  let inter = @pgq.leapfrog_intersect([[1, 3, 5, 7], [2, 3, 6, 7], [3, 7, 9]])
  assert_eq(inter, [3, 7])
}

///|
test "cypher kleene 3vl stdev exists count reduce foreach union" {
  let store = @memory.Store::new()
  let _ = @cypher.run(
    store, "CREATE (a:N {v: 2})-[:E]->(b:N {v: 4})-[:E]->(c:N {v: 6})",
  )
  let t3vl = @cypher.run(
    store, "RETURN null = null AS eq_nn, true OR null AS or_tn, false AND null AS and_fn",
  )
  assert_eq(t3vl.rows[0][0].to_text(), "null")
  assert_eq(t3vl.rows[0][1].to_text(), "true")
  assert_eq(t3vl.rows[0][2].to_text(), "false")

  let tsd = @cypher.run(store, "MATCH (n:N) RETURN stDev(n.v) AS sd")
  assert_eq(tsd.rows[0][0].to_text(), "2.0")

  let tex = @cypher.run(
    store, "MATCH (n:N) WHERE EXISTS { MATCH (n)-[:E]->() } RETURN COUNT { MATCH (n)-[:E]->() } AS c",
  )
  assert_eq(tex.rows.length(), 2)
  assert_eq(tex.rows[0][0].to_text(), "1")

  let tred = @cypher.run(
    store, "RETURN reduce(acc = 0, x IN [1, 2, 3, 4] | acc + x) AS total",
  )
  assert_eq(tred.rows[0][0].to_text(), "10")

  let _ = @cypher.run(store, "FOREACH (x IN [10, 20] | CREATE (:Tag {id: x}))")
  assert_eq(store.vertices_with_label("Tag").to_array().length(), 2)

  let tun = @cypher.run(
    store, "MATCH (n:N {v: 2}) RETURN n.v AS x UNION ALL MATCH (n:N {v: 2}) RETURN n.v AS x",
  )
  assert_eq(tun.rows.length(), 2)
  let tud = @cypher.run(
    store, "MATCH (n:N {v: 2}) RETURN n.v AS x UNION MATCH (n:N {v: 2}) RETURN n.v AS x",
  )
  assert_eq(tud.rows.length(), 1)
}
