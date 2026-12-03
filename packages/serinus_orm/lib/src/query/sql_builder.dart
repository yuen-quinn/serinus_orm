/// Internal SQL construction helpers. Not exported to application code.
library;

final class SqlBuilder {
  final List<Object?> parameters = [];

  String bind(Object? value) {
    parameters.add(value);
    return '\$${parameters.length}';
  }

  bool get isEmpty => parameters.isEmpty;
}

String quoteIdentifier(String identifier) {
  final escaped = identifier.replaceAll('"', '""');
  return '"$escaped"';
}

String quoteTable(String table, {String? schema}) {
  final quotedTable = quoteIdentifier(table);
  if (schema == null || schema.isEmpty) return quotedTable;
  return '${quoteIdentifier(schema)}.$quotedTable';
}

String quoteColumn(String column) => quoteIdentifier(column);
