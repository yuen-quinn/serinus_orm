import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/test_entity.dart';

void main() {
  late FakeSession session;

  setUp(() {
    session = FakeSession();
    session.result = const DbResult(rows: [], affectedRows: 0);
    OrmContext.setDefault(session);
  });

  tearDown(OrmContext.clearDefault);

  group('optimistic locking', () {
    test('update without expectedVersion still bumps the version', () async {
      await testUsers.query().where(userFields.id.eq(7)).update([
        userFields.email.set('x@example.com'),
      ]);

      final sql = session.lastSql;
      expect(sql, contains('"version" = "version" + 1'));
      expect(sql, isNot(contains('::int + 1')));
    });

    test('expectedVersion adds a version predicate', () async {
      session.result = const DbResult(rows: [], affectedRows: 1);
      await testUsers.query().where(userFields.id.eq(7)).update([
        userFields.email.set('x@example.com'),
      ], expectedVersion: 3);

      final sql = session.lastSql;
      expect(
        sql,
        contains('("id" = \$4 AND "deleted_at" IS NULL) AND "version" = \$5'),
      );
      expect(sql, contains('"version" = \$3::int + 1'));
      expect(session.lastParameters, [
        'x@example.com',
        isA<DateTime>(),
        3,
        7,
        3,
      ]);
    });

    test('expectedVersion throws OrmConflictError on zero rows', () {
      expect(
        () => testUsers.query().where(userFields.id.eq(7)).update([
          userFields.email.set('x@example.com'),
        ], expectedVersion: 1),
        throwsA(isA<OrmConflictError>()),
      );
    });

    test('expectedVersion needs a version column', () {
      final meta = EntityMeta<TestUser>(
        type: TestUser,
        table: 'no_version',
        columns: const [
          ColumnMeta(
            name: 'id',
            property: 'id',
            type: ColumnType.bigint,
            primaryKey: true,
          ),
        ],
        fromRow: testUserMeta.fromRow,
      );
      final repository = EntityRepository<TestUser>(meta);

      expect(
        () => repository
            .query()
            .where(Field<Object?>(meta.primaryKey).eq(1))
            .update([
              Field<Object?>(meta.primaryKey).set(2),
            ], expectedVersion: 1),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('soft delete lifecycle', () {
    test('softDelete sets the timestamp', () async {
      await testUsers.query().where(userFields.id.eq(3)).softDelete();

      final sql = session.lastSql;
      expect(sql, contains('UPDATE "users" SET "deleted_at" = \$1'));
      expect(sql, contains('"version" = "version" + 1'));
      expect(session.lastParameters.first, isA<DateTime>());
    });

    test('restore clears the timestamp and includes deleted rows', () async {
      await testUsers.query().where(userFields.id.eq(3)).restore();

      final sql = session.lastSql;
      expect(sql, contains('UPDATE "users" SET "deleted_at" = \$1'));
      expect(sql, isNot(contains('"deleted_at" IS NULL')));
      expect(session.lastParameters.first, isNull);
    });

    test('forceDelete ignores the soft-delete filter', () async {
      await testUsers.query().where(userFields.id.eq(3)).forceDelete();

      expect(session.lastSql, 'DELETE FROM "users" WHERE "id" = \$1');
      expect(session.lastParameters, [3]);
    });

    test('soft-delete helpers need a @SoftDelete column', () {
      final meta = EntityMeta<TestUser>(
        type: TestUser,
        table: 'plain',
        columns: const [
          ColumnMeta(
            name: 'id',
            property: 'id',
            type: ColumnType.bigint,
            primaryKey: true,
          ),
        ],
        fromRow: testUserMeta.fromRow,
      );
      final query = EntityRepository<TestUser>(meta).query();

      expect(query.softDelete, throwsA(isA<StateError>()));
      expect(query.restore, throwsA(isA<StateError>()));
    });

    test('soft-delete helpers require a predicate', () {
      expect(
        testUsers.query().softDelete,
        throwsA(isA<OrmUnsafeMutationError>()),
      );
      expect(testUsers.query().restore, throwsA(isA<OrmUnsafeMutationError>()));
      expect(
        testUsers.query().forceDelete,
        throwsA(isA<OrmUnsafeMutationError>()),
      );
    });
  });

  group('batch writes', () {
    test('insertMany sends one multi-row insert', () async {
      session.enqueue(const DbResult(rows: [], affectedRows: 2));

      await testUsers.insertMany([
        const TestUserInsert(email: 'a@example.com'),
        const TestUserInsert(email: 'b@example.com'),
      ]);

      final sql = session.lastSql;
      expect(sql, contains('), ('));
      expect(session.lastParameters, hasLength(10));
    });

    test('insertMany chunks by the parameter budget', () async {
      session.enqueue(const DbResult(rows: [], affectedRows: 1));
      session.enqueue(const DbResult(rows: [], affectedRows: 1));

      await testUsers.insertMany([
        const TestUserInsert(email: 'a@example.com'),
        const TestUserInsert(email: 'b@example.com'),
      ], maxParameters: 3);

      expect(session.calls, hasLength(2));
      expect(session.calls[0].parameters, hasLength(5));
      expect(session.calls[1].parameters, hasLength(5));
    });

    test('upsertMany applies ON CONFLICT with updateAll', () async {
      session.enqueue(const DbResult(rows: [], affectedRows: 0));

      await testUsers.upsertMany(
        [const TestUserInsert(email: 'a@example.com')],
        conflictColumns: ['email'],
        updateAll: true,
      );

      final sql = session.lastSql;
      expect(sql, contains('ON CONFLICT ("email")'));
      expect(sql, contains('DO UPDATE SET'));
      expect(sql, isNot(contains('"email" = EXCLUDED."email"')));
      expect(sql, isNot(contains('"id" = EXCLUDED."id"')));
    });

    test('upsertMany rejects an empty conflict target', () {
      expect(
        () => testUsers.upsertMany([
          const TestUserInsert(email: 'a@example.com'),
        ], conflictColumns: []),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
