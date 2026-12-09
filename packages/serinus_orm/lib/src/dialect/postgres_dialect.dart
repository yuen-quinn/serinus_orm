import '../metadata/metadata.dart';
import '../runtime/orm_session.dart' show DialectCapabilities;
import 'sql_dialect.dart';

/// PostgreSQL SQL rendering.
final class PostgresDialect implements SqlDialect {
  const PostgresDialect._();

  static const instance = PostgresDialect._();

  @override
  String get name => 'postgres';

  @override
  DialectCapabilities get capabilities => DialectCapabilities.postgres;

  @override
  String quoteIdentifier(String identifier) {
    final escaped = identifier.replaceAll('"', '""');
    return '"$escaped"';
  }

  @override
  String quoteTable(String table, {String? schema}) {
    final quotedTable = quoteIdentifier(OrmNaming.table(table));
    if (schema == null || schema.isEmpty) return quotedTable;
    return '${quoteIdentifier(schema)}.$quotedTable';
  }

  @override
  String quoteColumn(String column, {String? qualifier}) {
    final quotedColumn = quoteIdentifier(column);
    if (qualifier == null || qualifier.isEmpty) return quotedColumn;
    return '${quoteIdentifier(qualifier)}.$quotedColumn';
  }

  @override
  String placeholder(int index) => '\$$index';

  @override
  String vectorParameter(String placeholder, {bool half = false}) =>
      '$placeholder::${half ? 'halfvec' : 'vector'}';

  @override
  String limitOffset({int? limit, int? offset}) {
    final buffer = StringBuffer();
    if (limit != null) buffer.write(' LIMIT $limit');
    if (offset != null) buffer.write(' OFFSET $offset');
    return buffer.toString();
  }

  @override
  String returning(String target) => ' RETURNING $target';

  @override
  String forUpdate({bool skipLocked = false}) =>
      skipLocked ? ' FOR UPDATE SKIP LOCKED' : ' FOR UPDATE';
}
