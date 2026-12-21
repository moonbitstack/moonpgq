///|
struct FakeIndex {
  hits : Array[(@pgq.Value, Double)]
}

///|
impl @pgq.ExternalIndex for FakeIndex with fn search(self, _name, _query, k) {
  let cap = if k < self.hits.length() { k } else { self.hits.length() }
  Array::makei(cap, fn(i) { self.hits[i] })
}

///|
test "gremlin math and sack steps" {
  let store = @memory.Store::new()
  let _ = store.add(@pgq.Value::Int(1L), "Item", [("p", @pgq.Value::Int(10L))])
  let _ = store.add(@pgq.Value::Int(2L), "Item", [("p", @pgq.Value::Int(20L))])
  let t1 = @gremlin.parse("g.V().values('p').math('_ * 2 + 1')")
  let r1 = @pgq.values_of(store, t1)
  assert_eq(r1.length(), 2)
  assert_true(
    r1[0].as_double().unwrap() == 21.0 || r1[1].as_double().unwrap() == 21.0,
  )
  let t2 = @gremlin.parse("g.withSack(5).V().values('p').sack('sum').sack()")
  let r2 = @pgq.values_of(store, t2)
  assert_eq(r2.length(), 2)
  assert_eq(r2[1].as_double().unwrap(), 35.0)
}

///|
test "cypher list comp, map proj, call, merge on, aggregates, hash-join, and ext_knn" {
  let store = @memory.Store::new()
  let _ = store.add(@pgq.Value::Text("u1"), "User", [
    ("name", @pgq.Value::Text("Alice")),
    ("score", @pgq.Value::Int(10L)),
  ])
  let _ = store.add(@pgq.Value::Text("u2"), "User", [
    ("name", @pgq.Value::Text("Bob")),
    ("score", @pgq.Value::Int(20L)),
  ])
  let _ = store.add(@pgq.Value::Text("u3"), "User", [
    ("name", @pgq.Value::Text("Carol")),
    ("score", @pgq.Value::Int(30L)),
  ])
  let _ = store.add(@pgq.Value::Text("g1"), "Team", [
    ("name", @pgq.Value::Text("Alice")),
  ])

  // List comprehension + map projection
  let lc = @cypher.run(
    store, "RETURN [x IN [1, 2, 3, 4] WHERE x > 2 | x * 10] AS ys",
  )
  assert_eq(lc.rows[0][0].to_text(), "[30, 40]")
  let mp = @cypher.run(
    store, "MATCH (u:User {name: 'Alice'}) RETURN u { .name, dbl: u.score * 2 } AS p",
  )
  assert_eq(mp.rows.length(), 1)
  assert_true(mp.rows[0][0].to_text().contains("Alice"))

  // CALL { ... } subquery
  let cs = @cypher.run(
    store, "MATCH (u:User {name: 'Alice'}) CALL { MATCH (t:Team) RETURN t.name AS tn } RETURN u.name, tn",
  )
  assert_eq(cs.rows.length(), 1)

  // MERGE ON CREATE SET / ON MATCH SET
  let _ = @cypher.run(
    store, "MERGE (u:User {name: 'Dave'}) ON CREATE SET u.flag = 'new' ON MATCH SET u.flag = 'old'",
  )
  let _ = @cypher.run(
    store, "MERGE (u:User {name: 'Alice'}) ON CREATE SET u.flag = 'new' ON MATCH SET u.flag = 'old'",
  )
  let m1 = @cypher.run(store, "MATCH (u:User {name: 'Dave'}) RETURN u.flag")
  let m2 = @cypher.run(store, "MATCH (u:User {name: 'Alice'}) RETURN u.flag")
  assert_eq(m1.rows[0][0].to_text(), "new")
  assert_eq(m2.rows[0][0].to_text(), "old")

  // Aggregates: percentileDisc, percentileCont, stDev
  let ag = @cypher.run(
    store, "MATCH (u:User) WHERE u.score IS NOT NULL RETURN percentileDisc(u.score, 0.5) AS pd, percentileCont(u.score, 0.5) AS pc, stDev(u.score) AS sd",
  )
  assert_eq(ag.rows[0][0].as_double().unwrap(), 20.0)
  assert_eq(ag.rows[0][1].as_double().unwrap(), 20.0)
  assert_eq(ag.rows[0][2].as_double().unwrap(), 10.0)

  // Hash-join on disconnected MATCH
  let hj = @cypher.run(
    store, "MATCH (u:User), (t:Team) WHERE u.name = t.name RETURN u.name, t.name",
  )
  assert_eq(hj.rows.length(), 1)
  assert_eq(hj.rows[0][0].to_text(), "Alice")

  // ExternalIndex + ext_knn + planner
  let card = @pgq.estimate_label_card(store, "User")
  assert_eq(card, 4)
  let plan = @pgq.plan_label_scan(store, Some("User"), uses_external_index=true)
  assert_true(plan.uses_external_index)
  let fake : FakeIndex = { hits: [(@pgq.Value::Text("u2"), 0.1)], }
  let knn = @cypher.run_with_index(
    store,
    "MATCH (u:User) WHERE ext_knn(u, 'emb', $q, 1) RETURN u.name",
    fake,
    parameters=[("q", @pgq.Value::List([@pgq.Value::Double(1.0)]))],
  )
  assert_eq(knn.rows.length(), 1)
  assert_eq(knn.rows[0][0].to_text(), "Bob")
}
