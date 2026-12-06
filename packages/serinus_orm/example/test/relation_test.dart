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

final class _QueueSession implements OrmSession {
  _QueueSession(this.results);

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

DbRow _userRow(int id) => DbRow({
  'id': id,
  'email': 'u$id@example.com',
  'display_name': 'User $id',
  'role': 'user',
  'created_at': DateTime.utc(2026),
  'updated_at': DateTime.utc(2026),
  'version': 1,
});

DbRow _postRow(int id, int authorId, {bool published = true}) => DbRow({
  'id': id,
  'author_id': authorId,
  'title': 'Post $id',
  'body': null,
  'published': published,
  'created_at': DateTime.utc(2026, 1, id),
});

void main() {
  tearDown(OrmContext.clearDefault);

  test('include hasMany loads children in one extra query', () async {
    final session = _QueueSession([
      DbResult(rows: [_userRow(1), _userRow(2)], affectedRows: 2),
      DbResult(
        rows: [_postRow(11, 1), _postRow(12, 1), _postRow(21, 2)],
        affectedRows: 3,
      ),
    ]);
    OrmContext.setDefault(session);

    final users = await Users.where(
      (u) => u.role.eq(Role.user),
    ).include(Users.posts.orderBy((p) => p.createdAt.desc())).toList();

    expect(session.statements, hasLength(2));
    expect(session.statements.last, contains('"author_id" IN (\$1, \$2)'));
    expect(users[0].posts.map((p) => p.id), [11, 12]);
    expect(session.statements.last, contains('ORDER BY "created_at" DESC'));
    expect(users[1].posts.map((p) => p.id), [21]);
  });

  test('include belongsTo loads the parent in one extra query', () async {
    final session = _QueueSession([
      DbResult(rows: [_postRow(11, 1), _postRow(21, 2)], affectedRows: 2),
      DbResult(rows: [_userRow(1), _userRow(2)], affectedRows: 2),
    ]);
    OrmContext.setDefault(session);

    final posts = await Posts.where(
      (p) => p.published.eq(true),
    ).include(Posts.author).toList();

    expect(session.statements, hasLength(2));
    expect(session.statements.last, contains('"id" IN (\$1, \$2)'));
    expect(posts[0].author?.id, 1);
    expect(posts[1].author?.id, 2);
  });

  test('relation filters and per-parent limit are applied', () async {
    final session = _QueueSession([
      DbResult(rows: [_userRow(1)], affectedRows: 1),
      DbResult(
        rows: [
          _postRow(11, 1, published: true),
          _postRow(12, 1, published: false),
          _postRow(13, 1, published: true),
        ],
        affectedRows: 3,
      ),
    ]);
    OrmContext.setDefault(session);

    final users = await Users.where((u) => u.id.eq(1))
        .include(
          Users.posts
              .where((p) => p.published.eq(true))
              .orderBy((p) => p.createdAt.asc())
              .limit(1),
        )
        .toList();

    expect(users.single.posts.map((p) => p.id), [11]);
    expect(session.statements.last, contains('"published" = \$2'));
  });

  test('nested include loads grandchildren in batched queries', () async {
    final session = _QueueSession([
      DbResult(rows: [_userRow(1), _userRow(2)], affectedRows: 2),
      DbResult(rows: [_postRow(11, 1), _postRow(21, 2)], affectedRows: 2),
      DbResult(rows: [_userRow(1), _userRow(2)], affectedRows: 2),
    ]);
    OrmContext.setDefault(session);

    final users = await Users.where(
      (u) => u.role.eq(Role.user),
    ).include(Users.posts.include(Posts.author)).toList();

    expect(session.statements, hasLength(3));
    expect(session.statements[1], contains('"author_id" IN (\$1, \$2)'));
    expect(session.statements[2], contains('"id" IN (\$1, \$2)'));
    expect(users[0].posts.single.author?.id, 1);
    expect(users[1].posts.single.author?.id, 2);
  });

  test('nested include on an empty relation skips the extra query', () async {
    final session = _QueueSession([
      DbResult(rows: [_userRow(1)], affectedRows: 1),
      DbResult(rows: [], affectedRows: 0),
    ]);
    OrmContext.setDefault(session);

    final users = await Users.where(
      (u) => u.id.eq(1),
    ).include(Users.posts.include(Posts.author)).toList();

    expect(users.single.posts, isEmpty);
    expect(session.statements, hasLength(2));
  });

  test('two parents still use one child query', () async {
    final session = _QueueSession([
      DbResult(rows: [_userRow(1), _userRow(2), _userRow(3)], affectedRows: 3),
      DbResult(rows: [], affectedRows: 0),
    ]);
    OrmContext.setDefault(session);

    final users = await Users.where(
      (u) => u.role.eq(Role.user),
    ).include(Users.posts).toList();

    expect(users, hasLength(3));
    expect(users.every((user) => user.posts.isEmpty), isTrue);
    expect(session.statements, hasLength(2));
  });
}
