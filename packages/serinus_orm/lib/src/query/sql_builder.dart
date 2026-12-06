/// Internal SQL construction helpers. Not exported to application code.
library;

import '../dialect/postgres_dialect.dart';
import '../dialect/sql_dialect.dart';
import '../metadata/metadata.dart';
import 'column_ref.dart';

final class SqlBuilder {
  SqlBuilder({
    this.inlineLiterals = false,
    SqlDialect? dialect,
    this.defaultQualifier,
  }) : dialect = dialect ?? PostgresDialect.instance;

  /// When true, values are rendered as escaped literals instead of `$n`
  /// placeholders. PostgreSQL utility statements (DDL) do not accept bind
  /// parameters, so migrations use this mode.
  final bool inlineLiterals;

  /// Dialect used to quote identifiers and render placeholders.
  final SqlDialect dialect;

  final List<Object?> parameters = [];

  /// Default qualifier applied to columns that have none of their own.
  ///
  /// Joined queries set this to the base table alias so fields created without
  /// an explicit qualifier still compile to `"table"."column"`. Joined fields
  /// carry their own qualifier, so a self-join stays unambiguous.
  final String? defaultQualifier;

  /// Quotes [column], using [qualifier] or [defaultQualifier].
  String column(ColumnMeta column, {String? qualifier}) {
    final resolved = qualifier ?? defaultQualifier;
    return dialect.quoteColumn(column.name, qualifier: resolved);
  }

  /// Binds a value compared against [column].
  ///
  /// Values are encoded through the dialect codec when they came from a raw
  /// [ColumnMeta]. Typed [Field] values are already encoded by `Field._encode`,
  /// so an identical value is passed through untouched. Accepting an already
  /// encoded value keeps `Field.eq` from being encoded twice.
  String bindColumn(Object? value, {required ColumnRef column}) {
    final meta = column.meta;
    if (meta == null || value == null) return bind(value);
    final encoded = ValueCodecs.forDialect(dialect.name).encode(meta, value);
    return bind(encoded);
  }

  String bind(Object? value) {
    if (value is VectorParameter) return bindVector(value.values);
    if (inlineLiterals) return _literal(value);
    parameters.add(value);
    return dialect.placeholder(parameters.length);
  }

  /// Binds a pgvector value with the explicit `::vector` cast the driver needs.
  String bindVector(List<double> values) {
    final parameter = VectorParameter(values);
    if (inlineLiterals) return _literal(parameter);
    parameters.add(parameter.text);
    return dialect.vectorParameter(dialect.placeholder(parameters.length));
  }

  bool get isEmpty => parameters.isEmpty;

  static String _literal(Object? value) {
    if (value == null) return 'NULL';
    if (value is VectorParameter) return "'${value.text}'::vector";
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
