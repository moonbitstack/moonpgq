// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// An expression of a Cypher query.
pub(all) enum Expr {
  /// A constant value.
  Literal(@pgq.Value)
  /// A variable bound by a clause.
  Variable(String)
  /// A query parameter reference.
  Parameter(String)
  /// A property access on an expression.
  Property(Expr, String)
  /// A list or map index access.
  Index(Expr, Expr)
  /// A list literal.
  ListLiteral(Array[Expr])
  /// A map literal.
  MapLiteral(Array[(String, Expr)])
  /// A unary operator application.
  Unary(String, Expr)
  /// A binary operator application.
  Binary(String, Expr, Expr)
  /// An `IS NULL` or `IS NOT NULL` test.
  IsNull(Expr, Bool)
  /// A function call, possibly distinct.
  Call(String, Array[Expr], Bool)
  /// A `CASE` expression with optional alternatives.
  Case(Array[(Expr, Expr)], Expr?)
  /// A list comprehension `[x IN list WHERE pred | expr]`.
  ListComp(String, Expr, Expr?, Expr?)
  /// A map projection `n { .name, alias: expr }`.
  MapProj(Expr, Array[(String, Expr?)])
  /// An `EXISTS { MATCH pattern [WHERE pred] }` subquery predicate.
  ExistsSub(Array[PatternPart], Expr?)
  /// A `COUNT { MATCH pattern [WHERE pred] }` subquery expression.
  CountSub(Array[PatternPart], Expr?)
  /// A `reduce(acc = init, x IN list | expr)` fold expression.
  Reduce(String, Expr, String, Expr, Expr)
  /// The `*` argument used by `count(*)`.
  Star
}

///|
/// How a relationship pattern may be walked.
#derive(Eq)
pub(all) enum Direction {
  /// Follows outgoing relationships.
  Out
  /// Follows incoming relationships.
  In
  /// Follows relationships in either direction.
  Both
}

///|
/// A node pattern in a MATCH or CREATE clause.
pub(all) struct NodePattern {
  /// The optional variable bound to the node.
  variable : String?
  /// The labels the node must carry.
  labels : Array[String]
  /// The property constraints on the node.
  properties : Array[(String, Expr)]
}

///|
/// A relationship pattern between two nodes.
pub(all) struct RelPattern {
  /// The optional variable bound to the relationship.
  variable : String?
  /// The allowed relationship types.
  types : Array[String]
  /// The direction the relationship is followed in.
  direction : Direction
  /// The shortest and longest number of relationships the pattern stands for.
  min_hops : Int32
  /// The maximum number of hops for a variable-length pattern.
  max_hops : Int32
  /// The property constraints on the relationship.
  properties : Array[(String, Expr)]
}

///|
/// A chain of nodes joined by relationships.
pub(all) struct PatternPart {
  /// The name a `MATCH p = ...` gives the whole walk.
  path_variable : String?
  /// The nodes of the pattern, from first to last.
  nodes : Array[NodePattern]
  /// The relationships between consecutive nodes.
  rels : Array[RelPattern]
}

///|
/// One projected expression with its result column name.
pub(all) struct Item {
  /// The projected expression.
  expr : Expr
  /// The column name the expression is returned under.
  name : String
}

///|
/// One `ORDER BY` key and its direction.
pub(all) struct SortItem {
  /// The expression to sort by.
  expr : Expr
  /// Whether the key is sorted in descending order.
  descending : Bool
}

///|
/// One clause of an openCypher query, in written order.
pub(all) enum Clause {
  /// `MATCH` and `OPTIONAL MATCH`, with the filter written after them.
  Match(Array[PatternPart], Bool, Expr?)
  /// `MATCH ... WHERE` as its own clause, which is what a `WHERE` after a
  /// `WITH` becomes.
  Where(Expr)
  /// A `WITH` projection that continues the query.
  With(Array[Item], Bool, Array[SortItem], Expr?, Expr?, Expr?)
  /// An `UNWIND` over a list expression.
  Unwind(Expr, String)
  /// A `RETURN` projection at the end of the query.
  Return(Array[Item], Bool, Array[SortItem], Expr?, Expr?)
  /// A `CREATE` pattern.
  Create(Array[PatternPart])
  /// A `MERGE` pattern.
  Merge(Array[PatternPart])
  /// A `MERGE` pattern with optional `ON CREATE SET` / `ON MATCH SET` assignments.
  MergeExt(
    Array[PatternPart],
    Array[(String, String, Expr)],
    Array[(String, String, Expr)],
  )
  /// A `CALL { ... }` subquery.
  CallSub(Array[Clause])
  /// A `SET` assignment list.
  Set(Array[(String, String, Expr)])
  /// A `DELETE` or `DETACH DELETE` list.
  Delete(Array[Expr], Bool)
  /// A `REMOVE` property list.
  Remove(Array[(String, String)])
  /// A `FOREACH (x IN list | clauses)` update clause.
  Foreach(String, Expr, Array[Clause])
  /// A `UNION` / `UNION ALL` branch (`all = true` preserves duplicates).
  Union(Array[Clause], Bool)
}

///|
/// A query: its clauses, in the order they were written.
pub(all) struct Query {
  /// The clauses of the query, in written order.
  clauses : Array[Clause]
}

///|
/// What a query returns: named columns and their rows.
pub(all) struct Table {
  /// The column names of the result.
  columns : Array[String]
  /// The result rows, one value per column.
  rows : Array[Array[@pgq.Value]]
}

///|
/// Renders the table as aligned text with a header row.
pub fn Table::to_text(self : Table) -> String {
  let lines : Array[String] = [self.columns.join(" | ")]
  for row in self.rows {
    lines.push(row.map(fn(value) { value.to_text() }).join(" | "))
  }
  lines.join("\n")
}

///|
/// Renders the expression back into openCypher text.
pub fn Expr::to_text(self : Expr) -> String {
  match self {
    Literal(value) => value.to_text()
    Variable(name) => name
    Parameter(name) => "$" + name
    Property(target, key) => target.to_text() + "." + key
    Index(target, index) => target.to_text() + "[" + index.to_text() + "]"
    ListLiteral(items) =>
      "[" + items.map(fn(item) { item.to_text() }).join(", ") + "]"
    MapLiteral(entries) =>
      "{" +
      entries.map(fn(entry) { entry.0 + ": " + entry.1.to_text() }).join(", ") +
      "}"
    Unary(operator, operand) => operator + " " + operand.to_text()
    Binary(operator, left, right) =>
      left.to_text() + " " + operator + " " + right.to_text()
    IsNull(operand, negated) =>
      operand.to_text() + (if negated { " IS NOT NULL" } else { " IS NULL" })
    Call(name, args, distinct) =>
      name +
      "(" +
      (if distinct { "DISTINCT " } else { "" }) +
      args.map(fn(arg) { arg.to_text() }).join(", ") +
      ")"
    Case(_, _) => "CASE"
    ListComp(v, src, _, _) => "[" + v + " IN " + src.to_text() + "]"
    MapProj(t, _) => t.to_text() + " { ... }"
    ExistsSub(_, _) => "EXISTS { ... }"
    CountSub(_, _) => "COUNT { ... }"
    Reduce(acc, _, x, _, _) => "reduce(" + acc + ", " + x + ")"
    Star => "*"
  }
}
