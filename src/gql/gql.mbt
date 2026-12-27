// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Rewrites ISO GQL write/filter keywords (`INSERT` -> `CREATE`, `FILTER` -> `WHERE`)
/// only for legacy DML/non-QPP statements that delegate to the openCypher core.
pub fn lower_to_cypher(text : StringView) -> String {
  lower_legacy_dml(text)
}

///|
fn lower_legacy_dml(text : StringView) -> String {
  let toks = lex_gql(text)
  let out : Array[String] = []
  for tok in toks {
    if tok.kind == TokKind::Ident {
      if tok.upper == "INSERT" {
        out.push("CREATE")
      } else if tok.upper == "FILTER" {
        out.push("WHERE")
      } else {
        out.push(tok.raw)
      }
    } else {
      out.push(tok.raw)
    }
  }
  out.join(" ")
}

///|
/// Runs an ISO/IEC 39075:2024 GQL statement over any `&@moonpgq.Graph`.
pub fn run(
  graph : &@moonpgq.Graph,
  text : StringView,
  parameters~ : Array[(String, @moonpgq.Value)] = [],
) -> @cypher.Table raise @moonpgq.Refused {
  run_with_limits(graph, text, @moonpgq.Limits::default(), parameters~)
}

///|
/// Runs an ISO/IEC 39075:2024 GQL statement with explicit resource `Limits`.
pub fn run_with_limits(
  graph : &@moonpgq.Graph,
  text : StringView,
  limits : @moonpgq.Limits,
  parameters~ : Array[(String, @moonpgq.Value)] = [],
) -> @cypher.Table raise @moonpgq.Refused {
  let ast = parse_ast(text)
  let has_linear = ast.statements.any(fn(s) {
    match s {
      MatchQpp(_, _, _, _) | Let(_, _) | For(_, _, _) | Yield(_) | Next => true
      Return(_, gb, _) => !gb.is_empty()
      Filter(_) => false
    }
  })
  if ast.qpp is Some(_) || has_linear {
    return exec_linear(graph, ast.statements, limits~)
  }
  let lowered = lower_legacy_dml(text)
  @cypher.run_with_limits(graph, lowered, limits, parameters~)
}
