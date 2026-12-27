// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn GqlParser::parse_expr(self : GqlParser) -> GqlExpr {
  self.parse_or()
}

///|
fn GqlParser::parse_or(self : GqlParser) -> GqlExpr {
  let mut left = self.parse_and()
  while self.eat_kw("OR") {
    left = GqlExpr::Bin("OR", left, self.parse_and())
  }
  left
}

///|
fn GqlParser::parse_and(self : GqlParser) -> GqlExpr {
  let mut left = self.parse_cmp()
  while self.eat_kw("AND") {
    left = GqlExpr::Bin("AND", left, self.parse_cmp())
  }
  left
}

///|
fn GqlParser::parse_cmp(self : GqlParser) -> GqlExpr {
  let mut left = self.parse_add()
  while true {
    if self.eat_kw("IS") {
      let neg = self.eat_kw("NOT")
      let _ = self.eat_kw("NULL")
      left = GqlExpr::IsNull(left, neg)
      continue
    }
    match self.peek() {
      Some(tok) if tok.raw == "=" ||
        tok.raw == "<>" ||
        tok.raw == "<" ||
        tok.raw == "<=" ||
        tok.raw == ">" ||
        tok.raw == ">=" => {
        let op = tok.raw
        let _ = self.advance()
        left = GqlExpr::Bin(op, left, self.parse_add())
      }
      _ => break
    }
  }
  left
}

///|
fn GqlParser::parse_add(self : GqlParser) -> GqlExpr {
  let mut left = self.parse_mul()
  while true {
    if self.eat_sym("+") {
      left = GqlExpr::Bin("+", left, self.parse_mul())
    } else if self.eat_sym("-") {
      left = GqlExpr::Bin("-", left, self.parse_mul())
    } else {
      break
    }
  }
  left
}

///|
fn GqlParser::parse_mul(self : GqlParser) -> GqlExpr {
  let mut left = self.parse_primary()
  while true {
    if self.eat_sym("*") {
      left = GqlExpr::Bin("*", left, self.parse_primary())
    } else if self.eat_sym("/") {
      left = GqlExpr::Bin("/", left, self.parse_primary())
    } else {
      break
    }
  }
  left
}

///|
fn GqlParser::parse_primary(self : GqlParser) -> GqlExpr {
  if self.eat_kw("NOT") {
    return GqlExpr::Not(self.parse_primary())
  }
  if self.eat_sym("[") {
    let items : Array[GqlExpr] = []
    if !self.eat_sym("]") {
      while self.peek() is Some(_) {
        items.push(self.parse_expr())
        if !self.eat_sym(",") {
          break
        }
      }
      let _ = self.eat_sym("]")
    }
    return GqlExpr::List(items)
  }
  if self.eat_sym("(") {
    let inner = self.parse_expr()
    let _ = self.eat_sym(")")
    return inner
  }
  let mut expr = match self.advance() {
    None => GqlExpr::Lit(@moonpgq.Value::Nil)
    Some(tok) =>
      match tok.kind {
        TokKind::Number =>
          GqlExpr::Lit(@moonpgq.Value::Int(parse_int32(tok.raw, 0).to_int64()))
        TokKind::Str => {
          let inner = if tok.raw.length() >= 2 {
            tok.raw.exact_view(start=1, end=tok.raw.length() - 1).to_owned()
          } else {
            tok.raw
          }
          GqlExpr::Lit(@moonpgq.Value::Text(inner))
        }
        TokKind::Ident =>
          if tok.upper == "TRUE" {
            GqlExpr::Lit(@moonpgq.Value::Bool(true))
          } else if tok.upper == "FALSE" {
            GqlExpr::Lit(@moonpgq.Value::Bool(false))
          } else if tok.upper == "NULL" {
            GqlExpr::Lit(@moonpgq.Value::Nil)
          } else if self.eat_sym("(") {
            let args : Array[GqlExpr] = []
            if !self.eat_sym(")") {
              while self.peek() is Some(_) {
                args.push(self.parse_expr())
                if !self.eat_sym(",") {
                  break
                }
              }
              let _ = self.eat_sym(")")
            }
            GqlExpr::Call(tok.raw, args)
          } else {
            GqlExpr::Var(tok.raw)
          }
        TokKind::Sym => GqlExpr::Lit(@moonpgq.Value::Nil)
      }
  }
  while self.eat_sym(".") {
    let prop = self.take_ident()
    expr = GqlExpr::Prop(expr, prop)
  }
  expr
}

///|
fn gql_expr_name(expr : GqlExpr) -> String {
  match expr {
    Var(n) => n
    Prop(_, k) => k
    Call(n, _) => n
    _ => "col"
  }
}
