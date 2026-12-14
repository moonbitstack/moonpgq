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
