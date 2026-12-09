/// Internal SQL construction helpers. Not exported to application code.
library;

import '../dialect/postgres_dialect.dart';
import '../dialect/sql_dialect.dart';
import '../metadata/metadata.dart';
import 'column_ref.dart';

/// Accumulates bound parameters while rendering a statement.
final class SqlBuilder {
  SqlBuilder({
    this.inlineLiterals = false,
    SqlDialect? dialect,
    this.defaultQualifier,
    SqlBuilder? nestedIn,
    bool quoteIdentifiers = true,
  }) : dialect = dialect ?? PostgresDialect.instance,
       _nested = nestedIn,
       _quoteIdentifiers = quoteIdentifiers;

  /// When true, values are rendered as escaped literals instead of `$n`
  /// placeholders. PostgreSQL utility statements (DDL) do not accept bind
  /// parameters, so migrations use this mode.
  final bool inlineLiterals;

  /// Dialect used to quote identifiers and render placeholders.
  final SqlDialect dialect;

  /// Parameters bound by this statement, in placeholder order.
  final List<Object?> parameters = [];

  /// Outer builder used to share numbering with an embedded subquery.
  final SqlBuilder? _nested;

  /// When false [quoteTable] expects an already quoted table name.
  final bool _quoteIdentifiers;

  /// Default qualifier applied to columns that have none of their own.
  ///
  /// Joined queries set this to the base table alias so fields created without
  /// an explicit qualifier still compile to `"table"."column"`. Joined fields
  /// carry their own qualifier, so a self-join stays unambiguous.
  final String? defaultQualifier;

  /// Builder for a nested statement that shares this statement's numbering.
  SqlBuilder nested() => SqlBuilder(
    dialect: dialect,
    defaultQualifier: defaultQualifier,
    nestedIn: this,
    quoteIdentifiers: false,
  );

  String quoteTable(String table, {String? schema}) =>
      _quoteIdentifiers ? dialect.quoteTable(table, schema: schema) : table;

  /// Quotes [column], using [qualifier] or [defaultQualifier].
  String column(ColumnMeta column, {String? qualifier}) {
    final resolved = qualifier ?? defaultQualifier;
    return dialect.quoteColumn(column.name, qualifier: resolved);
  }

  /// Binds [value], encoding it for [column] when the column type needs it.
  String bindColumn(Object? value, {required ColumnRef column}) {
    final meta = column.meta;
    if (meta == null || value == null) return bind(value);
    return bind(ValueCodecs.forDialect(dialect.name).encode(meta, value));
  }

  String bind(Object? value) {
    if (value is VectorParameter) {
      return bindVector(value.values, half: value.half);
    }
    if (inlineLiterals) return _literal(value);
    return _bind(value);
  }

  /// Binds a pgvector value with the explicit `::vector` / `::halfvec` cast
  /// the driver needs.
  String bindVector(List<double> values, {bool half = false}) {
    final parameter = VectorParameter(values, half: half);
    if (inlineLiterals) return _literal(parameter);
    return dialect.vectorParameter(_bind(parameter.text), half: half);
  }

  /// Binds through the outer builder when a nested statement is being rendered,
  /// so its `$n` placeholders continue the outer numbering instead of restarting.
  String _bind(Object? value) {
    // A nested statement never owns parameters: it adds the value to the outer
    // statement and reuses the outer placeholder, so numbering stays continuous
    // for CTEs, subqueries and set operations alike.
    final nested = _nested;
    if (nested != null) return nested.bind(value);
    parameters.add(value);
    return placeholderAt(parameters.length);
  }

  /// Placeholder for the [index]-th parameter of this statement.
  String placeholderAt(int index) => dialect.placeholder(index);

  static String _literal(Object? value) {
    if (value == null) return 'NULL';
    if (value is VectorParameter) {
      return "'${value.text}'::${value.half ? 'halfvec' : 'vector'}";
    }
    if (value is bool) return value ? 'TRUE' : 'FALSE';
    if (value is num) return value.toString();
    if (value is String) return "'${value.replaceAll("'", "''")}'";
    if (value is DateTime) return "'${value.toUtc().toIso8601String()}'";
    throw ArgumentError.value(
      value,
      'value',
      'Unsupported literal for DDL expression',
    );
  }
}

String quoteIdentifier(String identifier) =>
    PostgresDialect.instance.quoteIdentifier(identifier);

String quoteTable(String table, {String? schema}) =>
    PostgresDialect.instance.quoteTable(table, schema: schema);

String quoteColumn(String column, {String? qualifier}) =>
    PostgresDialect.instance.quoteColumn(column, qualifier: qualifier);
