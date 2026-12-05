/// Internal SQL construction helpers. Not exported to application code.
library;

import '../metadata/metadata.dart';

final class SqlBuilder {
  SqlBuilder({this.inlineLiterals = false});

  /// When true, values are rendered as escaped literals instead of `$n`
  /// placeholders. PostgreSQL utility statements (DDL) do not accept bind
  /// parameters, so migrations use this mode.
  final bool inlineLiterals;

  final List<Object?> parameters = [];

  String bind(Object? value) {
    if (value is VectorParameter) return bindVector(value.values);
    if (inlineLiterals) return _literal(value);
    parameters.add(value);
    return '\$${parameters.length}';
  }

  /// Binds a pgvector value with the explicit `::vector` cast the driver needs.
  String bindVector(List<double> values) {
    final parameter = VectorParameter(values);
    if (inlineLiterals) return _literal(parameter);
    parameters.add(parameter.text);
    return '\$${parameters.length}::vector';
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

String quoteIdentifier(String identifier) {
  final escaped = identifier.replaceAll('"', '""');
  return '"$escaped"';
}

String quoteTable(String table, {String? schema}) {
  final quotedTable = quoteIdentifier(OrmNaming.table(table));
  if (schema == null || schema.isEmpty) return quotedTable;
  return '${quoteIdentifier(schema)}.$quotedTable';
}

String quoteColumn(String column) => quoteIdentifier(column);
