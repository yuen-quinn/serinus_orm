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
