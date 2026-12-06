import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm/src/query/sql_builder.dart';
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

  test('toSql compiles without executing', () {
    final sql = testUsers.query().where(userFields.email.eq('a@b.c')).toSql();

    expect(sql, contains('SELECT * FROM "users"'));
    expect(sql, contains('WHERE "email" = \$1'));
    expect(session.calls, isEmpty);
  });

  test('toQueryPlan exposes the bound parameters', () {
    final plan = testUsers
        .query()
        .where(userFields.email.eq('alex@example.com'))
        .toQueryPlan();

    expect(plan.sql, contains('"email" = \$1'));
    expect(plan.parameters, ['alex@example.com']);
    expect(session.calls, isEmpty);
  });

  test('projected queries can be compiled too', () {
    final sql = testUsers
        .query()
        .project(userFields, (u) => [u.id.named('id')])
        .toSql();

    expect(sql, contains('SELECT "id" AS "id" FROM "users"'));
    expect(session.calls, isEmpty);
  });

  group('SqlDialect', () {
    test('postgres dialect renders placeholders and limits', () {
      final dialect = dialectFor('postgres');

      expect(dialect.placeholder(1), '\$1');
      expect(dialect.vectorParameter('\$1'), '\$1::vector');
      expect(dialect.limitOffset(limit: 10, offset: 20), ' LIMIT 10 OFFSET 20');
      expect(dialect.limitOffset(), '');
      expect(dialect.forUpdate(skipLocked: true), ' FOR UPDATE SKIP LOCKED');
      expect(dialect.returning('*'), ' RETURNING *');
    });

    test('unknown dialects are rejected', () {
      expect(() => dialectFor('oracle'), throwsA(isA<UnsupportedError>()));
    });

    test('SqlBuilder uses the provided dialect', () {
      final builder = SqlBuilder(dialect: dialectFor('postgres'));

      expect(builder.bind(1), '\$1');
      expect(builder.bind(2), '\$2');
    });
  });

  test('projected toSql does not execute and respects distinct', () {
    final sql = testUsers
        .query()
        .distinct()
        .where(userFields.email.eq('a@b.c'))
        .project(userFields, (u) => [u.email.named('email')])
        .toSql();

    expect(
      sql,
      'SELECT DISTINCT "email" AS "email" FROM "users" '
      'WHERE "email" = \$1 AND "deleted_at" IS NULL',
    );
    expect(session.calls, isEmpty);
  });

  test('update rejects a base alias', () {
    expect(
      () => testUsers.query().alias('u').update([userFields.email.set('x')]),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('metadata caches derived columns', () {
    expect(testUserMeta.primaryKey.name, 'id');
    expect(testUserMeta.primaryKeys, hasLength(1));
    expect(testUserMeta.softDeleteColumn?.name, 'deleted_at');
    expect(testUserMeta.updatedAtColumn?.name, 'updated_at');
    expect(testUserMeta.versionColumn?.name, 'version');
    expect(testUserMeta.hasSoftDelete, isTrue);
  });
}
