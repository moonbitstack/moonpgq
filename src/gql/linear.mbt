// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One binding row inside the GQL linear query pipeline.
pub struct LinearRow {
  cols : Array[(String, @moonpgq.Value)]
}

///|
fn LinearRow::new() -> LinearRow {
  { cols: [], }
}

///|
fn LinearRow::get(self : LinearRow, name : String) -> @moonpgq.Value {
  for entry in self.cols {
    if entry.0 == name {
      return entry.1
    }
  }
  @moonpgq.Value::Nil
}

///|
fn LinearRow::put(
  self : LinearRow,
  name : String,
  val : @moonpgq.Value,
) -> LinearRow {
  let out : Array[(String, @moonpgq.Value)] = []
  let mut replaced = false
  for entry in self.cols {
    if entry.0 == name {
      out.push((name, val))
      replaced = true
    } else {
      out.push(entry)
    }
  }
  if !replaced {
    out.push((name, val))
  }
  { cols: out, }
}

///|
fn gql_truthy(v : @moonpgq.Value) -> Bool {
  match v {
    @moonpgq.Value::Bool(flag) => flag
    _ => false
  }
}

///|
fn gql_prop(target : @moonpgq.Value, key : String) -> @moonpgq.Value {
  match target {
    @moonpgq.Value::Vertex(v) => v.property(key).unwrap_or(@moonpgq.Value::Nil)
    @moonpgq.Value::Edge(e) => e.property(key).unwrap_or(@moonpgq.Value::Nil)
    @moonpgq.Value::Dict(entries) => {
      for e in entries {
        if e.0.to_text() == key {
          return e.1
        }
      }
      @moonpgq.Value::Nil
    }
    _ => @moonpgq.Value::Nil
  }
}

///|
fn eval_gql_expr(row : LinearRow, expr : GqlExpr) -> @moonpgq.Value {
  match expr {
    Lit(v) => v
    Var(n) => row.get(n)
    Prop(t, k) => gql_prop(eval_gql_expr(row, t), k)
    List(items) =>
      @moonpgq.Value::List(items.map(fn(e) { eval_gql_expr(row, e) }))
    Not(inner) =>
      match eval_gql_expr(row, inner) {
        @moonpgq.Value::Bool(b) => @moonpgq.Value::Bool(!b)
        _ => @moonpgq.Value::Nil
      }
    IsNull(inner, neg) => {
      let n = eval_gql_expr(row, inner) is @moonpgq.Value::Nil
      @moonpgq.Value::Bool(if neg { !n } else { n })
    }
    Bin(op, l, r) => {
      let lv = eval_gql_expr(row, l)
      let rv = eval_gql_expr(row, r)
      match op {
        "AND" =>
          match (lv, rv) {
            (@moonpgq.Value::Bool(false), _)
            | (_, @moonpgq.Value::Bool(false)) => @moonpgq.Value::Bool(false)
            (@moonpgq.Value::Bool(true), @moonpgq.Value::Bool(true)) =>
              @moonpgq.Value::Bool(true)
            _ => @moonpgq.Value::Nil
          }
        "OR" =>
          match (lv, rv) {
            (@moonpgq.Value::Bool(true), _) | (_, @moonpgq.Value::Bool(true)) =>
              @moonpgq.Value::Bool(true)
            (@moonpgq.Value::Bool(false), @moonpgq.Value::Bool(false)) =>
              @moonpgq.Value::Bool(false)
            _ => @moonpgq.Value::Nil
          }
        "=" => @moonpgq.Value::Bool(lv.equals(rv))
        "<>" => @moonpgq.Value::Bool(!lv.equals(rv))
        "<" => @moonpgq.Value::Bool(lv.compare(rv) < 0)
        "<=" => @moonpgq.Value::Bool(lv.compare(rv) <= 0)
        ">" => @moonpgq.Value::Bool(lv.compare(rv) > 0)
        ">=" => @moonpgq.Value::Bool(lv.compare(rv) >= 0)
        "+" =>
          match (lv, rv) {
            (@moonpgq.Value::Int(a), @moonpgq.Value::Int(b)) =>
              @moonpgq.Value::Int(a + b)
            (@moonpgq.Value::Text(a), @moonpgq.Value::Text(b)) =>
              @moonpgq.Value::Text(a + b)
            _ =>
              match (lv.as_double(), rv.as_double()) {
                (Some(a), Some(b)) => @moonpgq.Value::Double(a + b)
                _ => @moonpgq.Value::Nil
              }
          }
        "-" =>
          match (lv, rv) {
            (@moonpgq.Value::Int(a), @moonpgq.Value::Int(b)) =>
              @moonpgq.Value::Int(a - b)
            _ =>
              match (lv.as_double(), rv.as_double()) {
                (Some(a), Some(b)) => @moonpgq.Value::Double(a - b)
                _ => @moonpgq.Value::Nil
              }
          }
        "*" =>
          match (lv, rv) {
            (@moonpgq.Value::Int(a), @moonpgq.Value::Int(b)) =>
              @moonpgq.Value::Int(a * b)
            _ =>
              match (lv.as_double(), rv.as_double()) {
                (Some(a), Some(b)) => @moonpgq.Value::Double(a * b)
                _ => @moonpgq.Value::Nil
              }
          }
        "/" =>
          match (lv.as_double(), rv.as_double()) {
            (Some(a), Some(b)) if b != 0.0 => @moonpgq.Value::Double(a / b)
            _ => @moonpgq.Value::Nil
          }
        _ => @moonpgq.Value::Nil
      }
    }
    Call(name, args) => {
      let lower = name.to_lower()
      let vals = args.map(fn(a) { eval_gql_expr(row, a) })
      if lower == "size" || lower == "length" {
        match vals.get(0) {
          Some(@moonpgq.Value::List(xs)) =>
            @moonpgq.Value::Int(xs.length().to_int64())
          Some(@moonpgq.Value::Text(s)) =>
            @moonpgq.Value::Int(s.length().to_int64())
          _ => @moonpgq.Value::Nil
        }
      } else {
        @moonpgq.Value::Nil
      }
    }
  }
}

///|
fn eval_gql_group_item(
  group : Array[LinearRow],
  expr : GqlExpr,
) -> @moonpgq.Value {
  match expr {
    Call(name, args) => {
      let lower = name.to_lower()
      if lower == "count" {
        return @moonpgq.Value::Int(group.length().to_int64())
      }
      let vals : Array[@moonpgq.Value] = []
      if !args.is_empty() {
        for r in group {
          let v = eval_gql_expr(r, args[0])
          if !(v is @moonpgq.Value::Nil) {
            vals.push(v)
          }
        }
      }
      if lower == "sum" {
        let mut s = 0.0
        for v in vals {
          s += v.as_double().unwrap_or(0.0)
        }
        return if vals.all(fn(v) { v is @moonpgq.Value::Int(_) }) {
          @moonpgq.Value::Int(s.to_int64())
        } else {
          @moonpgq.Value::Double(s)
        }
      }
      if lower == "collect" {
        return @moonpgq.Value::List(vals)
      }
      @moonpgq.Value::Nil
    }
    _ =>
      if group.is_empty() {
        @moonpgq.Value::Nil
      } else {
        eval_gql_expr(group[0], expr)
      }
  }
}

///|
/// Executes a sequence of ISO GQL linear query clauses (`LET`, `FILTER`, `FOR`,
/// `RETURN ... GROUP BY`, `YIELD`, `NEXT`).
pub fn exec_linear(
  graph : &@moonpgq.Graph,
  clauses : Array[LinearClause],
  limits~ : @moonpgq.Limits = @moonpgq.Limits::default(),
) -> @cypher.Table raise @moonpgq.Refused {
  let budget = @moonpgq.Budget::new(limits~)
  let mut rows : Array[LinearRow] = [LinearRow::new()]
  let mut columns : Array[String] = []
  for clause in clauses {
    budget.tick()
    match clause {
      MatchQpp(pm, mm, qpp, where_expr) => {
        let matched = exec_qpp_rows(graph, pm, mm, qpp, budget)
        rows = match where_expr {
          Some(expr) =>
            matched.filter(fn(r) { gql_truthy(eval_gql_expr(r, expr)) })
          None => matched
        }
        columns = [qpp.src_var, qpp.dst_var, "path"]
      }
      Let(name, expr) =>
        rows = rows.map(fn(r) { r.put(name, eval_gql_expr(r, expr)) })
      Filter(expr) =>
        rows = rows.filter(fn(r) { gql_truthy(eval_gql_expr(r, expr)) })
      For(item_var, list_expr, ord_var) => {
        let next : Array[LinearRow] = []
        for r in rows {
          match eval_gql_expr(r, list_expr) {
            @moonpgq.Value::List(items) =>
              for i = 0; i < items.length(); i = i + 1 {
                let mut nr = r.put(item_var, items[i])
                match ord_var {
                  Some(ov) => nr = nr.put(ov, @moonpgq.Value::Int(i.to_int64()))
                  None => ()
                }
                next.push(nr)
                budget.check_rows(next.length().to_int64())
              }
            _ => ()
          }
        }
        rows = next
      }
      Yield(names) => {
        rows = rows.map(fn(r) {
          let nr = LinearRow::new()
          for n in names {
            nr.cols.push((n, r.get(n)))
          }
          nr
        })
        columns = names
      }
      Return(items, group_by, distinct) => {
        columns = items.map(fn(it) { it.alias_name })
        let out : Array[LinearRow] = []
        if !group_by.is_empty() {
          let keys : Array[String] = []
          let groups : Array[Array[LinearRow]] = []
          for r in rows {
            let k = group_by.map(fn(g) { eval_gql_expr(r, g).key() }).join("|")
            let mut idx = -1
            for i = 0; i < keys.length(); i = i + 1 {
              if keys[i] == k {
                idx = i
                break
              }
            }
            if idx >= 0 {
              groups[idx].push(r)
            } else {
              keys.push(k)
              groups.push([r])
            }
          }
          for g in groups {
            let nr = LinearRow::new()
            for it in items {
              nr.cols.push((it.alias_name, eval_gql_group_item(g, it.expr)))
            }
            out.push(nr)
          }
        } else {
          for r in rows {
            let nr = LinearRow::new()
            for it in items {
              nr.cols.push((it.alias_name, eval_gql_expr(r, it.expr)))
            }
            if !distinct ||
              !out.any(fn(prev) {
                prev.cols.map(fn(c) { c.1.key() }).join("|") ==
                nr.cols.map(fn(c) { c.1.key() }).join("|")
              }) {
              out.push(nr)
            }
          }
        }
        rows = out
      }
      Next => ()
    }
  }
  { columns, rows: rows.map(fn(r) { columns.map(fn(c) { r.get(c) }) }), }
}
