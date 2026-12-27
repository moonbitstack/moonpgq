// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A row of bindings: a variable name and its value, in the order the query bound them.
pub(all) struct Row {
  bindings : Array[(String, @pgq.Value)] // Member `bindings` of `Row`.
}

///|
/// Method `new` on `Row`.
pub fn Row::new() -> Row {
  { bindings: [], }
}

///|
/// Method `bindings` on `Row`.
pub fn Row::bindings(self : Row) -> Array[(String, @pgq.Value)] {
  self.bindings
}

///|
/// One query run against one graph, with parameters, external index, and budget.
pub struct Session {
  graph : &@pgq.Graph
  parameters : Array[(String, @pgq.Value)]
  ext_index : &@pgq.ExternalIndex?
  budget : @pgq.Budget
}

///|
fn Row::get(self : Row, name : String) -> @pgq.Value? {
  for entry in self.bindings {
    if entry.0 == name {
      return Some(entry.1)
    }
  }
  None
}

///|
fn Row::has(self : Row, name : String) -> Bool {
  self.get(name) is Some(_)
}

///|
fn Row::put(self : Row, name : String, value : @pgq.Value) -> Row {
  let out : Array[(String, @pgq.Value)] = []
  let mut replaced = false
  for entry in self.bindings {
    if entry.0 == name {
      out.push((name, value))
      replaced = true
    } else {
      out.push(entry)
    }
  }
  if !replaced {
    out.push((name, value))
  }
  { bindings: out, }
}

///|
fn is_true(value : @pgq.Value) -> Bool {
  match value {
    Bool(flag) => flag
    _ => false
  }
}

///|
fn number_of(value : @pgq.Value) -> Double? {
  match value {
    Int(number) => Some(number.to_double())
    Double(number) => Some(number)
    _ => None
  }
}

///|
fn text_of(value : @pgq.Value) -> String {
  value.to_text()
}

///|
fn read_property(target : @pgq.Value, key : String) -> @pgq.Value {
  match target {
    @pgq.Value::Vertex(vertex) =>
      vertex.property(key).unwrap_or(@pgq.Value::Nil)
    @pgq.Value::Edge(edge) => edge.property(key).unwrap_or(@pgq.Value::Nil)
    @pgq.Value::Dict(entries) =>
      match array_find(entries, fn(entry) { entry.0.to_text() == key }) {
        Some(entry) => entry.1
        None => @pgq.Value::Nil
      }
    _ => @pgq.Value::Nil
  }
}

///|
fn[T] array_find(items : Array[T], accept : (T) -> Bool) -> T? {
  for item in items {
    if accept(item) {
      return Some(item)
    }
  }
  None
}

///|
fn Session::eval(self : Session, row : Row, expr : Expr) -> @pgq.Value {
  match expr {
    Literal(value) => value
    Variable(name) => row.get(name).unwrap_or(@pgq.Value::Nil)
    Parameter(name) =>
      array_find(self.parameters, fn(entry) { entry.0 == name })
      .map(fn(entry) { entry.1 })
      .unwrap_or(@pgq.Value::Nil)
    Property(target, key) => read_property(self.eval(row, target), key)
    Index(target, index) => {
      let container = self.eval(row, target)
      match self.eval(row, index) {
        @pgq.Value::Text(key) => read_property(container, key)
        @pgq.Value::Int(position) =>
          match container {
            @pgq.Value::List(items) =>
              if position >= 0L && position < items.length().to_int64() {
                items[position.to_int()]
              } else {
                @pgq.Value::Nil
              }
            _ => @pgq.Value::Nil
          }
        _ => @pgq.Value::Nil
      }
    }
    ListLiteral(items) =>
      @pgq.Value::List(items.map(fn(item) { self.eval(row, item) }))
    MapLiteral(entries) =>
      @pgq.Value::Dict(
        entries.map(fn(entry) {
          (@pgq.Value::Text(entry.0), self.eval(row, entry.1))
        }),
      )
    Unary("NOT", operand) =>
      match self.eval(row, operand) {
        @pgq.Value::Bool(flag) => @pgq.Value::Bool(!flag)
        _ => @pgq.Value::Nil
      }
    Unary(_, operand) =>
      match self.eval(row, operand) {
        @pgq.Value::Int(number) => @pgq.Value::Int(-number)
        @pgq.Value::Double(number) => @pgq.Value::Double(-number)
        _ => @pgq.Value::Nil
      }
    Binary("AND", left, right) =>
      match (self.eval(row, left), self.eval(row, right)) {
        (@pgq.Value::Bool(false), _) | (_, @pgq.Value::Bool(false)) =>
          @pgq.Value::Bool(false)
        (@pgq.Value::Bool(true), @pgq.Value::Bool(true)) =>
          @pgq.Value::Bool(true)
        _ => @pgq.Value::Nil
      }
    Binary("OR", left, right) =>
      match (self.eval(row, left), self.eval(row, right)) {
        (@pgq.Value::Bool(true), _) | (_, @pgq.Value::Bool(true)) =>
          @pgq.Value::Bool(true)
        (@pgq.Value::Bool(false), @pgq.Value::Bool(false)) =>
          @pgq.Value::Bool(false)
        _ => @pgq.Value::Nil
      }
    Binary("XOR", left, right) =>
      match (self.eval(row, left), self.eval(row, right)) {
        (@pgq.Value::Bool(a), @pgq.Value::Bool(b)) => @pgq.Value::Bool(a != b)
        _ => @pgq.Value::Nil
      }
    Binary(operator, left, right) =>
      self.binary(operator, self.eval(row, left), self.eval(row, right))
    IsNull(operand, negated) => {
      let is_null = self.eval(row, operand) is @pgq.Value::Nil
      @pgq.Value::Bool(if negated { !is_null } else { is_null })
    }
    Call(name, args, _) => self.call(row, name, args)
    Case(branches, fallback) => {
      for branch in branches {
        if is_true(self.eval(row, branch.0)) {
          return self.eval(row, branch.1)
        }
      }
      match fallback {
        Some(value) => self.eval(row, value)
        None => @pgq.Value::Nil
      }
    }
    ListComp(vname, src, pred, proj) => {
      let out : Array[@pgq.Value] = []
      match self.eval(row, src) {
        @pgq.Value::List(items) =>
          for item in items {
            let sub = row.put(vname, item)
            let keep = match pred {
              Some(p) => is_true(self.eval(sub, p))
              None => true
            }
            if keep {
              let val = match proj {
                Some(pe) => self.eval(sub, pe)
                None => item
              }
              out.push(val)
            }
          }
        _ => ()
      }
      @pgq.Value::List(out)
    }
    MapProj(target, entries) => {
      let base = self.eval(row, target)
      let out : Array[(@pgq.Value, @pgq.Value)] = []
      for entry in entries {
        let v = match entry.1 {
          Some(ex) => self.eval(row, ex)
          None => read_property(base, entry.0)
        }
        out.push((@pgq.Value::Text(entry.0), v))
      }
      @pgq.Value::Dict(out)
    }
    ExistsSub(parts, filter) => {
      let matched = self.match_rows([row], parts, false, filter) catch {
        _ => []
      }
      @pgq.Value::Bool(!matched.is_empty())
    }
    CountSub(parts, filter) => {
      let matched = self.match_rows([row], parts, false, filter) catch {
        _ => []
      }
      @pgq.Value::Int(matched.length().to_int64())
    }
    Reduce(acc, init, item_var, list_expr, body) => {
      let mut state = self.eval(row, init)
      match self.eval(row, list_expr) {
        @pgq.Value::List(items) =>
          for item in items {
            let sub = row.put(acc, state).put(item_var, item)
            state = self.eval(sub, body)
          }
        _ => ()
      }
      state
    }
    Star => @pgq.Value::Nil
  }
}

///|
fn Session::binary(
  _self : Session,
  operator : String,
  left : @pgq.Value,
  right : @pgq.Value,
) -> @pgq.Value {
  match operator {
    "=" =>
      if left is @pgq.Value::Nil || right is @pgq.Value::Nil {
        @pgq.Value::Nil
      } else {
        @pgq.Value::Bool(left.equals(right))
      }
    "<>" =>
      if left is @pgq.Value::Nil || right is @pgq.Value::Nil {
        @pgq.Value::Nil
      } else {
        @pgq.Value::Bool(!left.equals(right))
      }
    "<" =>
      if left is @pgq.Value::Nil || right is @pgq.Value::Nil {
        @pgq.Value::Nil
      } else {
        @pgq.Value::Bool(compare_ordered(left, right) < 0)
      }
    "<=" =>
      if left is @pgq.Value::Nil || right is @pgq.Value::Nil {
        @pgq.Value::Nil
      } else {
        @pgq.Value::Bool(compare_ordered(left, right) <= 0)
      }
    ">" =>
      if left is @pgq.Value::Nil || right is @pgq.Value::Nil {
        @pgq.Value::Nil
      } else {
        @pgq.Value::Bool(compare_ordered(left, right) > 0)
      }
    ">=" =>
      if left is @pgq.Value::Nil || right is @pgq.Value::Nil {
        @pgq.Value::Nil
      } else {
        @pgq.Value::Bool(compare_ordered(left, right) >= 0)
      }
    "IN" =>
      match right {
        @pgq.Value::List(items) =>
          @pgq.Value::Bool(items.any(fn(item) { item.equals(left) }))
        _ => @pgq.Value::Nil
      }
    "STARTS WITH" =>
      match (left, right) {
        (@pgq.Value::Text(text), @pgq.Value::Text(prefix)) =>
          @pgq.Value::Bool(text.has_prefix(prefix))
        _ => @pgq.Value::Nil
      }
    "ENDS WITH" =>
      match (left, right) {
        (@pgq.Value::Text(text), @pgq.Value::Text(suffix)) =>
          @pgq.Value::Bool(text.has_suffix(suffix))
        _ => @pgq.Value::Nil
      }
    "CONTAINS" =>
      match (left, right) {
        (@pgq.Value::Text(text), @pgq.Value::Text(part)) =>
          @pgq.Value::Bool(text.contains(part))
        _ => @pgq.Value::Nil
      }
    "=~" => @pgq.Value::Nil
    "+" =>
      match (left, right) {
        (@pgq.Value::Text(a), @pgq.Value::Text(b)) => @pgq.Value::Text(a + b)
        (@pgq.Value::Text(a), _) => @pgq.Value::Text(a + text_of(right))
        (@pgq.Value::List(a), @pgq.Value::List(b)) => @pgq.Value::List(a + b)
        _ => arith(left, right, "+")
      }
    _ => arith(left, right, operator)
  }
}

///|
fn compare_ordered(left : @pgq.Value, right : @pgq.Value) -> Int32 {
  match (left, right) {
    (@pgq.Value::Int(a), @pgq.Value::Double(b)) => a.to_double().compare(b)
    (@pgq.Value::Double(a), @pgq.Value::Int(b)) => a.compare(b.to_double())
    _ => left.compare(right)
  }
}
