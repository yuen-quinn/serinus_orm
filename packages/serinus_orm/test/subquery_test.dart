import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm/src/query/sql_builder.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/join_entity.dart';

void main() {
  late FakeSession session;

  setUp(() {
    session = FakeSession();
    session.result = const DbResult(rows: [], affectedRows: 0);
    OrmContext.setDefault(session);
  });

  tearDown(OrmContext.clearDefault);

  EntityQuery<JoinPost> posts() => EntityQuery<JoinPost>(session, joinPostMeta);

  EntityQuery<JoinUser> users() => EntityQuery<JoinUser>(session, joinUserMeta);

  test('whereExists embeds a parameterised subquery', () async {
    await users()
        .whereExists(
          posts()
              .where(joinPostFields.published.eq(true))
              .project(joinPostFields, (p) => [p.id.named('id')]),
        )
        .toList();

    expect(
      session.lastSql,
      'SELECT * FROM "users" WHERE EXISTS ('
      'SELECT "id" AS "id" FROM "posts" WHERE "published" = \$1'
      ') AND "deleted_at" IS NULL',
    );
    expect(session.lastParameters, [true]);
  });

  test('whereNotExists negates the subquery', () async {
    await users()
        .whereNotExists(
          posts().project(joinPostFields, (p) => [p.id.named('id')]),
        )
        .toList();

    expect(session.lastSql, contains('WHERE NOT EXISTS (SELECT'));
  });

  test('whereInSubquery binds the inner parameters', () async {
    await posts()
        .whereInSubquery(
          joinPostFields.authorId,
          users()
              .where(joinUserFields.role.eq('admin'))
              .project(joinUserFields, (u) => [u.id.named('id')]),
        )
        .toList();

    expect(
      session.lastSql,
      'SELECT * FROM "posts" WHERE "author_id" IN ('
      'SELECT "id" AS "id" FROM "users" '
      'WHERE "role" = \$1 AND "deleted_at" IS NULL)',
    );
    expect(session.lastParameters, ['admin']);
  });

  test('whereAny groups conditions with OR', () async {
    await posts().whereAny([
      joinPostFields.title.ilike('%dart%'),
      joinPostFields.published.eq(false),
    ]).toList();

    expect(
      session.lastSql,
      contains('WHERE ("title" ILIKE \$1 OR "published" = \$2)'),
    );
    expect(session.lastParameters, ['%dart%', false]);
  });

  test('whereIf skips a false condition', () async {
    final omitted = posts().whereIf(false, joinPostFields.published.eq(true));
    final included = posts().whereIf(true, joinPostFields.published.eq(true));

    expect(omitted.toSql(), isNot(contains('"published"')));
    expect(included.toSql(), contains('"published" = \$1'));
  });

  test('whereAll joins predicates with AND', () async {
    await posts().whereAll([
      joinPostFields.published.eq(true),
      joinPostFields.title.isNotNull(),
    ]).toList();

    expect(
      session.lastSql,
      contains('WHERE "published" = \$1 AND "title" IS NOT NULL'),
    );
  });

  test(
    'comparison expressions can be combined with column predicates',
    () async {
      final authorId = users().alias('u');
      expect(authorId, isNotNull);

      await posts()
          .where(
            joinPostFields.authorId.expr
                .eqExpr(joinUserFields.id.expr)
                .and(joinPostFields.published.eq(true)),
          )
          .toList();

      expect(
        session.lastSql,
        contains('WHERE ("author_id" = "id" AND "published" = \$1)'),
      );
    },
  );

  test('expression comparisons expose BooleanExpr', () {
    final expr = joinPostFields.authorId.expr.eqExpr(joinUserFields.id.expr);
    expect(expr, isA<BooleanExpr>());
  });

  test(
    'outer and inner parameters are numbered together on the outer plan',
    () {
      final plan = posts()
          .where(joinPostFields.published.eq(true))
          .whereExists(
            users()
                .where(joinUserFields.role.eq('admin'))
                .project(joinUserFields, (u) => [u.id.named('id')]),
          )
          .where(joinPostFields.title.ilike('%dart%'))
          .toQueryPlan();

      expect(plan.parameters, [true, 'admin', '%dart%']);
      expect(plan.sql, contains('WHERE "published" = \$1 AND EXISTS ('));
      expect(plan.sql, contains('"role" = \$2'));
      expect(plan.sql, contains('AND "title" ILIKE \$3'));
    },
  );

  test('nested subqueries also share the outer numbering', () {
    final plan = posts()
        .whereExists(
          users()
              .whereExists(
                EntityQuery<JoinPost>(session, joinPostMeta)
                    .where(joinPostFields.published.eq(false))
                    .project(joinPostFields, (p) => [p.id.named('id')]),
              )
              .project(joinUserFields, (u) => [u.id.named('id')]),
        )
        .where(joinPostFields.title.eq('x'))
        .toQueryPlan();

    expect(plan.parameters, [false, 'x']);
    expect(plan.sql, contains('"published" = \$1'));
    expect(plan.sql, contains('"title" = \$2'));
  });

  test('distinctOn renders DISTINCT ON with qualified columns', () async {
    await users()
        .alias('u')
        .distinctOn([joinUserFields.role])
        .orderBy(joinUserFields.email.asc())
        .toList();

    expect(
      session.lastSql,
      'SELECT DISTINCT ON ("u"."role") "u".* FROM "users" AS "u" '
      'WHERE "u"."deleted_at" IS NULL ORDER BY "u"."email" ASC',
    );
  });

  test('distinct and distinctOn cannot be combined', () {
    final query = posts().distinct().distinctOn([joinPostFields.title]);

    expect(query.toSql, throwsA(isA<StateError>()));
  });

  test('case expressions compile with ELSE and without', () async {
    final withElse = SqlFunctions.caseWhen<String>(
      branches: [
        CaseBranch(
          joinPostFields.published.eq(true),
          const ValueExpression('live'),
        ),
      ],
      otherwise: const ValueExpression('draft'),
    );
    final withoutElse = SqlFunctions.caseWhen<String>(
      branches: [
        CaseBranch(
          joinPostFields.published.eq(true),
          const ValueExpression('live'),
        ),
      ],
    );

    await posts()
        .project(
          joinPostFields,
          (_) => [withElse.named('state'), withoutElse.named('state_opt')],
        )
        .toList();

    expect(
      session.lastSql,
      'SELECT (CASE WHEN "published" = \$1 THEN \$2 ELSE \$3 END) AS "state", '
      '(CASE WHEN "published" = \$4 THEN \$5 END) AS "state_opt" '
      'FROM "posts"',
    );
    expect(session.lastParameters, [true, 'live', 'draft', true, 'live']);
  });

  test('coalesceOf keeps the element type', () {
    final expr = SqlFunctions.coalesceOf<String>([
      joinPostFields.title.expr,
      const ValueExpression('untitled'),
    ]);

    expect(expr.compile(SqlBuilder()), 'coalesce("title", \$1)');
  });

  test('withCte emits a parameterised WITH clause', () {
    final plan = posts()
        .withCte(
          'active_users',
          users()
              .where(joinUserFields.role.eq('admin'))
              .project(
                joinUserFields,
                (u) => [u.id.named('id'), u.email.named('email')],
              ),
        )
        .where(joinPostFields.published.eq(true))
        .toQueryPlan();

    // The outer statement owns parameter 1, so the CTE body uses $2.
    expect(
      plan.sql,
      'WITH "active_users" AS (SELECT "id" AS "id", "email" AS "email" '
      'FROM "users" WHERE "role" = \$2 AND "deleted_at" IS NULL) '
      'SELECT * FROM "posts" WHERE "published" = \$1',
    );
    expect(plan.parameters, [true, 'admin']);
  });

  test('multiple CTEs are comma separated', () {
    final plan = posts()
        .withCte(
          'a',
          users().project(joinUserFields, (u) => [u.id.named('id')]),
        )
        .withCte(
          'b',
          posts().project(joinPostFields, (p) => [p.id.named('id')]),
        )
        .toQueryPlan();

    expect(
      plan.sql,
      'WITH "a" AS (SELECT "id" AS "id" FROM "users" '
      'WHERE "deleted_at" IS NULL), '
      '"b" AS (SELECT "id" AS "id" FROM "posts") SELECT * FROM "posts"',
    );
  });

  test('union combines two typed selections', () {
    final plan = posts()
        .where(joinPostFields.published.eq(true))
        .project(joinPostFields, (p) => [p.id.named('id')])
        .toQueryPlan();

    final postsQuery = posts().project(
      joinPostFields,
      (p) => [p.id.named('id')],
    );

    final union = EntityQuery<JoinPost>(session, joinPostMeta)
        .where(joinPostFields.published.eq(true))
        .union(
          posts()
              .where(joinPostFields.published.eq(false))
              .project(joinPostFields, (p) => [p.id.named('id')]),
        )
        .union(
          posts().project(joinPostFields, (p) => [p.id.named('id')]),
          operator: SetOperator.except,
        );

    expect(plan.parameters, [true]);
    expect(postsQuery.toSql(), contains('SELECT "id" AS "id" FROM "posts"'));

    final sql = union.toSql();
    expect(
      sql,
      contains(
        'SELECT * FROM "posts" WHERE "published" = \$1 '
        'UNION SELECT "id" AS "id" FROM "posts" WHERE "published" = \$2 '
        'EXCEPT SELECT "id" AS "id" FROM "posts"',
      ),
    );
  });

  test('unionAll and intersect render their keywords', () {
    final base = EntityQuery<JoinPost>(session, joinPostMeta);
    final other = posts().project(joinPostFields, (p) => [p.id.named('id')]);

    expect(
      base.union(other, operator: SetOperator.unionAll).toSql(),
      contains('UNION ALL SELECT'),
    );
    expect(
      base.union(other, operator: SetOperator.intersectAll).toSql(),
      contains('INTERSECT ALL SELECT'),
    );
  });

  test('typed projections map rows through RowMapper', () async {
    session.result = const DbResult(
      rows: [
        DbRow({'id': 1, 'email': 'a@example.com'}),
      ],
      affectedRows: 1,
    );

    final rows = await users()
        .project(
          joinUserFields,
          (u) => [u.id.named('id'), u.email.named('email')],
        )
        .toTypedList(_EmailRow.mapper);

    expect(rows, hasLength(1));
    expect(rows.single.id, 1);
    expect(rows.single.email, 'a@example.com');
  });

  test('firstTypedOrNull returns null for an empty result', () async {
    final value = await users()
        .project(joinUserFields, (u) => [u.id.named('id')])
        .firstTypedOrNull(_EmailRow.mapper);

    expect(value, isNull);
  });

  test('CTEs cannot be nested inside a subquery', () async {
    final cteQuery = posts().withCte(
      'a',
      users().project(joinUserFields, (u) => [u.id.named('id')]),
    );

    expect(
      () => users().whereExists(cteQuery).toList(),
      throwsA(isA<UnsupportedError>()),
    );
  });

  group('many-to-many include', () {
    test('loads targets through the join table in one query', () async {
      session.enqueue(
        DbResult(rows: [joinUserRow(1), joinUserRow(2)], affectedRows: 2),
      );
      session.enqueue(
        DbResult(
          rows: [
            DbRow({...joinPostRow(11).values, '__through_user_id': 1}),
            DbRow({...joinPostRow(12).values, '__through_user_id': 1}),
            DbRow({...joinPostRow(21).values, '__through_user_id': 2}),
          ],
          affectedRows: 3,
        ),
      );

      final users = await EntityQuery<JoinUser>(
        session,
        joinUserMeta,
      ).include(userPostLikes).toList();

      expect(session.calls, hasLength(2));
      final sql = session.calls[1].sql;
      expect(sql, contains('FROM "posts"'));
      expect(
        sql,
        contains(
          'INNER JOIN "post_likes" AS "post_likes" '
          'ON "post_likes"."post_id" = "posts"."id"',
        ),
      );
      expect(sql, contains('"posts"."id" IN (\$1, \$2)'));
      expect(sql, contains('"post_likes"."user_id" AS "__through_user_id"'));
      expect(users, hasLength(2));
      expect(users[0].likedPosts.map((post) => post.id), [11, 12]);
      expect(users[1].likedPosts.map((post) => post.id), [21]);
      expect(session.calls[1].parameters, [1, 2]);
    });
  });

  test('withCount renders a correlated count subquery', () {
    final sql = EntityQuery<JoinUser>(
      session,
      joinUserMeta,
    ).withCount(userPosts).toSql();

    expect(
      sql,
      'SELECT *, (SELECT COUNT(*) FROM "posts" '
      'WHERE "author_id" = "users"."id" AND TRUE) '
      'AS "posts_count" FROM "users" WHERE "deleted_at" IS NULL',
    );
  });

  test('withCount rejects many-to-many relations', () {
    expect(
      () =>
          EntityQuery<JoinUser>(session, joinUserMeta).withCount(userPostLikes),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('countIf renders a filtered aggregate', () {
    final fields = joinPostFields;
    final sql = posts()
        .project(
          fields,
          (p) => [
            p.id.countIf(p.published.eq(true), name: 'live'),
            p.id.countIf(p.title.isNull(), name: 'untitled'),
          ],
        )
        .toSql();

    expect(
      sql,
      'SELECT COUNT("id") FILTER (WHERE "published" = \$1) AS "live", '
      'COUNT("id") FILTER (WHERE "title" IS NULL) AS "untitled" FROM "posts"',
    );
    expect(session.calls, isEmpty);
  });

  test('partial indexes compile a WHERE clause', () {
    final index = IndexMeta(
      columns: const ['conversation_id'],
      name: 'conversations_active',
      where: null,
    );
    expect(
      SchemaSync.indexStatement('posts', index: index),
      'CREATE INDEX IF NOT EXISTS "conversations_active" '
      'ON "posts" USING btree ("conversation_id")',
    );
  });

  test('subqueries reject FOR UPDATE', () async {
    final locked = posts().forUpdate().project(
      joinPostFields,
      (p) => [p.id.named('id')],
    );

    expect(
      () => users().whereExists(locked).toList(),
      throwsA(isA<UnsupportedError>()),
    );
  });
}

final class _EmailRow {
  const _EmailRow(this.id, this.email);

  final int id;
  final String email;

  static final mapper = _EmailRowMapper();
}

final class _EmailRowMapper implements RowMapper<_EmailRow> {
  @override
  _EmailRow fromRow(DbRow row) =>
      _EmailRow(row.getInt('id'), row.getString('email'));
}
