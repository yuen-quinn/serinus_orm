/// SQL rendering strategy for one database engine.
///
/// Query builders and compilers depend on this interface instead of calling
/// PostgreSQL-specific helpers directly. Only PostgreSQL is implemented today;
/// SQLite and MySQL can be added without touching the query layer.
library;

import '../runtime/orm_session.dart' show DialectCapabilities;

abstract interface class SqlDialect {
  /// Dialect name as reported by [OrmSession.dialect].
  String get name;

  /// Features this dialect supports.
  DialectCapabilities get capabilities;

  String quoteIdentifier(String identifier);

  String quoteTable(String table, {String? schema});

  String quoteColumn(String column, {String? qualifier});

  /// Positional placeholder for the given 1-based [index].
  String placeholder(int index);

  /// Placeholder with the cast needed to bind a pgvector value.
  String vectorParameter(String placeholder, {bool half = false});

  /// Appends `LIMIT` / `OFFSET` to a statement.
  String limitOffset({int? limit, int? offset});

  /// Appends a `RETURNING` clause, or an empty string when unsupported.
  String returning(String target);

  /// Appends a row lock clause.
  String forUpdate({bool skipLocked = false});
}
