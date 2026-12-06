import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm_example/entities.dart';
import 'package:test/test.dart';

final class _Ids implements IdGenerator {
  @override
  Future<int> nextId() async => nextIdSync();

  @override
  int nextIdSync() => 1;
}

final class _Session implements OrmSession {
  _Session(this.result);

  DbResult result;
  final List<String> statements = [];
  final List<List<Object?>> parameters = [];

  @override
  final IdGenerator ids = _Ids();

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
    this.parameters.add(parameters);
    return result;
  }
}

void main() {
  tearDown(OrmContext.clearDefault);

  test('projects columns', () async {
    final session = _Session(
      const DbResult(
        rows: [
          DbRow({'id': 1, 'email': 'a@example.com'}),
        ],
        affectedRows: 1,
      ),
    );
    OrmContext.setDefault(session);

    final rows = await Users.select(
      (u) => [u.id.named('id'), u.email.named('email')],
    ).toList();

    expect(rows.single.getInt('id'), 1);
    expect(rows.single.getString('email'), 'a@example.com');
    expect(
      session.statements.single,
      'SELECT "id" AS "id", "email" AS "email" FROM "users" '
      'WHERE "deleted_at" IS NULL',
    );
  });

  test('aggregates, group by, having and order', () async {
    final session = _Session(
      const DbResult(
        rows: [
          DbRow({'role': 'admin', 'total': 2, 'latest': null}),
        ],
        affectedRows: 1,
      ),
    );
    OrmContext.setDefault(session);

    final rows = await Users.where((u) => u.role.eq(Role.admin))
        .select(
          (u) => [
            u.role.named('role'),
            u.id.count(name: 'total'),
            u.createdAt.max(name: 'latest'),
          ],
        )
        .groupBy((u) => [u.role])
        .having((u) => u.id.count().gt(1))
        .orderBy((u) => u.id.count(name: 'total').desc())
        .toList();

    expect(rows.single.getInt('total'), 2);
    expect(session.statements.single, contains('COUNT("id") AS "total"'));
    expect(
      session.statements.single,
      contains('MAX("created_at") AS "latest"'),
    );
    expect(session.statements.single, contains('GROUP BY "role"'));
    expect(session.statements.single, contains('HAVING COUNT("id") > \$2'));
    expect(session.statements.single, contains('ORDER BY "total" DESC'));
    expect(session.parameters.single, ['admin', 1]);
  });

  test('sum, avg, min and countDistinct compile', () async {
    final session = _Session(DbResult.empty);
    OrmContext.setDefault(session);

    await Users.select(
      (u) => [
        u.version.sum(name: 'sum'),
        u.version.avg(name: 'avg'),
        u.version.min(name: 'min'),
        u.version.max(name: 'max'),
        u.email.countDistinct(name: 'distinct'),
      ],
    ).toList();

    final sql = session.statements.single;
    expect(sql, contains('SUM("version") AS "sum"'));
    expect(sql, contains('AVG("version") AS "avg"'));
    expect(sql, contains('MIN("version") AS "min"'));
    expect(sql, contains('MAX("version") AS "max"'));
    expect(sql, contains('COUNT(DISTINCT "email") AS "distinct"'));
  });

  test('window functions compile', () async {
    final session = _Session(DbResult.empty);
    OrmContext.setDefault(session);

    await Users.select(
      (u) => [
        u.id.named('id'),
        rowNumber()
            .over(partitionBy: [u.role], orderBy: [u.createdAt.desc()])
            .named('rn'),
      ],
    ).toList();

    expect(
      session.statements.single,
      contains(
        'ROW_NUMBER() OVER (PARTITION BY "role" ORDER BY "created_at" DESC) '
        'AS "rn"',
      ),
    );
  });

  test('rejects aggregates with FOR UPDATE', () async {
    final session = _Session(DbResult.empty);
    OrmContext.setDefault(session);

    expect(
      Users.where(
        (u) => u.id.eq(1),
      ).forUpdate().select((u) => [u.id.count()]).toList,
      throwsA(isA<UnsupportedError>()),
    );
  });
}
