import 'dart:convert';

import '../metadata/metadata.dart';
import 'predicate.dart';
import 'selection.dart';
import 'sql_builder.dart';

/// A type-safe path into a `jsonb` column.
///
/// Keys are data paths, never SQL fragments.
final class JsonPath {
  const JsonPath(this.column, this.segments, {this.qualifier});

  final ColumnMeta column;
  final List<String> segments;

  /// Optional table alias or name used to qualify the column.
  final String? qualifier;

  JsonPath at(String key) =>
      JsonPath(column, [...segments, key], qualifier: qualifier);

  Predicate eq(Object? value) =>
      _JsonComparison(this, CompareOperator.eq, value);

  Predicate neq(Object? value) =>
      _JsonComparison(this, CompareOperator.neq, value);

  Predicate gt(Object? value) =>
      _JsonComparison(this, CompareOperator.gt, value);

  Predicate gte(Object? value) =>
      _JsonComparison(this, CompareOperator.gte, value);

  Predicate lt(Object? value) =>
      _JsonComparison(this, CompareOperator.lt, value);

  Predicate lte(Object? value) =>
      _JsonComparison(this, CompareOperator.lte, value);

  Predicate isNull() => _JsonNull(this, isNull: true);

  Predicate isNotNull() => _JsonNull(this, isNull: false);

  /// `jsonb @> value`, useful for objects and arrays.
  Predicate contains(Object? value) => _JsonContains(this, value);

  /// Projects this path as text under [alias].
  Selection named(String alias) => _JsonSelection(this, alias);

  String expressionSql({required bool text, SqlBuilder? builder}) {
    final sqlBuilder = builder ?? SqlBuilder();
    var sql = sqlBuilder.column(column, qualifier: qualifier);
    for (var i = 0; i < segments.length; i++) {
      final isLast = i == segments.length - 1;
      final operator = isLast && text ? '->>' : '->';
      sql = "$sql$operator'${_escape(segments[i])}'";
    }
    return sql;
  }

  static String _escape(String value) => value.replaceAll("'", "''");
}

final class _JsonComparison extends Predicate {
  const _JsonComparison(this.path, this.operator, this.value);

  final JsonPath path;
  final CompareOperator operator;
  final Object? value;

  @override
  String compile(SqlBuilder builder) {
    if (value == null) {
      return switch (operator) {
        CompareOperator.eq =>
          '${path.expressionSql(text: true, builder: builder)} IS NULL',
        CompareOperator.neq =>
          '${path.expressionSql(text: true, builder: builder)} IS NOT NULL',
        _ => throw ArgumentError(
          'Cannot compare a JSON path with null using ${operator.name}',
        ),
      };
    }

    final expression = path.expressionSql(text: true, builder: builder);
    final cast = switch (value) {
      num() => '::numeric',
      bool() => '::boolean',
      _ => '',
    };
    final placeholder = builder.bind(value);
    return '($expression)$cast ${operator.sql} $placeholder';
  }
}

final class _JsonNull extends Predicate {
  const _JsonNull(this.path, {required this.isNull});

  final JsonPath path;
  final bool isNull;

  @override
  String compile(SqlBuilder builder) =>
      '${path.expressionSql(text: true, builder: builder)} '
      'IS ${isNull ? '' : 'NOT '}NULL';
}

final class _JsonContains extends Predicate {
  const _JsonContains(this.path, this.value);

  final JsonPath path;
  final Object? value;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bind(jsonEncode(value));
    return '${path.expressionSql(text: false, builder: builder)} '
        '@> $placeholder::jsonb';
  }
}

final class _JsonSelection extends Selection {
  const _JsonSelection(this.path, this.alias);

  final JsonPath path;

  @override
  final String alias;

  @override
  String expressionSql(SqlBuilder builder) =>
      path.expressionSql(text: true, builder: builder);
}
