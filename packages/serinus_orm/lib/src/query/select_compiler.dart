import 'column_ref.dart';
import 'predicate.dart';
import 'selection.dart';
import 'sql_builder.dart';

/// Compiles a `SELECT` from a FROM/WHERE fragment.
///
/// Both [EntityQuery] and [ProjectedQuery] use this so joins, DISTINCT, ORDER
/// BY, LIMIT/OFFSET and FOR UPDATE rules live in one place.
final class SelectCompiler {
  const SelectCompiler._();

  static String compile(
    SqlBuilder builder, {
    required String target,
    required bool distinct,
    String? distinctOn,
    required String fromWhere,
    List<String> orderBy = const [],
    int? limit,
    int? offset,
    bool forUpdate = false,
    bool skipLocked = false,
    String? groupBy,
    String? having,
  }) {
    final buffer = StringBuffer('SELECT ');
    if (distinctOn != null) {
      buffer.write('DISTINCT ON ($distinctOn) ');
    } else if (distinct) {
      buffer.write('DISTINCT ');
    }
    buffer
      ..write(target)
      ..write(' FROM ')
      ..write(fromWhere);

    if (groupBy != null) buffer.write(' GROUP BY $groupBy');
    if (having != null) buffer.write(' HAVING $having');

    if (orderBy.isNotEmpty) {
      buffer.write(' ORDER BY ${orderBy.join(', ')}');
    }

    buffer.write(builder.dialect.limitOffset(limit: limit, offset: offset));

    if (forUpdate) {
      buffer.write(builder.dialect.forUpdate(skipLocked: skipLocked));
    }

    return buffer.toString();
  }

  /// Renders selections joined by `, `.
  static String selections(SqlBuilder builder, List<Selection> selections) =>
      selections.map((selection) => selection.compile(builder)).join(', ');

  /// Renders column references joined by `, `.
  static String columns(SqlBuilder builder, List<ColumnRef> columns) =>
      columns.map((column) => column.sql(builder)).join(', ');

  /// Renders predicates joined by ` AND `.
  static String predicates(SqlBuilder builder, List<Predicate> predicates) =>
      predicates.map((predicate) => predicate.compile(builder)).join(' AND ');
}
