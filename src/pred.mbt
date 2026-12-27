// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A test on one value, as `has()` and `is()` take it.
pub(all) enum Predicate {
  Equal(Value) // Member `Equal` of `Predicate`.
  NotEqual(Value) // Member `NotEqual` of `Predicate`.
  Less(Value) // Member `Less` of `Predicate`.
  LessEqual(Value) // Member `LessEqual` of `Predicate`.
  Greater(Value) // Member `Greater` of `Predicate`.
  GreaterEqual(Value) // Member `GreaterEqual` of `Predicate`.
  Between(Value, Value) // Member `Between` of `Predicate`.
  Inside(Value, Value) // Member `Inside` of `Predicate`.
  Outside(Value, Value) // Member `Outside` of `Predicate`.
  Within(Array[Value]) // Member `Within` of `Predicate`.
  Without(Array[Value]) // Member `Without` of `Predicate`.
  StartingWith(String) // Member `StartingWith` of `Predicate`.
  EndingWith(String) // Member `EndingWith` of `Predicate`.
  Containing(String) // Member `Containing` of `Predicate`.
  NotStartingWith(String) // Member `NotStartingWith` of `Predicate`.
  NotEndingWith(String) // Member `NotEndingWith` of `Predicate`.
  NotContaining(String) // Member `NotContaining` of `Predicate`.
  And(Predicate, Predicate) // Member `And` of `Predicate`.
  Or(Predicate, Predicate) // Member `Or` of `Predicate`.
  Not(Predicate) // Member `Not` of `Predicate`.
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
/// Rewrites every value a predicate compares against.
fn Predicate::substitute(
  self : Predicate,
  rewrite : (Value) -> Value,
) -> Predicate {
  match self {
    Equal(value) => Equal(rewrite(value))
    NotEqual(value) => NotEqual(rewrite(value))
    Less(value) => Less(rewrite(value))
    LessEqual(value) => LessEqual(rewrite(value))
    Greater(value) => Greater(rewrite(value))
    GreaterEqual(value) => GreaterEqual(rewrite(value))
    Between(low, high) => Between(rewrite(low), rewrite(high))
    Inside(low, high) => Inside(rewrite(low), rewrite(high))
    Outside(low, high) => Outside(rewrite(low), rewrite(high))
    Within(values) => Within(values.map(rewrite))
    Without(values) => Without(values.map(rewrite))
    And(left, right) => And(left.substitute(rewrite), right.substitute(rewrite))
    Or(left, right) => Or(left.substitute(rewrite), right.substitute(rewrite))
    Not(inner) => Not(inner.substitute(rewrite))
    other => other
  }
}

///|
/// How a step maps a value before it uses it: a property key, a traversal, a
/// token or a map column.
pub(all) struct By {
  key : String? // Member `key` of `By`.
  traversal : Traversal? // Member `traversal` of `By`.
  token : Token? // Member `token` of `By`.
  column : Column? // Member `column` of `By`.
}

///|
/// Method `identity` on `By`.
pub fn By::identity() -> By {
  { key: None, traversal: None, token: None, column: None, }
}

///|
/// Method `of_key` on `By`.
pub fn By::of_key(key : String) -> By {
  { key: Some(key), traversal: None, token: None, column: None, }
}

///|
/// Method `of_traversal` on `By`.
pub fn By::of_traversal(traversal : Traversal) -> By {
  { key: None, traversal: Some(traversal), token: None, column: None, }
}

///|
/// Method `of_token` on `By`.
pub fn By::of_token(token : Token) -> By {
  { key: None, traversal: None, token: Some(token), column: None, }
}

///|
/// Method `of_column` on `By`.
pub fn By::of_column(column : Column) -> By {
  { key: None, traversal: None, token: None, column: Some(column), }
}

///|
/// One `by()` of a barrier step: how to read the value and which order to sort in.
pub(all) struct Comparator {
  by : By // Member `by` of `Comparator`.
  order : Order // Member `order` of `Comparator`.
}

///|
/// Method `of` on `Comparator`.
pub fn Comparator::of(by : By) -> Comparator {
  { by, order: Order::Asc, }
}

///|
/// What `has()` looks for on an element.
pub(all) struct Has {
  key : String // Member `key` of `Has`.
  predicate : Predicate // Member `predicate` of `Has`.
}

///|
/// The state a `repeat()` step needs.
pub(all) struct Repeat {
  body : Traversal // Member `body` of `Repeat`.
  until : Traversal? // Member `until` of `Repeat`.
  until_first : Bool // Member `until_first` of `Repeat`.
  emit : Traversal? // Member `emit` of `Repeat`.
  emit_first : Bool // Member `emit_first` of `Repeat`.
  times : Int64? // Member `times` of `Repeat`.
}

///|
/// Method `of` on `Repeat`.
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
/// The state a `choose()` step needs.
pub(all) struct Choose {
  predicate : Predicate? // Member `predicate` of `Choose`.
  choice : Traversal? // Member `choice` of `Choose`.
  on : By? // Member `on` of `Choose`.
  then : Traversal? // Member `then` of `Choose`.
  otherwise : Traversal? // Member `otherwise` of `Choose`.
  options : Array[(OptionKey, Traversal)] // Member `options` of `Choose`.
}

///|
/// Public enum `OptionKey`.
pub(all) enum OptionKey {
  Value(Value) // Member `Value` of `OptionKey`.
  Predicate(Predicate) // Member `Predicate` of `OptionKey`.
  Default // Member `Default` of `OptionKey`.
}

///|
/// Method `to_text` on `OptionKey`.
pub fn OptionKey::to_text(self : OptionKey) -> String {
  match self {
    Value(value) => value.to_text()
    Predicate(_) => "predicate"
    Default => "none"
  }
}

///|
/// Method `of_predicate` on `Choose`.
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
/// Method `of_traversal` on `Choose`.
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
/// Method `of_value` on `Choose`.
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
  Name(String) // Member `Name` of `SelectKey`.
  Column(Column) // Member `Column` of `SelectKey`.
}

///|
/// Method `to_text` on `SelectKey`.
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
  Traversal(Traversal) // Member `Traversal` of `WhereKind`.
  Predicate(Predicate) // Member `Predicate` of `WhereKind`.
  Label(String, Predicate) // Member `Label` of `WhereKind`.
}

///|
fn filter_where(
  ctx : Ctx,
  input : Array[Traverser],
  kind : WhereKind,
) -> Array[Traverser] raise Refused {
  match kind {
    Traversal(inner) => filter_by_traversal(ctx, input, inner)
    Predicate(predicate) =>
      input.filter(fn(traverser) { predicate.accepts(traverser.value) })
    Label(name, predicate) => {
      let out : Array[Traverser] = []
      for traverser in input {
        match lookup_label(traverser, name, Pop::Last) {
          Some(value) =>
            if predicate
              .substitute(fn(operand) { resolve_operand(traverser, operand) })
              .accepts(value) {
              out.push(traverser)
            }
          None => ()
        }
      }
      out
    }
  }
}

///|
fn resolve_operand(traverser : Traverser, operand : Value) -> Value {
  match operand {
    Text(name) =>
      match lookup_label(traverser, name, Pop::Last) {
        Some(value) => value
        None => operand
      }
    _ => operand
  }
}
