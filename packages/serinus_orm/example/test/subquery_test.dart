import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm_example/entities.dart';
import 'package:test/test.dart';

final class _Session implements OrmSession {
  final List<String> statements = [];

  @override
  final IdGenerator ids = SnowflakeGenerator(const SnowflakeConfig());

  @override
  String get dialect => 'postgres';

  @override
  DialectCapabilities get capabilities => DialectCapabilities.postgres;

  @override
  Future<DbResult> execute(
    String sql, {
    List<Object?> parameters = const [],
  }) async {
    statements.add(sql);
    return DbResult.empty;
  }
}

void main() {
  tearDown(OrmContext.clearDefault);

  test('generated gateway supports EXISTS and distinctOn', () async {
    final session = _Session();
    OrmContext.setDefault(session);

    final sql = Users.query()
        .whereExists(
          Posts.query()
              .where((p) => p.published.eq(true))
              .select((p) => [p.id.named('id')]),
        )
        .whereAny([
          (u) => u.email.ilike('%@example.com'),
          (u) => u.displayName.isNull(),
        ])
        .whereIf(true, (u) => u.role.eq(Role.admin))
        .distinctOn((u) => [u.role])
        .toSql();

    expect(session.statements, isEmpty);
    expect(
      sql,
      'SELECT DISTINCT ON ("role") * FROM "users" WHERE EXISTS ('
      'SELECT "id" AS "id" FROM "posts" WHERE "published" = \$1) '
      'AND ("email" ILIKE \$2 OR "display_name" IS NULL) '
      'AND "role" = \$3 AND "deleted_at" IS NULL',
    );
  });

  test('generated gateway supports CTEs and typed projections', () async {
    final session = _Session();
    OrmContext.setDefault(session);

    final cte = Users.query()
        .where((u) => u.role.eq(Role.admin))
        .select((u) => [u.id.named('id')]);
    expect(cte, isA<CteSource>());

    final plan = Posts.query()
        .withCte('admins', cte)
        .where((p) => p.published.eq(true))
        .select((p) => [p.id.named('id'), p.title.named('title')])
        .toQueryPlan();

    expect(plan.parameters, [true, Role.admin.name]);
    expect(
      plan.sql,
      contains(
        'WITH "admins" AS (SELECT "id" AS "id" FROM "users" '
        'WHERE "role" = \$2 AND "deleted_at" IS NULL)',
      ),
    );
  });
}
