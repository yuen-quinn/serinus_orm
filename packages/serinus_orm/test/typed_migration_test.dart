import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/test_entity.dart';

final class _TypedSchema extends Migration {
  @override
  String get version => '20261204_001';

  @override
  String get name => 'typed_schema';

  @override
  Future<void> up(MigrationBuilder builder) async {
    await builder.addGeneratedColumn(
      'users',
      GeneratedColumnSpec(
        'email_lower',
        ColumnType.text,
        SqlFunctions.lower(userFields.email.expr),
        stored: false,
      ),
    );
    await builder.createIndexSpec(
      'users',
      IndexSpec(
        name: 'ix_users_lower_email',
        expression: SqlFunctions.lower(userFields.email.expr),
      ),
    );
    await builder.createIndexSpec(
      'users',
      IndexSpec(
        name: 'ix_users_active_email',
        columns: const ['email'],
        where: userFields.deletedAt.isNull(),
      ),
    );
    await builder.addCheck(
      'users',
      CheckSpec('users_version_ck', userFields.version.gte(1)),
    );
    await builder.addForeignKey(
      'users',
      const ForeignKeySpec(
        name: 'users_email_ref_ck',
        columns: ['email'],
        referencesTable: 'users',
        referencedColumns: ['email'],
      ),
    );
  }

  @override
  Future<void> down(MigrationBuilder builder) => builder.dropTable('users');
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

  setUp(() {
    session = FakeSession();
  });

  test('typed migration generates DDL without raw SQL in application code',
      () async {
    final runner = MigrationRunner(
      migrations: [_TypedSchema()],
      store: _MemoryStore(),
    );

    await runner.applyToSession(session);
    final sql = session.calls.map((call) => call.sql).toList();

    expect(
      sql,
      contains(
        'ALTER TABLE "users" ADD COLUMN "email_lower" text '
        'GENERATED ALWAYS AS (lower("email")) VIRTUAL',
      ),
    );
    expect(
      sql,
      contains(
        'CREATE INDEX IF NOT EXISTS "ix_users_lower_email" '
        'ON "users" USING btree ((lower("email")))',
      ),
    );
    expect(
      sql,
      contains(
        'CREATE INDEX IF NOT EXISTS "ix_users_active_email" '
        'ON "users" USING btree ("email") WHERE "deleted_at" IS NULL',
      ),
    );
    expect(
      sql,
      contains(
        'ALTER TABLE "users" ADD CONSTRAINT "users_version_ck" '
        'CHECK ("version" >= 1)',
      ),
    );
    expect(
      sql,
      contains(
        'ALTER TABLE "users" ADD CONSTRAINT "users_email_ref_ck" '
        'FOREIGN KEY ("email") REFERENCES "users" ("email") '
        'ON DELETE CASCADE ON UPDATE NO ACTION',
      ),
    );
    expect(session.calls.every((call) => call.parameters.isEmpty), isTrue);
  });
}
