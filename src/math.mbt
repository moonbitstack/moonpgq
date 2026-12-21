// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0
// Evaluators for Gremlin `math()` and `sack()` steps.

///|
fn step_math(
  ctx : Ctx,
  input : Array[Traverser],
  expr : String,
  bys : Array[By],
) -> Array[Traverser] raise Refused {
  let out : Array[Traverser] = []
  for traverser in input {
    let vars : Array[(String, Double)] = []
    let cur = match bys.get(0) {
      Some(by) => read_by(ctx, by, traverser.value)
      None => traverser.value
    }
    match cur.as_double() {
      Some(v) => vars.push(("_", v))
      None => ()
    }
    for lb in traverser.labels {
      match lb.2.as_double() {
        Some(v) => vars.push((lb.0, v))
        None => ()
      }
    }
    let val = eval_arith_expr(expr, vars)
    out.push(advance(traverser, Value::Double(val)))
  }
  out
}

///|
fn skip_math_ws(expr : String, pos : Ref[Int32]) -> Unit {
  while pos.val < expr.length() {
    let c = expr[pos.val]
    if c == ' ' || c == '\t' || c == '\n' {
      pos.val += 1
    } else {
      break
    }
  }
}

///|
fn parse_math_add(
  expr : String,
  pos : Ref[Int32],
  vars : Array[(String, Double)],
) -> Double {
  let mut left = parse_math_mul(expr, pos, vars)
  while true {
    skip_math_ws(expr, pos)
    if pos.val < expr.length() && expr[pos.val] == '+' {
      pos.val += 1
      left = left + parse_math_mul(expr, pos, vars)
    } else if pos.val < expr.length() && expr[pos.val] == '-' {
      pos.val += 1
      left = left - parse_math_mul(expr, pos, vars)
    } else {
      break
    }
  }
  left
}

///|
fn parse_math_mul(
  expr : String,
  pos : Ref[Int32],
  vars : Array[(String, Double)],
) -> Double {
  let mut left = parse_math_unary(expr, pos, vars)
  while true {
    skip_math_ws(expr, pos)
    if pos.val < expr.length() && expr[pos.val] == '*' {
      pos.val += 1
      left = left * parse_math_unary(expr, pos, vars)
    } else if pos.val < expr.length() && expr[pos.val] == '/' {
      pos.val += 1
      let r = parse_math_unary(expr, pos, vars)
      left = if r == 0.0 { 0.0 } else { left / r }
    } else if pos.val < expr.length() && expr[pos.val] == '%' {
      pos.val += 1
      let r = parse_math_unary(expr, pos, vars)
      left = if r == 0.0 { 0.0 } else { left % r }
    } else {
      break
    }
  }
  left
}

///|
fn parse_math_unary(
  expr : String,
  pos : Ref[Int32],
  vars : Array[(String, Double)],
) -> Double {
  skip_math_ws(expr, pos)
  if pos.val < expr.length() && expr[pos.val] == '-' {
    pos.val += 1
    return -parse_math_unary(expr, pos, vars)
  }
  if pos.val < expr.length() && expr[pos.val] == '+' {
    pos.val += 1
    return parse_math_unary(expr, pos, vars)
  }
  parse_math_atom(expr, pos, vars)
}

///|
fn parse_math_atom(
  expr : String,
  pos : Ref[Int32],
  vars : Array[(String, Double)],
) -> Double {
  skip_math_ws(expr, pos)
  if pos.val >= expr.length() {
    return 0.0
  }
  let ch = expr[pos.val]
  if ch == '(' {
    pos.val += 1
    let v = parse_math_add(expr, pos, vars)
    skip_math_ws(expr, pos)
    if pos.val < expr.length() && expr[pos.val] == ')' {
      pos.val += 1
    }
    return v
  }
  if (ch >= '0' && ch <= '9') || ch == '.' {
    let start = pos.val
    while pos.val < expr.length() {
      let c = expr[pos.val]
      if (c >= '0' && c <= '9') || c == '.' {
        pos.val += 1
      } else {
        break
      }
    }
    return parse_num_simple(expr.exact_view(start~, end=pos.val).to_owned())
  }
  if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_' {
    let start = pos.val
    while pos.val < expr.length() {
      let c = expr[pos.val]
      if (c >= 'a' && c <= 'z') ||
        (c >= 'A' && c <= 'Z') ||
        (c >= '0' && c <= '9') ||
        c == '_' {
        pos.val += 1
      } else {
        break
      }
    }
    let name = expr.exact_view(start~, end=pos.val).to_owned()
    for entry in vars {
      if entry.0 == name {
        return entry.1
      }
    }
    return 0.0
  }
  0.0
}

///|
fn eval_arith_expr(expr : String, vars : Array[(String, Double)]) -> Double {
  let pos : Ref[Int32] = { val: 0, }
  parse_math_add(expr, pos, vars)
}

///|
fn parse_num_simple(s : String) -> Double {
  let mut int_part = 0.0
  let mut frac_part = 0.0
  let mut frac_div = 1.0
  let mut in_frac = false
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i]
    if c == '.' {
      in_frac = true
    } else if c >= '0' && c <= '9' {
      let d = (c.to_int() - '0'.to_int()).to_double()
      if in_frac {
        frac_div *= 10.0
        frac_part += d / frac_div
      } else {
        int_part = int_part * 10.0 + d
      }
    }
  }
  int_part + frac_part
}

///|
fn step_sack(
  ctx : Ctx,
  input : Array[Traverser],
  op : String?,
) -> Array[Traverser] {
  match op {
    None => input.map(fn(t) { advance(t, ctx.sack) })
    Some(name) => {
      for t in input {
        let a = ctx.sack.as_double().unwrap_or(0.0)
        let b = t.value.as_double().unwrap_or(0.0)
        ctx.sack = match name {
          "sum" => Value::Double(a + b)
          "mult" => Value::Double(a * b)
          "min" => Value::Double(if a < b { a } else { b })
          "max" => Value::Double(if a > b { a } else { b })
          "assign" => t.value
          _ => ctx.sack
        }
      }
      input
    }
  }
}
