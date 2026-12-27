// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Resource ceilings enforced live inside traversal, path-expansion, and join loops.
#derive(Eq)
pub(all) struct Limits {
  max_steps : Int64 // Member `max_steps` of `Limits`.
  max_rows : Int64 // Member `max_rows` of `Limits`.
  max_hops : Int32 // Member `max_hops` of `Limits`.
  max_traversers : Int64 // Member `max_traversers` of `Limits`.
  max_subquery_depth : Int32 // Member `max_subquery_depth` of `Limits`.
}

///|
/// Method `default` on `Limits`.
pub fn Limits::default() -> Limits {
  {
    max_steps: 1000000L,
    max_rows: 100000L,
    max_hops: 32,
    max_traversers: 200000L,
    max_subquery_depth: 16,
  }
}

///|
/// Method `new` on `Limits`.
pub fn Limits::new(
  max_steps~ : Int64 = 1000000L,
  max_rows~ : Int64 = 100000L,
  max_hops~ : Int32 = 32,
  max_traversers~ : Int64 = 200000L,
  max_subquery_depth~ : Int32 = 16,
) -> Limits {
  { max_steps, max_rows, max_hops, max_traversers, max_subquery_depth, }
}

///|
/// Method `resolve` on `Limits`.
pub fn Limits::resolve(
  base~ : Limits = Limits::default(),
  max_steps? : Int64,
  max_rows? : Int64,
  max_hops? : Int32,
  max_traversers? : Int64,
  max_subquery_depth? : Int32,
  wins~ : @moonknob.Wins = @moonknob.Wins::Extra,
) -> Limits {
  let merge = @moonknob.Merge::new(wins)
  {
    max_steps: merge.pick("max_steps", base.max_steps, max_steps),
    max_rows: merge.pick("max_rows", base.max_rows, max_rows),
    max_hops: merge.pick("max_hops", base.max_hops, max_hops),
    max_traversers: merge.pick(
      "max_traversers",
      base.max_traversers,
      max_traversers,
    ),
    max_subquery_depth: merge.pick(
      "max_subquery_depth",
      base.max_subquery_depth,
      max_subquery_depth,
    ),
  }
}

///|
pub impl @moonknob.Mergeable for Limits with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  let key = fn(name : String) { @moonknob.Merge::scoped_name(prefix, name) }
  {
    max_steps: merge.pick(
      key("max_steps"),
      self.max_steps,
      Some(other.max_steps),
    ),
    max_rows: merge.pick(key("max_rows"), self.max_rows, Some(other.max_rows)),
    max_hops: merge.pick(key("max_hops"), self.max_hops, Some(other.max_hops)),
    max_traversers: merge.pick(
      key("max_traversers"),
      self.max_traversers,
      Some(other.max_traversers),
    ),
    max_subquery_depth: merge.pick(
      key("max_subquery_depth"),
      self.max_subquery_depth,
      Some(other.max_subquery_depth),
    ),
  }
}

///|
/// Three-tier query execution configuration resolved via `Preset < Config < Flat`.
#derive(Eq)
pub(all) struct PgqConfig {
  limits : Limits // Member `limits` of `PgqConfig`.
  optimize : Bool // Member `optimize` of `PgqConfig`.
  bulk : Bool // Member `bulk` of `PgqConfig`.
  wcoj : Bool // Member `wcoj` of `PgqConfig`.
}

///|
/// Method `default` on `PgqConfig`.
pub fn PgqConfig::default() -> PgqConfig {
  { limits: Limits::default(), optimize: true, bulk: true, wcoj: true, }
}

///|
/// Method `resolve` on `PgqConfig`.
pub fn PgqConfig::resolve(
  config~ : PgqConfig = PgqConfig::default(),
  limits? : Limits,
  optimize? : Bool,
  bulk? : Bool,
  wcoj? : Bool,
  wins~ : @moonknob.Wins = @moonknob.Wins::Extra,
) -> PgqConfig {
  let merge = @moonknob.Merge::new(wins)
  let lim = match limits {
    Some(l) => merge.combine(config.limits, l, prefix="limits")
    None => config.limits
  }
  {
    limits: lim,
    optimize: merge.pick("optimize", config.optimize, optimize),
    bulk: merge.pick("bulk", config.bulk, bulk),
    wcoj: merge.pick("wcoj", config.wcoj, wcoj),
  }
}

///|
pub impl @moonknob.Mergeable for PgqConfig with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  let key = fn(name : String) { @moonknob.Merge::scoped_name(prefix, name) }
  {
    limits: merge.combine(self.limits, other.limits, prefix=key("limits")),
    optimize: merge.pick(key("optimize"), self.optimize, Some(other.optimize)),
    bulk: merge.pick(key("bulk"), self.bulk, Some(other.bulk)),
    wcoj: merge.pick(key("wcoj"), self.wcoj, Some(other.wcoj)),
  }
}

///|
/// Mutable runtime counter that guards query loops against runaway expansion.
pub struct Budget {
  limits : Limits
  mut steps : Int64
  mut rows : Int64
  mut depth : Int32
}

///|
/// Method `new` on `Budget`.
pub fn Budget::new(limits~ : Limits = Limits::default()) -> Budget {
  { limits, steps: 0L, rows: 0L, depth: 0, }
}

///|
/// Method `steps` on `Budget`.
pub fn Budget::steps(self : Budget) -> Int64 {
  self.steps
}

///|
/// Method `tick` on `Budget`.
pub fn Budget::tick(self : Budget, delta~ : Int64 = 1L) -> Unit raise Refused {
  self.steps += delta
  if self.limits.max_steps > 0L && self.steps > self.limits.max_steps {
    raise Exceeded("steps", self.steps, self.limits.max_steps)
  }
}

///|
/// Method `check_rows` on `Budget`.
pub fn Budget::check_rows(self : Budget, count : Int64) -> Unit raise Refused {
  self.rows = count
  if self.limits.max_rows > 0L && count > self.limits.max_rows {
    raise Exceeded("rows", count, self.limits.max_rows)
  }
}

///|
/// Method `check_hops` on `Budget`.
pub fn Budget::check_hops(self : Budget, hops : Int32) -> Unit raise Refused {
  if self.limits.max_hops >= 0 && hops > self.limits.max_hops {
    raise Exceeded("hops", hops.to_int64(), self.limits.max_hops.to_int64())
  }
}

///|
/// Method `check_traversers` on `Budget`.
pub fn Budget::check_traversers(
  self : Budget,
  count : Int64,
) -> Unit raise Refused {
  if self.limits.max_traversers > 0L && count > self.limits.max_traversers {
    raise Exceeded("traversers", count, self.limits.max_traversers)
  }
}

///|
/// Method `enter_subquery` on `Budget`.
pub fn Budget::enter_subquery(self : Budget) -> Unit raise Refused {
  self.depth += 1
  if self.limits.max_subquery_depth >= 0 &&
    self.depth > self.limits.max_subquery_depth {
    raise Exceeded(
      "subquery_depth",
      self.depth.to_int64(),
      self.limits.max_subquery_depth.to_int64(),
    )
  }
}

///|
/// Method `leave_subquery` on `Budget`.
pub fn Budget::leave_subquery(self : Budget) -> Unit {
  if self.depth > 0 {
    self.depth -= 1
  }
}
