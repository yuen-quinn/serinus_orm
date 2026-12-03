import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/test_entity.dart';

final class _CreateUsers extends Migration {
  @override
  String get version => '20261203_001';

  @override
  String get name => 'create_users';

  @override
  Future<void> up(MigrationBuilder builder) =>
      builder.createTable(testUserMeta);

  @override
  Future<void> down(MigrationBuilder builder) => builder.dropTable('users');
}

final class _AddBio extends Migration {
  @override
  String get version => '20261203_002';

  @override
  String get name => 'add_bio';

  @override
  Future<void> up(MigrationBuilder builder) => builder.addColumn(
        'users',
        Schema.text('bio', nullable: true),
      );

  @override
  Future<void> down(MigrationBuilder builder) => builder.dropColumn(
        'users',
        'bio',
      );
}

final class _MemoryStore implements MigrationStore {
  final Set<String> versions = {};

  @override
  Future<Set<String>> applied(OrmSession session) async => {...versions};

  @override
  Future<void> ensure(OrmSession session) async {}

  @override
  Future<void> forget(OrmSession session, String version) async {
    versions.remove(version);
  }

  @override
  Future<String?> last(OrmSession session) async {
    if (versions.isEmpty) return null;
    final sorted = versions.toList()..sort();
    return sorted.last;
  }

  @override
  Future<void> record(OrmSession session, Migration migration) async {
    versions.add(migration.version);
  }
}

void main() {
  late FakeSession session;
  late _MemoryStore store;
  late MigrationRunner runner;

  setUp(() {
    session = FakeSession();
    store = _MemoryStore();
    runner = MigrationRunner(
      migrations: [_AddBio(), _CreateUsers()],
      store: store,
    );
  });

  test('applies migrations in version order', () async {
    final report = await runner.applyToSession(session);

    expect(report.applied, ['20261203_001', '20261203_002']);
    expect(report.skipped, isEmpty);
    expect(store.versions, {'20261203_001', '20261203_002'});
    expect(
      session.calls.first.sql,
      startsWith('CREATE TABLE IF NOT EXISTS "users"'),
    );
    expect(
      session.calls.map((call) => call.sql),
      contains(startsWith('ALTER TABLE "users" ADD COLUMN "bio" text')),
    );
  });

  test('skips already applied migrations', () async {
    await runner.applyToSession(session);
    final callsAfterFirstRun = session.calls.length;

    final report = await runner.applyToSession(session);

    expect(report.applied, isEmpty);
    expect(
      report.skipped,
      ['20261203_001', '20261203_002'],
    );
    expect(session.calls.length, callsAfterFirstRun);
  });

  test('reports status', () async {
    expect((await runner.statusForSession(session)).pending, [
      '20261203_001',
      '20261203_002',
    ]);

    await runner.applyToSession(session);

    final status = await runner.statusForSession(session);
    expect(status.applied, ['20261203_001', '20261203_002']);
    expect(status.pending, isEmpty);
    expect(status.isUpToDate, isTrue);
  });

  test('rolls back the last migration', () async {
    await runner.applyToSession(session);

    final version = await runner.rollbackLastToSession(session);

    expect(version, '20261203_002');
    expect(store.versions, {'20261203_001'});
    expect(
      session.calls.last.sql,
      'ALTER TABLE "users" DROP COLUMN IF EXISTS "bio"',
    );
    expect(await runner.rollbackLastToSession(session), '20261203_001');
    expect(await runner.rollbackLastToSession(session), isNull);
  });

  test('rejects duplicate versions', () async {
    final duplicate = MigrationRunner(
      migrations: [_CreateUsers(), _CreateUsers()],
      store: store,
    );

    expect(
      () => duplicate.applyToSession(session),
      throwsA(isA<MigrationError>()),
    );
  });

  test('migration builder compiles typed operations', () async {
    final recording = FakeSession();
    final realBuilder = MigrationBuilder(recording);

    await realBuilder.dropTable('users');
    await realBuilder.addColumn('users', Schema.text('bio', nullable: true));
    await realBuilder.dropColumn('users', 'bio');
    await realBuilder.renameColumn('users', 'bio', 'about');
    await realBuilder.renameTable('users', 'accounts');
    await realBuilder.createIndex(
      'users',
      const IndexMeta(columns: ['email'], unique: true),
    );
    await realBuilder.dropIndex('idx_users_email');

    expect(recording.calls[0].sql, 'DROP TABLE IF EXISTS "users"');
    expect(
      recording.calls[1].sql,
      'ALTER TABLE "users" ADD COLUMN "bio" text',
    );
    expect(
      recording.calls[2].sql,
      'ALTER TABLE "users" DROP COLUMN IF EXISTS "bio"',
    );
    expect(
      recording.calls[3].sql,
      'ALTER TABLE "users" RENAME COLUMN "bio" TO "about"',
    );
    expect(recording.calls[4].sql, 'ALTER TABLE "users" RENAME TO "accounts"');
    expect(recording.calls[5].sql, contains('CREATE UNIQUE INDEX'));
    expect(recording.calls[6].sql, 'DROP INDEX IF EXISTS "idx_users_email"');
  });
}
