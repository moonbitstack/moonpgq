// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Runs a plan against a graph using default limits and optimizer settings.
pub fn run(graph : &Graph, traversal : Traversal) -> Outcome raise Refused {
  run_with_config(graph, traversal, PgqConfig::default())
}

///|
/// Runs a plan against a graph with explicit `Limits`.
pub fn run_with_limits(
  graph : &Graph,
  traversal : Traversal,
  limits : Limits,
) -> Outcome raise Refused {
  let cfg = PgqConfig::resolve(limits~)
  run_with_config(graph, traversal, cfg)
}

///|
/// Runs a plan against a graph with explicit `PgqConfig`.
pub fn run_with_config(
  graph : &Graph,
  traversal : Traversal,
  config : PgqConfig,
) -> Outcome raise Refused {
  let plan = if config.optimize { optimize(traversal) } else { traversal }
  let ctx = Ctx::new(graph, limits=config.limits)
  let raw = run_steps(ctx, [], plan, 0)
  let results = expand_bulk(raw)
  let effects : Array[(String, Value)] = []
  for entry in ctx.effects {
    for value in entry.1 {
      effects.push((entry.0, value))
    }
  }
  {
    values: results.map(fn(traverser) { traverser.value }),
    side_effects: effects,
  }
}

///|
/// Runs a plan and returns only its results.
pub fn values_of(
  graph : &Graph,
  traversal : Traversal,
) -> Array[Value] raise Refused {
  run(graph, traversal).values
}

///|
/// The executor contract: a component that runs a plan against a graph.
pub(open) trait Executor {
  fn execute(Self, &Graph, Traversal) -> Outcome raise Refused
}

///|
/// The executor this module ships.
pub(all) struct Standard {}

///|
pub impl Executor for Standard with fn execute(_self, graph, traversal) {
  run(graph, traversal)
}

///|
fn run_steps(
  ctx : Ctx,
  input : Array[Traverser],
  traversal : Traversal,
  at : Int32,
) -> Array[Traverser] raise Refused {
  let mut current = input
  let mut index = at
  while index < traversal.steps.length() {
    ctx.budget.tick()
    current = apply_step(ctx, current, traversal.steps[index])
    ctx.budget.check_traversers(current.length().to_int64())
    index = index + 1
  }
  current
}

///|
fn run_on(
  ctx : Ctx,
  inner : Traversal,
  traverser : Traverser,
) -> Array[Traverser] raise Refused {
  ctx.budget.enter_subquery()
  let res = run_steps(ctx, [traverser], inner, 0)
  ctx.budget.leave_subquery()
  res
}

///|
fn apply_step(
  ctx : Ctx,
  input : Array[Traverser],
  step : Step,
) -> Array[Traverser] raise Refused {
  match step {
    Vertices(ids) => step_vertices(ctx, ids)
    Edges(ids) => step_edges(ctx, ids)
    AddVertex(label, properties) =>
      step_add_vertex(ctx, input, label, properties)
    AddEdge(label, properties, from, to) =>
      step_add_edge(ctx, input, label, properties, from, to)
    Out(labels) => step_adjacent(ctx, input, labels, Direction::Out)
    In(labels) => step_adjacent(ctx, input, labels, Direction::In)
    Both(labels) => step_adjacent(ctx, input, labels, Direction::Both)
    OutEdges(labels) => step_incident(ctx, input, labels, Direction::Out)
    InEdges(labels) => step_incident(ctx, input, labels, Direction::In)
    BothEdges(labels) => step_incident(ctx, input, labels, Direction::Both)
    OutVertex => step_incident_vertex(ctx, input, Direction::Out)
    InVertex => step_incident_vertex(ctx, input, Direction::In)
    BothVertices => step_incident_vertex(ctx, input, Direction::Both)
    OtherVertex => step_other_vertex(ctx, input)
    HasLabel(labels) => filter_has_label(input, labels)
    HasId(ids) => filter_has_id(input, ids)
    HasKey(keys) => filter_has_key(input, keys)
    HasValue(values) => filter_has_value(input, values)
    Has(has) => filter_has(input, has)
    HasNot(keys) => filter_has_not(input, keys)
    Values(keys) => step_values(ctx, input, keys)
    ValueMap(keys, bys, with_tokens) =>
      step_value_map(ctx, input, keys, bys, with_tokens)
    ElementMap(keys, bys) => step_element_map(ctx, input, keys, bys)
    PropertyMap(keys, bys) => step_property_map(ctx, input, keys, bys)
    Properties(keys, bys) => step_properties(ctx, input, keys, bys)
    ElementKey => step_element_key(ctx, input)
    ElementValue => step_element_value(ctx, input)
    ElementLabel => step_element_label(ctx, input)
    ElementId => step_element_id(ctx, input)
    Count(scope) => step_count(ctx, input, scope)
    Sum(scope, bys) => step_sum(ctx, expand_bulk(input), scope, bys)
    Mean(scope, bys) => step_mean(ctx, expand_bulk(input), scope, bys)
    Max(scope, bys) => step_extreme(ctx, input, scope, bys, true)
    Min(scope, bys) => step_extreme(ctx, input, scope, bys, false)
    Fold(scope) => step_fold(expand_bulk(input), scope)
    Unfold => step_unfold(ctx, input)
    Limit(limit, scope) => step_range(ctx, expand_bulk(input), 0L, limit, scope)
    Skip(offset, scope) =>
      step_range(ctx, expand_bulk(input), offset, -1L, scope)
    Range(low, high, scope) =>
      step_range(ctx, expand_bulk(input), low, high, scope)
    Tail(limit, scope) => step_tail(ctx, expand_bulk(input), limit, scope)
    Dedup(labels, bys, scope) => step_dedup(ctx, input, labels, bys, scope)
    Order(scope, comparators) =>
      step_order(ctx, expand_bulk(input), scope, comparators)
    Group(key, comparators) =>
      step_group(ctx, expand_bulk(input), key, comparators)
    GroupCount(key, by) => step_group_count(ctx, expand_bulk(input), key, by)
    Cap(keys) => step_cap(ctx, keys)
    PathStep(bys, from, to) => step_path(ctx, expand_bulk(input), bys, from, to)
    SimplePath => filter_simple_path(expand_bulk(input), true)
    CyclicPath => filter_simple_path(expand_bulk(input), false)
    Select(keys, bys, pop) => step_select(ctx, input, keys, bys, pop)
    WhereStep(kind) => filter_where(ctx, input, kind)
    FilterStep(inner) => filter_by_traversal(ctx, input, inner)
    NotStep(inner) => filter_not(ctx, input, inner)
    AndStep(inners) => filter_and(ctx, input, inners)
    OrStep(inners) => filter_or(ctx, input, inners)
    Is(predicate) => filter_is(input, predicate)
    Constant(value) => input.map(fn(traverser) { advance(traverser, value) })
    MapStep(inner, _scope) => step_map(ctx, input, inner)
    FlatMapStep(inner) => step_flat_map(ctx, input, inner)
    LocalStep(inner) => step_local(ctx, input, inner)
    RepeatStep(repeat) => step_repeat(ctx, input, repeat)
    Coalesce(inners) => step_coalesce(ctx, input, inners)
    OptionalStep(inner) => step_optional(ctx, input, inner)
    Union(inners) => step_union(ctx, input, inners)
    ChooseStep(choose) => step_choose(ctx, input, choose)
    Inject(values) => step_inject(values, input)
    Aggregate(key, scope, by) =>
      step_collect(ctx, expand_bulk(input), key, scope, by)
    Store(key, scope, by) =>
      step_collect(ctx, expand_bulk(input), key, scope, by)
    SideEffect(inner) => step_side_effect(ctx, expand_bulk(input), inner)
    Project(keys, bys) => step_project(ctx, input, keys, bys)
    Sample(amount, scope) => step_sample(ctx, expand_bulk(input), amount, scope)
    Loops =>
      input.map(fn(traverser) {
        advance(traverser, Value::Int(traverser.loops.to_int64()))
      })
    Drop => step_drop(ctx, expand_bulk(input))
    PropertyStep(key, value, cardinality) =>
      step_property(ctx, expand_bulk(input), key, value, cardinality)
    As(name) => input.map(fn(traverser) { relabel(traverser, name) })
    Math(expr, bys) => step_math(ctx, input, expr, bys)
    Sack(op) => step_sack(ctx, input, op)
    WithSack(init) => {
      ctx.sack = init
      input
    }
    Identity => input
  }
}

///|
/// Public enum `Direction`.
#derive(Eq)
pub(all) enum Direction {
  Out // Member `Out` of `Direction`.
  In // Member `In` of `Direction`.
  Both // Member `Both` of `Direction`.
}

///|
fn step_vertices(ctx : Ctx, ids : Array[Value]) -> Array[Traverser] {
  if ids.is_empty() {
    ctx.graph
    .vertices()
    .map(fn(vertex) { start_traverser(Value::Vertex(vertex)) })
    .to_array()
  } else {
    let found : Array[Traverser] = []
    for id in ids {
      match ctx.graph.vertex(id) {
        Some(vertex) => found.push(start_traverser(Value::Vertex(vertex)))
        None => ()
      }
    }
    found
  }
}

///|
fn step_edges(ctx : Ctx, ids : Array[Value]) -> Array[Traverser] {
  if ids.is_empty() {
    ctx.graph
    .edges()
    .map(fn(edge) { start_traverser(Value::Edge(edge)) })
    .to_array()
  } else {
    let found : Array[Traverser] = []
    for id in ids {
      match ctx.graph.edge(id) {
        Some(edge) => found.push(start_traverser(Value::Edge(edge)))
        None => ()
      }
    }
    found
  }
}

///|
fn step_adjacent(
  ctx : Ctx,
  input : Array[Traverser],
  labels : Array[String],
  direction : Direction,
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    ctx.budget.tick()
    let vertex = require_vertex("out()/in()/both()", traverser.value)
    let edges : Array[Edge] = []
    if direction == Direction::Out || direction == Direction::Both {
      ctx.graph
      .out_edges(vertex.id(), labels)
      .each(fn(edge) { edges.push(edge) })
    }
    if direction == Direction::In || direction == Direction::Both {
      ctx.graph
      .in_edges(vertex.id(), labels)
      .each(fn(edge) { edges.push(edge) })
    }
    for edge in edges {
      let step_out = direction == Direction::Out ||
        (direction == Direction::Both && edge.out_id().equals(vertex.id()))
      let next = if step_out { edge.in_vertex() } else { edge.out_vertex() }
      match next {
        Some(next) => out.push(advance(traverser, Value::Vertex(next)))
        None => ()
      }
    }
  }
  out
}

///|
fn step_incident(
  ctx : Ctx,
  input : Array[Traverser],
  labels : Array[String],
  direction : Direction,
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    ctx.budget.tick()
    let vertex = require_vertex("outE()/inE()/bothE()", traverser.value)
    if direction == Direction::Out || direction == Direction::Both {
      ctx.graph
      .out_edges(vertex.id(), labels)
      .each(fn(edge) { out.push(advance(traverser, Value::Edge(edge))) })
    }
    if direction == Direction::In || direction == Direction::Both {
      ctx.graph
      .in_edges(vertex.id(), labels)
      .each(fn(edge) { out.push(advance(traverser, Value::Edge(edge))) })
    }
  }
  out
}

///|
fn step_incident_vertex(
  _ctx : Ctx,
  input : Array[Traverser],
  direction : Direction,
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    let edge = require_edge("outV()/inV()/bothV()", traverser.value)
    if direction == Direction::Out || direction == Direction::Both {
      match edge.out_vertex() {
        Some(vertex) => out.push(advance(traverser, Value::Vertex(vertex)))
        None => ()
      }
    }
    if direction == Direction::In || direction == Direction::Both {
      match edge.in_vertex() {
        Some(vertex) => out.push(advance(traverser, Value::Vertex(vertex)))
        None => ()
      }
    }
  }
  out
}

///|
fn step_other_vertex(
  _ctx : Ctx,
  input : Array[Traverser],
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    let edge = require_edge("otherV()", traverser.value)
    let previous = traverser.path
      .rev_iter()
      .find_first(fn(value) {
        match value {
          Vertex(_) => true
          _ => false
        }
      })
    let next = match previous {
      Some(Vertex(vertex)) =>
        if vertex.id().equals(edge.out_id()) {
          edge.in_vertex()
        } else {
          edge.out_vertex()
        }
      _ => edge.out_vertex()
    }
    match next {
      Some(vertex) => out.push(advance(traverser, Value::Vertex(vertex)))
      None => ()
    }
  }
  out
}
