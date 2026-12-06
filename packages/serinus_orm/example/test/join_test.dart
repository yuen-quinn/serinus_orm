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
  final List<String> statements = [];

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
    return DbResult.empty;
  }
}

void main() {
  tearDown(OrmContext.clearDefault);

  test('generated gateway joins a relation and filters typed fields', () async {
    final session = _Session();
    OrmContext.setDefault(session);

    await Posts.join(
      Posts.author,
      alias: 'author',
      where: (author) => author.role.eq(Role.admin),
    ).toList();

    expect(session.statements, hasLength(1));
    expect(
      session.statements.single,
      contains(
        'SELECT "posts".* FROM "posts" '
        'INNER JOIN "users" AS "author" '
        'ON "posts"."author_id" = "author"."id"',
      ),
    );
    expect(session.statements.single, contains('WHERE "author"."role" = \$1'));
  });

  test('generated selectJoin projects base and joined columns', () async {
    final session = _Session();
    OrmContext.setDefault(session);

    await Posts.selectJoin(
      Posts.author,
      (post, author) => [
        post.title.named('title'),
        author.email.named('email'),
      ],
      alias: 'author',
    ).toList();

    expect(
      session.statements.single,
      contains(
        'SELECT "posts"."title" AS "title", '
        '"author"."email" AS "email" FROM "posts" '
        'INNER JOIN "users" AS "author"',
      ),
    );
  });
}
