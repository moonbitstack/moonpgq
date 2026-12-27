// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Anonymous traversal (`__`) builders and `P` predicate constructors for the
/// MoonBit-native Gremlin DSL.
pub fn v(ids~ : Array[@pgq.Value] = []) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Vertices(ids)])
}

///|
/// Public fn `out`.
pub fn out(labels~ : Array[String] = []) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Out(labels)])
}

///|
/// Public fn `in_`.
pub fn in_(labels~ : Array[String] = []) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::In(labels)])
}

///|
/// Public fn `both`.
pub fn both(labels~ : Array[String] = []) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Both(labels)])
}

///|
/// Public fn `has`.
pub fn has(key : String, pred : @pgq.Predicate) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Has({ key, predicate: pred, })])
}

///|
/// Public fn `has_label`.
pub fn has_label(labels : Array[String]) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::HasLabel(labels)])
}

///|
/// Public fn `values`.
pub fn values(keys : Array[String]) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Values(keys)])
}

///|
/// Public fn `fold`.
pub fn fold(scope~ : @pgq.Scope = @pgq.Scope::Global) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Fold(scope)])
}

///|
/// Public fn `count`.
pub fn count(scope~ : @pgq.Scope = @pgq.Scope::Global) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Count(scope)])
}

///|
/// Public fn `limit`.
pub fn limit(
  n : Int64,
  scope~ : @pgq.Scope = @pgq.Scope::Global,
) -> @pgq.Traversal {
  @pgq.Traversal::of([@pgq.Step::Limit(n, scope)])
}

///|
/// Public fn `select`.
pub fn select(
  keys : Array[String],
  pop~ : @pgq.Pop = @pgq.Pop::Last,
) -> @pgq.Traversal {
  @pgq.Traversal::of([
    @pgq.Step::Select(keys.map(fn(k) { @pgq.SelectKey::Name(k) }), [], pop),
  ])
}

///|
/// Public fn `eq`.
pub fn eq(value : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::Equal(value)
}

///|
/// Public fn `neq`.
pub fn neq(value : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::NotEqual(value)
}

///|
/// Public fn `lt`.
pub fn lt(value : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::Less(value)
}

///|
/// Public fn `lte`.
pub fn lte(value : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::LessEqual(value)
}

///|
/// Public fn `gt`.
pub fn gt(value : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::Greater(value)
}

///|
/// Public fn `gte`.
pub fn gte(value : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::GreaterEqual(value)
}

///|
/// Public fn `between`.
pub fn between(low : @pgq.Value, high : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::Between(low, high)
}

///|
/// Public fn `inside`.
pub fn inside(low : @pgq.Value, high : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::Inside(low, high)
}

///|
/// Public fn `outside`.
pub fn outside(low : @pgq.Value, high : @pgq.Value) -> @pgq.Predicate {
  @pgq.Predicate::Outside(low, high)
}

///|
/// Public fn `within`.
pub fn within(values : Array[@pgq.Value]) -> @pgq.Predicate {
  @pgq.Predicate::Within(values)
}

///|
/// Public fn `without`.
pub fn without(values : Array[@pgq.Value]) -> @pgq.Predicate {
  @pgq.Predicate::Without(values)
}

///|
/// Public fn `starting_with`.
pub fn starting_with(prefix : String) -> @pgq.Predicate {
  @pgq.Predicate::StartingWith(prefix)
}

///|
/// Public fn `ending_with`.
pub fn ending_with(suffix : String) -> @pgq.Predicate {
  @pgq.Predicate::EndingWith(suffix)
}

///|
/// Public fn `containing`.
pub fn containing(sub : String) -> @pgq.Predicate {
  @pgq.Predicate::Containing(sub)
}

///|
fn attach_by(
  parser : Parser,
  build : Build,
  args : Array[Arg],
) -> Unit raise @pgq.Refused {
  let by = match args.get(0) {
    None => @pgq.By::identity()
    Some(Value(@pgq.Value::Text(key))) => @pgq.By::of_key(key)
    Some(Trav(traversal)) => @pgq.By::of_traversal(traversal)
    Some(Column(column)) => @pgq.By::of_column(column)
    Some(Token(token)) => @pgq.By::of_token(token)
    Some(Order(_)) => @pgq.By::identity()
    Some(_) =>
      raise @pgq.Refused::Unsupported("by", "a key, a traversal or a column")
  }
  let order = match args.get(1) {
    Some(Order(order)) => order
    Some(_) => raise @pgq.Refused::Unsupported("by", "an order")
    None =>
      match args.get(0) {
        Some(Order(order)) => order
        _ => @pgq.Order::Asc
      }
  }
  let last = match build.steps.get(build.steps.length() - 1) {
    Some(step) => step
    None => raise parser.fail("a step for by() to modulate")
  }
  build.steps[build.steps.length() - 1] = with_by(last, by, order)
}

///|
fn with_by(
  step : @pgq.Step,
  by : @pgq.By,
  order : @pgq.Order,
) -> @pgq.Step raise @pgq.Refused {
  match step {
    @pgq.Step::ValueMap(keys, bys, tokens) =>
      @pgq.Step::ValueMap(keys, bys + [by], tokens)
    @pgq.Step::ElementMap(keys, bys) => @pgq.Step::ElementMap(keys, bys + [by])
    @pgq.Step::PropertyMap(keys, bys) =>
      @pgq.Step::PropertyMap(keys, bys + [by])
    @pgq.Step::Properties(keys, bys) => @pgq.Step::Properties(keys, bys + [by])
    @pgq.Step::Dedup(labels, bys, scope) =>
      @pgq.Step::Dedup(labels, bys + [by], scope)
    @pgq.Step::Order(scope, comparators) =>
      @pgq.Step::Order(scope, comparators + [{ by, order, }])
    @pgq.Step::PathStep(bys, from, to) =>
      @pgq.Step::PathStep(bys + [by], from, to)
    @pgq.Step::Select(keys, bys, pop) =>
      @pgq.Step::Select(keys, bys + [by], pop)
    @pgq.Step::Group(key, comparators) =>
      @pgq.Step::Group(key, comparators + [{ by, order, }])
    @pgq.Step::GroupCount(key, _) => @pgq.Step::GroupCount(key, Some(by))
    @pgq.Step::Sum(scope, bys) => @pgq.Step::Sum(scope, bys + [by])
    @pgq.Step::Mean(scope, bys) => @pgq.Step::Mean(scope, bys + [by])
    @pgq.Step::Max(scope, bys) => @pgq.Step::Max(scope, bys + [by])
    @pgq.Step::Min(scope, bys) => @pgq.Step::Min(scope, bys + [by])
    @pgq.Step::Project(keys, bys) => @pgq.Step::Project(keys, bys + [by])
    @pgq.Step::Aggregate(key, scope, _) =>
      @pgq.Step::Aggregate(key, scope, Some(by))
    @pgq.Step::Store(key, scope, _) => @pgq.Step::Store(key, scope, Some(by))
    _ => raise @pgq.Refused::Unsupported("by", "this step")
  }
}

///|
fn attach_end(
  parser : Parser,
  build : Build,
  args : Array[Arg],
  is_from : Bool,
) -> Unit raise @pgq.Refused {
  let mark = match args.get(0) {
    Some(Value(@pgq.Value::Text(name))) => @pgq.By::of_key(name)
    Some(Trav(traversal)) => @pgq.By::of_traversal(traversal)
    _ => raise @pgq.Refused::Unsupported("from/to", "a label or a traversal")
  }
  let last = match build.steps.get(build.steps.length() - 1) {
    Some(step) => step
    None => raise parser.fail("a step for from() or to()")
  }
  let updated = match last {
    @pgq.Step::PathStep(bys, from, to) =>
      if is_from {
        @pgq.Step::PathStep(bys, Some(mark), to)
      } else {
        @pgq.Step::PathStep(bys, from, Some(mark))
      }
    @pgq.Step::AddEdge(label, properties, from, to) =>
      if is_from {
        @pgq.Step::AddEdge(label, properties, Some(mark), to)
      } else {
        @pgq.Step::AddEdge(label, properties, from, Some(mark))
      }
    _ => raise @pgq.Refused::Unsupported("from/to", last.to_text())
  }
  build.steps[build.steps.length() - 1] = updated
}

///|
fn attach_option(
  parser : Parser,
  build : Build,
  args : Array[Arg],
) -> Unit raise @pgq.Refused {
  let key = match args.get(0) {
    Some(Value(value)) => @pgq.OptionKey::Value(value)
    Some(Pred(predicate)) => @pgq.OptionKey::Predicate(predicate)
    Some(Pick(name)) =>
      if name == "none" {
        @pgq.OptionKey::Default
      } else {
        raise @pgq.Refused::Unsupported("option", "Pick." + name)
      }
    _ => raise @pgq.Refused::Unsupported("option", "a value")
  }
  let branch = match args.get(1) {
    Some(Trav(traversal)) => traversal
    _ => raise @pgq.Refused::Unsupported("option", "a traversal")
  }
  let last = match build.steps.get(build.steps.length() - 1) {
    Some(step) => step
    None => raise parser.fail("a choose() for option()")
  }
  match last {
    @pgq.ChooseStep(choose) =>
      build.steps[build.steps.length() - 1] = @pgq.ChooseStep({
        predicate: choose.predicate,
        choice: choose.choice,
        on: choose.on,
        then: choose.then,
        otherwise: choose.otherwise,
        options: choose.options + [(key, branch)],
      })
    _ => raise @pgq.Refused::Unsupported("option", last.to_text())
  }
}

///|
fn record_until(build : Build, until : @pgq.Traversal) -> Unit {
  match build.steps.get(build.steps.length() - 1) {
    Some(@pgq.Step::RepeatStep(repeat)) =>
      build.steps[build.steps.length() - 1] = @pgq.Step::RepeatStep({
        body: repeat.body,
        until: Some(until),
        until_first: false,
        emit: repeat.emit,
        emit_first: repeat.emit_first,
        times: repeat.times,
      })
    _ => {
      build.until = Some(until)
      build.until_first = true
    }
  }
}

///|
fn record_emit(build : Build, args : Array[Arg]) -> Unit {
  let emit = match args.get(0) {
    Some(Trav(traversal)) => traversal
    _ => @pgq.Traversal::new()
  }
  match build.steps.get(build.steps.length() - 1) {
    Some(@pgq.Step::RepeatStep(repeat)) =>
      build.steps[build.steps.length() - 1] = @pgq.Step::RepeatStep({
        body: repeat.body,
        until: repeat.until,
        until_first: repeat.until_first,
        emit: Some(emit),
        emit_first: false,
        times: repeat.times,
      })
    _ => {
      build.emit = Some(emit)
      build.emit_first = true
    }
  }
}

///|
fn record_times(build : Build, args : Array[Arg]) -> Unit raise @pgq.Refused {
  let times = match args.get(0) {
    Some(Value(@pgq.Value::Int(count))) => count
    Some(Value(@pgq.Value::Double(count))) => count.to_int64()
    _ => raise @pgq.Refused::Unsupported("times", "a number")
  }
  match build.steps.get(build.steps.length() - 1) {
    Some(@pgq.Step::RepeatStep(repeat)) =>
      build.steps[build.steps.length() - 1] = @pgq.Step::RepeatStep({
        body: repeat.body,
        until: repeat.until,
        until_first: repeat.until_first,
        emit: repeat.emit,
        emit_first: repeat.emit_first,
        times: Some(times),
      })
    _ => build.times = Some(times)
  }
}

///|
fn record_repeat(
  parser : Parser,
  build : Build,
  args : Array[Arg],
) -> Unit raise @pgq.Refused {
  let body = first_traversal(parser, args, "repeat")
  build.steps.push(
    @pgq.Step::RepeatStep({
      body,
      until: build.until,
      until_first: build.until_first,
      emit: build.emit,
      emit_first: build.emit_first,
      times: build.times,
    }),
  )
  build.until = None
  build.until_first = false
  build.emit = None
  build.emit_first = false
  build.times = None
}
