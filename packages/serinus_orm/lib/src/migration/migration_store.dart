import '../query/sql_builder.dart';
import '../runtime/orm_session.dart';
import 'migration.dart';

/// Persists which migrations have been applied.
abstract interface class MigrationStore {
  Future<void> ensure(OrmSession session);

  Future<Set<String>> applied(OrmSession session);

  Future<String?> last(OrmSession session);

  Future<void> record(OrmSession session, Migration migration);

  Future<void> forget(OrmSession session, String version);
}

/// PostgreSQL migration history table.
final class PostgresMigrationStore implements MigrationStore {
  const PostgresMigrationStore({
    this.table = '_serinus_orm_migrations',
  });

  final String table;

  @override
  Future<void> ensure(OrmSession session) async {
    await session.execute(
      'CREATE TABLE IF NOT EXISTS ${_table()} ('
      '"version" text PRIMARY KEY, '
      '"name" text NOT NULL, '
      '"applied_at" timestamptz NOT NULL DEFAULT now()'
      ')',
    );
  }

  @override
  Future<Set<String>> applied(OrmSession session) async {
    final result = await session.execute(
      'SELECT "version" FROM ${_table()} ORDER BY "version" ASC',
    );
    return {
      for (final row in result.rows) row.getString('version'),
    };
  }

  @override
  Future<String?> last(OrmSession session) async {
    final result = await session.execute(
      'SELECT "version" FROM ${_table()} '
      'ORDER BY "version" DESC LIMIT 1',
    );
    if (result.rows.isEmpty) return null;
    return result.rows.first.getString('version');
  }

  @override
  Future<void> record(OrmSession session, Migration migration) async {
    await session.execute(
      'INSERT INTO ${_table()} ("version", "name") VALUES (\$1, \$2)',
      parameters: [migration.version, migration.name],
    );
  }

  @override
  Future<void> forget(OrmSession session, String version) async {
    await session.execute(
      'DELETE FROM ${_table()} WHERE "version" = \$1',
      parameters: [version],
    );
  }

  String _table() => quoteIdentifier(table);
}
