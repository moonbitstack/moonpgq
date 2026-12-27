// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The order a comparator sorts in.
#derive(Eq)
pub(all) enum Order {
  Asc // Member `Asc` of `Order`.
  Desc // Member `Desc` of `Order`.
  Shuffle // Member `Shuffle` of `Order`.
}

///|
/// Whether a step works on the whole stream or on each value on its own.
#derive(Eq)
pub(all) enum Scope {
  Global // Member `Global` of `Scope`.
  Local // Member `Local` of `Scope`.
}

///|
/// Which value of a labelled step a select reads.
#derive(Eq)
pub(all) enum Pop {
  First // Member `First` of `Pop`.
  Last // Member `Last` of `Pop`.
  All // Member `All` of `Pop`.
  Mixed // Member `Mixed` of `Pop`.
}

///|
/// The token steps and `valueMap(true)` use to name an element's parts.
#derive(Eq)
pub(all) enum Token {
  Id // Member `Id` of `Token`.
  Label // Member `Label` of `Token`.
  Key // Member `Key` of `Token`.
  Value // Member `Value` of `Token`.
}

///|
/// Which half of a map a step reads.
#derive(Eq)
pub(all) enum Column {
  Keys // Member `Keys` of `Column`.
  Values // Member `Values` of `Column`.
}

///|
/// How `property()` stores a value.
#derive(Eq)
pub(all) enum Cardinality {
  Single // Member `Single` of `Cardinality`.
  List // Member `List` of `Cardinality`.
  Set // Member `Set` of `Cardinality`.
}

///|
/// One step of a traversal.
pub(all) enum Step {
  Vertices(Array[Value]) // Member `Vertices` of `Step`.
  Edges(Array[Value]) // Member `Edges` of `Step`.
  AddVertex(String, Array[(String, Value)]) // Member `AddVertex` of `Step`.
  AddEdge(String, Array[(String, Value)], By?, By?) // Member `AddEdge` of `Step`.
  Out(Array[String]) // Member `Out` of `Step`.
  In(Array[String]) // Member `In` of `Step`.
  Both(Array[String]) // Member `Both` of `Step`.
  OutEdges(Array[String]) // Member `OutEdges` of `Step`.
  InEdges(Array[String]) // Member `InEdges` of `Step`.
  BothEdges(Array[String]) // Member `BothEdges` of `Step`.
  OutVertex // Member `OutVertex` of `Step`.
  InVertex // Member `InVertex` of `Step`.
  BothVertices // Member `BothVertices` of `Step`.
  OtherVertex // Member `OtherVertex` of `Step`.
  HasLabel(Array[String]) // Member `HasLabel` of `Step`.
  HasId(Array[Value]) // Member `HasId` of `Step`.
  HasKey(Array[String]) // Member `HasKey` of `Step`.
  HasValue(Array[Value]) // Member `HasValue` of `Step`.
  Has(Has) // Member `Has` of `Step`.
  HasNot(Array[String]) // Member `HasNot` of `Step`.
  Values(Array[String]) // Member `Values` of `Step`.
  ValueMap(Array[String], Array[By], Bool) // Member `ValueMap` of `Step`.
  ElementMap(Array[String], Array[By]) // Member `ElementMap` of `Step`.
  PropertyMap(Array[String], Array[By]) // Member `PropertyMap` of `Step`.
  Properties(Array[String], Array[By]) // Member `Properties` of `Step`.
  ElementKey // Member `ElementKey` of `Step`.
  ElementValue // Member `ElementValue` of `Step`.
  ElementLabel // Member `ElementLabel` of `Step`.
  ElementId // Member `ElementId` of `Step`.
  Count(Scope) // Member `Count` of `Step`.
  Sum(Scope, Array[By]) // Member `Sum` of `Step`.
  Mean(Scope, Array[By]) // Member `Mean` of `Step`.
  Max(Scope, Array[By]) // Member `Max` of `Step`.
  Min(Scope, Array[By]) // Member `Min` of `Step`.
  Fold(Scope) // Member `Fold` of `Step`.
  Unfold // Member `Unfold` of `Step`.
  Limit(Int64, Scope) // Member `Limit` of `Step`.
  Skip(Int64, Scope) // Member `Skip` of `Step`.
  Range(Int64, Int64, Scope) // Member `Range` of `Step`.
  Tail(Int64, Scope) // Member `Tail` of `Step`.
  Dedup(Array[String], Array[By], Scope) // Member `Dedup` of `Step`.
  Order(Scope, Array[Comparator]) // Member `Order` of `Step`.
  Group(String?, Array[Comparator]) // Member `Group` of `Step`.
  GroupCount(String?, By?) // Member `GroupCount` of `Step`.
  Cap(Array[String]) // Member `Cap` of `Step`.
  PathStep(Array[By], By?, By?) // Member `PathStep` of `Step`.
  SimplePath // Member `SimplePath` of `Step`.
  CyclicPath // Member `CyclicPath` of `Step`.
  Select(Array[SelectKey], Array[By], Pop) // Member `Select` of `Step`.
  WhereStep(WhereKind) // Member `WhereStep` of `Step`.
  FilterStep(Traversal) // Member `FilterStep` of `Step`.
  NotStep(Traversal) // Member `NotStep` of `Step`.
  AndStep(Array[Traversal]) // Member `AndStep` of `Step`.
  OrStep(Array[Traversal]) // Member `OrStep` of `Step`.
  Is(Predicate) // Member `Is` of `Step`.
  Constant(Value) // Member `Constant` of `Step`.
  MapStep(Traversal, Scope) // Member `MapStep` of `Step`.
  FlatMapStep(Traversal) // Member `FlatMapStep` of `Step`.
  LocalStep(Traversal) // Member `LocalStep` of `Step`.
  RepeatStep(Repeat) // Member `RepeatStep` of `Step`.
  Coalesce(Array[Traversal]) // Member `Coalesce` of `Step`.
  OptionalStep(Traversal) // Member `OptionalStep` of `Step`.
  Union(Array[Traversal]) // Member `Union` of `Step`.
  ChooseStep(Choose) // Member `ChooseStep` of `Step`.
  Inject(Array[Value]) // Member `Inject` of `Step`.
  Aggregate(String, Scope, By?) // Member `Aggregate` of `Step`.
  Store(String, Scope, By?) // Member `Store` of `Step`.
  SideEffect(Traversal) // Member `SideEffect` of `Step`.
  Project(Array[String], Array[By]) // Member `Project` of `Step`.
  Sample(Int64, Scope) // Member `Sample` of `Step`.
  Loops // Member `Loops` of `Step`.
  Drop // Member `Drop` of `Step`.
  PropertyStep(String, Value, Cardinality) // Member `PropertyStep` of `Step`.
  As(String) // Member `As` of `Step`.
  Math(String, Array[By]) // Member `Math` of `Step`.
  Sack(String?) // Member `Sack` of `Step`.
  WithSack(Value) // Member `WithSack` of `Step`.
  Identity // Member `Identity` of `Step`.
}

///|
/// A sequence of steps: the query plan for one traversal.
pub(all) struct Traversal {
  steps : Array[Step] // Member `steps` of `Traversal`.
}

///|
/// Method `new` on `Traversal`.
pub fn Traversal::new() -> Traversal {
  { steps: [], }
}

///|
/// Method `of` on `Traversal`.
pub fn Traversal::of(steps : Array[Step]) -> Traversal {
  { steps, }
}

///|
/// Method `then` on `Traversal`.
pub fn Traversal::then(self : Traversal, step : Step) -> Traversal {
  self.steps.push(step)
  self
}

///|
/// Method `is_empty` on `Traversal`.
pub fn Traversal::is_empty(self : Traversal) -> Bool {
  self.steps.is_empty()
}

///|
/// Method `size` on `Traversal`.
pub fn Traversal::size(self : Traversal) -> Int32 {
  self.steps.length()
}

///|
/// Method `to_text` on `Traversal`.
pub fn Traversal::to_text(self : Traversal) -> String {
  self.steps.map(fn(step) { step.to_text() }).join(".")
}

///|
/// Method `to_text` on `Step`.
pub fn Step::to_text(self : Step) -> String {
  match self {
    Vertices(ids) => "V(" + join_values(ids) + ")"
    Edges(ids) => "E(" + join_values(ids) + ")"
    AddVertex(label, _) => "addV(" + label + ")"
    AddEdge(label, _, _, _) => "addE(" + label + ")"
    Out(labels) => "out(" + labels.join(",") + ")"
    In(labels) => "in(" + labels.join(",") + ")"
    Both(labels) => "both(" + labels.join(",") + ")"
    OutEdges(labels) => "outE(" + labels.join(",") + ")"
    InEdges(labels) => "inE(" + labels.join(",") + ")"
    BothEdges(labels) => "bothE(" + labels.join(",") + ")"
    OutVertex => "outV()"
    InVertex => "inV()"
    BothVertices => "bothV()"
    OtherVertex => "otherV()"
    HasLabel(labels) => "hasLabel(" + labels.join(",") + ")"
    HasId(ids) => "hasId(" + join_values(ids) + ")"
    HasKey(keys) => "hasKey(" + keys.join(",") + ")"
    HasValue(values) => "hasValue(" + join_values(values) + ")"
    Has(has) => "has(" + has.key + ")"
    HasNot(keys) => "hasNot(" + keys.join(",") + ")"
    Values(keys) => "values(" + keys.join(",") + ")"
    ValueMap(keys, _, _) => "valueMap(" + keys.join(",") + ")"
    ElementMap(keys, _) => "elementMap(" + keys.join(",") + ")"
    PropertyMap(keys, _) => "propertyMap(" + keys.join(",") + ")"
    Properties(keys, _) => "properties(" + keys.join(",") + ")"
    ElementKey => "key()"
    ElementValue => "value()"
    ElementLabel => "label()"
    ElementId => "id()"
    Count(_) => "count()"
    Sum(_, _) => "sum()"
    Mean(_, _) => "mean()"
    Max(_, _) => "max()"
    Min(_, _) => "min()"
    Fold(_) => "fold()"
    Unfold => "unfold()"
    Limit(limit, _) => "limit(" + limit.to_string() + ")"
    Skip(offset, _) => "skip(" + offset.to_string() + ")"
    Range(low, high, _) =>
      "range(" + low.to_string() + "," + high.to_string() + ")"
    Tail(limit, _) => "tail(" + limit.to_string() + ")"
    Dedup(_, _, _) => "dedup()"
    Order(_, _) => "order()"
    Group(_, _) => "group()"
    GroupCount(_, _) => "groupCount()"
    Cap(keys) => "cap(" + keys.join(",") + ")"
    PathStep(_, _, _) => "path()"
    SimplePath => "simplePath()"
    CyclicPath => "cyclicPath()"
    Select(keys, _, _) =>
      "select(" + keys.map(fn(key) { key.to_text() }).join(",") + ")"
    WhereStep(_) => "where()"
    FilterStep(_) => "filter()"
    NotStep(_) => "not()"
    AndStep(_) => "and()"
    OrStep(_) => "or()"
    Is(_) => "is()"
    Constant(value) => "constant(" + value.to_text() + ")"
    MapStep(_, _) => "map()"
    FlatMapStep(_) => "flatMap()"
    LocalStep(_) => "local()"
    RepeatStep(_) => "repeat()"
    Coalesce(_) => "coalesce()"
    OptionalStep(_) => "optional()"
    Union(_) => "union()"
    ChooseStep(_) => "choose()"
    Inject(values) => "inject(" + join_values(values) + ")"
    Aggregate(key, _, _) => "aggregate(" + key + ")"
    Store(key, _, _) => "store(" + key + ")"
    SideEffect(_) => "sideEffect()"
    Project(keys, _) => "project(" + keys.join(",") + ")"
    Sample(amount, _) => "sample(" + amount.to_string() + ")"
    Loops => "loops()"
    Drop => "drop()"
    PropertyStep(key, _, _) => "property(" + key + ")"
    As(name) => "as(" + name + ")"
    Math(expr, _) => "math(" + expr + ")"
    Sack(Some(op)) => "sack(" + op + ")"
    Sack(None) => "sack()"
    WithSack(v) => "withSack(" + v.to_text() + ")"
    Identity => "identity()"
  }
}

///|
fn join_values(values : Array[Value]) -> String {
  values.map(fn(value) { value.to_text() }).join(",")
}
