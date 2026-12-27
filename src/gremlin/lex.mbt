// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A list `[1, 2]` or a map `["a": 1]`.
fn parse_collection(parser : Parser) -> @pgq.Value raise @pgq.Refused {
  let items : Array[@pgq.Value] = []
  let entries : Array[(@pgq.Value, @pgq.Value)] = []
  let mut is_map = false
  parser.skip_space()
  if parser.eat(']') {
    return @pgq.Value::List([])
  }
  while true {
    let key = match parser.string() {
      Some(text) => @pgq.Value::Text(text)
      None =>
        match parser.number() {
          Some(value) => value
          None => raise parser.fail("a list item")
        }
    }
    parser.skip_space()
    if parser.eat(':') {
      is_map = true
      let value = match parse_arg(parser) {
        Arg::Value(value) => value
        _ => raise parser.fail("a value")
      }
      entries.push((key, value))
    } else {
      items.push(key)
    }
    if parser.eat(',') {
      continue
    }
    break
  }
  parser.expect(']', "a closing bracket")
  if is_map {
    @pgq.Value::Dict(entries)
  } else {
    @pgq.Value::List(items)
  }
}

///|
fn is_predicate_name(name : String) -> Bool {
  match name {
    "eq"
    | "neq"
    | "lt"
    | "lte"
    | "gt"
    | "gte"
    | "between"
    | "inside"
    | "outside"
    | "within"
    | "without"
    | "startingWith"
    | "endingWith"
    | "containing"
    | "notStartingWith"
    | "notEndingWith"
    | "notContaining"
    | "not"
    | "and"
    | "or" => true
    _ => false
  }
}

///|
fn parse_predicate_call(
  parser : Parser,
  name : String,
) -> Arg raise @pgq.Refused {
  parser.expect('(', "an argument list")
  let predicate = parse_predicate(parser, name)
  parser.expect(')', "a closing parenthesis")
  Arg::Pred(predicate)
}

///|
fn parse_predicate_const_name(
  parser : Parser,
  name : String,
) -> @pgq.Predicate raise @pgq.Refused {
  parser.expect('(', "an argument list")
  let predicate = parse_predicate(parser, name)
  parser.expect(')', "a closing parenthesis")
  predicate
}

///|
fn parse_predicate(
  parser : Parser,
  name : String,
) -> @pgq.Predicate raise @pgq.Refused {
  match name {
    "eq" => @pgq.Predicate::Equal(one_value(parser, name))
    "neq" => @pgq.Predicate::NotEqual(one_value(parser, name))
    "lt" => @pgq.Predicate::Less(one_value(parser, name))
    "lte" => @pgq.Predicate::LessEqual(one_value(parser, name))
    "gt" => @pgq.Predicate::Greater(one_value(parser, name))
    "gte" => @pgq.Predicate::GreaterEqual(one_value(parser, name))
    "between" => {
      let (low, high) = two_values(parser, name)
      @pgq.Predicate::Between(low, high)
    }
    "inside" => {
      let (low, high) = two_values(parser, name)
      @pgq.Predicate::Inside(low, high)
    }
    "outside" => {
      let (low, high) = two_values(parser, name)
      @pgq.Predicate::Outside(low, high)
    }
    "within" => @pgq.Predicate::Within(many_values(parser))
    "without" => @pgq.Predicate::Without(many_values(parser))
    "startingWith" => @pgq.Predicate::StartingWith(one_text(parser, name))
    "endingWith" => @pgq.Predicate::EndingWith(one_text(parser, name))
    "containing" => @pgq.Predicate::Containing(one_text(parser, name))
    "notStartingWith" => @pgq.Predicate::NotStartingWith(one_text(parser, name))
    "notEndingWith" => @pgq.Predicate::NotEndingWith(one_text(parser, name))
    "notContaining" => @pgq.Predicate::NotContaining(one_text(parser, name))
    "not" => @pgq.Predicate::Not(one_predicate(parser, name))
    "and" => {
      let left = one_predicate(parser, name)
      parser.expect(',', "a second predicate")
      @pgq.Predicate::And(left, parse_predicate(parser, predicate_name(parser)))
    }
    "or" => {
      let left = one_predicate(parser, name)
      parser.expect(',', "a second predicate")
      @pgq.Predicate::Or(left, parse_predicate(parser, predicate_name(parser)))
    }
    _ => raise @pgq.Refused::Unsupported("P." + name, "a predicate")
  }
}

///|
fn predicate_name(parser : Parser) -> String raise @pgq.Refused {
  match parser.ident() {
    Some(name) => name
    None => raise parser.fail("a predicate name")
  }
}

///|
fn one_value(parser : Parser, name : String) -> @pgq.Value raise @pgq.Refused {
  match parse_arg(parser) {
    Arg::Value(value) => value
    _ => raise @pgq.Refused::Unsupported("P." + name, "a value")
  }
}

///|
fn two_values(
  parser : Parser,
  name : String,
) -> (@pgq.Value, @pgq.Value) raise @pgq.Refused {
  let low = one_value(parser, name)
  parser.skip_space()
  parser.expect(',', "a second value")
  let high = one_value(parser, name)
  (low, high)
}

///|
fn many_values(parser : Parser) -> Array[@pgq.Value] raise @pgq.Refused {
  let values : Array[@pgq.Value] = []
  parser.skip_space()
  if parser.eat(')') {
    parser.at = parser.at - 1
    return values
  }
  while true {
    values.push(one_value(parser, "within"))
    if parser.eat(',') {
      continue
    }
    break
  }
  values
}

///|
fn one_text(parser : Parser, name : String) -> String raise @pgq.Refused {
  match one_value(parser, name) {
    @pgq.Value::Text(text) => text
    other => raise @pgq.Refused::Unsupported("P." + name, other.to_text())
  }
}

///|
fn one_predicate(
  parser : Parser,
  _name : String,
) -> @pgq.Predicate raise @pgq.Refused {
  let const_name = predicate_name(parser)
  parser.expect('(', "an argument list")
  let predicate = parse_predicate(parser, const_name)
  parser.expect(')', "a closing parenthesis")
  predicate
}
