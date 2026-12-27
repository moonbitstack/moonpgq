// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct GqlParser {
  tokens : Array[GqlTok]
  mut pos : Int32
}

///|
fn GqlParser::new(tokens : Array[GqlTok]) -> GqlParser {
  { tokens, pos: 0, }
}

///|
fn GqlParser::peek(self : GqlParser) -> GqlTok? {
  self.tokens.get(self.pos)
}

///|
fn GqlParser::advance(self : GqlParser) -> GqlTok? {
  let tok = self.peek()
  if tok is Some(_) {
    self.pos += 1
  }
  tok
}

///|
fn GqlParser::eat_kw(self : GqlParser, kw : String) -> Bool {
  match self.peek() {
    Some(tok) if tok.kind == TokKind::Ident && tok.upper == kw => {
      self.pos += 1
      true
    }
    _ => false
  }
}

///|
fn GqlParser::eat_sym(self : GqlParser, sym : String) -> Bool {
  match self.peek() {
    Some(tok) if tok.raw == sym => {
      self.pos += 1
      true
    }
    _ => false
  }
}

///|
fn GqlParser::take_ident(self : GqlParser) -> String {
  match self.advance() {
    Some(tok) => tok.raw
    None => ""
  }
}

///|
fn parse_int32(s : String, fallback : Int32) -> Int32 {
  let mut acc = 0
  let mut seen = false
  for i = 0; i < s.length(); i = i + 1 {
    let ch = s.get_char(i).unwrap_or(' ')
    if ch >= '0' && ch <= '9' {
      acc = acc * 10 + (ch.to_int() - '0'.to_int())
      seen = true
    } else if seen {
      break
    }
  }
  if seen {
    acc
  } else {
    fallback
  }
}

///|
fn GqlParser::parse_program(self : GqlParser) -> GqlAst {
  let raw_tokens = self.tokens.map(fn(t) { t.raw })
  let mut mode = PathMode::Walk
  let mut match_mode = MatchMode::RepeatableElements
  let mut qpp : Qpp? = None
  let stmts : Array[LinearClause] = []
  while self.peek() is Some(_) {
    if self.eat_kw("NEXT") {
      stmts.push(LinearClause::Next)
      continue
    }
    if self.eat_kw("MATCH") {
      let mm = self.parse_match_mode()
      let pm = self.parse_path_mode()
      match_mode = mm
      mode = pm
      if self.try_parse_qpp() is Some(q) {
        let where_expr = if self.eat_kw("WHERE") {
          Some(self.parse_expr())
        } else {
          None
        }
        qpp = Some(q)
        stmts.push(LinearClause::MatchQpp(pm, mm, q, where_expr))
      }
      continue
    }
    if self.eat_kw("LET") {
      let name = self.take_ident()
      let _ = self.eat_sym("=")
      stmts.push(LinearClause::Let(name, self.parse_expr()))
      continue
    }
    if self.eat_kw("FILTER") {
      stmts.push(LinearClause::Filter(self.parse_expr()))
      continue
    }
    if self.eat_kw("FOR") {
      let item_var = self.take_ident()
      let _ = self.eat_kw("IN")
      let list_expr = self.parse_expr()
      let ord_var : String? = if self.eat_kw("WITH") {
        let _ = self.eat_kw("ORDINALITY")
        Some(self.take_ident())
      } else {
        None
      }
      stmts.push(LinearClause::For(item_var, list_expr, ord_var))
      continue
    }
    if self.eat_kw("YIELD") {
      let names : Array[String] = []
      while self.peek() is Some(_) {
        let n = self.take_ident()
        if n != "" && n != "," {
          names.push(n)
        }
        if !self.eat_sym(",") {
          break
        }
      }
      stmts.push(LinearClause::Yield(names))
      continue
    }
    if self.eat_kw("RETURN") {
      let distinct = self.eat_kw("DISTINCT")
      let items : Array[GqlItem] = []
      while self.peek() is Some(_) && !self.is_clause_start() {
        let expr = self.parse_expr()
        let alias_name = if self.eat_kw("AS") {
          self.take_ident()
        } else {
          gql_expr_name(expr)
        }
        items.push({ expr, alias_name, })
        if !self.eat_sym(",") {
          break
        }
      }
      let group_by : Array[GqlExpr] = []
      if self.eat_kw("GROUP") {
        let _ = self.eat_kw("BY")
        while self.peek() is Some(_) && !self.is_clause_start() {
          group_by.push(self.parse_expr())
          if !self.eat_sym(",") {
            break
          }
        }
      }
      stmts.push(LinearClause::Return(items, group_by, distinct))
      continue
    }
    let _ = self.advance()
  }
  GqlAst::new(mode, match_mode, qpp, stmts, raw_tokens)
}

///|
fn GqlParser::is_clause_start(self : GqlParser) -> Bool {
  match self.peek() {
    Some(tok) if tok.kind == TokKind::Ident =>
      tok.upper == "GROUP" ||
      tok.upper == "NEXT" ||
      tok.upper == "FILTER" ||
      tok.upper == "LET" ||
      tok.upper == "FOR" ||
      tok.upper == "RETURN" ||
      tok.upper == "YIELD" ||
      tok.upper == "MATCH"
    _ => false
  }
}

///|
fn GqlParser::parse_match_mode(self : GqlParser) -> MatchMode {
  if self.eat_kw("REPEATABLE") {
    let _ = self.eat_kw("ELEMENTS")
    return MatchMode::RepeatableElements
  }
  if self.eat_kw("DIFFERENT") {
    let _ = self.eat_kw("EDGES")
    return MatchMode::DifferentEdges
  }
  if self.eat_kw("WALK") {
    return MatchMode::RepeatableElements
  }
  if self.eat_kw("TRAIL") {
    return MatchMode::DifferentEdges
  }
  if self.eat_kw("SIMPLE") {
    return MatchMode::Simple
  }
  if self.eat_kw("ACYCLIC") {
    return MatchMode::Acyclic
  }
  MatchMode::RepeatableElements
}

///|
fn GqlParser::parse_path_mode(self : GqlParser) -> PathMode {
  if self.eat_kw("ANY") {
    return if self.eat_kw("SHORTEST") {
      PathMode::AnyShortest
    } else {
      PathMode::Walk
    }
  }
  if self.eat_kw("ALL") {
    return if self.eat_kw("SHORTEST") {
      PathMode::AllShortest
    } else {
      PathMode::Walk
    }
  }
  if self.eat_kw("SHORTEST") {
    let k = match self.peek() {
      Some(tok) if tok.kind == TokKind::Number => {
        let _ = self.advance()
        parse_int32(tok.raw, 1)
      }
      _ => 1
    }
    return if self.eat_kw("GROUPS") || self.eat_kw("GROUP") {
      PathMode::ShortestKGroups(k)
    } else {
      PathMode::ShortestK(k)
    }
  }
  PathMode::Walk
}

///|
fn GqlParser::try_parse_qpp(self : GqlParser) -> Qpp? {
  let saved = self.pos
  if !self.eat_sym("(") || !self.eat_sym("(") {
    self.pos = saved
    return None
  }
  let src_var = self.take_ident()
  while self.peek() is Some(_) && !self.eat_sym(")") {
    let _ = self.advance()
  }
  let mut rel_var : String? = None
  let mut rel_label : String? = None
  while self.peek() is Some(_) && !self.eat_sym("(") {
    match self.advance() {
      Some(tok) if tok.raw == ":" => {
        let lbl = self.take_ident()
        if lbl != "" {
          rel_label = Some(lbl)
        }
      }
      Some(tok) if tok.kind == TokKind::Ident =>
        if rel_var is None {
          rel_var = Some(tok.raw)
        }
      _ => ()
    }
  }
  let dst_var = self.take_ident()
  while self.peek() is Some(_) && !self.eat_sym(")") {
    let _ = self.advance()
  }
  let _ = self.eat_sym(")")
  let mut min_hops = 1
  let mut max_hops = 1
  if self.eat_sym("+") {
    min_hops = 1
    max_hops = 6
  } else if self.eat_sym("*") {
    min_hops = 0
    max_hops = 6
  } else if self.eat_sym("{") {
    min_hops = parse_int32(
      self.advance().map(fn(t) { t.raw }).unwrap_or("1"),
      1,
    )
    if self.eat_sym(",") {
      let hi_tok = self.peek().map(fn(t) { t.raw }).unwrap_or("6")
      if hi_tok == "}" {
        max_hops = 6
      } else {
        let _ = self.advance()
        max_hops = parse_int32(hi_tok, 6)
      }
    } else {
      max_hops = min_hops
    }
    let _ = self.eat_sym("}")
  } else {
    self.pos = saved
    return None
  }
  Some({ src_var, dst_var, rel_var, rel_label, min_hops, max_hops, })
}
