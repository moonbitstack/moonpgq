///|
test "iso gql insert filter match set remove detach delete" {
  let store = @memory.Store::new()
  let _ = @gql.run(
    store, "INSERT (a:Person {name: 'Alice', age: 30})-[:KNOWS]->(b:Person {name: 'Bob', age: 25})",
  )
  let t1 = @gql.run(
    store, "MATCH (p:Person) FILTER p.age >= 28 RETURN p.name AS name",
  )
  assert_eq(t1.rows.length(), 1)
  assert_eq(t1.rows[0][0].to_text(), "Alice")

  let _ = @gql.run(store, "MATCH (p:Person {name: 'Bob'}) SET p.age = 26")
  let t2 = @gql.run(store, "MATCH (p:Person {name: 'Bob'}) RETURN p.age AS age")
  assert_eq(t2.rows[0][0].to_text(), "26")

  let _ = @gql.run(store, "MATCH (p:Person {name: 'Alice'}) DETACH DELETE p")
  assert_eq(store.vertex_count(), 1)
  assert_eq(store.edge_count(), 0)
}

///|
test "iso gql native ast, qpp, and any/all/k shortest modes" {
  let store = @memory.Store::new()
  let _ = @gql.run(
    store, "INSERT (a:N {id: 1})-[:E]->(b:N {id: 2})-[:E]->(c:N {id: 3})",
  )
  let _ = @gql.run(
    store, "MATCH (a:N {id: 1}), (c:N {id: 3}) CREATE (a)-[:E]->(c)",
  )
  let ast = @gql.parse("MATCH ANY SHORTEST ((a)-[:E]->(b)){1,3} RETURN a, b")
  assert_true(ast.mode == @gql.PathMode::AnyShortest)
  assert_true(ast.qpp is Some(_))
  let t_any = @gql.run(
    store, "MATCH ANY SHORTEST ((a)-[:E]->(b)){1,3} RETURN a, b",
  )
  assert_true(t_any.rows.length() >= 3)
  let t_all = @gql.run(
    store, "MATCH ALL SHORTEST ((a)-[:E]->(b)){1,3} RETURN a, b",
  )
  assert_true(t_all.rows.length() >= t_any.rows.length())
  let t_k = @gql.run(store, "MATCH SHORTEST 2 ((a)-[:E]->(b)){1,3} RETURN a, b")
  assert_true(t_k.rows.length() >= t_any.rows.length())
}

///|
test "iso gql walk trail simple acyclic and shortest k groups" {
  let store = @memory.Store::new()
  let a = store.add(@moonpgq.Value::Int(1L), "N", [])
  let b = store.add(@moonpgq.Value::Int(2L), "N", [])
  let c = store.add(@moonpgq.Value::Int(3L), "N", [])
  let _ = store.connect(@moonpgq.Value::Int(10L), "E", a.id(), b.id(), [])
  let _ = store.connect(@moonpgq.Value::Int(11L), "E", b.id(), c.id(), [])
  let _ = store.connect(@moonpgq.Value::Int(12L), "E", c.id(), a.id(), [])
  let _ = store.connect(@moonpgq.Value::Int(13L), "E", a.id(), c.id(), [])
  let walk = @gql.run(
    store, "MATCH REPEATABLE ELEMENTS ((a)-[r:E]->(b)){1,4} RETURN a, b, r",
  )
  let trail = @gql.run(
    store, "MATCH DIFFERENT EDGES ((a)-[r:E]->(b)){1,4} RETURN a, b, r",
  )
  let acyclic = @gql.run(
    store, "MATCH ACYCLIC ((a)-[r:E]->(b)){1,4} RETURN a, b, r",
  )
  let groups = @gql.run(
    store, "MATCH SHORTEST 2 GROUPS ((a)-[r:E]->(b)){1,4} RETURN a, b",
  )
  assert_true(walk.rows.length() >= trail.rows.length())
  assert_true(trail.rows.length() >= acyclic.rows.length())
  assert_true(groups.rows.length() >= 3)
  let parsed = @gql.parse("MATCH SIMPLE ((a)-[:E]->(b)){1,3} RETURN a, b")
  assert_true(parsed.match_mode == @gql.MatchMode::Simple)
}

///|
test "iso gql graph type schema closed enforcement" {
  let schema = @gql.GraphType::new("social", closed=true)
  schema.add_vertex("Person", [
    {
      name: "name",
      val_type: @gql.ValueType::String,
      not_null: true,
      unique: true,
    },
  ])
  schema.add_edge("KNOWS", "Person", "Person")
  let store = @memory.Store::new()
  let a = store.add(@moonpgq.Value::Int(1L), "Person", [
    ("name", @moonpgq.Value::Text("Alice")),
  ])
  let b = store.add(@moonpgq.Value::Int(2L), "Person", [
    ("name", @moonpgq.Value::Text("Bob")),
  ])
  let _ = store.connect(@moonpgq.Value::Int(10L), "KNOWS", a.id(), b.id(), [])
  let ok = try {
    @gql.validate_graph(store, schema)
    true
  } catch {
    _ => false
  }
  assert_true(ok)
  let _ = store.add(@moonpgq.Value::Int(3L), "Person", [
    ("name", @moonpgq.Value::Text("Alice")),
  ])
  let dup_rejected = try {
    @gql.validate_graph(store, schema)
    false
  } catch {
    @moonpgq.Refused::Mismatch(_, _, _) => true
    _ => false
  }
  assert_true(dup_rejected)
  let bad_edge = try {
    @gql.check_edge_write(schema, "KNOWS", "Person", "Company", [])
    false
  } catch {
    @moonpgq.Refused::Mismatch(_, _, _) => true
    _ => false
  }
  assert_true(bad_edge)
}

///|
test "iso gql linear pipeline let filter for group by" {
  let store = @memory.Store::new()
  let a = store.add(@moonpgq.Value::Int(1L), "N", [])
  let b = store.add(@moonpgq.Value::Int(2L), "N", [])
  let _ = store.connect(@moonpgq.Value::Int(10L), "E", a.id(), b.id(), [])
  let res = @gql.run(
    store, "MATCH ((a)-[r:E]->(b)){1,2} LET n = size(r) FILTER n >= 1 RETURN a, count(b) AS cnt GROUP BY a",
  )
  assert_eq(res.columns.length(), 2)
  assert_eq(res.rows.length(), 1)
  assert_eq(res.rows[0][1].to_text(), "1")
}
