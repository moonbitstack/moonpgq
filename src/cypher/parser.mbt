// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Parses a Cypher query into clauses.
pub fn parse(text : StringView) -> Query raise @pgq.Refused {
  let lexer = Lexer::of(text.to_owned())
  { clauses: parse_clauses(lexer, false), }
}

///|
fn parse_clauses(
  lexer : Lexer,
  stop_at_delim : Bool,
) -> Array[Clause] raise @pgq.Refused {
  let clauses : Array[Clause] = []
  while true {
    match lexer.peek() {
      End => break
      Symbol("}") if stop_at_delim => break
      Symbol(")") if stop_at_delim => break
      _ => ()
    }
    if lexer.eat_symbol(";") {
      continue
    }
    if lexer.eat_word("union") {
      let all = lexer.eat_word("all")
      let rhs = parse_clauses(lexer, stop_at_delim)
      clauses.push(Clause::Union(rhs, all))
      break
    }
    if lexer.eat_word("foreach") {
      lexer.expect_symbol("(")
      let var_name = lexer.take_word("a loop variable")
      lexer.expect_word("in")
      let list_expr = parse_expr(lexer)
      lexer.expect_symbol("|")
      let body = parse_clauses(lexer, true)
      lexer.expect_symbol(")")
      clauses.push(Clause::Foreach(var_name, list_expr, body))
      continue
    }
    if lexer.check_word("match") || lexer.check_word("optional") {
      let optional = lexer.check_word("optional")
      if optional {
        lexer.advance()
      }
      lexer.expect_word("match")
      let parts = parse_pattern(lexer)
      let filter = if lexer.eat_word("where") {
        Some(parse_expr(lexer))
      } else {
        None
      }
      clauses.push(Clause::Match(parts, optional, filter))
      continue
    }
    if lexer.eat_word("where") {
      clauses.push(Clause::Where(parse_expr(lexer)))
      continue
    }
    if lexer.eat_word("unwind") {
      let source = parse_expr(lexer)
      lexer.expect_word("as")
      let name = lexer.take_word("a variable")
      clauses.push(Clause::Unwind(source, name))
      continue
    }
    if lexer.eat_word("with") {
      clauses.push(parse_with(lexer))
      continue
    }
    if lexer.eat_word("return") {
      clauses.push(parse_return(lexer))
      continue
    }
    if lexer.eat_word("create") {
      clauses.push(Clause::Create(parse_pattern(lexer)))
      continue
    }
    if lexer.eat_word("call") {
      lexer.expect_symbol("{")
      let inner = parse_clauses(lexer, true)
      lexer.expect_symbol("}")
      clauses.push(Clause::CallSub(inner))
      continue
    }
    if lexer.eat_word("merge") {
      let parts = parse_pattern(lexer)
      let on_create : Array[(String, String, Expr)] = []
      let on_match : Array[(String, String, Expr)] = []
      while lexer.eat_word("on") {
        if lexer.eat_word("create") {
          lexer.expect_word("set")
          for it in parse_set_items(lexer) {
            on_create.push(it)
          }
        } else if lexer.eat_word("match") {
          lexer.expect_word("set")
          for it in parse_set_items(lexer) {
            on_match.push(it)
          }
        } else {
          raise lexer.fail("CREATE or MATCH after ON")
        }
      }
      if on_create.is_empty() && on_match.is_empty() {
        clauses.push(Clause::Merge(parts))
      } else {
        clauses.push(Clause::MergeExt(parts, on_create, on_match))
      }
      continue
    }
    if lexer.eat_word("set") {
      clauses.push(Clause::Set(parse_set_items(lexer)))
      continue
    }
    if lexer.eat_word("detach") {
      lexer.expect_word("delete")
      let exprs : Array[Expr] = []
      while true {
        exprs.push(parse_expr(lexer))
        if !lexer.eat_symbol(",") {
          break
        }
      }
      clauses.push(Clause::Delete(exprs, true))
      continue
    }
    if lexer.eat_word("delete") {
      let exprs : Array[Expr] = []
      while true {
        exprs.push(parse_expr(lexer))
        if !lexer.eat_symbol(",") {
          break
        }
      }
      clauses.push(Clause::Delete(exprs, false))
      continue
    }
    if lexer.eat_word("remove") {
      let items : Array[(String, String)] = []
      while true {
        let var_name = lexer.take_word("a variable")
        lexer.expect_symbol(".")
        let prop_key = lexer.take_word("a property name")
        items.push((var_name, prop_key))
        if !lexer.eat_symbol(",") {
          break
        }
      }
      clauses.push(Clause::Remove(items))
      continue
    }
    raise lexer.fail("a clause")
  }
  clauses
}

///|
fn parse_set_items(
  lexer : Lexer,
) -> Array[(String, String, Expr)] raise @pgq.Refused {
  let items : Array[(String, String, Expr)] = []
  while true {
    let var_name = lexer.take_word("a variable")
    lexer.expect_symbol(".")
    let prop_key = lexer.take_word("a property name")
    lexer.expect_symbol("=")
    let val_expr = parse_expr(lexer)
    items.push((var_name, prop_key, val_expr))
    if !lexer.eat_symbol(",") {
      break
    }
  }
  items
}

///|
fn parse_pattern(lexer : Lexer) -> Array[PatternPart] raise @pgq.Refused {
  let parts : Array[PatternPart] = []
  while true {
    parts.push(parse_pattern_part(lexer))
    if !lexer.eat_symbol(",") {
      break
    }
  }
  parts
}

///|
fn parse_pattern_part(lexer : Lexer) -> PatternPart raise @pgq.Refused {
  let path_variable = match lexer.peek() {
    Word(name) =>
      if lexer.next_is_assignment() {
        lexer.advance()
        lexer.expect_symbol("=")
        Some(name)
      } else {
        None
      }
    _ => None
  }
  let nodes : Array[NodePattern] = [parse_node(lexer)]
  let rels : Array[RelPattern] = []
  while true {
    let rel = parse_relationship(lexer)
    match rel {
      None => break
      Some(rel) => {
        rels.push(rel)
        nodes.push(parse_node(lexer))
      }
    }
  }
  { path_variable, nodes, rels, }
}

///|
fn parse_node(lexer : Lexer) -> NodePattern raise @pgq.Refused {
  lexer.expect_symbol("(")
  let variable = match lexer.peek() {
    Word(name) =>
      if lexer.check_symbol(":") || name == "" {
        None
      } else {
        lexer.advance()
        Some(name)
      }
    _ => None
  }
  let labels : Array[String] = []
  while lexer.eat_symbol(":") {
    labels.push(lexer.take_word("a label"))
  }
  let properties = parse_properties(lexer)
  lexer.expect_symbol(")")
  { variable, labels, properties, }
}

///|
fn parse_properties(lexer : Lexer) -> Array[(String, Expr)] raise @pgq.Refused {
  let entries : Array[(String, Expr)] = []
  if !lexer.eat_symbol("{") || lexer.eat_symbol("}") {
    return entries
  }
  while true {
    let key = lexer.take_word("a property name")
    lexer.expect_symbol(":")
    entries.push((key, parse_expr(lexer)))
    if !lexer.eat_symbol(",") {
      break
    }
  }
  lexer.expect_symbol("}")
  entries
}

///|
fn parse_relationship(lexer : Lexer) -> RelPattern? raise @pgq.Refused {
  let mut from_left = false
  if lexer.check_symbol("<") {
    lexer.advance()
    lexer.expect_symbol("-")
    from_left = true
  } else if !lexer.eat_symbol("-") {
    return None
  }
  let mut variable : String? = None
  let types : Array[String] = []
  let mut min_hops = 1
  let mut max_hops = 1
  let mut properties : Array[(String, Expr)] = []
  if lexer.eat_symbol("[") {
    match lexer.peek() {
      Word(name) =>
        if !lexer.check_symbol(":") && !lexer.check_symbol("]") {
          lexer.advance()
          variable = Some(name)
        }
      _ => ()
    }
    if lexer.eat_symbol(":") {
      while true {
        types.push(lexer.take_word("a relationship type"))
        if !lexer.eat_symbol("|") {
          break
        }
        lexer.eat_symbol(":") |> ignore
      }
    }
    if lexer.eat_symbol("*") {
      min_hops = 1
      max_hops = 64
      match lexer.peek() {
        Number(value, _) => {
          lexer.advance()
          min_hops = value.to_int()
          max_hops = min_hops
          if lexer.eat_symbol("..") {
            match lexer.peek() {
              Number(high, _) => {
                lexer.advance()
                max_hops = high.to_int()
              }
              _ => max_hops = 64
            }
          }
        }
        Symbol(".") => {
          lexer.advance()
          lexer.expect_symbol(".")
          match lexer.peek() {
            Number(high, _) => {
              lexer.advance()
              max_hops = high.to_int()
            }
            _ => max_hops = 64
          }
          min_hops = 1
        }
        _ => ()
      }
    }
    properties = parse_properties(lexer)
    lexer.expect_symbol("]")
  }
  lexer.expect_symbol("-")
  let to_right = lexer.eat_symbol(">")
  let direction = if from_left && to_right {
    Direction::Both
  } else if from_left {
    Direction::In
  } else if to_right {
    Direction::Out
  } else {
    Direction::Both
  }
  Some({ variable, types, direction, min_hops, max_hops, properties, })
}
