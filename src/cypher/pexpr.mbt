// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn parse_expr(lexer : Lexer) -> Expr raise @pgq.Refused {
  parse_or(lexer)
}

///|
fn parse_or(lexer : Lexer) -> Expr raise @pgq.Refused {
  let mut left = parse_xor(lexer)
  while lexer.eat_word("or") {
    left = Expr::Binary("OR", left, parse_xor(lexer))
  }
  left
}

///|
fn parse_xor(lexer : Lexer) -> Expr raise @pgq.Refused {
  let mut left = parse_and(lexer)
  while lexer.eat_word("xor") {
    left = Expr::Binary("XOR", left, parse_and(lexer))
  }
  left
}

///|
fn parse_and(lexer : Lexer) -> Expr raise @pgq.Refused {
  let mut left = parse_not(lexer)
  while lexer.eat_word("and") {
    left = Expr::Binary("AND", left, parse_not(lexer))
  }
  left
}

///|
fn parse_not(lexer : Lexer) -> Expr raise @pgq.Refused {
  if lexer.eat_word("not") {
    return Expr::Unary("NOT", parse_not(lexer))
  }
  parse_comparison(lexer)
}

///|
fn parse_comparison(lexer : Lexer) -> Expr raise @pgq.Refused {
  let mut left = parse_additive(lexer)
  while true {
    if lexer.check_word("is") {
      lexer.advance()
      let negated = lexer.eat_word("not")
      lexer.expect_word("null")
      left = Expr::IsNull(left, negated)
      continue
    }
    if lexer.eat_word("in") {
      left = Expr::Binary("IN", left, parse_additive(lexer))
      continue
    }
    if lexer.eat_word("starts") {
      lexer.expect_word("with")
      left = Expr::Binary("STARTS WITH", left, parse_additive(lexer))
      continue
    }
    if lexer.eat_word("ends") {
      lexer.expect_word("with")
      left = Expr::Binary("ENDS WITH", left, parse_additive(lexer))
      continue
    }
    if lexer.eat_word("contains") {
      left = Expr::Binary("CONTAINS", left, parse_additive(lexer))
      continue
    }
    match lexer.peek() {
      Symbol(operator) =>
        match operator {
          "=" | "<>" | "<" | "<=" | ">" | ">=" | "=~" => {
            lexer.advance()
            left = Expr::Binary(operator, left, parse_additive(lexer))
            continue
          }
          _ => break
        }
      _ => break
    }
  }
  left
}

///|
fn parse_additive(lexer : Lexer) -> Expr raise @pgq.Refused {
  let mut left = parse_multiplicative(lexer)
  while true {
    if lexer.eat_symbol("+") {
      left = Expr::Binary("+", left, parse_multiplicative(lexer))
    } else if lexer.eat_symbol("-") {
      left = Expr::Binary("-", left, parse_multiplicative(lexer))
    } else {
      break
    }
  }
  left
}

///|
fn parse_multiplicative(lexer : Lexer) -> Expr raise @pgq.Refused {
  let mut left = parse_power(lexer)
  while true {
    if lexer.eat_symbol("*") {
      left = Expr::Binary("*", left, parse_power(lexer))
    } else if lexer.eat_symbol("/") {
      left = Expr::Binary("/", left, parse_power(lexer))
    } else if lexer.eat_symbol("%") {
      left = Expr::Binary("%", left, parse_power(lexer))
    } else {
      break
    }
  }
  left
}

///|
fn parse_power(lexer : Lexer) -> Expr raise @pgq.Refused {
  let left = parse_unary(lexer)
  if lexer.eat_symbol("^") {
    return Expr::Binary("^", left, parse_power(lexer))
  }
  left
}

///|
fn parse_unary(lexer : Lexer) -> Expr raise @pgq.Refused {
  if lexer.eat_symbol("-") {
    return Expr::Unary("-", parse_unary(lexer))
  }
  if lexer.eat_symbol("+") {
    return parse_unary(lexer)
  }
  parse_postfix(lexer)
}

///|
fn parse_postfix(lexer : Lexer) -> Expr raise @pgq.Refused {
  let mut value = parse_primary(lexer)
  while true {
    if lexer.eat_symbol(".") {
      match lexer.peek() {
        Word(key) => {
          lexer.advance()
          value = Expr::Property(value, key)
        }
        _ => raise lexer.fail("a property name")
      }
      continue
    }
    if lexer.eat_symbol("[") {
      let index = parse_expr(lexer)
      lexer.expect_symbol("]")
      value = Expr::Index(value, index)
      continue
    }
    if lexer.eat_symbol("{") {
      let entries : Array[(String, Expr?)] = []
      if !lexer.eat_symbol("}") {
        while true {
          if lexer.eat_symbol(".") {
            entries.push((lexer.take_word("a property name"), None))
          } else {
            let key = match lexer.peek() {
              Word(name) | Text(name) => {
                lexer.advance()
                name
              }
              _ => raise lexer.fail("a map projection key")
            }
            lexer.expect_symbol(":")
            entries.push((key, Some(parse_expr(lexer))))
          }
          if !lexer.eat_symbol(",") {
            break
          }
        }
        lexer.expect_symbol("}")
      }
      value = Expr::MapProj(value, entries)
      continue
    }
    break
  }
  value
}

///|
fn parse_primary(lexer : Lexer) -> Expr raise @pgq.Refused {
  match lexer.peek() {
    Number(value, raw) => {
      lexer.advance()
      let is_double = raw.contains(".") ||
        raw.contains("e") ||
        raw.contains("E")
      if is_double {
        Expr::Literal(@pgq.Value::Double(value))
      } else {
        Expr::Literal(@pgq.Value::Int(value.to_int64()))
      }
    }
    Text(text) => {
      lexer.advance()
      Expr::Literal(@pgq.Value::Text(text))
    }
    Parameter(name) => {
      lexer.advance()
      Expr::Parameter(name)
    }
    Symbol("(") => {
      lexer.advance()
      let inner = parse_expr(lexer)
      lexer.expect_symbol(")")
      inner
    }
    Symbol("[") => parse_list_or_comp(lexer)
    Symbol("{") => parse_map_literal(lexer)
    Word(name) => parse_word_primary(lexer, name)
    _ => raise lexer.fail("an expression")
  }
}

///|
fn parse_list_or_comp(lexer : Lexer) -> Expr raise @pgq.Refused {
  lexer.advance()
  if lexer.eat_symbol("]") {
    return Expr::ListLiteral([])
  }
  match lexer.peek() {
    Word(vname) => {
      let saved = lexer.at
      lexer.advance()
      if lexer.eat_word("in") {
        let src = parse_expr(lexer)
        let pred = if lexer.eat_word("where") {
          Some(parse_expr(lexer))
        } else {
          None
        }
        let proj = if lexer.eat_symbol("|") {
          Some(parse_expr(lexer))
        } else {
          None
        }
        lexer.expect_symbol("]")
        return Expr::ListComp(vname, src, pred, proj)
      }
      lexer.at = saved
    }
    _ => ()
  }
  let items : Array[Expr] = []
  while true {
    items.push(parse_expr(lexer))
    if !lexer.eat_symbol(",") {
      break
    }
  }
  lexer.expect_symbol("]")
  Expr::ListLiteral(items)
}

///|
fn parse_map_literal(lexer : Lexer) -> Expr raise @pgq.Refused {
  lexer.advance()
  let entries : Array[(String, Expr)] = []
  if !lexer.eat_symbol("}") {
    while true {
      let key = match lexer.peek() {
        Word(name) | Text(name) => {
          lexer.advance()
          name
        }
        _ => raise lexer.fail("a map key")
      }
      lexer.expect_symbol(":")
      entries.push((key, parse_expr(lexer)))
      if !lexer.eat_symbol(",") {
        break
      }
    }
    lexer.expect_symbol("}")
  }
  Expr::MapLiteral(entries)
}

///|
fn parse_word_primary(lexer : Lexer, name : String) -> Expr raise @pgq.Refused {
  if equal_fold(name, "true") {
    lexer.advance()
    return Expr::Literal(@pgq.Value::Bool(true))
  }
  if equal_fold(name, "false") {
    lexer.advance()
    return Expr::Literal(@pgq.Value::Bool(false))
  }
  if equal_fold(name, "null") {
    lexer.advance()
    return Expr::Literal(@pgq.Value::Nil)
  }
  if equal_fold(name, "case") {
    return parse_case(lexer)
  }
  if equal_fold(name, "exists") || equal_fold(name, "count") {
    let saved = lexer.at
    lexer.advance()
    if lexer.eat_symbol("{") {
      lexer.eat_word("match") |> ignore
      let parts = parse_pattern(lexer)
      let filter = if lexer.eat_word("where") {
        Some(parse_expr(lexer))
      } else {
        None
      }
      lexer.expect_symbol("}")
      return if equal_fold(name, "exists") {
        Expr::ExistsSub(parts, filter)
      } else {
        Expr::CountSub(parts, filter)
      }
    }
    lexer.at = saved
  }
  lexer.advance()
  if equal_fold(name, "reduce") && lexer.eat_symbol("(") {
    let acc = lexer.take_word("an accumulator variable")
    lexer.expect_symbol("=")
    let init = parse_expr(lexer)
    lexer.expect_symbol(",")
    let item_var = lexer.take_word("a loop variable")
    lexer.expect_word("in")
    let list_expr = parse_expr(lexer)
    lexer.expect_symbol("|")
    let body = parse_expr(lexer)
    lexer.expect_symbol(")")
    return Expr::Reduce(acc, init, item_var, list_expr, body)
  }
  if lexer.check_symbol("(") {
    lexer.advance()
    let distinct = lexer.eat_word("distinct")
    let args : Array[Expr] = []
    if !lexer.eat_symbol(")") {
      while true {
        if lexer.eat_symbol("*") {
          args.push(Expr::Star)
        } else {
          args.push(parse_expr(lexer))
        }
        if !lexer.eat_symbol(",") {
          break
        }
      }
      lexer.expect_symbol(")")
    }
    return Expr::Call(name, args, distinct)
  }
  Expr::Variable(name)
}

///|
fn parse_case(lexer : Lexer) -> Expr raise @pgq.Refused {
  lexer.expect_word("case")
  let subject : Expr? = if lexer.check_word("when") {
    None
  } else {
    Some(parse_expr(lexer))
  }
  let branches : Array[(Expr, Expr)] = []
  while lexer.eat_word("when") {
    let condition = parse_expr(lexer)
    lexer.expect_word("then")
    let outcome = parse_expr(lexer)
    match subject {
      Some(cond) => branches.push((Expr::Binary("=", cond, condition), outcome))
      None => branches.push((condition, outcome))
    }
  }
  let fallback = if lexer.eat_word("else") {
    Some(parse_expr(lexer))
  } else {
    None
  }
  lexer.expect_word("end")
  Expr::Case(branches, fallback)
}
