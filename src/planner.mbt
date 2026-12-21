// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0
// Cost-based query plan metadata and external vector-index contract.
// Keeps `moonpgq` strictly free of heavy vector/ANN module dependencies.

///|
/// External nearest-neighbor index contract injected by hosts such as `moonvec` or `moonrag`.
pub(open) trait ExternalIndex {
  fn search(Self, String, Array[Double], Int32) -> Array[(Value, Double)]
}

///|
/// Lightweight query plan descriptor returned by planners and EXPLAIN helpers.
#derive(Eq)
pub(all) struct QueryPlan {
  /// Execution strategy label.
  strategy : String
  /// Estimated output row count.
  estimated_rows : Int32
  /// Whether the plan delegates scanning to an injected `ExternalIndex`.
  uses_external_index : Bool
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
