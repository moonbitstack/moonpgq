// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn Session::call(
  self : Session,
  row : Row,
  name : String,
  args : Array[Expr],
) -> @pgq.Value {
  let values = args.map(fn(arg) { self.eval(row, arg) })
  let lower = name.to_lower()
  if lower == "labels" {
    return match values.get(0) {
      Some(@pgq.Value::Vertex(vertex)) =>
        @pgq.Value::List([@pgq.Value::Text(vertex.label())])
      Some(@pgq.Value::Edge(edge)) =>
        @pgq.Value::List([@pgq.Value::Text(edge.label())])
      _ => @pgq.Value::List([])
    }
  }
  if lower == "type" {
    return match values.get(0) {
      Some(@pgq.Value::Edge(edge)) => @pgq.Value::Text(edge.label())
      _ => @pgq.Value::Nil
    }
  }
  if lower == "id" {
    return match values.get(0) {
      Some(@pgq.Value::Vertex(vertex)) => vertex.id()
      Some(@pgq.Value::Edge(edge)) => edge.id()
      _ => @pgq.Value::Nil
    }
  }
  if lower == "size" || lower == "length" {
    return match values.get(0) {
      Some(@pgq.Value::List(items)) =>
        @pgq.Value::Int(items.length().to_int64())
      Some(@pgq.Value::Text(text)) => @pgq.Value::Int(text.length().to_int64())
      Some(@pgq.Value::Path(path)) =>
        @pgq.Value::Int(
          path
          .objects()
          .filter(fn(object) { object is @pgq.Value::Edge(_) })
          .length()
          .to_int64(),
        )
      Some(@pgq.Value::Dict(entries)) =>
        @pgq.Value::Int(entries.length().to_int64())
      _ => @pgq.Value::Nil
    }
  }
  if lower == "keys" {
    return match values.get(0) {
      Some(@pgq.Value::Dict(entries)) =>
        @pgq.Value::List(entries.map(fn(entry) { entry.0 }))
      Some(@pgq.Value::Vertex(vertex)) =>
        @pgq.Value::List(
          vertex.properties().map(fn(entry) { @pgq.Value::Text(entry.0) }),
        )
      Some(@pgq.Value::Edge(edge)) =>
        @pgq.Value::List(
          edge.properties().map(fn(entry) { @pgq.Value::Text(entry.0) }),
        )
      _ => @pgq.Value::Nil
    }
  }
  if lower == "nodes" {
    return match values.get(0) {
      Some(@pgq.Value::Path(path)) =>
        @pgq.Value::List(
          path.objects().filter(fn(object) { object is @pgq.Value::Vertex(_) }),
        )
      _ => @pgq.Value::Nil
    }
  }
  if lower == "relationships" {
    return match values.get(0) {
      Some(@pgq.Value::Path(path)) =>
        @pgq.Value::List(
          path.objects().filter(fn(object) { object is @pgq.Value::Edge(_) }),
        )
      _ => @pgq.Value::Nil
    }
  }
  if lower == "coalesce" {
    for value in values {
      if !(value is @pgq.Value::Nil) {
        return value
      }
    }
    return @pgq.Value::Nil
  }
  if lower == "head" {
    return match values.get(0) {
      Some(@pgq.Value::List(items)) => items.get(0).unwrap_or(@pgq.Value::Nil)
      _ => @pgq.Value::Nil
    }
  }
  if lower == "last" {
    return match values.get(0) {
      Some(@pgq.Value::List(items)) =>
        items.get(items.length() - 1).unwrap_or(@pgq.Value::Nil)
      _ => @pgq.Value::Nil
    }
  }
  if lower == "tointeger" {
    return match values.get(0) {
      Some(@pgq.Value::Int(number)) => @pgq.Value::Int(number)
      Some(@pgq.Value::Double(number)) => @pgq.Value::Int(number.to_int64())
      Some(@pgq.Value::Text(text)) => @pgq.Value::Int(parse_integer(text))
      Some(@pgq.Value::Bool(flag)) =>
        @pgq.Value::Int(if flag { 1L } else { 0L })
      _ => @pgq.Value::Nil
    }
  }
  if lower == "tofloat" {
    return match values.get(0) {
      Some(number) =>
        number_of(number)
        .map(fn(value) { @pgq.Value::Double(value) })
        .unwrap_or(@pgq.Value::Nil)
      None => @pgq.Value::Nil
    }
  }
  if lower == "tostring" {
    return match values.get(0) {
      Some(@pgq.Value::Nil) => @pgq.Value::Nil
      Some(value) => @pgq.Value::Text(text_of(value))
      None => @pgq.Value::Nil
    }
  }
  if lower == "abs" {
    return match values.get(0) {
      Some(@pgq.Value::Int(number)) =>
        @pgq.Value::Int(if number < 0L { -number } else { number })
      Some(@pgq.Value::Double(number)) =>
        @pgq.Value::Double(if number < 0.0 { -number } else { number })
      _ => @pgq.Value::Nil
    }
  }
  if lower == "round" || lower == "floor" || lower == "ceil" {
    return match values.get(0) {
      Some(number) =>
        match number_of(number) {
          Some(value) =>
            @pgq.Value::Double(
              if lower == "round" {
                round_half_up(value)
              } else if lower == "floor" {
                floor_of(value)
              } else {
                ceil_of(value)
              },
            )
          None => @pgq.Value::Nil
        }
      None => @pgq.Value::Nil
    }
  }
  if lower == "range" {
    let start = values.get(0).bind(number_of).unwrap_or(0.0)
    let stop = values.get(1).bind(number_of).unwrap_or(0.0)
    let step = values.get(2).bind(number_of).unwrap_or(1.0)
    let items : Array[@pgq.Value] = []
    if step != 0.0 {
      let mut cursor = start
      if step > 0.0 {
        while cursor <= stop {
          items.push(
            if cursor == cursor.to_int().to_double() {
              @pgq.Value::Int(cursor.to_int64())
            } else {
              @pgq.Value::Double(cursor)
            },
          )
          cursor = cursor + step
        }
      } else {
        while cursor >= stop {
          items.push(
            if cursor == cursor.to_int().to_double() {
              @pgq.Value::Int(cursor.to_int64())
            } else {
              @pgq.Value::Double(cursor)
            },
          )
          cursor = cursor + step
        }
      }
    }
    return @pgq.Value::List(items)
  }
  if lower == "exists" {
    return match values.get(0) {
      Some(@pgq.Value::Nil) => @pgq.Value::Bool(false)
      Some(_) => @pgq.Value::Bool(true)
      None => @pgq.Value::Bool(false)
    }
  }
  @pgq.Value::Nil
}

///|
fn is_aggregate(expr : Expr) -> Bool {
  match expr {
    Call(name, _, _) => {
      let lower = name.to_lower()
      lower == "count" ||
      lower == "sum" ||
      lower == "avg" ||
      lower == "min" ||
      lower == "max" ||
      lower == "collect" ||
      lower == "stdev" ||
      lower == "stdevp" ||
      lower == "percentiledisc" ||
      lower == "percentilecont"
    }
    _ => false
  }
}

///|
fn expr_has_aggregate(expr : Expr) -> Bool {
  if is_aggregate(expr) {
    return true
  }
  match expr {
    Binary(_, l, r) => expr_has_aggregate(l) || expr_has_aggregate(r)
    Unary(_, o) => expr_has_aggregate(o)
    Property(o, _) => expr_has_aggregate(o)
    Call(_, args, _) => args.any(expr_has_aggregate)
    ListLiteral(items) => items.any(expr_has_aggregate)
    _ => false
  }
}

///|
fn Session::eval_aggregate(
  self : Session,
  rows : Array[Row],
  name : String,
  args : Array[Expr],
  distinct : Bool,
) -> @pgq.Value {
  let lower = name.to_lower()
  if lower == "count" {
    match args.get(0) {
      Some(Star) | None => return @pgq.Value::Int(rows.length().to_int64())
      Some(arg) => {
        let seen : Array[@pgq.Value] = []
        let mut count = 0L
        for row in rows {
          let v = self.eval(row, arg)
          if !(v is @pgq.Value::Nil) {
            if distinct {
              if !seen.any(fn(x) { x.equals(v) }) {
                seen.push(v)
                count += 1L
              }
            } else {
              count += 1L
            }
          }
        }
        return @pgq.Value::Int(count)
      }
    }
  }
  let arg = match args.get(0) {
    Some(a) => a
    None => return @pgq.Value::Nil
  }
  let vals : Array[@pgq.Value] = []
  for row in rows {
    let v = self.eval(row, arg)
    if !(v is @pgq.Value::Nil) {
      if !distinct || !vals.any(fn(x) { x.equals(v) }) {
        vals.push(v)
      }
    }
  }
  if lower == "collect" {
    return @pgq.Value::List(vals)
  }
  if vals.is_empty() {
    return @pgq.Value::Nil
  }
  if lower == "min" || lower == "max" {
    let mut best = vals[0]
    for i = 1; i < vals.length(); i = i + 1 {
      let c = compare_ordered(vals[i], best)
      if (lower == "min" && c < 0) || (lower == "max" && c > 0) {
        best = vals[i]
      }
    }
    return best
  }
  let nums = vals.filter_map(number_of)
  if nums.is_empty() {
    return @pgq.Value::Nil
  }
  if lower == "sum" {
    let total = nums.fold(init=0.0, fn(a, b) { a + b })
    return if vals.all(fn(v) { v is @pgq.Value::Int(_) }) {
      @pgq.Value::Int(total.to_int64())
    } else {
      @pgq.Value::Double(total)
    }
  }
  let n = nums.length().to_double()
  let mean = nums.fold(init=0.0, fn(a, b) { a + b }) / n
  if lower == "avg" {
    return @pgq.Value::Double(mean)
  }
  if lower == "stdev" || lower == "stdevp" {
    let denom = if lower == "stdev" { n - 1.0 } else { n }
    if denom <= 0.0 {
      return @pgq.Value::Double(0.0)
    }
    let var_sum = nums.fold(init=0.0, fn(acc, x) {
      let d = x - mean
      acc + d * d
    })
    return @pgq.Value::Double((var_sum / denom).sqrt())
  }
  if lower == "percentiledisc" || lower == "percentilecont" {
    let p = match args.get(1) {
      Some(pe) => number_of(self.eval(rows[0], pe)).unwrap_or(0.5)
      None => 0.5
    }
    nums.sort()
    if lower == "percentiledisc" {
      let idx = (p * (n - 1.0) + 0.5).to_int()
      let clamped = if idx < 0 {
        0
      } else if idx >= nums.length() {
        nums.length() - 1
      } else {
        idx
      }
      return @pgq.Value::Double(nums[clamped])
    } else {
      let pos = p * (n - 1.0)
      let lo = pos.to_int()
      let hi = if lo + 1 < nums.length() { lo + 1 } else { lo }
      return @pgq.Value::Double(
        nums[lo] + (pos - lo.to_double()) * (nums[hi] - nums[lo]),
      )
    }
  }
  @pgq.Value::Nil
}
