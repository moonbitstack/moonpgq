// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The order a comparator sorts in.
#derive(Eq)
pub(all) enum Order {
  /// Ascending order.
  Asc
  /// Descending order.
  Desc
  /// Shuffled order, seeded by the runtime.
  Shuffle
}

///|
/// Whether a step works on the whole stream or on each value on its own.
#derive(Eq)
pub(all) enum Scope {
  /// Applies the step across the whole traversal.
  Global
  /// Applies the step to each traverser separately.
  Local
}

///|
/// Which value of a labelled step a select reads.
#derive(Eq)
pub(all) enum Pop {
  /// Keep the first binding of a label.
  First
  /// Keep the last binding of a label.
  Last
  /// Keep every binding of a label as a list.
  All
  /// Keep every binding that is not a single value.
  Mixed
}

///|
/// The token steps and `valueMap(true)` use to name an element's parts.
#derive(Eq)
pub(all) enum Token {
  /// The id token.
  Id
  /// The label token.
  Label
  /// The key token.
  Key
  /// The value token.
  Value
}

///|
/// Which half of a map a step reads.
#derive(Eq)
pub(all) enum Column {
  /// The keys of a map value.
  Keys
  /// The values of a map value.
  Values
}

///|
/// A test on one value, as `has()` and `is()` take it.
pub(all) enum Predicate {
  /// Matches values equal to the operand.
  Equal(Value)
  /// Matches values not equal to the operand.
  NotEqual(Value)
  /// Matches values less than the operand.
  Less(Value)
  /// Matches values less than or equal to the operand.
  LessEqual(Value)
  /// Matches values greater than the operand.
  Greater(Value)
  /// Matches values greater than or equal to the operand.
  GreaterEqual(Value)
  /// Matches values inside an inclusive range.
  Between(Value, Value)
  /// Matches values inside an exclusive range.
  Inside(Value, Value)
  /// Matches values outside an inclusive range.
  Outside(Value, Value)
  /// Matches values in the given collection.
  Within(Array[Value])
  /// Matches values not in the given collection.
  Without(Array[Value])
  /// Matches text with the given prefix.
  StartingWith(String)
  /// Matches text with the given suffix.
  EndingWith(String)
  /// Matches text containing the substring.
  Containing(String)
  /// Matches text without the given prefix.
  NotStartingWith(String)
  /// Matches text without the given suffix.
  NotEndingWith(String)
  /// Matches text not containing the substring.
  NotContaining(String)
  /// Matches when both predicates hold.
  And(Predicate, Predicate)
  /// Matches when either predicate holds.
  Or(Predicate, Predicate)
  /// Matches when the inner predicate fails.
  Not(Predicate)
}

///|
/// Tests a value against the predicate.
pub fn Predicate::accepts(self : Predicate, value : Value) -> Bool {
  match self {
    Equal(want) => value.equals(want)
    NotEqual(want) => !value.equals(want)
    Less(want) => value.compare(want) < 0
    LessEqual(want) => value.compare(want) <= 0
    Greater(want) => value.compare(want) > 0
    GreaterEqual(want) => value.compare(want) >= 0
    Between(low, high) => value.compare(low) >= 0 && value.compare(high) < 0
    Inside(low, high) => value.compare(low) > 0 && value.compare(high) < 0
    Outside(low, high) => value.compare(low) < 0 || value.compare(high) > 0
    Within(options) => options.any(fn(option) { value.equals(option) })
    Without(options) => !options.any(fn(option) { value.equals(option) })
    StartingWith(prefix) =>
      match value {
        Text(text) => text.has_prefix(prefix)
        _ => false
      }
    EndingWith(suffix) =>
      match value {
        Text(text) => text.has_suffix(suffix)
        _ => false
      }
    Containing(part) =>
      match value {
        Text(text) => text.contains(part)
        _ => false
      }
    NotStartingWith(prefix) =>
      match value {
        Text(text) => !text.has_prefix(prefix)
        _ => false
      }
    NotEndingWith(suffix) =>
      match value {
        Text(text) => !text.has_suffix(suffix)
        _ => false
      }
    NotContaining(part) =>
      match value {
        Text(text) => !text.contains(part)
        _ => false
      }
    And(left, right) => left.accepts(value) && right.accepts(value)
    Or(left, right) => left.accepts(value) || right.accepts(value)
    Not(inner) => !inner.accepts(value)
  }
}

///|
/// How a step maps a value before it uses it: a property key, a traversal, a
/// token or a map column. `by()` with no argument is the identity, which is
/// what an absent `By` means.
pub(all) struct By {
  /// A property key read from the current element.
  key : String?
  /// A nested traversal whose first result is used.
  traversal : Traversal?
  /// A token such as `id`, `label` or `key`.
  token : Token?
  /// A column of the current map, keys or values.
  column : Column?
}

///|
/// A `by()` that leaves the current value unchanged.
pub fn By::identity() -> By {
  { key: None, traversal: None, token: None, column: None, }
}

///|
/// Reads a property by key from the current element.
pub fn By::of_key(key : String) -> By {
  { key: Some(key), traversal: None, token: None, column: None, }
}

///|
/// Uses the first result of a nested traversal.
pub fn By::of_traversal(traversal : Traversal) -> By {
  { key: None, traversal: Some(traversal), token: None, column: None, }
}

///|
/// Reads a token such as the id or label.
pub fn By::of_token(token : Token) -> By {
  { key: None, traversal: None, token: Some(token), column: None, }
}

///|
/// Selects keys or values from a map value.
pub fn By::of_column(column : Column) -> By {
  { key: None, traversal: None, token: None, column: Some(column), }
}

///|
/// One `by()` of a barrier step: how to read the value and which order to sort
/// in.
pub(all) struct Comparator {
  /// The `by()` modulator that produces the sort key.
  by : By
  /// Ascending, descending or shuffled order.
  order : Order
}

///|
/// Builds a comparator from a `by()` modulator.
pub fn Comparator::of(by : By) -> Comparator {
  { by, order: Order::Asc, }
}

///|
/// What `has()` looks for on an element: the property key and the test applied
/// to each of its values.
pub(all) struct Has {
  /// The property key the predicate reads.
  key : String
  /// The predicate the property value must satisfy.
  predicate : Predicate
}

///|
/// The state a `repeat()` step needs.
pub(all) struct Repeat {
  /// The traversal run on each round.
  body : Traversal
  /// The traversal that stops the loop when it yields a result.
  until : Traversal?
  /// True when `until()` was written before `repeat()`: the body runs before
  /// the test, so a step is taken even when the test already holds.
  until_first : Bool
  /// The traversal that emits results during the loop.
  emit : Traversal?
  /// Whether `emit` also checks the starting value.
  emit_first : Bool
  /// The fixed number of rounds, if any.
  times : Int64?
}

///|
/// Starts a `repeat` step over a body traversal.
pub fn Repeat::of(body : Traversal) -> Repeat {
  {
    body,
    until: None,
    until_first: false,
    emit: None,
    emit_first: false,
    times: None,
  }
}

///|
/// The state a `choose()` step needs. Exactly one of `predicate`, `choice` and
/// `on` is set; `options` carries `option()` branches keyed by value.
pub(all) struct Choose {
  /// A predicate that picks between the two branches.
  predicate : Predicate?
  /// A nested traversal evaluated as the condition.
  choice : Traversal?
  /// The `by()` modulator applied before the choice.
  on : By?
  /// The branch taken when the condition holds.
  then : Traversal?
  /// The branch taken when the condition fails.
  otherwise : Traversal?
  /// Traversal options keyed by a constant or predicate.
  options : Array[(OptionKey, Traversal)]
}

///|
/// What an `option()` of `choose()` matches: one value, one predicate, or the
/// branch taken when nothing else matched.
pub(all) enum OptionKey {
  /// Matches a constant value.
  Value(Value)
  /// Matches a predicate.
  Predicate(Predicate)
  /// The fallback branch.
  Default
}

///|
/// Renders the option key for diagnostics.
pub fn OptionKey::to_text(self : OptionKey) -> String {
  match self {
    Value(value) => value.to_text()
    Predicate(_) => "predicate"
    Default => "none"
  }
}

///|
/// Builds a choice on a predicate.
pub fn Choose::of_predicate(predicate : Predicate) -> Choose {
  {
    predicate: Some(predicate),
    choice: None,
    on: None,
    then: None,
    otherwise: None,
    options: ([] : Array[(OptionKey, Traversal)]),
  }
}

///|
/// Builds a choice on a nested traversal.
pub fn Choose::of_traversal(choice : Traversal) -> Choose {
  {
    predicate: None,
    choice: Some(choice),
    on: None,
    then: None,
    otherwise: None,
    options: ([] : Array[(OptionKey, Traversal)]),
  }
}

///|
/// Builds a choice on a `by()` value.
pub fn Choose::of_value(on : By) -> Choose {
  {
    predicate: None,
    choice: None,
    on: Some(on),
    then: None,
    otherwise: None,
    options: ([] : Array[(OptionKey, Traversal)]),
  }
}

///|
/// One key of a `select()`: a label, or a column of the map being read.
pub(all) enum SelectKey {
  /// Selects a label by name.
  Name(String)
  /// Selects the keys or values of a map.
  Column(Column)
}

///|
/// Renders the select key.
pub fn SelectKey::to_text(self : SelectKey) -> String {
  match self {
    Name(name) => name
    Column(Column::Keys) => "keys"
    Column(Column::Values) => "values"
  }
}

///|
/// What `where()` filters with.
pub(all) enum WhereKind {
  /// A nested traversal used as the condition.
  Traversal(Traversal)
  /// A predicate applied to the current value.
  Predicate(Predicate)
  /// `where("a", P.eq("b"))`: compare the value bound to one label with a
  /// value or with another label.
  Label(String, Predicate)
}

///|
/// One step of a traversal. A traversal is the query plan: the parser, the
/// embedded builder and the openCypher planner all produce steps, and the
/// executor walks them over a stream of traversers. Adding a step therefore
/// means adding one variant here and one case in the engine, never a second
/// plan representation.
pub(all) enum Step {
  /// `V(ids)`: start from vertices, all of them when no id is given.
  Vertices(Array[Value])
  /// `E(ids)`.
  Edges(Array[Value])
  /// `addV`: add a vertex with a label and properties.
  AddVertex(String, Array[(String, Value)])
  /// `addE`: add an edge between two vertices.
  AddEdge(String, Array[(String, Value)], By?, By?)
  /// `out`: move along outgoing edges with the given labels.
  Out(Array[String])
  /// `in`: move along incoming edges with the given labels.
  In(Array[String])
  /// `both`: move along edges in either direction.
  Both(Array[String])
  /// `outE`: move to outgoing edges.
  OutEdges(Array[String])
  /// `inE`: move to incoming edges.
  InEdges(Array[String])
  /// `bothE`: move to edges in either direction.
  BothEdges(Array[String])
  /// `outV`: move from an edge to its out vertex.
  OutVertex
  /// `inV`: move from an edge to its in vertex.
  InVertex
  /// `bothV`: move from an edge to both endpoints.
  BothVertices
  /// `otherV`: move from an edge to the endpoint not used to reach it.
  OtherVertex
  /// `hasLabel`: keep elements carrying one of the labels.
  HasLabel(Array[String])
  /// `hasId`: keep elements with one of the ids.
  HasId(Array[Value])
  /// `hasKey`: keep elements that have one of the property keys.
  HasKey(Array[String])
  /// `hasValue`: keep elements that have one of the property values.
  HasValue(Array[Value])
  /// `has`: keep elements whose property satisfies a predicate.
  Has(Has)
  /// `hasNot`: keep elements without the given property keys.
  HasNot(Array[String])
  /// `values`: emit the values of the given properties.
  Values(Array[String])
  /// `valueMap`: emit a map of property values for each element.
  ValueMap(Array[String], Array[By], Bool)
  /// `elementMap`: emit a map of ids, labels and property values.
  ElementMap(Array[String], Array[By])
  /// `propertyMap`: emit a map of property values by key.
  PropertyMap(Array[String], Array[By])
  /// `properties`: emit the property entries of each element.
  Properties(Array[String], Array[By])
  /// `key`: emit the key of a property entry.
  ElementKey
  /// `value`: emit the value of a property entry.
  ElementValue
  /// `label`: emit the label of an element or property.
  ElementLabel
  /// `id`: emit the id of an element.
  ElementId
  /// `count`: count the traversers, globally or locally.
  Count(Scope)
  /// `sum`: sum numeric values, globally or locally.
  Sum(Scope, Array[By])
  /// `mean`: average numeric values, globally or locally.
  Mean(Scope, Array[By])
  /// `max`: keep the largest value.
  Max(Scope, Array[By])
  /// `min`: keep the smallest value.
  Min(Scope, Array[By])
  /// `fold`: collect every traverser into one list.
  Fold(Scope)
  /// `unfold`: split a list or map back into values.
  Unfold
  /// `limit`: keep at most this many traversers.
  Limit(Int64, Scope)
  /// `skip`: drop this many leading traversers.
  Skip(Int64, Scope)
  /// `range`: keep traversers between two indices.
  Range(Int64, Int64, Scope)
  /// `tail`: keep the last few traversers.
  Tail(Int64, Scope)
  /// `dedup`: drop repeated values, optionally by labels or a modulator.
  Dedup(Array[String], Array[By], Scope)
  /// `order`: sort traversers by the given comparators.
  Order(Scope, Array[Comparator])
  /// `group`: group values by a key and reduce each group.
  Group(String?, Array[Comparator])
  /// `groupCount`: count values per key.
  GroupCount(String?, By?)
  /// `cap`: emit the stored value of a side-effect key.
  Cap(Array[String])
  /// `path`: emit the walk with the chosen modulators.
  PathStep(Array[By], By?, By?)
  /// `simplePath`: keep traversers that never revisited an object.
  SimplePath
  /// `cyclicPath`: keep traversers that revisited an object.
  CyclicPath
  /// `select`: emit labelled values or map columns.
  Select(Array[SelectKey], Array[By], Pop)
  /// `where`: keep traversers whose condition holds.
  WhereStep(WhereKind)
  /// `filter`: keep traversers whose nested traversal yields a result.
  FilterStep(Traversal)
  /// `not`: keep traversers whose nested traversal yields nothing.
  NotStep(Traversal)
  /// `and`: keep traversers when every inner traversal yields a result.
  AndStep(Array[Traversal])
  /// `or`: keep traversers when some inner traversal yields a result.
  OrStep(Array[Traversal])
  /// `is`: keep traversers satisfying the predicate.
  Is(Predicate)
  /// `constant`: replace each traverser with a fixed value.
  Constant(Value)
  /// `map`: replace each traverser with the first result of a traversal.
  MapStep(Traversal, Scope)
  /// `flatMap`: replace each traverser with every result of a traversal.
  FlatMapStep(Traversal)
  /// `local`: run a traversal independently on each traverser.
  LocalStep(Traversal)
  /// `repeat`: loop a traversal until `until`, `emit` or `times` stops it.
  RepeatStep(Repeat)
  /// `coalesce`: run the inner traversals until one yields a result.
  Coalesce(Array[Traversal])
  /// `optional`: run an inner traversal but keep the traverser when it yields nothing.
  OptionalStep(Traversal)
  /// `union`: merge the results of several inner traversals.
  Union(Array[Traversal])
  /// `choose`: branch between traversals on a condition.
  ChooseStep(Choose)
  /// `inject`: prepend fixed values to the traversers.
  Inject(Array[Value])
  /// `aggregate`: add traversers to a side-effect collection.
  Aggregate(String, Scope, By?)
  /// `store`: lazily add traversers to a side-effect collection.
  Store(String, Scope, By?)
  /// `sideEffect`: run an inner traversal and keep the traverser.
  SideEffect(Traversal)
  /// `project`: emit a map with a key for each modulator.
  Project(Array[String], Array[By])
  /// `sample`: keep each traverser with a probability.
  Sample(Int64, Scope)
  /// `loops`: emit the current loop count of a repeat.
  Loops
  /// `drop`: drop the current element and keep the traverser.
  Drop
  /// `property`: write a property on the current element.
  PropertyStep(String, Value, Cardinality)
  /// `as`: bind the current traverser to a label.
  As(String)
  /// `math`: evaluate an arithmetic expression over `_` and `by()` bindings.
  Math(String, Array[By])
  /// `sack`: read the current sack value or apply a binary operator (`sum`, `mult`, `min`, `max`, `assign`).
  Sack(String?)
  /// `withSack`: initialize the sack value for following steps.
  WithSack(Value)
  /// `identity`: leave each traverser unchanged.
  Identity
}

///|
/// How `property()` stores a value: replacing the key's value, adding a value,
/// or adding it only when the key is empty.
#derive(Eq)
pub(all) enum Cardinality {
  /// One value per key; a new write replaces the old value.
  Single
  /// Any number of values per key, kept in insertion order.
  List
  /// Any number of values per key, without duplicates.
  Set
}

///|
/// A sequence of steps: the query plan for one traversal.
pub(all) struct Traversal {
  /// The steps of the plan, in execution order.
  steps : Array[Step]
}

///|
/// Creates an empty traversal.
pub fn Traversal::new() -> Traversal {
  { steps: [], }
}

///|
/// Creates a traversal from a list of steps.
pub fn Traversal::of(steps : Array[Step]) -> Traversal {
  { steps, }
}

///|
/// Appends a step and returns the traversal, so a traversal reads in step order.
pub fn Traversal::then(self : Traversal, step : Step) -> Traversal {
  self.steps.push(step)
  self
}

///|
/// True when the plan has no steps.
pub fn Traversal::is_empty(self : Traversal) -> Bool {
  self.steps.is_empty()
}

///|
/// How many steps the traversal has.
pub fn Traversal::size(self : Traversal) -> Int32 {
  self.steps.length()
}

///|
/// The text form of the plan, for messages and tests. It is not the Gremlin
/// someone wrote: the parser has already resolved abbreviations.
pub fn Traversal::to_text(self : Traversal) -> String {
  self.steps.map(fn(step) { step.to_text() }).join(".")
}

///|
/// Renders the step in Gremlin text form.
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
