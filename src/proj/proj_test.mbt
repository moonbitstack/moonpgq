///|
test "moongraph projection pagerank, shortest_path and graphson" {
  let store = @memory.Store::new()
  let _ = store.add(@moonpgq.Value::Text("A"), "Node", [
    ("name", @moonpgq.Value::Text("A")),
  ])
  let _ = store.add(@moonpgq.Value::Text("B"), "Node", [
    ("name", @moonpgq.Value::Text("B")),
  ])
  let _ = store.add(@moonpgq.Value::Text("C"), "Node", [
    ("name", @moonpgq.Value::Text("C")),
  ])
  let _ = store.connect(
    @moonpgq.Value::Int(1L),
    "LINK",
    @moonpgq.Value::Text("A"),
    @moonpgq.Value::Text("B"),
    [],
  )
  let _ = store.connect(
    @moonpgq.Value::Int(2L),
    "LINK",
    @moonpgq.Value::Text("B"),
    @moonpgq.Value::Text("C"),
    [],
  )
  let _ = store.connect(
    @moonpgq.Value::Int(3L),
    "LINK",
    @moonpgq.Value::Text("A"),
    @moonpgq.Value::Text("C"),
    [],
  )
  let _ = store.connect(
    @moonpgq.Value::Int(4L),
    "LINK",
    @moonpgq.Value::Text("C"),
    @moonpgq.Value::Text("A"),
    [],
  )

  let pr = @proj.pagerank(store)
  assert_eq(pr.length(), 3)
  // Python ref: C > A > B (~0.3941, ~0.3878, ~0.2181)
  let mut sa = 0.0
  let mut sb = 0.0
  let mut sc = 0.0
  for item in pr {
    match item.0 {
      @moonpgq.Value::Text("A") => sa = item.1
      @moonpgq.Value::Text("B") => sb = item.1
      @moonpgq.Value::Text("C") => sc = item.1
      _ => ()
    }
  }
  assert_true(sc > sa && sa > sb)
  assert_true((sc - 0.3974).abs() < 1.0e-2)

  match
    @proj.shortest_path(
      store,
      @moonpgq.Value::Text("A"),
      @moonpgq.Value::Text("C"),
    ) {
    Some(p) => assert_eq(p.map(fn(v) { v.to_text() }), ["A", "C"])
    None => assert_true(false)
  }

  let gson = @proj.to_graphson(store)
  assert_true(gson.contains("tinker:graph"))
  assert_true(gson.contains("\"vertices\":["))
  assert_true(gson.contains("\"edges\":["))

  // GraphSON & PG-JSON round-trip
  let re_gs = @memory.Store::new()
  assert_true(@proj.from_graphson(gson, re_gs))
  assert_eq(re_gs.vertex_count(), 3)
  assert_eq(re_gs.edge_count(), 4)
  let pgj = @proj.to_pg_json(store)
  let re_pg = @memory.Store::new()
  assert_true(@proj.from_pg_json(pgj, re_pg))
  assert_eq(re_pg.vertex_count(), 3)
  assert_eq(re_pg.edge_count(), 4)

  // WCC (add isolated component D-E)
  let _ = store.add(@moonpgq.Value::Text("D"), "Tag", [])
  let _ = store.add(@moonpgq.Value::Text("E"), "Tag", [])
  let _ = store.connect(
    @moonpgq.Value::Int(5L),
    "TAGGED",
    @moonpgq.Value::Text("A"),
    @moonpgq.Value::Text("D"),
    [],
  )
  let comps = @proj.wcc(store)
  assert_eq(comps.length(), 5)
  let distinct_c : Map[Int32, Bool] = Map([])
  for pair in comps {
    distinct_c[pair.1] = true
  }
  assert_eq(distinct_c.length(), 2)

  // Louvain community detection
  let comms = @proj.louvain(store)
  assert_eq(comms.length(), 5)

  // HeteroEdgeTable extraction
  let htables = @proj.hetero_edges(store)
  assert_eq(htables.length(), 2)

  // load_tables bulk ingestion
  let bulk = @memory.Store::new()
  @proj.load_tables(
    bulk,
    [(@moonpgq.Value::Int(1L), "User", [("name", @moonpgq.Value::Text("Ada"))])],
    [],
  )
  assert_eq(bulk.vertex_count(), 1)
}
