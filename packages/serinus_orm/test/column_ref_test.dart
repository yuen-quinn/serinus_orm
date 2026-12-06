import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/join_entity.dart';

void main() {
  group('ColumnRef', () {
    test('renders a bare or qualified column', () {
      expect(const ColumnRef('email').toSql(), '"email"');
      expect(const ColumnRef('email', qualifier: 'u').toSql(), '"u"."email"');
    });

    test('compares by column and qualifier', () {
      expect(const ColumnRef('id'), const ColumnRef('id'));
      expect(
        const ColumnRef('id', qualifier: 'a'),
        isNot(const ColumnRef('id', qualifier: 'b')),
      );
    });

    test('withQualifier returns a plain reference', () {
      final ref = const ColumnRef('id', qualifier: 'a').withQualifier('b');
      expect(ref, const ColumnRef('id', qualifier: 'b'));
      expect(ref, isNot(isA<QualifiedColumn>()));
    });
  });

  group('qualified compilation', () {
    late FakeSession session;

    setUp(() {
      session = FakeSession();
      session.result = DbResult(rows: [joinPostRow(1)], affectedRows: 1);
      OrmContext.setDefault(session);
    });

    tearDown(OrmContext.clearDefault);

    test('plain queries leave columns bare', () async {
      await EntityQuery<JoinPost>(
        session,
        joinPostMeta,
      ).where(joinPostFields.published.eq(true)).toList();

      expect(session.lastSql, contains('WHERE "published" = \$1'));
    });

    test('joined queries qualify unqualified base fields', () async {
      await EntityQuery<JoinPost>(session, joinPostMeta)
          .join(postAuthor, alias: 'author')
          .where(joinPostFields.published.eq(true))
          .toList();

      expect(session.lastSql, contains('WHERE "posts"."published" = \$1'));
      expect(session.lastSql, contains('ON "posts"."author_id"'));
    });

    test('base alias qualifies the SELECT target', () async {
      await EntityQuery<JoinPost>(
        session,
        joinPostMeta,
      ).alias('posts').join(postAuthor, alias: 'author').toList();

      expect(
        session.lastSql,
        contains('SELECT "posts".* FROM "posts" AS "posts"'),
      );
    });

    test('ordered joins keep the order of the join keys', () async {
      await EntityQuery<JoinPost>(
        session,
        joinPostMeta,
      ).join(postAuthor).where(joinPostFields.published.eq(true)).toList();

      expect(
        session.lastSql,
        contains('ON "posts"."author_id" = "users"."id"'),
      );
    });
  });
}
