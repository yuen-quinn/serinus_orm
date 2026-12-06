/// A compiled SQL statement and its bound parameters.
///
/// Produced by `toQueryPlan()` so callers can inspect, log, cache or explain a
/// query without executing it.
final class QueryPlan {
  const QueryPlan(this.sql, this.parameters);

  final String sql;
  final List<Object?> parameters;

  @override
  String toString() => sql;
}
