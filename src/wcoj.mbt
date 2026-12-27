// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Sorted adjacency cursor for worst-case optimal join (Leapfrog Triejoin).
pub struct TrieIter {
  items : Array[Int32]
  mut pos : Int32
}

///|
/// Method `from_sorted` on `TrieIter`.
pub fn TrieIter::from_sorted(items : Array[Int32]) -> TrieIter {
  { items, pos: 0, }
}

///|
/// Method `from_unsorted` on `TrieIter`.
pub fn TrieIter::from_unsorted(items : Array[Int32]) -> TrieIter {
  let copy = items.copy()
  copy.sort()
  let dedup : Array[Int32] = []
  for x in copy {
    if dedup.is_empty() || dedup[dedup.length() - 1] != x {
      dedup.push(x)
    }
  }
  { items: dedup, pos: 0, }
}

///|
/// Method `at_end` on `TrieIter`.
pub fn TrieIter::at_end(self : TrieIter) -> Bool {
  self.pos >= self.items.length()
}

///|
/// Method `key` on `TrieIter`.
pub fn TrieIter::key(self : TrieIter) -> Int32 {
  self.items[self.pos]
}

///|
/// Method `next` on `TrieIter`.
pub fn TrieIter::next(self : TrieIter) -> Unit {
  if self.pos < self.items.length() {
    self.pos += 1
  }
}

///|
/// Galloping binary search advancing `pos` to the first element `>= target`.
pub fn TrieIter::seek(self : TrieIter, target : Int32) -> Unit {
  let n = self.items.length()
  if self.pos >= n || self.items[self.pos] >= target {
    return
  }
  let mut lo = self.pos
  let mut step = 1
  while lo + step < n && self.items[lo + step] < target {
    lo += step
    step = step * 2
  }
  let mut hi = if lo + step < n { lo + step } else { n }
  lo += 1
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if self.items[mid] < target {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  self.pos = lo
}

///|
/// Multi-way Leapfrog Join intersecting an arbitrary number of sorted integer arrays.
pub struct LeapfrogJoin {
  iters : Array[TrieIter]
  mut p : Int32
  mut at_end : Bool
  mut steps : Int64
}

///|
/// Method `new` on `LeapfrogJoin`.
pub fn LeapfrogJoin::new(iters : Array[TrieIter]) -> LeapfrogJoin {
  if iters.is_empty() {
    return { iters, p: 0, at_end: true, steps: 0L, }
  }
  for it in iters {
    if it.at_end() {
      return { iters, p: 0, at_end: true, steps: 0L, }
    }
  }
  iters.sort_by(fn(a, b) { a.key().compare(b.key()) })
  let join : LeapfrogJoin = { iters, p: 0, at_end: false, steps: 0L, }
  join.search()
  join
}

///|
fn LeapfrogJoin::search(self : LeapfrogJoin) -> Unit {
  let k = self.iters.length()
  if k == 0 || self.at_end {
    self.at_end = true
    return
  }
  let prev = if self.p == 0 { k - 1 } else { self.p - 1 }
  let mut max_key = self.iters[prev].key()
  while true {
    self.steps += 1L
    let cur = self.iters[self.p]
    let x = cur.key()
    if x == max_key {
      return
    }
    cur.seek(max_key)
    if cur.at_end() {
      self.at_end = true
      return
    }
    max_key = cur.key()
    self.p = (self.p + 1) % k
  }
}

///|
/// Method `done` on `LeapfrogJoin`.
pub fn LeapfrogJoin::done(self : LeapfrogJoin) -> Bool {
  self.at_end
}

///|
/// Method `key` on `LeapfrogJoin`.
pub fn LeapfrogJoin::key(self : LeapfrogJoin) -> Int32 {
  self.iters[self.p].key()
}

///|
/// Method `steps` on `LeapfrogJoin`.
pub fn LeapfrogJoin::steps(self : LeapfrogJoin) -> Int64 {
  self.steps
}

///|
/// Method `next` on `LeapfrogJoin`.
pub fn LeapfrogJoin::next(self : LeapfrogJoin) -> Unit {
  if self.at_end {
    return
  }
  let k = self.iters.length()
  self.iters[self.p].next()
  if self.iters[self.p].at_end() {
    self.at_end = true
    return
  }
  self.p = (self.p + 1) % k
  self.search()
}

///|
/// Intersects multiple sorted integer arrays using Leapfrog Triejoin.
pub fn leapfrog_intersect(
  lists : Array[Array[Int32]],
  budget~ : Budget = Budget::new(),
) -> Array[Int32] raise Refused {
  let iters = lists.map(fn(xs) { TrieIter::from_unsorted(xs) })
  let join = LeapfrogJoin::new(iters)
  let out : Array[Int32] = []
  while !join.done() {
    budget.tick()
    out.push(join.key())
    budget.check_rows(out.length().to_int64())
    join.next()
  }
  out
}

///|
/// Detects whether an edge pattern list `(src_var, dst_var)` contains a cycle of length `>= 3`.
pub fn has_triangle_cycle(edges : Array[(String, String)]) -> Bool {
  let adj : Map[String, Array[String]] = Map([])
  for e in edges {
    let (u, v) = e
    if u == v {
      continue
    }
    let nu = match adj.get(u) {
      Some(xs) => xs
      None => {
        let fresh : Array[String] = []
        adj[u] = fresh
        fresh
      }
    }
    if !nu.contains(v) {
      nu.push(v)
    }
    let nv = match adj.get(v) {
      Some(xs) => xs
      None => {
        let fresh : Array[String] = []
        adj[v] = fresh
        fresh
      }
    }
    if !nv.contains(u) {
      nv.push(u)
    }
  }
  let mut found = false
  adj.each(fn(u, nu) {
    if found {
      return
    }
    for i = 0; i < nu.length(); i = i + 1 {
      let v = nu[i]
      if v <= u {
        continue
      }
      for j = i + 1; j < nu.length(); j = j + 1 {
        let w = nu[j]
        if w <= v {
          continue
        }
        match adj.get(v) {
          Some(nv) => if nv.contains(w) { found = true }
          None => ()
        }
      }
    }
  })
  found
}

///|
/// Enumerates all directed triangles `(a, b, c)` (`a -> b -> c -> a`) in a graph via WCOJ.
pub fn leapfrog_triangles(
  graph : &Graph,
  edge_label~ : String = "",
  budget~ : Budget = Budget::new(),
) -> Array[(Value, Value, Value)] raise Refused {
  let ids : Array[Value] = []
  let key_to_idx : Map[String, Int32] = Map([])
  graph
  .vertices()
  .each(fn(v) {
    let k = v.id().key()
    if !key_to_idx.contains(k) {
      key_to_idx[k] = ids.length()
      ids.push(v.id())
    }
  })
  let n = ids.length()
  let out_adj : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let in_adj : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  graph
  .edges()
  .each(fn(e) {
    if edge_label != "" && e.label() != edge_label {
      return
    }
    match (key_to_idx.get(e.out_id().key()), key_to_idx.get(e.in_id().key())) {
      (Some(u), Some(v)) => {
        out_adj[u].push(v)
        in_adj[v].push(u)
      }
      _ => ()
    }
  })
  for i = 0; i < n; i = i + 1 {
    out_adj[i].sort()
    in_adj[i].sort()
  }
  let res : Array[(Value, Value, Value)] = []
  for a = 0; a < n; a = a + 1 {
    let oa = out_adj[a]
    let ia = in_adj[a]
    if oa.is_empty() || ia.is_empty() {
      continue
    }
    for b in oa {
      if b == a {
        continue
      }
      budget.tick()
      let join = LeapfrogJoin::new([
        TrieIter::from_unsorted(out_adj[b]),
        TrieIter::from_unsorted(ia),
      ])
      while !join.done() {
        let c = join.key()
        budget.tick()
        if c != a && c != b {
          res.push((ids[a], ids[b], ids[c]))
          budget.check_rows(res.length().to_int64())
        }
        join.next()
      }
    }
  }
  res
}
