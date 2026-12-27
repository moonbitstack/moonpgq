// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Runs a query and returns its table.
pub fn run(
  graph : &@pgq.Graph,
  text : StringView,
  parameters~ : Array[(String, @pgq.Value)] = [],
) -> Table raise @pgq.Refused {
  let query = parse(text)
  execute(graph, query, parameters~)
}

///|
/// Runs a query with explicit resource `Limits`.
pub fn run_with_limits(
  graph : &@pgq.Graph,
  text : StringView,
  limits : @pgq.Limits,
  parameters~ : Array[(String, @pgq.Value)] = [],
) -> Table raise @pgq.Refused {
  let query = parse(text)
  execute_full(graph, query, None, limits, parameters~)
}

///|
/// Runs a query with an injected external vector/KNN index for `ext_knn(n, "idx", $q, k)`.
pub fn[I : @pgq.ExternalIndex] run_with_index(
  graph : &@pgq.Graph,
  text : StringView,
  index : I,
  parameters~ : Array[(String, @pgq.Value)] = [],
) -> Table raise @pgq.Refused {
  let query = parse(text)
  execute_full(graph, query, Some(index), @pgq.Limits::default(), parameters~)
}

///|
/// Runs an already parsed query.
pub fn execute(
  graph : &@pgq.Graph,
  query : Query,
  parameters~ : Array[(String, @pgq.Value)] = [],
) -> Table raise @pgq.Refused {
  execute_full(graph, query, None, @pgq.Limits::default(), parameters~)
}

///|
fn execute_full(
  graph : &@pgq.Graph,
  query : Query,
  ext_index : &@pgq.ExternalIndex?,
  limits : @pgq.Limits,
  parameters~ : Array[(String, @pgq.Value)] = [],
) -> Table raise @pgq.Refused {
  let session : Session = {
    graph,
    parameters,
    ext_index,
    budget: @pgq.Budget::new(limits~),
  }
  let (_, table) = eval_clauses(session, [Row::new()], query.clauses)
  table
}

///|
fn eval_clauses(
  session : Session,
  init_rows : Array[Row],
  clauses : Array[Clause],
) -> (Array[Row], Table) raise @pgq.Refused {
  let mut rows : Array[Row] = init_rows
  let mut table : Table = { columns: [], rows: [], }
  for clause in clauses {
    match clause {
      Match(parts, optional, filter) =>
        rows = match_clause(session, rows, parts, optional, filter)
      Where(expr) =>
        rows = rows.filter(fn(row) { is_true(session.eval(row, expr)) })
      Unwind(source, name) => {
        let next : Array[Row] = []
        for row in rows {
          match session.eval(row, source) {
            @pgq.Value::List(items) =>
              for item in items {
                next.push(row.put(name, item))
              }
            @pgq.Value::Nil => ()
            other => next.push(row.put(name, other))
          }
        }
        rows = next
      }
      With(items, distinct, sort, skip, limit, filter) => {
        let projected = project(session, rows, items, distinct)
        let ordered = sort_rows(session, projected, sort)
        let sliced = slice_rows(session, ordered, skip, limit)
        let kept : Array[Row] = []
        for entry in sliced {
          match filter {
            Some(expr) =>
              if is_true(session.eval(entry.0, expr)) {
                kept.push(entry.0)
              }
            None => kept.push(entry.0)
          }
        }
        rows = kept
      }
      Return(items, distinct, sort, skip, limit) => {
        let projected = project(session, rows, items, distinct)
        let ordered = sort_rows(session, projected, sort)
        let sliced = slice_rows(session, ordered, skip, limit)
        let columns = if items.any(fn(item) { item.expr is Star }) {
          match sliced.get(0) {
            Some(entry) => entry.0.bindings.map(fn(binding) { binding.0 })
            None => []
          }
        } else {
          items.map(fn(item) { item.name })
        }
        table = {
          columns,
          rows: sliced.map(fn(entry) {
            entry.0.bindings.map(fn(binding) { binding.1 })
          }),
        }
        rows = sliced.map(fn(entry) { entry.0 })
      }
      Create(parts) => rows = create_rows(session, rows, parts)
      Merge(parts) => rows = apply_merge(session, rows, parts, [], [])
      MergeExt(parts, on_create, on_match) =>
        rows = apply_merge(session, rows, parts, on_create, on_match)
      CallSub(inner) => {
        session.budget.enter_subquery()
        let next : Array[Row] = []
        for row in rows {
          let (sub_rows, _) = eval_clauses(session, [row], inner)
          for sr in sub_rows {
            let mut merged = row
            for b in sr.bindings {
              merged = merged.put(b.0, b.1)
            }
            next.push(merged)
          }
        }
        session.budget.leave_subquery()
        rows = next
      }
      Set(items) => apply_set_items(session, rows, items)
      Delete(exprs, detach) => apply_delete(session, rows, exprs, detach)
      Remove(items) => apply_remove(session, rows, items)
      Foreach(var_name, list_expr, body) =>
        apply_foreach(session, rows, var_name, list_expr, body)
      Union(rhs, all) => {
        let (_, right_tbl) = eval_clauses(session, [Row::new()], rhs)
        let merged_rows : Array[Array[@pgq.Value]] = []
        for r in table.rows {
          merged_rows.push(r)
        }
        for r in right_tbl.rows {
          if all ||
            !merged_rows.any(fn(existing) { row_values_equal(existing, r) }) {
            merged_rows.push(r)
          }
        }
        table = {
          columns: if table.columns.is_empty() {
            right_tbl.columns
          } else {
            table.columns
          },
          rows: merged_rows,
        }
      }
    }
  }
  (rows, table)
}

///|
fn row_values_equal(a : Array[@pgq.Value], b : Array[@pgq.Value]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if !a[i].equals(b[i]) {
      return false
    }
  }
  true
}

///|
fn any_aggregate(items : Array[Item]) -> Bool {
  items.any(fn(item) { expr_has_aggregate(item.expr) })
}

///|
fn eval_item_agg(
  session : Session,
  rows : Array[Row],
  expr : Expr,
) -> @pgq.Value {
  match expr {
    Call(name, args, distinct) if is_aggregate(expr) =>
      session.eval_aggregate(rows, name, args, distinct)
    _ =>
      if rows.is_empty() {
        @pgq.Value::Nil
      } else {
        session.eval(rows[0], expr)
      }
  }
}

///|
fn project(
  session : Session,
  rows : Array[Row],
  items : Array[Item],
  distinct : Bool,
) -> Array[(Row, Row)] {
  let out : Array[(Row, Row)] = []
  if any_aggregate(items) {
    let keys : Array[@pgq.Value] = []
    let groups : Array[Array[Row]] = []
    for row in rows {
      let key : Array[@pgq.Value] = []
      for item in items {
        if !is_aggregate(item.expr) {
          key.push(session.eval(row, item.expr))
        }
      }
      match find_group(keys, key) {
        Some(index) => groups[index].push(row)
        None => {
          keys.push(@pgq.Value::List(key))
          groups.push([row])
        }
      }
    }
    if rows.is_empty() && keys.is_empty() {
      let projected = Row::new()
      for item in items {
        projected.bindings.push(
          (item.name, eval_item_agg(session, [], item.expr)),
        )
      }
      out.push((projected, Row::new()))
      return out
    }
    for index in 0..<groups.length() {
      let members = groups[index]
      let source = if members.length() > 0 { members[0] } else { Row::new() }
      let projected = Row::new()
      for item in items {
        projected.bindings.push(
          (item.name, eval_item_agg(session, members, item.expr)),
        )
      }
      out.push((projected, source))
    }
    return if distinct { distinct_entries(out) } else { out }
  }
  for row in rows {
    let projected = Row::new()
    for item in items {
      if item.expr is Star {
        for entry in row.bindings {
          projected.bindings.push(entry)
        }
      } else {
        projected.bindings.push((item.name, session.eval(row, item.expr)))
      }
    }
    out.push((projected, row))
  }
  if distinct {
    distinct_entries(out)
  } else {
    out
  }
}

///|
fn find_group(keys : Array[@pgq.Value], key : Array[@pgq.Value]) -> Int32? {
  let wrapped = @pgq.Value::List(key)
  for index in 0..<keys.length() {
    if keys[index].equals(wrapped) {
      return Some(index)
    }
  }
  None
}

///|
fn distinct_entries(entries : Array[(Row, Row)]) -> Array[(Row, Row)] {
  let seen : Array[@pgq.Value] = []
  let out : Array[(Row, Row)] = []
  for entry in entries {
    let key = @pgq.Value::List(entry.0.bindings.map(fn(binding) { binding.1 }))
    if !seen.any(fn(other) { other.equals(key) }) {
      seen.push(key)
      out.push(entry)
    }
  }
  out
}

///|
fn sort_rows(
  session : Session,
  entries : Array[(Row, Row)],
  sort : Array[SortItem],
) -> Array[(Row, Row)] {
  if sort.is_empty() {
    return entries
  }
  let out = entries.copy()
  out.sort_by(fn(left, right) {
    for item in sort {
      let lv = session.eval(merged_row(left), item.expr)
      let rv = session.eval(merged_row(right), item.expr)
      let order = order_of(lv, rv)
      if order != 0 {
        return if item.descending { -order } else { order }
      }
    }
    0
  })
  out
}

///|
fn merged_row(entry : (Row, Row)) -> Row {
  let mut merged = entry.0
  for binding in entry.1.bindings {
    if !merged.has(binding.0) {
      merged = merged.put(binding.0, binding.1)
    }
  }
  merged
}

///|
fn order_of(left : @pgq.Value, right : @pgq.Value) -> Int32 {
  let ln = left is @pgq.Value::Nil
  let rn = right is @pgq.Value::Nil
  if ln && rn {
    return 0
  }
  if ln {
    return 1
  }
  if rn {
    return -1
  }
  compare_ordered(left, right)
}

///|
fn slice_rows(
  session : Session,
  entries : Array[(Row, Row)],
  skip : Expr?,
  limit : Expr?,
) -> Array[(Row, Row)] {
  let start = match skip {
    Some(expr) =>
      match number_of(session.eval(Row::new(), expr)) {
        Some(v) => v.to_int()
        None => 0
      }
    None => 0
  }
  let count = match limit {
    Some(expr) =>
      match number_of(session.eval(Row::new(), expr)) {
        Some(v) => v.to_int()
        None => entries.length()
      }
    None => entries.length()
  }
  let out : Array[(Row, Row)] = []
  let mut i = start
  let end = start + count
  while i < end && i < entries.length() {
    if i >= 0 {
      out.push(entries[i])
    }
    i += 1
  }
  out
}
