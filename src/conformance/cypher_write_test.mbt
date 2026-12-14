///|
test "cypher merge, set, remove, delete and detach delete" {
  let store = @memory.Store::open()
  let _ = @cypher.run(store, "MERGE (a:Person {name: 'Alice'})")
  let _ = @cypher.run(store, "MERGE (a:Person {name: 'Alice'})")
  assert_eq(store.vertex_count(), 1)

  let _ = @cypher.run(
    store, "MATCH (a:Person {name: 'Alice'}) SET a.age = 31, a.role = 'lead'",
  )
  let t1 = @cypher.run(
    store, "MATCH (a:Person {name: 'Alice'}) RETURN a.age AS age, a.role AS role",
  )
  assert_eq(t1.rows[0][0].to_text(), "31")
  assert_eq(t1.rows[0][1].to_text(), "lead")

  let _ = @cypher.run(store, "MATCH (a:Person {name: 'Alice'}) REMOVE a.role")
  let t2 = @cypher.run(
    store, "MATCH (a:Person {name: 'Alice'}) RETURN a.role AS role",
  )
  assert_eq(t2.rows[0][0].to_text(), "null")

  let _ = @cypher.run(
    store, "CREATE (b:Person {name: 'Bob'}), (a:Person {name: 'Carol'})-[:KNOWS]->(b)",
  )
  let _ = @cypher.run(store, "MATCH (c:Person {name: 'Carol'}) DETACH DELETE c")
  assert_eq(store.edge_count(), 0)
  assert_eq(store.vertex_count(), 2)
}
