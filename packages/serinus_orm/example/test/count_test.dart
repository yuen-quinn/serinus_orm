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

final class _QueryCall {
  _QueryCall(this.sql, this.parameters);

  final String sql;
  final List<Object?> parameters;
}

final class _QueueSession implements OrmSession {
  _QueueSession(this.results);

  final List<DbResult> results;
  final List<_QueryCall> calls = [];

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
    calls.add(_QueryCall(sql, parameters));
    if (results.isEmpty) return DbResult.empty;
    return results.removeAt(0);
  }
}

DbRow _userRow(int id, int posts, {String column = 'posts_count'}) => DbRow({
  'id': id,
  'email': 'u$id@example.com',
  'display_name': 'User $id',
  'role': 'user',
  'created_at': DateTime.utc(2026),
  'updated_at': DateTime.utc(2026),
  'version': 1,
  'deleted_at': null,
  column: posts,
});

void main() {
  tearDown(OrmContext.clearDefault);

  test('withCount adds a correlated subquery per row', () async {
    final session = _QueueSession([
      DbResult(rows: [_userRow(1, 3)], affectedRows: 1),
    ]);
    OrmContext.setDefault(session);

    final users = await Users.query().withCount(Users.posts).toList();

    expect(users.single.id, 1);
    final sql = session.calls.single.sql;
    expect(sql, contains('(SELECT COUNT(*) FROM "posts"'));
    expect(sql, contains('"author_id" = "users"."id"'));
    expect(sql, contains('AS "posts_count"'));
  });

  test('toCounts returns the counts keyed by entity', () async {
    final session = _QueueSession([
      DbResult(rows: [_userRow(1, 3), _userRow(2, 0)], affectedRows: 2),
    ]);
    OrmContext.setDefault(session);

    final counts = await Users.query().withCount(Users.posts).toCounts();

    expect(counts.values.map((value) => value['posts']), [3, 0]);
  });

  test('withCount honours relation filters', () async {
    final session = _QueueSession([
      DbResult(
        rows: [_userRow(1, 1, column: 'publishedPosts_count')],
        affectedRows: 1,
      ),
    ]);
    OrmContext.setDefault(session);

    await Users.query()
        .withCount(
          Users.posts.where((p) => p.published.eq(true)),
          as: 'publishedPosts',
        )
        .toCounts();

    final call = session.calls.single;
    expect(call.sql, contains('"published" = \$1'));
    expect(call.parameters, [true]);
    expect(call.sql, contains('AS "publishedPosts_count"'));
  });
}
