/// Internal SQL construction helpers. Not exported to application code.
library;

import '../dialect/postgres_dialect.dart';
import '../dialect/sql_dialect.dart';
import '../metadata/metadata.dart';

final class SqlBuilder {
  SqlBuilder({this.inlineLiterals = false, SqlDialect? dialect})
    : dialect = dialect ?? PostgresDialect.instance;

  /// When true, values are rendered as escaped literals instead of `$n`
  /// placeholders. PostgreSQL utility statements (DDL) do not accept bind
  /// parameters, so migrations use this mode.
  final bool inlineLiterals;

  /// Dialect used to quote identifiers and render placeholders.
  final SqlDialect dialect;

  final List<Object?> parameters = [];

  /// Default table qualifier for each entity column.
  ///
  /// Joined queries register the base and joined entities here so columns that
  /// were created without an explicit [Field.qualifier] still compile to
  /// `"table"."column"`.
  final Map<ColumnMeta, String> _columnQualifiers = {};

  /// Registers [qualifier] for every column of [meta].
  ///
  /// When [overwrite] is false an existing mapping is kept. This lets a
  /// self-join keep the base table as the default while joined fields use an
  /// explicit qualifier.
  void setEntityQualifier(
    EntityMeta<dynamic> meta,
    String qualifier, {
    bool overwrite = true,
  }) {
    for (final column in meta.columns) {
      if (!overwrite && _columnQualifiers.containsKey(column)) continue;
      _columnQualifiers[column] = qualifier;
    }
  }

  /// Quotes [column], using [qualifier], the registered table qualifier, or no
  /// qualifier at all.
  String column(ColumnMeta column, {String? qualifier}) {
    final resolved = qualifier ?? _columnQualifiers[column];
    return dialect.quoteColumn(column.name, qualifier: resolved);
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
