// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0
// Cost-based query plan metadata, cardinality estimation, and external index contract.
// Keeps `moonpgq` strictly free of heavy vector/ANN module dependencies.

///|
/// External multi-modal index contract injected by hosts such as `moonvec` or `moonrag`.
pub(open) trait ExternalIndex {
  fn search(Self, String, Array[Double], Int32) -> Array[(Value, Double)]
  fn search_text(Self, String, String, Int32) -> Array[(Value, Double)] = _
  fn search_range(Self, String, String, Value, Value) -> Array[Value] = _
}

///|
impl ExternalIndex with fn search_text(_self, _index, _query, _k) {
  []
}

///|
impl ExternalIndex with fn search_range(_self, _index, _prop, _lo, _hi) {
  []
}

///|
/// Lightweight query plan descriptor returned by planners and EXPLAIN helpers.
#derive(Eq)
pub(all) struct QueryPlan {
  strategy : String // Member `strategy` of `QueryPlan`.
  estimated_rows : Int32 // Member `estimated_rows` of `QueryPlan`.
  uses_external_index : Bool // Member `uses_external_index` of `QueryPlan`.
}

///|
/// Operator tree node for `EXPLAIN` / `PROFILE` inspection.
#derive(Eq)
pub(all) struct PlanNode {
  op : String // Member `op` of `PlanNode`.
  detail : String // Member `detail` of `PlanNode`.
  estimated_rows : Int32 // Member `estimated_rows` of `PlanNode`.
  actual_rows : Int32 // Member `actual_rows` of `PlanNode`.
  children : Array[PlanNode] // Member `children` of `PlanNode`.
}

///|
/// Method `leaf` on `PlanNode`.
pub fn PlanNode::leaf(
  op : String,
  detail : String,
  estimated_rows : Int32,
  actual_rows~ : Int32 = -1,
) -> PlanNode {
  { op, detail, estimated_rows, actual_rows, children: [], }
}

///|
/// Method `format` on `PlanNode`.
pub fn PlanNode::format(self : PlanNode, indent~ : Int32 = 0) -> String {
  let buf = StringBuilder()
  for _i = 0; _i < indent; _i = _i + 1 {
    buf.write_string("  ")
  }
  buf.write_string(self.op)
  if self.detail != "" {
    buf.write_string("(")
    buf.write_string(self.detail)
    buf.write_string(")")
  }
  buf.write_string(" [est=")
  buf.write_string(self.estimated_rows.to_string())
  if self.actual_rows >= 0 {
    buf.write_string(", act=")
    buf.write_string(self.actual_rows.to_string())
  }
  buf.write_string("]")
  for child in self.children {
    buf.write_string("\n")
    buf.write_string(child.format(indent=indent + 1))
  }
  buf.to_string()
}

///|
/// Collected cardinality statistics for cost-based planning.
pub struct GraphStats {
  total_vertices : Int32
  total_edges : Int32
  label_counts : Map[String, Int32]
  edge_counts : Map[String, Int32]
  out_degree_sum : Map[String, Int64]
}

///|
/// Public fn `collect_stats`.
pub fn collect_stats(graph : &Graph) -> GraphStats {
  let label_counts : Map[String, Int32] = Map([])
  let edge_counts : Map[String, Int32] = Map([])
  let out_degree_sum : Map[String, Int64] = Map([])
  graph
  .vertices()
  .each(fn(v) {
    let lbl = v.label()
    label_counts[lbl] = label_counts.get(lbl).unwrap_or(0) + 1
  })
  graph
  .edges()
  .each(fn(e) {
    let lbl = e.label()
    edge_counts[lbl] = edge_counts.get(lbl).unwrap_or(0) + 1
    out_degree_sum[lbl] = out_degree_sum.get(lbl).unwrap_or(0L) + 1L
  })
  {
    total_vertices: graph.vertex_count(),
    total_edges: graph.edge_count(),
    label_counts,
    edge_counts,
    out_degree_sum,
  }
}

///|
/// Method `label_card` on `GraphStats`.
pub fn GraphStats::label_card(self : GraphStats, label : String) -> Int32 {
  self.label_counts.get(label).unwrap_or(0)
}

///|
/// Method `edge_card` on `GraphStats`.
pub fn GraphStats::edge_card(self : GraphStats, label : String) -> Int32 {
  self.edge_counts.get(label).unwrap_or(0)
}

///|
/// Method `avg_fanout` on `GraphStats`.
pub fn GraphStats::avg_fanout(self : GraphStats, edge_label : String) -> Double {
  if self.total_vertices <= 0 {
    return 0.0
  }
  let ec = self.edge_counts.get(edge_label).unwrap_or(0).to_double()
  ec / self.total_vertices.to_double()
}

///|
/// Estimates vertex cardinality for `label` by scanning the store's label iterator.
pub fn estimate_label_card(graph : &Graph, label : String) -> Int32 {
  let mut count = 0
  graph.vertices_with_label(label).each(fn(_) { count = count + 1 })
  count
}

///|
/// Plans a scan strategy given an optional label filter and external index availability.
pub fn plan_label_scan(
  graph : &Graph,
  label : String?,
  uses_external_index~ : Bool = false,
) -> QueryPlan {
  if uses_external_index {
    return {
      strategy: "ExternalIndexScan",
      estimated_rows: 10,
      uses_external_index: true,
    }
  }
  match label {
    Some(lbl) => {
      let card = estimate_label_card(graph, lbl)
      {
        strategy: "LabelIndexScan:" + lbl,
        estimated_rows: card,
        uses_external_index: false,
      }
    }
    None =>
      {
        strategy: "AllVerticesScan",
        estimated_rows: graph.vertex_count(),
        uses_external_index: false,
      }
  }
}

///|
/// Node pattern descriptor for multi-pattern join planning.
#derive(Eq)
pub(all) struct PatternAnchor {
  variable : String // Member `variable` of `PatternAnchor`.
  label : String? // Member `label` of `PatternAnchor`.
  has_eq_filter : Bool // Member `has_eq_filter` of `PatternAnchor`.
  has_range_filter : Bool // Member `has_range_filter` of `PatternAnchor`.
  uses_external_index : Bool // Member `uses_external_index` of `PatternAnchor`.
}

///|
/// Estimates selectivity-adjusted cardinality for an anchor pattern.
pub fn estimate_anchor_cost(
  stats : GraphStats,
  anchor : PatternAnchor,
) -> Int32 {
  if anchor.uses_external_index {
    return 10
  }
  let base = match anchor.label {
    Some(lbl) => stats.label_card(lbl)
    None => stats.total_vertices
  }
  let mut est = base.to_double()
  if anchor.has_eq_filter {
    est = est * 0.1
    if est < 1.0 && base > 0 {
      est = 1.0
    }
  }
  if anchor.has_range_filter {
    est = est * 0.3
    if est < 1.0 && base > 0 {
      est = 1.0
    }
  }
  est.to_int()
}

///|
/// Chooses the lowest-cardinality starting anchor and returns an ordered join plan.
pub fn plan_multi_pattern(
  graph : &Graph,
  anchors : Array[PatternAnchor],
  edges : Array[(String, String)],
) -> PlanNode {
  let stats = collect_stats(graph)
  if anchors.is_empty() {
    return PlanNode::leaf("Empty", "", 0)
  }
  let mut best_idx = 0
  let mut best_cost = estimate_anchor_cost(stats, anchors[0])
  for i = 1; i < anchors.length(); i = i + 1 {
    let c = estimate_anchor_cost(stats, anchors[i])
    if c < best_cost {
      best_cost = c
      best_idx = i
    }
  }
  let start = anchors[best_idx]
  let start_op = if start.uses_external_index {
    "ExternalIndexScan"
  } else if start.has_eq_filter {
    "PropertyIndexScan"
  } else if start.has_range_filter {
    "RangeIndexScan"
  } else {
    match start.label {
      Some(_) => "LabelIndexScan"
      None => "AllVerticesScan"
    }
  }
  let detail = match start.label {
    Some(lbl) => start.variable + ":" + lbl
    None => start.variable
  }
  let mut current = PlanNode::leaf(start_op, detail, best_cost)
  if has_triangle_cycle(edges) {
    current = {
      op: "LeapfrogWcoj",
      detail: edges.length().to_string() + " edges",
      estimated_rows: best_cost,
      actual_rows: -1,
      children: [current],
    }
  } else if !edges.is_empty() {
    for e in edges {
      let (u, v) = e
      current = {
        op: "Expand",
        detail: u + "->" + v,
        estimated_rows: best_cost,
        actual_rows: -1,
        children: [current],
      }
    }
  }
  current
}
