import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/test_entity.dart';

void main() {
  late FakeSession session;

  setUp(() {
    session = FakeSession();
    OrmContext.setDefault(session);
  });

  tearDown(OrmContext.clearDefault);

  test('select filters by predicate and soft delete', () async {
    session.result = DbResult(
      rows: [
        DbRow({
          'id': 1,
          'email': 'a@example.com',
          'name': null,
          'created_at': DateTime.utc(2026),
          'updated_at': DateTime.utc(2026),
          'version': 1,
          'deleted_at': null,
        }),
      ],
      affectedRows: 1,
    );

    final rows = await testUsers
        .query()
        .where(userFields.email.eq('a@example.com'))
        .orderBy(userFields.createdAt.desc())
        .limit(10)
        .toList();

    expect(rows, hasLength(1));
    expect(rows.single.email, 'a@example.com');
    expect(
      session.lastSql,
      contains('WHERE "email" = \$1 AND "deleted_at" IS NULL'),
    );
    expect(session.lastSql, contains('ORDER BY "created_at" DESC'));
    expect(session.lastSql, contains('LIMIT 10'));
    expect(session.lastParameters, ['a@example.com']);
  });

  test('withDeleted removes the soft delete filter', () async {
    await testUsers.query().withDeleted().toList();

    expect(session.lastSql, isNot(contains('"deleted_at" IS NULL')));
  });

  test('insert fills the snowflake id and timestamps', () async {
    session.result = DbResult(
      rows: [
        DbRow({
          'id': 1,
          'email': 'new@example.com',
          'name': 'New',
          'created_at': DateTime.utc(2026),
          'updated_at': DateTime.utc(2026),
          'version': 1,
          'deleted_at': null,
        }),
      ],
      affectedRows: 1,
    );

    final user = await testUsers.insert(
      const TestUserInsert(email: 'new@example.com', name: 'New'),
    );

    expect(user.id, 1);
    expect(session.lastSql, startsWith('INSERT INTO "users"'));
    expect(session.lastSql, contains('RETURNING *'));
    expect(session.lastParameters, contains(1));
    expect(session.lastParameters.whereType<DateTime>(), hasLength(2));
  });

  test('insertMany uses one statement', () async {
    session.result = DbResult(
      rows: [
        DbRow({
          'id': 1,
          'email': 'a@example.com',
          'name': null,
          'created_at': DateTime.utc(2026),
          'updated_at': DateTime.utc(2026),
          'version': 1,
          'deleted_at': null,
        }),
        DbRow({
          'id': 2,
          'email': 'b@example.com',
          'name': null,
          'created_at': DateTime.utc(2026),
          'updated_at': DateTime.utc(2026),
          'version': 1,
          'deleted_at': null,
        }),
      ],
      affectedRows: 2,
    );

    final users = await testUsers.insertMany(const [
      TestUserInsert(email: 'a@example.com'),
      TestUserInsert(email: 'b@example.com'),
    ]);

    expect(users, hasLength(2));
    expect(session.calls, hasLength(1));
    expect(session.lastSql, contains('), ('));
  });

  test('update refreshes updated_at and increments version', () async {
    session.result = const DbResult(rows: [], affectedRows: 1);

    final affected = await testUsers.query().where(
      userFields.id.eq(42),
    ).update([
      userFields.name.set('Renamed'),
    ]);

    expect(affected, 1);
    expect(session.lastSql, startsWith('UPDATE "users" SET '));
    expect(session.lastSql, contains('"name" = \$1'));
    expect(session.lastSql, contains('"updated_at" = \$2'));
    expect(
      session.lastSql,
      contains('"version" = "version" + 1'),
    );
    expect(session.lastSql, contains('WHERE "id" = \$3'));
    expect(
      session.lastSql,
      contains('"deleted_at" IS NULL'),
    );
    expect(session.lastParameters.first, 'Renamed');
    expect(session.lastParameters[1], isA<DateTime>());
    expect(session.lastParameters[2], 42);
  });

  test('delete requires a predicate', () async {
    expect(
      testUsers.query().delete,
      throwsA(isA<OrmUnsafeMutationError>()),
    );
  });

  test('update requires a predicate', () async {
    expect(
      () => testUsers.query().update([userFields.name.set('x')]),
      throwsA(isA<OrmUnsafeMutationError>()),
    );
  });

  test('delete compiles a predicate', () async {
    session.result = const DbResult(rows: [], affectedRows: 2);

    final affected = await testUsers
        .query()
        .where(userFields.email.ilike('%@spam.com'))
        .delete();

    expect(affected, 2);
    expect(session.lastSql, startsWith('DELETE FROM "users" WHERE '));
    expect(session.lastSql, contains('"email" ILIKE \$1'));
    expect(session.lastSql, contains('"deleted_at" IS NULL'));
    expect(session.lastParameters, ['%@spam.com']);
  });

  test('count and exists use the same filters', () async {
    session.result = const DbResult(
      rows: [DbRow({'count': 3})],
      affectedRows: 1,
    );

    expect(await testUsers.query().count(), 3);
    expect(session.lastSql, contains('COUNT(*)'));
    expect(session.lastSql, contains('"deleted_at" IS NULL'));

    session.result = const DbResult(
      rows: [DbRow({'exists': 1})],
      affectedRows: 1,
    );
    expect(await testUsers.query().exists(), isTrue);
    expect(session.lastSql, contains('LIMIT 1'));
  });

  test('findByPk queries the primary key', () async {
    session.result = const DbResult(rows: [], affectedRows: 0);

    final user = await testUsers.findByPk(99);

    expect(user, isNull);
    expect(session.lastSql, contains('"id" = \$1'));
    expect(session.lastParameters, [99]);
  });

  test('inList expands to bound parameters', () async {
    await testUsers.query().where(userFields.id.inList([1, 2, 3])).toList();

    expect(session.lastSql, contains('"id" IN (\$1, \$2, \$3)'));
    expect(session.lastParameters, [1, 2, 3]);
  });

  test('null comparison uses IS NULL', () async {
    await testUsers.query().where(userFields.name.eq(null)).toList();

    expect(session.lastSql, contains('"name" IS NULL'));
  });

  test('offset pagination returns total and bounds', () async {
    session.enqueue(
      const DbResult(rows: [DbRow({'count': 25})], affectedRows: 1),
    );
    session.enqueue(
      DbResult(rows: [_row(11), _row(12)], affectedRows: 2),
    );

    final page = await testUsers.query().paginate(page: 2, pageSize: 10);

    expect(page.items.map((row) => row.id), [11, 12]);
    expect(page.total, 25);
    expect(page.page, 2);
    expect(page.pageSize, 10);
    expect(page.pageCount, 3);
    expect(page.hasNext, isTrue);
    expect(page.hasPrevious, isTrue);
    expect(session.calls[0].sql, contains('COUNT(*)'));
    expect(session.calls[1].sql, contains('LIMIT 10 OFFSET 10'));
  });

  test('cursor pagination uses the primary key and returns next cursor', () async {
    session.enqueue(
      DbResult(rows: [_row(1), _row(2), _row(3)], affectedRows: 3),
    );

    final page = await testUsers.query().paginateAfter(
      key: userFields.id,
      keyOf: (user) => user.id,
      limit: 2,
    );

    expect(page.items.map((row) => row.id), [1, 2]);
    expect(page.nextCursor, 2);
    expect(page.hasMore, isTrue);
    expect(session.lastSql, contains('ORDER BY "id" ASC'));
    expect(session.lastSql, contains('LIMIT 3'));
  });

  test('cursor pagination applies the cursor predicate', () async {
    session.enqueue(
      DbResult(rows: [_row(21), _row(22)], affectedRows: 2),
    );

    final page = await testUsers.query().paginateAfter(
      key: userFields.id,
      keyOf: (user) => user.id,
      cursor: 20,
      limit: 1,
      ascending: false,
    );

    expect(page.items.map((row) => row.id), [21]);
    expect(page.nextCursor, 21);
    expect(page.hasMore, isTrue);
    expect(session.lastSql, contains('"id" < \$1'));
    expect(session.lastSql, contains('ORDER BY "id" DESC'));
    expect(session.lastParameters, [20]);
  });
}

DbRow _row(int id) => DbRow({
      'id': id,
      'email': 'u$id@example.com',
      'name': 'User $id',
      'created_at': DateTime.utc(2026),
      'updated_at': DateTime.utc(2026),
      'version': 1,
      'deleted_at': null,
    });
