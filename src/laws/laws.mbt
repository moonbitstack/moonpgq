///|
/// Vertex and edge counts are never negative.
pub fn law_graph_counts_nonneg(
  vc : Int32,
  ec : Int32,
) -> Bool where {
  proof_require: vc >= 0 && ec >= 0,
  proof_ensure: res => res == true,
} {
  vc >= 0 && ec >= 0
}

///|
/// A projected graph never has more nodes than its source.
pub fn law_projection_nodes_bounded(
  proj_n : Int32,
  src_n : Int32,
) -> Bool where {
  proof_require: proj_n >= 0 && src_n >= 0 && proj_n <= src_n,
  proof_ensure: res => res == true,
} {
  proj_n <= src_n
}

///|
/// A single-cardinality key has at most one value.
pub fn law_single_cardinality_len(
  len : Int32,
) -> Bool where {
  proof_require: len >= 0 && len <= 1,
  proof_ensure: res => res == true,
} {
  len <= 1
}

///|
/// Detaching a vertex removes exactly its incident edges.
pub fn law_detach_delete_edges(
  before_e : Int32,
  dropped_e : Int32,
  after_e : Int32,
) -> Bool where {
  proof_require: before_e >= 0 &&
  dropped_e >= 0 &&
  dropped_e <= before_e &&
  after_e == before_e - dropped_e,
  proof_ensure: res => res == true,
} {
  after_e >= 0 && after_e <= before_e
}

///|
/// A shortest path never has a negative hop count.
pub fn law_shortest_path_hops_nonneg(
  hops : Int32,
) -> Bool where {
  proof_require: hops >= 0,
  proof_ensure: res => res == true,
} {
  hops >= 0
}
