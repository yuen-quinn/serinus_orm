import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm_example/entities.dart';
import 'package:test/test.dart';

final class _Ids implements IdGenerator {
  int _next = 1;

  @override
  Future<int> nextId() async => nextIdSync();

  @override
  int nextIdSync() => _next++;
}

final class _Session implements OrmSession {
  _Session(this.results);

  final List<DbResult> results;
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
    if (results.isEmpty) return DbResult.empty;
    return results.removeAt(0);
  }
}

void main() {
  tearDown(OrmContext.clearDefault);

  test('generated gateway soft deletes and restores', () async {
    final session = _Session([
      const DbResult(rows: [], affectedRows: 1),
      const DbResult(rows: [], affectedRows: 1),
    ]);
    OrmContext.setDefault(session);

    final removed = await Users.where((u) => u.id.eq(5)).softDelete();
    final restored = await Users.where((u) => u.id.eq(5)).restore();

    expect(removed, 1);
    expect(restored, 1);
    expect(session.statements[0], contains('SET "deleted_at" = \$1'));
    expect(session.statements[1], contains('SET "deleted_at" = \$1'));
    expect(
      session.statements[1],
      isNot(contains('WHERE "deleted_at" IS NULL')),
    );
  });

  test('forceDelete removes soft-deleted rows', () async {
    final session = _Session([const DbResult(rows: [], affectedRows: 1)]);
    OrmContext.setDefault(session);

    await Users.where((u) => u.id.eq(5)).forceDelete();

    expect(session.statements.single, 'DELETE FROM "users" WHERE "id" = \$1');
  });
}
