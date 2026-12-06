import 'postgres_dialect.dart';
import 'sql_dialect.dart';

/// Resolves the [SqlDialect] for a session dialect name.
SqlDialect dialectFor(String name) {
  return switch (name) {
    'postgres' => PostgresDialect.instance,
    _ => throw UnsupportedError('Unsupported SQL dialect "$name"'),
  };
}
