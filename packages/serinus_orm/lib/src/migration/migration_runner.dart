import '../runtime/errors.dart';
import '../runtime/orm.dart';
import '../runtime/orm_session.dart';
import 'migration.dart';
import 'migration_store.dart';

/// Applies, rolls back and reports migrations.
final class MigrationRunner {
  MigrationRunner({
    required this.migrations,
    MigrationStore? store,
  }) : store = store ?? const PostgresMigrationStore();

  final List<Migration> migrations;
  final MigrationStore store;

  /// Applies all pending migrations inside individual transactions.
  Future<MigrationReport> apply(Orm orm) async {
    _validateVersions();
    await store.ensure(orm.session);

    final applied = await store.applied(orm.session);
    final pending = _sortedMigrations()
        .where((migration) => !applied.contains(migration.version))
        .toList(growable: false);

    final appliedNow = <String>[];
    for (final migration in pending) {
      await orm.transaction((tx) async {
        await migration.up(MigrationBuilder(tx));
        await store.record(tx, migration);
      });
      appliedNow.add(migration.version);
    }

    return MigrationReport(
      applied: appliedNow,
      skipped: _sortedMigrations()
          .where((migration) => applied.contains(migration.version))
          .map((migration) => migration.version)
          .toList(growable: false),
    );
  }

  /// Applies pending migrations on an already bound session.
  ///
  /// Prefer [apply] in production: it wraps every migration in a transaction.
  Future<MigrationReport> applyToSession(OrmSession session) async {
    _validateVersions();
    await store.ensure(session);

    final applied = await store.applied(session);
    final pending = _sortedMigrations()
        .where((migration) => !applied.contains(migration.version))
        .toList(growable: false);

    for (final migration in pending) {
      await migration.up(MigrationBuilder(session));
      await store.record(session, migration);
    }

    return MigrationReport(
      applied: pending.map((migration) => migration.version).toList(),
      skipped: applied.toList(growable: false),
    );
  }

  /// Rolls back the most recently applied migration.
  ///
  /// Returns the rolled-back version, or `null` when no migration is applied.
  Future<String?> rollbackLast(Orm orm) async {
    await store.ensure(orm.session);
    final last = await store.last(orm.session);
    if (last == null) return null;

    final migration = _findByVersion(last);
    await orm.transaction((tx) async {
      await migration.down(MigrationBuilder(tx));
      await store.forget(tx, last);
    });
    return last;
  }

  /// Rolls back the last migration on an already bound session.
  Future<String?> rollbackLastToSession(OrmSession session) async {
    await store.ensure(session);
    final last = await store.last(session);
    if (last == null) return null;

    final migration = _findByVersion(last);
    await migration.down(MigrationBuilder(session));
    await store.forget(session, last);
    return last;
  }

  /// Returns the applied and pending versions.
  Future<MigrationStatus> status(Orm orm) => statusForSession(orm.session);

  /// Returns the applied and pending versions for an already bound session.
  Future<MigrationStatus> statusForSession(OrmSession session) async {
    _validateVersions();
    await store.ensure(session);

    final applied = await store.applied(session);
    final all = _sortedMigrations();
    return MigrationStatus(
      applied: all
          .where((migration) => applied.contains(migration.version))
          .map((migration) => migration.version)
          .toList(growable: false),
      pending: all
          .where((migration) => !applied.contains(migration.version))
          .map((migration) => migration.version)
          .toList(growable: false),
    );
  }

  Migration _findByVersion(String version) {
    for (final migration in migrations) {
      if (migration.version == version) return migration;
    }
    throw MigrationError(
      'Applied migration "$version" is not present in the migration list.',
    );
  }

  List<Migration> _sortedMigrations() {
    final sorted = [...migrations]
      ..sort((left, right) => left.version.compareTo(right.version));
    return sorted;
  }

  void _validateVersions() {
    final seen = <String>{};
    for (final migration in migrations) {
      if (migration.version.trim().isEmpty) {
        throw MigrationError(
          'Migration ${migration.runtimeType} has an empty version.',
        );
      }
      if (!seen.add(migration.version)) {
        throw MigrationError(
          'Duplicate migration version "${migration.version}".',
        );
      }
    }
  }
}
