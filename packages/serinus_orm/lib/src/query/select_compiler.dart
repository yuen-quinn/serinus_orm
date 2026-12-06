import 'column_ref.dart';
import 'entity_query.dart' show SetOperation;
import 'predicate.dart';
import 'selection.dart';
import 'sql_builder.dart';
import 'typed_query.dart';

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
    List<Cte> ctes = const [],
    List<SetOperation> setOperations = const [],
  }) {
    final buffer = StringBuffer();
    buffer.write('SELECT ');
    if (distinctOn != null) {
      buffer.write('DISTINCT ON ($distinctOn) ');
    } else if (distinct) {
      buffer.write('DISTINCT ');
    }
    buffer
      ..write(target)
      ..write(' FROM ')
      ..write(fromWhere);

    for (final operation in setOperations) {
      buffer
        ..write(' ${operation.operator.sql} ')
        ..write(operation.query.compileScalar(builder));
    }

    if (groupBy != null) buffer.write(' GROUP BY $groupBy');
    if (having != null) buffer.write(' HAVING $having');

    if (orderBy.isNotEmpty) {
      buffer.write(' ORDER BY ${orderBy.join(', ')}');
    }

    buffer.write(builder.dialect.limitOffset(limit: limit, offset: offset));

    if (forUpdate) {
      buffer.write(builder.dialect.forUpdate(skipLocked: skipLocked));
    }

    final body = buffer.toString();
    if (ctes.isEmpty) return body;

    // CTEs are rendered last so their parameters follow the outer WHERE and
    // every placeholder already emitted stays in order.
    final cteBuffer = StringBuffer();
    _writeCtes(builder, cteBuffer, ctes);
    return '$cteBuffer$body';
  }

  /// Emits `WITH name AS (SELECT ...), ...` before a statement.
  static void _writeCtes(
    SqlBuilder builder,
    StringBuffer buffer,
    List<Cte> ctes,
  ) {
    if (ctes.isEmpty) return;
    final parts = [
      for (final cte in ctes)
        '${builder.dialect.quoteIdentifier(cte.name)} AS ('
            '${cte.source.compileCte(builder)})',
    ];
    buffer
      ..write('WITH ')
      ..write(parts.join(', '))
      ..write(' ');
  }

  /// Compiles the `COUNT` target for a query.
  static String count(
    SqlBuilder builder,
    String key, {
    required bool distinct,
  }) =>
      'COUNT(${distinct ? 'DISTINCT $key' : '*'}) '
      'AS ${builder.dialect.quoteIdentifier('count')}';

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
