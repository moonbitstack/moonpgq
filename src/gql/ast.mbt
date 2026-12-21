// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0
// Native ISO/IEC 39075 GQL AST for quantified path patterns (QPP) and SHORTEST queries.

///|
/// Path-selection mode in ISO GQL `MATCH`.
#derive(Eq)
pub(all) enum PathMode {
  /// Default walk semantics without shortest-path pruning.
  Walk
  /// Return one shortest path per endpoint pair.
  AnyShortest
  /// Return all shortest paths per endpoint pair.
  AllShortest
  /// Return up to `k` shortest paths per endpoint pair.
  ShortestK(Int32)
}

///|
/// Quantified path pattern `((src)-[rel]->(dst)){min_reps, max_reps}`.
#derive(Eq)
pub(all) struct QuantifiedPath {
  /// Source vertex variable name.
  src_var : String
  /// Destination vertex variable name.
  dst_var : String
  /// Optional edge label filter.
  edge_label : String?
  /// Minimum quantifier repetition count.
  min_reps : Int32
  /// Maximum quantifier repetition count.
  max_reps : Int32
}

///|
/// Parsed ISO GQL query envelope.
pub(all) struct GqlQuery {
  /// Requested path selection mode.
  mode : PathMode
  /// Optional quantified path pattern descriptor.
  qpp : QuantifiedPath?
  /// Original query text.
  raw : String
}

///|
fn eq_ci(a : String, b : String) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    let c1 = a[i]
    let c2 = b[i]
    let l1 = if c1 >= 'A' && c1 <= 'Z' { c1.to_int() + 32 } else { c1.to_int() }
    let l2 = if c2 >= 'A' && c2 <= 'Z' { c2.to_int() + 32 } else { c2.to_int() }
    if l1 != l2 {
      return false
    }
  }
  true
}

///|
/// Parses an ISO GQL query into a native `GqlQuery` AST detecting `PathMode` and `QPP`.
pub fn parse(text : StringView) -> GqlQuery {
  let raw = text.to_owned()
  let toks = tokenize_gql(raw)
  let mut mode = PathMode::Walk
  let mut qpp : QuantifiedPath? = None
  for i = 0; i < toks.length(); i = i + 1 {
    match toks[i] {
      Word(w) if eq_ci(w, "any") =>
        if i + 1 < toks.length() {
          match toks[i + 1] {
            Word(w2) if eq_ci(w2, "shortest") => mode = PathMode::AnyShortest
            _ => ()
          }
        }
      Word(w) if eq_ci(w, "all") =>
        if i + 1 < toks.length() {
          match toks[i + 1] {
            Word(w2) if eq_ci(w2, "shortest") => mode = PathMode::AllShortest
            _ => ()
          }
        }
      Word(w) if eq_ci(w, "shortest") =>
        if mode == PathMode::Walk {
          if i + 1 < toks.length() {
            match toks[i + 1] {
              Int(k) => mode = PathMode::ShortestK(k)
              _ => mode = PathMode::AnyShortest
            }
          }
        }
      Symbol(")") =>
        // Detect trailing `{min,max}` quantifier for QPP `((a)-[r]->(b)){m,n}`
        if i + 1 < toks.length() && toks[i + 1] is Symbol("{") {
          let mut min_r = 1
          let mut max_r = 1
          let mut j = i + 2
          if j < toks.length() {
            match toks[j] {
              Int(m) => {
                min_r = m
                max_r = m
                j += 1
              }
              _ => ()
            }
          }
          if j < toks.length() && toks[j] is Symbol(",") {
            j += 1
            if j < toks.length() {
              match toks[j] {
                Int(mx) => max_r = mx
                _ => max_r = 8
              }
            }
          }
          // Extract src_var, optional edge label, dst_var looking backward inside `(...)`.
          let mut src_v = "a"
          let mut dst_v = "b"
          let mut elabel : String? = None
          let mut p_idx = i - 1
          while p_idx >= 0 {
            match toks[p_idx] {
              Symbol(")") => break
              _ => p_idx -= 1
            }
          }
          let mut found_open = -1
          for k = i - 1; k >= 0; k = k - 1 {
            if toks[k] is Symbol("(") {
              if k - 1 >= 0 && toks[k - 1] is Symbol("(") {
                found_open = k
                break
              }
            }
          }
          if found_open >= 0 {
            let vars : Array[String] = []
            for k = found_open; k < i; k = k + 1 {
              match toks[k] {
                Symbol(":") =>
                  if k + 1 < i {
                    match toks[k + 1] {
                      Word(lbl) => elabel = Some(lbl)
                      _ => ()
                    }
                  }
                Word(w) =>
                  if k == 0 || !(toks[k - 1] is Symbol(":")) {
                    vars.push(w)
                  }
                _ => ()
              }
            }
            if vars.length() >= 1 {
              src_v = vars[0]
            }
            if vars.length() >= 2 {
              dst_v = vars[vars.length() - 1]
            }
            qpp = Some({
              src_var: src_v,
              dst_var: dst_v,
              edge_label: elabel,
              min_reps: min_r,
              max_reps: max_r,
            })
            let _ = vars
          }
        }
      Text(s) => ignore(s)
      End => break
      _ => ()
    }
  }
  { mode, qpp, raw, }
}
