// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// ISO/IEC 39075:2024 GQL path selection modes.
#derive(Eq)
pub(all) enum PathMode {
  Walk // Member `Walk` of `PathMode`.
  AnyShortest // Member `AnyShortest` of `PathMode`.
  AllShortest // Member `AllShortest` of `PathMode`.
  ShortestK(Int32) // Member `ShortestK` of `PathMode`.
  ShortestKGroups(Int32) // Member `ShortestKGroups` of `PathMode`.
}

///|
/// ISO/IEC 39075:2024 GQL path pattern match modes (Clause 16.2).
#derive(Eq)
pub(all) enum MatchMode {
  RepeatableElements // Member `RepeatableElements` of `MatchMode`.
  DifferentEdges // Member `DifferentEdges` of `MatchMode`.
  Simple // Member `Simple` of `MatchMode`.
  Acyclic // Member `Acyclic` of `MatchMode`.
}

///|
/// Quantified path pattern (QPP) descriptor `((src)-[rel]->(dst)){min,max}`.
#derive(Eq)
pub(all) struct Qpp {
  src_var : String // Member `src_var` of `Qpp`.
  dst_var : String // Member `dst_var` of `Qpp`.
  rel_var : String? // Member `rel_var` of `Qpp`.
  rel_label : String? // Member `rel_label` of `Qpp`.
  min_hops : Int32 // Member `min_hops` of `Qpp`.
  max_hops : Int32 // Member `max_hops` of `Qpp`.
}

///|
/// Scalar / property expression inside ISO GQL statements.
pub(all) enum GqlExpr {
  Lit(@moonpgq.Value) // Member `Lit` of `GqlExpr`.
  Var(String) // Member `Var` of `GqlExpr`.
  Prop(GqlExpr, String) // Member `Prop` of `GqlExpr`.
  Bin(String, GqlExpr, GqlExpr) // Member `Bin` of `GqlExpr`.
  Not(GqlExpr) // Member `Not` of `GqlExpr`.
  IsNull(GqlExpr, Bool) // Member `IsNull` of `GqlExpr`.
  List(Array[GqlExpr]) // Member `List` of `GqlExpr`.
  Call(String, Array[GqlExpr]) // Member `Call` of `GqlExpr`.
}

///|
/// Projection item `expr [AS alias]`.
pub(all) struct GqlItem {
  expr : GqlExpr // Member `expr` of `GqlItem`.
  alias_name : String // Member `alias_name` of `GqlItem`.
}

///|
/// Linear query statement clauses (ISO GQL Clause 13-15).
pub(all) enum LinearClause {
  MatchQpp(PathMode, MatchMode, Qpp, GqlExpr?) // Member `MatchQpp` of `LinearClause`.
  Let(String, GqlExpr) // Member `Let` of `LinearClause`.
  Filter(GqlExpr) // Member `Filter` of `LinearClause`.
  For(String, GqlExpr, String?) // Member `For` of `LinearClause`.
  Return(Array[GqlItem], Array[GqlExpr], Bool) // Member `Return` of `LinearClause`.
  Yield(Array[String]) // Member `Yield` of `LinearClause`.
  Next // Member `Next` of `LinearClause`.
}

///|
/// Top-level typed GQL statement AST.
pub(all) struct GqlAst {
  mode : PathMode // Member `mode` of `GqlAst`.
  match_mode : MatchMode // Member `match_mode` of `GqlAst`.
  qpp : Qpp? // Member `qpp` of `GqlAst`.
  statements : Array[LinearClause] // Member `statements` of `GqlAst`.
  raw_tokens : Array[String] // Member `raw_tokens` of `GqlAst`.
}

///|
/// Method `new` on `GqlAst`.
pub fn GqlAst::new(
  mode : PathMode,
  match_mode : MatchMode,
  qpp : Qpp?,
  statements : Array[LinearClause],
  raw_tokens : Array[String],
) -> GqlAst {
  { mode, match_mode, qpp, statements, raw_tokens, }
}

///|
/// Method `token_count` on `GqlAst`.
pub fn GqlAst::token_count(self : GqlAst) -> Int32 {
  self.raw_tokens.length()
}

///|
/// Public fn `parse_ast`.
pub fn parse_ast(text : StringView) -> GqlAst {
  let toks = lex_gql(text)
  let parser = GqlParser::new(toks)
  parser.parse_program()
}

///|
/// Backwards-compatible alias for `parse_ast`.
pub fn parse(text : StringView) -> GqlAst {
  parse_ast(text)
}
