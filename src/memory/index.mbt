// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Comparable wrapper around `@pgq.Value` for ordered `@moonstl/map.FlatMap` indexes.
priv struct OrdKey {
  val : @pgq.Value
}

///|
impl Eq for OrdKey with fn equal(self, other) {
  self.val.equals(other.val)
}

///|
impl Compare for OrdKey with fn compare(self, other) {
  self.val.compare(other.val)
}

///|
/// Hash and ordered secondary indexes over vertex slots in a `Store`.
struct Indexes {
  by_label : Map[String, Array[Int32]]
  by_prop : Map[String, Array[Int32]]
  range_idx : Map[String, @smap.FlatMap[OrdKey, Array[Int32]]]
}

///|
fn Indexes::new() -> Indexes {
  { by_label: Map([]), by_prop: Map([]), range_idx: Map([]), }
}

///|
fn Indexes::clear(self : Indexes) -> Unit {
  self.by_label.clear()
  self.by_prop.clear()
  self.range_idx.clear()
}

///|
fn prop_hash_key(key : String, val : @pgq.Value) -> String {
  key + "\u0000" + id_key(val)
}

///|
fn push_unique(arr : Array[Int32], slot : Int32) -> Unit {
  if !arr.contains(slot) {
    arr.push(slot)
  }
}

///|
fn remove_slot(arr : Array[Int32], slot : Int32) -> Unit {
  let mut i = 0
  while i < arr.length() {
    if arr[i] == slot {
      let _ = arr.remove(i)
      return
    }
    i += 1
  }
}

///|
fn Indexes::add_label(self : Indexes, label : String, slot : Int32) -> Unit {
  match self.by_label.get(label) {
    Some(arr) => push_unique(arr, slot)
    None => self.by_label[label] = [slot]
  }
}

///|
fn Indexes::remove_label(self : Indexes, label : String, slot : Int32) -> Unit {
  match self.by_label.get(label) {
    Some(arr) => {
      remove_slot(arr, slot)
      if arr.is_empty() {
        self.by_label.remove(label)
      }
    }
    None => ()
  }
}

///|
fn Indexes::add_prop(
  self : Indexes,
  key : String,
  val : @pgq.Value,
  slot : Int32,
) -> Unit {
  let hk = prop_hash_key(key, val)
  match self.by_prop.get(hk) {
    Some(arr) => push_unique(arr, slot)
    None => self.by_prop[hk] = [slot]
  }
  let ok : OrdKey = { val, }
  let fm = match self.range_idx.get(key) {
    Some(existing) => existing
    None => {
      let fresh : @smap.FlatMap[OrdKey, Array[Int32]] = @smap.FlatMap::new()
      self.range_idx[key] = fresh
      fresh
    }
  }
  match fm.get(ok) {
    Some(arr) => push_unique(arr, slot)
    None => fm[ok] = [slot]
  }
}

///|
fn Indexes::remove_prop(
  self : Indexes,
  key : String,
  val : @pgq.Value,
  slot : Int32,
) -> Unit {
  let hk = prop_hash_key(key, val)
  match self.by_prop.get(hk) {
    Some(arr) => {
      remove_slot(arr, slot)
      if arr.is_empty() {
        self.by_prop.remove(hk)
      }
    }
    None => ()
  }
  match self.range_idx.get(key) {
    Some(fm) => {
      let ok : OrdKey = { val, }
      match fm.get(ok) {
        Some(arr) => {
          remove_slot(arr, slot)
          if arr.is_empty() {
            let _ = fm.remove(ok)
          }
        }
        None => ()
      }
    }
    None => ()
  }
}

///|
fn Indexes::replace_props(
  self : Indexes,
  slot : Int32,
  old_props : Array[(String, Array[@pgq.Value])],
  new_props : Array[(String, Array[@pgq.Value])],
) -> Unit {
  for entry in old_props {
    for v in entry.1 {
      self.remove_prop(entry.0, v, slot)
    }
  }
  for entry in new_props {
    for v in entry.1 {
      self.add_prop(entry.0, v, slot)
    }
  }
}

///|
fn Indexes::slots_for_label(self : Indexes, label : String) -> Array[Int32] {
  match self.by_label.get(label) {
    Some(arr) => arr.copy()
    None => []
  }
}

///|
fn Indexes::slots_for_prop(
  self : Indexes,
  key : String,
  val : @pgq.Value,
) -> Array[Int32] {
  match self.by_prop.get(prop_hash_key(key, val)) {
    Some(arr) => arr.copy()
    None => []
  }
}

///|
fn Indexes::slots_in_range(
  self : Indexes,
  key : String,
  lo : @pgq.Value,
  hi : @pgq.Value,
) -> Array[Int32] {
  let out : Array[Int32] = []
  match self.range_idx.get(key) {
    Some(fm) => {
      let start : OrdKey = { val: lo, }
      let end : OrdKey = { val: hi, }
      fm
      .range(start~, end~)
      .each(fn(entry) {
        for slot in entry.1 {
          push_unique(out, slot)
        }
      })
    }
    None => ()
  }
  out
}

///|
/// Enumerates vertices whose property `key` falls in the inclusive range `[lo, hi]`.
pub fn Store::vertices_in_range(
  self : Store,
  key : String,
  lo : @pgq.Value,
  hi : @pgq.Value,
) -> Iter[@pgq.Vertex] {
  let out : Array[@pgq.Vertex] = []
  for slot in self.indexes.slots_in_range(key, lo, hi) {
    match self.vertices.get(slot) {
      Some(Some(record)) => out.push(self.element_of_vertex(record))
      _ => ()
    }
  }
  out.iter()
}
