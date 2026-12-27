// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Algebraic optimization strategies applied to a `Traversal` before execution.
pub(all) enum OptStrategy {
  IdentityRemoval // Member `IdentityRemoval` of `OptStrategy`.
  FilterRanking // Member `FilterRanking` of `OptStrategy`.
  IncidentToAdjacent // Member `IncidentToAdjacent` of `OptStrategy`.
  IndexLookup // Member `IndexLookup` of `OptStrategy`.
  EarlyLimit // Member `EarlyLimit` of `OptStrategy`.
}

///|
/// Removes redundant `Identity` steps from a traversal.
pub fn opt_identity_removal(steps : Array[Step]) -> Array[Step] {
  steps.filter(fn(step) {
    match step {
      Identity => false
      _ => true
    }
  })
}

///|
fn is_pure_filter(step : Step) -> Bool {
  match step {
    HasLabel(_) | HasId(_) | HasKey(_) | HasValue(_) | Has(_) | HasNot(_) =>
      true
    _ => false
  }
}

///|
fn filter_rank(step : Step) -> Int32 {
  match step {
    HasId(_) => 0
    HasLabel(_) => 1
    Has(_) => 2
    HasKey(_) => 3
    HasValue(_) => 4
    HasNot(_) => 5
    _ => 10
  }
}

///|
/// Reorders adjacent pure element filters so the most selective runs first.
pub fn opt_filter_ranking(steps : Array[Step]) -> Array[Step] {
  let out : Array[Step] = []
  let mut i = 0
  while i < steps.length() {
    if is_pure_filter(steps[i]) {
      let run : Array[Step] = []
      while i < steps.length() && is_pure_filter(steps[i]) {
        run.push(steps[i])
        i += 1
      }
      run.sort_by(fn(a, b) { filter_rank(a).compare(filter_rank(b)) })
      for s in run {
        out.push(s)
      }
    } else {
      out.push(steps[i])
      i += 1
    }
  }
  out
}

///|
/// Fuses `outE(labels).inV()` -> `out(labels)`, `inE(labels).outV()` -> `in(labels)`,
/// and `bothE(labels).otherV()` -> `both(labels)`.
pub fn opt_incident_to_adjacent(steps : Array[Step]) -> Array[Step] {
  let out : Array[Step] = []
  let mut i = 0
  while i < steps.length() {
    if i + 1 < steps.length() {
      match (steps[i], steps[i + 1]) {
        (OutEdges(labels), InVertex) => {
          out.push(Out(labels))
          i += 2
          continue
        }
        (InEdges(labels), OutVertex) => {
          out.push(In(labels))
          i += 2
          continue
        }
        (BothEdges(labels), OtherVertex) => {
          out.push(Both(labels))
          i += 2
          continue
        }
        _ => ()
      }
    }
    out.push(steps[i])
    i += 1
  }
  out
}

///|
/// Rewrites `V().hasId(ids)` into a direct `V(ids)` index lookup.
pub fn opt_index_lookup(steps : Array[Step]) -> Array[Step] {
  let out : Array[Step] = []
  let mut i = 0
  while i < steps.length() {
    if i + 1 < steps.length() {
      match (steps[i], steps[i + 1]) {
        (Vertices(cur), HasId(ids)) if cur.is_empty() => {
          out.push(Vertices(ids))
          i += 2
          continue
        }
        (Edges(cur), HasId(ids)) if cur.is_empty() => {
          out.push(Edges(ids))
          i += 2
          continue
        }
        _ => ()
      }
    }
    out.push(steps[i])
    i += 1
  }
  out
}

///|
/// Collapses consecutive global `Limit(a).Limit(b)` into `Limit(min(a, b))`.
pub fn opt_early_limit(steps : Array[Step]) -> Array[Step] {
  let out : Array[Step] = []
  for s in steps {
    match (out.last(), s) {
      (Some(Limit(a, Scope::Global)), Limit(b, Scope::Global)) => {
        let _ = out.pop()
        out.push(Limit(if a < b { a } else { b }, Scope::Global))
      }
      _ => out.push(s)
    }
  }
  out
}

///|
/// Runs all traversal rewrite optimization strategies in order.
pub fn optimize(traversal : Traversal) -> Traversal {
  let mut steps = traversal.steps
  steps = opt_identity_removal(steps)
  steps = opt_index_lookup(steps)
  steps = opt_incident_to_adjacent(steps)
  steps = opt_filter_ranking(steps)
  steps = opt_early_limit(steps)
  { steps, }
}
