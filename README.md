<p align="center">
  <a href="https://moonbitstack.github.io/moonpgq/"><img src="docs/assets/logo.svg" width="96" height="96" alt="moonpgq mark: three query ribbons looping through one graph"></a>
</p>

<p align="center">
  <a href="https://moonbitstack.github.io/moonpgq/"><strong>Homepage</strong></a> ·
  <a href="https://moonbitstack.github.io/moonpgq/guide.html"><strong>Guide</strong></a> ·
  <a href="https://moonbitstack.github.io/moonpgq/api.html"><strong>API reference</strong></a> ·
  <a href="https://mooncakes.io/docs/#/moonbitstack/moonpgq/"><strong>mooncakes</strong></a>
</p>

# moonpgq

Property-graph query languages for MoonBit. One store contract, three language
front ends over it:

- **Gremlin** — a traversal step machine with its text parser.
- **openCypher** — `MATCH`, `OPTIONAL MATCH`, `WHERE`, `WITH`, `UNWIND`, `RETURN`
  and aggregation, plus `CREATE`, `MERGE`, `SET`, `DELETE`, `DETACH DELETE` and
  `REMOVE`.
- **ISO GQL** — a subset that lowers `INSERT` and `FILTER` onto the same
  openCypher engine.

Nothing here needs a database. A graph of a few thousand vertices lives in
memory, a store of your own plugs in by implementing one trait, and any
property graph can be projected into a `moongraph` topology for analytics.

```moonbit
///|
test {
  let graph = @memory.Store::new()
  let alice = graph.add(@moonpgq.Value::Text("alice"), "person", [
    ("name", @moonpgq.Value::Text("alice")),
    ("age", @moonpgq.Value::Int(34L)),
  ])
  let bob = graph.add(@moonpgq.Value::Text("bob"), "person", [
    ("name", @moonpgq.Value::Text("bob")),
    ("age", @moonpgq.Value::Int(28L)),
  ])
  graph.connect(@moonpgq.Value::Text("alice-knows-bob"), "knows", alice.id(), bob.id(), [])
  |> ignore
  let names = @gremlin.run(graph, "g.V().hasLabel('person').values('name').order()")
  assert_eq(names.map(fn(value) { value.to_text() }), ["alice", "bob"])
}
```

The same graph, the same question, in openCypher:

```moonbit
///|
test {
  let graph = @memory.Store::new()
  graph.add(@moonpgq.Value::Text("alice"), "person", [
    ("name", @moonpgq.Value::Text("alice")),
    ("age", @moonpgq.Value::Int(34L)),
  ])
  |> ignore
  graph.add(@moonpgq.Value::Text("bob"), "person", [
    ("name", @moonpgq.Value::Text("bob")),
    ("age", @moonpgq.Value::Int(28L)),
  ])
  |> ignore
  let table = @cypher.run(
    graph,
    "MATCH (n:person) WHERE n.age > 30 RETURN n.name AS name",
  )
  assert_eq(table.columns, ["name"])
  assert_eq(table.rows.map(fn(row) { row[0].to_text() }), ["alice"])
}
```

## The store contract

`@moonpgq.Graph` is what a query engine needs from a graph: vertices and edges
by id, enumeration, lookup by label and by property value, adjacency in both
directions, and the writes that the structural steps perform. The traversal
engine, the Gremlin parser and the Cypher executor are written against the
trait, so a store backed by a file, another process or a key-value contract
plugs in without touching this module.

```moonbit
///|
fn count_people(graph : &@moonpgq.Graph) -> Int {
  graph.vertices_with_label("person").count()
}
```

The in-memory store is `@memory.Store`. Topology, adjacency and node numbering
come from `moongraph`; labels, properties and multi-valued keys live beside it,
because a property graph needs them and a plain graph does not.

```moonbit
///|
test {
  let graph = @memory.Store::open(multi_valued=true)
  let marko = graph.add(@moonpgq.Value::Text("marko"), "person", [])
  graph.add_property(@moonpgq.Element::Vertex(marko), "location", @moonpgq.Value::Text("san diego"))
  graph.add_property(@moonpgq.Element::Vertex(marko), "location", @moonpgq.Value::Text("santa fe"))
  assert_eq(marko.values("location").length(), 2)
}
```

## Gremlin

A traversal is the plan. The text form and the embedded form produce the same
sequence of steps, so a query can be parsed, inspected, stored and run later.

```moonbit
///|
test {
  let graph = @memory.Store::new()
  let a = graph.add(@moonpgq.Value::Int(1L), "person", [("name", @moonpgq.Value::Text("a"))])
  let b = graph.add(@moonpgq.Value::Int(2L), "person", [("name", @moonpgq.Value::Text("b"))])
  graph.connect(@moonpgq.Value::Int(3L), "knows", a.id(), b.id(), []) |> ignore
  let plan = @gremlin.parse("g.V().out('knows').values('name')")
  assert_eq(plan.to_text(), "V().out(knows).values(name)")
  let results = @moonpgq.values_of(graph, plan)
  assert_eq(results.map(fn(value) { value.to_text() }), ["b"])
}
```

The steps are the ones the traversal language defines: `V`, `E`, `out`, `in`,
`both`, `outE`, `inV`, `bothE`, `otherV`, `has`, `hasLabel`, `hasId`, `hasKey`,
`hasValue`, `hasNot`, `is`, `where`, `filter`, `not`, `and`, `or`, `values`,
`valueMap`, `elementMap`, `propertyMap`, `properties`, `key`, `value`, `label`,
`id`, `as`, `select`, `path`, `simplePath`, `cyclicPath`, `order`, `limit`,
`skip`, `range`, `tail`, `dedup`, `sample`, `count`, `sum`, `mean`, `max`, `min`,
`fold`, `unfold`, `group`, `groupCount`, `aggregate`, `store`, `cap`,
`sideEffect`, `project`, `inject`, `map`, `flatMap`, `local`, `coalesce`,
`optional`, `union`, `choose`, `branch`, `repeat` with `until`/`emit`/`times`,
`loops`, `identity`, `constant`, `drop`, `property`, `addV` and `addE`.

Predicates come in both spellings, `has('age', gt(30))` and
`has('age', P.gt(30))`, and `by()` modulates the step before it:

```moonbit
///|
test {
  let graph = @memory.Store::new()
  let a = graph.add(@moonpgq.Value::Int(1L), "person", [
    ("name", @moonpgq.Value::Text("a")),
    ("age", @moonpgq.Value::Int(30L)),
  ])
  let b = graph.add(@moonpgq.Value::Int(2L), "person", [
    ("name", @moonpgq.Value::Text("b")),
    ("age", @moonpgq.Value::Int(40L)),
  ])
  graph.connect(@moonpgq.Value::Int(3L), "knows", a.id(), b.id(), []) |> ignore
  let names = @gremlin.run(
    graph,
    "g.V().has('age', P.gt(20)).order().by('age', Order.desc).values('name')",
  )
  assert_eq(names.map(fn(value) { value.to_text() }), ["b", "a"])
}
```

A scenario that binds ids passes them by name:

```moonbit
///|
test {
  let graph = @memory.Store::new()
  graph.add(@moonpgq.Value::Int(7L), "person", [("name", @moonpgq.Value::Text("a"))])
  |> ignore
  let names = @gremlin.run(graph, "g.V(vid).values('name')", bindings=[
    ("vid", @moonpgq.Value::Int(7L)),
  ])
  assert_eq(names.map(fn(value) { value.to_text() }), ["a"])
}
```

## openCypher

`MATCH` with variable-length paths, `OPTIONAL MATCH`, `WHERE`, `WITH` with
aggregation, `UNWIND`, `RETURN` with `DISTINCT`, `ORDER BY`, `SKIP` and `LIMIT`.
`CREATE` is there too, so a fixture can be loaded before the read.

```moonbit
///|
test {
  let graph = @memory.Store::new()
  let table = @cypher.run(
    graph,
    "CREATE (a:person {name: 'ada'})-[:knows {since: 1843}]->(b:person {name: 'charles'}) " +
    "RETURN a.name AS a, b.name AS b",
  )
  assert_eq(table.rows.length(), 1)
  let walked = @cypher.run(
    graph,
    "MATCH p = (a)-[r:knows]->(b) RETURN length(p) AS hops, r.since AS since",
  )
  assert_eq(walked.rows[0].map(fn(value) { value.to_text() }), ["1", "1843"])
}
```

Aggregation groups by the items that are not aggregates:

```moonbit
///|
test {
  let graph = @memory.Store::new()
  for name in ["ada", "charles", "grace"] {
    graph.add(@moonpgq.Value::Text(name), "person", [
      ("name", @moonpgq.Value::Text(name)),
      ("city", @moonpgq.Value::Text("london")),
    ])
    |> ignore
  }
  let table = @cypher.run(
    graph,
    "MATCH (n:person) RETURN n.city AS city, count(*) AS people",
  )
  assert_eq(table.columns, ["city", "people"])
  assert_eq(table.rows[0].map(fn(value) { value.to_text() }), ["london", "3"])
}
```

## ISO GQL

The `gql` package accepts a subset of ISO/IEC 39075 GQL. `INSERT` and `FILTER`
are lowered to openCypher before execution, so the same store and the same
write path serve all three dialects.

```moonbit
///|
test {
  let graph = @memory.Store::new()
  @gql.run(
    graph,
    "INSERT (ada:person {name: 'ada'})-[:works_on]->(atlas:project {name: 'atlas'})",
  )
  |> ignore
  let table = @gql.run(
    graph,
    "MATCH (p:person)-[:works_on]->(pr:project) FILTER pr.name = 'atlas' RETURN p.name AS person, pr.name AS project",
  )
  assert_eq(table.columns, ["person", "project"])
  assert_eq(table.rows[0].map(fn(value) { value.to_text() }), ["ada", "atlas"])
}
```

## Project into analytics

`@proj` projects any `&Graph` into a `moongraph` topology by vertex and edge
label, so PageRank and shortest paths run directly on the property graph. It
also exports the graph as GraphSON 3.0.

```moonbit
///|
test {
  let graph = @memory.Store::new()
  let ada = graph.add(@moonpgq.Value::Text("ada"), "person", [
    ("name", @moonpgq.Value::Text("ada")),
  ])
  let atlas = graph.add(@moonpgq.Value::Text("atlas"), "project", [
    ("name", @moonpgq.Value::Text("atlas")),
  ])
  graph.connect(@moonpgq.Value::Text("e1"), "works_on", ada.id(), atlas.id(), [])
  |> ignore
  let ranked = @proj.pagerank(graph)
  assert_eq(ranked.length(), 2)
  let path = @proj.shortest_path(graph, ada.id(), atlas.id())
  let route = match path {
    Some(ids) => ids.map(fn(id) { id.to_text() }).join(" -> ")
    None => "none"
  }
  assert_eq(route, "ada -> atlas")
  let doc = @proj.to_graphson(graph)
  assert_eq(doc.contains("\"@type\":\"tinker:graph\""), true)
}
```

## Packages

| Package | What it holds |
|:--|:--|
| `moonbitstack/moonpgq` | values, elements, the store contract, the step plan and the engine |
| `moonbitstack/moonpgq/memory` | the in-memory store, on a `moongraph` graph |
| `moonbitstack/moonpgq/gremlin` | the text form of Gremlin |
| `moonbitstack/moonpgq/cypher` | openCypher queries and writes |
| `moonbitstack/moonpgq/gql` | the ISO GQL subset lowered onto openCypher |
| `moonbitstack/moonpgq/proj` | projection into `moongraph`, PageRank, shortest paths and GraphSON |
| `moonbitstack/moonpgq/laws` | proof-carrying graph invariants |
| `moonbitstack/moonpgq/conformance` | the vendored TinkerPop and openCypher replay suites |

## Conformance

Two official suites run against the engine, replayed from the files they ship
in. The counts come from `moon test -p moonbitstack/moonpgq/conformance`; the
vendored files live under `scripts/conformance/`, and the case data beside them
is generated by `scripts/gen_gremlin_cases.py` and `scripts/gen_cypher_cases.py`.

### Gremlin feature suite

1213 scenarios from 60 feature files of the Apache TinkerPop suite: **555 pass,
484 return a different result, 174 are refused**.

| Reason | Count |
|:--|--:|
| the query returns a different result | 357 |
| a step outside the read core: `match`, `math`, `concat`, `asString`, `element`, `labels`, `branch`, `combine`, `mergeV`, `mergeE`, `call` | 61 |
| a predicate whose operand is a traversal, as in `has('name', eq(constant('x')))` | 48 |
| the query is accepted but the scenario expects a refusal | 10 |
| `sack()` and the `withSack` traversal source | 2 |
| other: a value or a path the table formats differently | 6 |

174 further scenarios are refused before they run: 95 build their graph with a
traversal instead of the fixture, 54 use a graph other than the modern, the crew
or an empty one, 10 use multi-label vertices, 6 use geometry values, 4 expect
null property values, 3 pass side effects as parameters and 2 use an assertion
the runner does not read.

The different results cluster on four things: a tie in `order()`, whose order
the language does not pin down; results of `properties()` and `valueMap()`,
which carry `VertexProperty` values that the value model does not have; the
cardinality of a multi-valued property; and the order inside `group()`.

### openCypher TCK

287 scenarios from 25 feature files of the openCypher compliance suite: **158
pass, 113 return a different result, 16 are refused**.

16 scenarios are refused before they run: 12 pass parameters, 3 expect a
runtime error of a kind this engine does not raise, and 1 asserts on side
effects.

The different results cluster on patterns that would need more than one label
per vertex, relationship uniqueness inside one `MATCH` (Cypher forbids walking
the same relationship twice in a path, which this engine allows), and the type
of an expression whose operand is null.

Both suites assert the number that must keep passing, so a regression fails the
build.
