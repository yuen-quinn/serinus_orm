import '../runtime/orm_session.dart' show DbRow;
import 'sql_builder.dart';

/// Maps one result row to an application type.
///
/// Generated projection classes implement this so `selectAs` can return typed
/// objects instead of raw [DbRow] instances.
abstract interface class RowMapper<R> {
  R fromRow(DbRow row);
}

/// A query that can be embedded with `WITH name AS (...)`.
abstract interface class CteSource {
  /// Renders the inner `SELECT` and copies its parameters into [outer].
  String compileCte(SqlBuilder outer);
}

/// A common table expression declared with `EntityQuery.withCte`.
final class Cte {
  const Cte(this.name, this.source);

  final String name;
  final CteSource source;
}

/// Supported set operations between two queries.
enum SetOperator {
  union('UNION'),
  unionAll('UNION ALL'),
  intersect('INTERSECT'),
  intersectAll('INTERSECT ALL'),
  except('EXCEPT'),
  exceptAll('EXCEPT ALL');

  const SetOperator(this.sql);

  final String sql;
}
