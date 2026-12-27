// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "memory hash and ordered range secondary indexes" {
  let store = @memory.Store::new()
  let _ = store.add(@pgq.Value::Int(1L), "Person", [
    ("name", @pgq.Value::Text("Alice")),
    ("age", @pgq.Value::Int(25L)),
  ])
  let _ = store.add(@pgq.Value::Int(2L), "Person", [
    ("name", @pgq.Value::Text("Bob")),
    ("age", @pgq.Value::Int(30L)),
  ])
  let _ = store.add(@pgq.Value::Int(3L), "Person", [
    ("name", @pgq.Value::Text("Carol")),
    ("age", @pgq.Value::Int(40L)),
  ])
  let people = store.vertices_with_label("Person").to_array()
  assert_eq(people.length(), 3)
  let bob = store
    .vertices_with_property("name", @pgq.Value::Text("Bob"))
    .to_array()
  assert_eq(bob.length(), 1)
  let ranged = store
    .vertices_in_range("age", @pgq.Value::Int(25L), @pgq.Value::Int(35L))
    .to_array()
  assert_eq(ranged.length(), 2)
  store.drop_vertex(@pgq.Value::Int(2L))
  assert_eq(
    store
    .vertices_with_property("name", @pgq.Value::Text("Bob"))
    .to_array()
    .length(),
    0,
  )
  assert_eq(
    store
    .vertices_in_range("age", @pgq.Value::Int(25L), @pgq.Value::Int(35L))
    .to_array()
    .length(),
    1,
  )
}

///|
test "memory tx undo-log rollback on raised error" {
  let store = @memory.Store::new()
  let v1 = store.add(@pgq.Value::Int(1L), "Person", [
    ("name", @pgq.Value::Text("Alice")),
  ])
  let _ = store.add(@pgq.Value::Int(2L), "Person", [
    ("name", @pgq.Value::Text("Bob")),
  ])
  let caught = try {
    @memory.with_tx(store, fn(tx) raise @pgq.Refused {
      let v3 = tx.add_vertex("Person", Some(@pgq.Value::Int(3L)))
      tx.put_property(@pgq.Element::Vertex(v3), "name", @pgq.Value::Text("Eve"))
      let _ = tx.add_edge(v1.id(), "KNOWS", v3.id(), Some(@pgq.Value::Int(10L)))
      tx.put_property(
        @pgq.Element::Vertex(v1),
        "name",
        @pgq.Value::Text("Mutated"),
      )
      raise @pgq.Refused::Mismatch("tx", "boom", "ok")
    })
    false
  } catch {
    @pgq.Refused::Mismatch(_, _, _) => true
    _ => false
  }
  assert_true(caught)
  assert_eq(store.vertex_count(), 2)
  assert_eq(store.edge_count(), 0)
  assert_eq(
    store
    .vertex(@pgq.Value::Int(1L))
    .unwrap()
    .property("name")
    .unwrap()
    .to_text(),
    "Alice",
  )
  assert_eq(
    store
    .vertices_with_property("name", @pgq.Value::Text("Eve"))
    .to_array()
    .length(),
    0,
  )
}
