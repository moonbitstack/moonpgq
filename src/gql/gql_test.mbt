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
