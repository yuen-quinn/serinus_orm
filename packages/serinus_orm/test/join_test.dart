import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/join_entity.dart';

void main() {
  late FakeSession session;

  setUp(() {
    session = FakeSession();
    OrmContext.setDefault(session);
  });

  tearDown(OrmContext.clearDefault);

  test(
    'inner join derives the ON condition and qualifies joined filters',
    () async {
      session.result = DbResult(rows: [joinPostRow(1)], affectedRows: 1);

      final posts = await EntityQuery<JoinPost>(session, joinPostMeta)
          .join(
            postAuthor,
            alias: 'author',
            where: (author) => author.role.eq('admin'),
          )
          .toList();

      expect(posts, hasLength(1));
      expect(
        session.lastSql,
        contains(
          'SELECT "posts".* FROM "posts" '
          'INNER JOIN "users" AS "author" '
          'ON "posts"."author_id" = "author"."id" '
          'AND "author"."deleted_at" IS NULL',
        ),
      );
      expect(session.lastSql, contains('WHERE "author"."role" = \$1'));
      expect(session.lastParameters, ['admin']);
    },
  );

  test(
    'left join keeps soft-deleted joined rows when withDeleted is set',
    () async {
      session.result = DbResult(rows: [joinPostRow(1)], affectedRows: 1);

      await EntityQuery<JoinPost>(session, joinPostMeta)
          .join(
            postAuthor,
            type: JoinType.left,
            alias: 'author',
            withDeleted: true,
          )
          .toList();

      expect(session.lastSql, contains('LEFT JOIN "users" AS "author"'));
      expect(session.lastSql, isNot(contains('"author"."deleted_at"')));
    },
  );

  test('hasMany join uses the base key and target foreign key', () async {
    session.result = DbResult(rows: [joinUserRow(1)], affectedRows: 1);

    await EntityQuery<JoinUser>(
      session,
      joinUserMeta,
    ).join(userPosts).distinct().toList();

    expect(
      session.lastSql,
      contains(
        'SELECT DISTINCT "users".* FROM "users" '
        'INNER JOIN "posts" AS "posts" '
        'ON "users"."id" = "posts"."author_id"',
      ),
    );
  });

  test('projectWith selects qualified base and joined columns', () async {
    session.result = const DbResult(rows: [], affectedRows: 0);

    final query = EntityQuery<JoinPost>(
      session,
      joinPostMeta,
    ).join(postAuthor, alias: 'author');

    await query
        .projectWith(
          joinPostFields,
          postAuthor,
          alias: 'author',
          selections: (post, author) => [
            post.title.named('title'),
            author.email.named('email'),
          ],
        )
        .toList();

    expect(
      session.lastSql,
      contains(
        'SELECT "posts"."title" AS "title", '
        '"author"."email" AS "email" FROM "posts" '
        'INNER JOIN "users" AS "author"',
      ),
    );
  });

  test('join count counts distinct base rows', () async {
    session.result = const DbResult(
      rows: [
        DbRow({'count': 2}),
      ],
      affectedRows: 1,
    );

    final total = await EntityQuery<JoinUser>(
      session,
      joinUserMeta,
    ).join(userPosts).count();

    expect(total, 2);
    expect(
      session.lastSql,
      contains('COUNT(DISTINCT "users"."id") AS "count"'),
    );
  });

  test('base alias qualifies unqualified base predicates', () async {
    session.result = DbResult(rows: [joinPostRow(1)], affectedRows: 1);

    await EntityQuery<JoinPost>(session, joinPostMeta)
        .alias('p')
        .where(joinPostFields.published.eq(true))
        .join(
          postAuthor,
          alias: 'a',
          where: (author) => author.role.eq('admin'),
        )
        .toList();

    expect(
      session.lastSql,
      contains(
        'FROM "posts" AS "p" '
        'INNER JOIN "users" AS "a" '
        'ON "p"."author_id" = "a"."id" '
        'AND "a"."deleted_at" IS NULL',
      ),
    );
    expect(
      session.lastSql,
      contains('WHERE "p"."published" = \$1 AND "a"."role" = \$2'),
    );
    expect(session.lastParameters, [true, 'admin']);
  });

  test('base alias applies to count and exists', () async {
    session.result = const DbResult(
      rows: [
        DbRow({'count': 0}),
      ],
      affectedRows: 1,
    );

    await EntityQuery<JoinPost>(
      session,
      joinPostMeta,
    ).alias('p').join(postAuthor, alias: 'a').count();

    expect(session.lastSql, contains('FROM "posts" AS "p" INNER JOIN'));

    session.result = const DbResult(rows: [], affectedRows: 0);

    await EntityQuery<JoinPost>(
      session,
      joinPostMeta,
    ).alias('p').join(postAuthor, alias: 'a').exists();

    expect(session.lastSql, contains('FROM "posts" AS "p" INNER JOIN'));
  });

  test(
    'belongsTo count skips DISTINCT because the join cannot multiply rows',
    () async {
      session.enqueue(
        const DbResult(
          rows: [
            DbRow({'count': 2}),
          ],
          affectedRows: 1,
        ),
      );
      session.enqueue(
        DbResult(rows: [joinPostRow(1), joinPostRow(2)], affectedRows: 2),
      );

      await EntityQuery<JoinPost>(session, joinPostMeta)
          .join(postAuthor, alias: 'author', where: (a) => a.role.eq('admin'))
          .paginate(page: 2, pageSize: 10);

      expect(session.calls[0].sql, contains('SELECT COUNT(*) AS "count"'));
      expect(session.calls[1].sql, contains('LIMIT 10 OFFSET 10'));
    },
  );

  test('paginate uses the joined count and select queries', () async {
    session.enqueue(
      const DbResult(
        rows: [
          DbRow({'count': 2}),
        ],
        affectedRows: 1,
      ),
    );
    session.enqueue(
      DbResult(rows: [joinUserRow(1), joinUserRow(2)], affectedRows: 2),
    );

    final page = await EntityQuery<JoinUser>(session, joinUserMeta)
        .join(userPosts, where: (p) => p.published.eq(true))
        .distinct()
        .paginate(page: 2, pageSize: 10);

    expect(page.total, 2);
    expect(page.items.map((user) => user.id), [1, 2]);
    expect(page.hasPrevious, isTrue);
    expect(session.calls, hasLength(2));
    expect(session.calls[0].sql, contains('COUNT(DISTINCT "users"."id")'));
    expect(session.calls[0].sql, contains('INNER JOIN "posts" AS "posts"'));
    expect(session.calls[1].sql, contains('SELECT DISTINCT "users".*'));
    expect(session.calls[1].sql, contains('LIMIT 10 OFFSET 10'));
  });

  test('paginateAfter preserves joins and applies the cursor', () async {
    session.result = DbResult(
      rows: [joinPostRow(3), joinPostRow(4), joinPostRow(5)],
      affectedRows: 3,
    );

    final page = await EntityQuery<JoinPost>(session, joinPostMeta)
        .alias('p')
        .join(postAuthor, alias: 'author')
        .paginateAfter(
          key: joinPostFields.id,
          keyOf: (post) => post.id,
          cursor: 2,
          limit: 2,
        );

    expect(page.items.map((post) => post.id), [3, 4]);
    expect(page.nextCursor, 4);
    expect(
      session.lastSql,
      contains('FROM "posts" AS "p" INNER JOIN "users" AS "author"'),
    );
    expect(session.lastSql, contains('WHERE "p"."id" > \$1'));
    expect(session.lastSql, contains('ORDER BY "p"."id" ASC LIMIT 3'));
  });

  test('cross join has no ON condition', () async {
    session.result = DbResult(rows: [joinPostRow(1)], affectedRows: 1);

    await EntityQuery<JoinPost>(
      session,
      joinPostMeta,
    ).join(postAuthor, type: JoinType.cross, alias: 'other').toList();

    expect(session.lastSql, contains('CROSS JOIN "users" AS "other"'));
    expect(session.lastSql, isNot(contains(' ON ')));
  });

  test('duplicate join aliases are rejected', () {
    final query = EntityQuery<JoinPost>(
      session,
      joinPostMeta,
    ).join(postAuthor, alias: 'author');

    expect(
      () => query.join(postAuthor, alias: 'author'),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('missing join is rejected when selecting joined fields', () {
    final query = EntityQuery<JoinPost>(session, joinPostMeta);

    expect(() => query.fields(postAuthor), throwsA(isA<StateError>()));
  });

  test('mutations cannot be combined with joins', () {
    final query = EntityQuery<JoinPost>(
      session,
      joinPostMeta,
    ).join(postAuthor).where(joinPostFields.published.eq(true));

    expect(
      () => query.update([joinPostFields.title.set('x')]),
      throwsA(isA<UnsupportedError>()),
    );
    expect(query.delete, throwsA(isA<UnsupportedError>()));
  });
}
