// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct Build {
  steps : Array[@pgq.Step]
  mut until : @pgq.Traversal?
  mut until_first : Bool
  mut emit : @pgq.Traversal?
  mut emit_first : Bool
  mut times : Int64?
}

///|
fn Build::new() -> Build {
  {
    steps: [],
    until: None,
    until_first: false,
    emit: None,
    emit_first: false,
    times: None,
  }
}

///|
/// Parses the text form of a traversal starting with `g.` or `__.`.
pub fn parse(
  text : StringView,
  bindings~ : Array[(String, @pgq.Value)] = [],
) -> @pgq.Traversal raise @pgq.Refused {
  let parser = Parser::new(text.to_owned(), bindings)
  parser.skip_space()
  match parser.ident() {
    Some("g") | Some("__") => ()
    Some(other) => raise @pgq.Refused::Malformed(0, other, "g")
    None => raise @pgq.Refused::Malformed(0, "end of input", "g")
  }
  let build = Build::new()
  parse_chain(parser, build)
  parser.skip_space()
  if !parser.at_end() {
    raise parser.fail("the end of the traversal")
  }
  if build.until is Some(_) || build.emit is Some(_) || build.times is Some(_) {
    raise @pgq.Refused::Malformed(parser.at, "a modulation step", "repeat()")
  }
  @pgq.Traversal::of(build.steps)
}

///|
fn parse_chain(parser : Parser, build : Build) -> Unit raise @pgq.Refused {
  while parser.eat('.') {
    let start = parser.at
    let name = match parser.ident() {
      Some(name) => name
      None => raise parser.fail("a step name")
    }
    parser.expect('(', "an argument list")
    if is_source_modifier(name) {
      parser.skip_parens()
      continue
    }
    let args = parse_args(parser)
    parser.expect(')', "a closing parenthesis")
    apply_step(parser, build, name, args, start)
  }
}

///|
fn is_source_modifier(name : String) -> Bool {
  match name {
    "withStrategies"
    | "withoutStrategies"
    | "with"
    | "without"
    | "withBulk"
    | "withPath"
    | "withSideEffect" => true
    _ => false
  }
}

///|
fn parse_args(parser : Parser) -> Array[Arg] raise @pgq.Refused {
  let args : Array[Arg] = []
  parser.skip_space()
  if parser.eat(')') {
    parser.at = parser.at - 1
    return args
  }
  while true {
    args.push(parse_arg(parser))
    if parser.eat(',') {
      continue
    }
    break
  }
  args
}

///|
fn parse_arg(parser : Parser) -> Arg raise @pgq.Refused {
  parser.skip_space()
  match parser.string() {
    Some(text) => return Arg::Value(@pgq.Value::Text(text))
    None => ()
  }
  match parser.number() {
    Some(value) => return Arg::Value(value)
    None => ()
  }
  parser.skip_space()
  if parser.eat('[') {
    return Arg::Value(parse_collection(parser))
  }
  let start = parser.at
  match parser.ident() {
    None => raise parser.fail("an argument")
    Some(name) =>
      match name {
        "true" => Arg::Value(@pgq.Value::Bool(true))
        "false" => Arg::Value(@pgq.Value::Bool(false))
        "null" => Arg::Value(@pgq.Value::Nil)
        "__" => Arg::Trav(parse_anonymous(parser))
        _ => {
          parser.skip_space()
          if parser.eat('.') {
            parse_qualified(parser, name, start)
          } else if parser.at < parser.text.length() &&
            char_at(parser.text, parser.at) == '(' {
            if is_predicate_name(name) {
              parse_predicate_call(parser, name)
            } else {
              Arg::Trav(parse_named_anonymous(parser, name))
            }
          } else {
            match array_find(parser.bindings, fn(entry) { entry.0 == name }) {
              Some(entry) => Arg::Value(entry.1)
              None =>
                match name {
                  "asc" => Arg::Order(@pgq.Order::Asc)
                  "desc" => Arg::Order(@pgq.Order::Desc)
                  "shuffle" => Arg::Order(@pgq.Order::Shuffle)
                  "set" => Arg::Cardinality(@pgq.Cardinality::Set)
                  "single" => Arg::Cardinality(@pgq.Cardinality::Single)
                  "list" => Arg::Cardinality(@pgq.Cardinality::List)
                  "local" => Arg::Scope(@pgq.Scope::Local)
                  "global" => Arg::Scope(@pgq.Scope::Global)
                  "keys" => Arg::Column(@pgq.Column::Keys)
                  "values" => Arg::Column(@pgq.Column::Values)
                  _ => raise parser.fail("a parameter named " + name)
                }
            }
          }
        }
      }
  }
}

///|
fn parse_anonymous(parser : Parser) -> @pgq.Traversal raise @pgq.Refused {
  let build = Build::new()
  parse_chain(parser, build)
  @pgq.Traversal::of(build.steps)
}

///|
fn parse_named_anonymous(
  parser : Parser,
  name : String,
) -> @pgq.Traversal raise @pgq.Refused {
  let build = Build::new()
  parser.expect('(', "an argument list")
  let args = parse_args(parser)
  parser.expect(')', "a closing parenthesis")
  apply_step(parser, build, name, args, 0)
  parse_chain(parser, build)
  @pgq.Traversal::of(build.steps)
}

///|
fn parse_qualified(
  parser : Parser,
  owner : String,
  at : Int32,
) -> Arg raise @pgq.Refused {
  let const_name = match parser.ident() {
    Some(const_name) => const_name
    None => raise parser.fail("a constant or a const_name name")
  }
  parser.skip_space()
  let takes_arguments = parser.at < parser.text.length() &&
    char_at(parser.text, parser.at) == '('
  if owner == "P" || owner == "TextP" {
    return Arg::Pred(parse_predicate_const_name(parser, const_name))
  }
  guard !takes_arguments else {
    raise @pgq.Refused::Unsupported(
      owner + "." + const_name,
      "a call on a constant",
    )
  }
  match owner {
    "Order" =>
      match const_name {
        "asc" => Arg::Order(@pgq.Order::Asc)
        "desc" => Arg::Order(@pgq.Order::Desc)
        "shuffle" => Arg::Order(@pgq.Order::Shuffle)
        _ => raise @pgq.Refused::Unsupported("Order." + const_name, "an order")
      }
    "Scope" =>
      match const_name {
        "local" => Arg::Scope(@pgq.Scope::Local)
        "global" => Arg::Scope(@pgq.Scope::Global)
        _ => raise @pgq.Refused::Unsupported("Scope." + const_name, "a scope")
      }
    "Column" =>
      match const_name {
        "keys" => Arg::Column(@pgq.Column::Keys)
        "values" => Arg::Column(@pgq.Column::Values)
        _ => raise @pgq.Refused::Unsupported("Column." + const_name, "a column")
      }
    "T" =>
      match const_name {
        "id" => Arg::Token(@pgq.Token::Id)
        "label" => Arg::Token(@pgq.Token::Label)
        "key" => Arg::Token(@pgq.Token::Key)
        "value" => Arg::Token(@pgq.Token::Value)
        _ => raise @pgq.Refused::Unsupported("T." + const_name, "a token")
      }
    "Pick" => Arg::Pick(const_name)
    "Pop" =>
      match const_name {
        "first" => Arg::Pop(@pgq.Pop::First)
        "last" => Arg::Pop(@pgq.Pop::Last)
        "all" => Arg::Pop(@pgq.Pop::All)
        "mixed" => Arg::Pop(@pgq.Pop::Mixed)
        _ => raise @pgq.Refused::Unsupported("Pop." + const_name, "a pop")
      }
    "Cardinality" =>
      match const_name {
        "single" => Arg::Cardinality(@pgq.Cardinality::Single)
        "list" => Arg::Cardinality(@pgq.Cardinality::List)
        "set" => Arg::Cardinality(@pgq.Cardinality::Set)
        _ =>
          raise @pgq.Refused::Unsupported(
            "Cardinality." + const_name,
            "a cardinality",
          )
      }
    _ =>
      raise @pgq.Refused::Malformed(
        at,
        owner + "." + const_name,
        "a known constant",
      )
  }
}
