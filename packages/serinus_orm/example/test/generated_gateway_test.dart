import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm_example/entities.dart';
import 'package:test/test.dart';

final class _Ids implements IdGenerator {
  int _next = 100;

  @override
  Future<int> nextId() async => nextIdSync();

  @override
  int nextIdSync() => _next++;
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

DbResult _userRow({int id = 1, String email = 'a@example.com'}) {
  return DbResult(
    rows: [
      DbRow({
        'id': id,
        'email': email,
        'display_name': 'Alex',
        'role': 'admin',
        'created_at': DateTime.utc(2026),
        'updated_at': DateTime.utc(2026),
        'version': 1,
      }),
    ],
    affectedRows: 1,
  );
}

void main() {
  tearDown(OrmContext.clearDefault);

  test('generated schema DDL', () {
    final statements = SchemaSync.createStatements($UserMeta);
    expect(statements.first, startsWith('CREATE TABLE IF NOT EXISTS "users"'));
    expect(statements.first, contains('"id" bigint NOT NULL PRIMARY KEY'));
    expect(
      statements,
      contains(
        'CREATE UNIQUE INDEX IF NOT EXISTS "idx_users_email" '
        'ON "users" USING btree ("email")',
      ),
    );
  });

  test('generated table and index metadata', () {
    expect($UserMeta.table, 'users');
    final emailIndex = $UserMeta.indexes.firstWhere(
      (index) => index.name == null || index.name == 'idx_users_email',
    );
    expect(emailIndex.columns, ['email']);
    expect(emailIndex.unique, isTrue);

    // Property names in `@Index` are resolved to column names.
    final displayNameIndex = $UserMeta.indexes.firstWhere(
      (index) => index.name == 'users_display_name',
    );
    expect(displayNameIndex.columns, ['display_name']);
    expect($PostMeta.table, 'posts');
    expect($PostMeta.relations.single.kind, RelationKind.belongsTo);
    expect($PostMeta.relations.single.foreignKey, 'author_id');
  });

  test('generated gateway queries use typed fields', () async {
    final session = _Session(_userRow());
    OrmContext.setDefault(session);

    final users = await Users.where(
      (u) => u.email.ilike('%@example.com'),
    ).orderBy((u) => u.createdAt.desc()).limit(5).toList();

    expect(users.single.email, 'a@example.com');
    expect(users.single.role, Role.admin);
    expect(
      session.statements.single,
      allOf(
        contains('FROM "users"'),
        contains('"email" ILIKE \$1'),
        contains('ORDER BY "created_at" DESC'),
        contains('LIMIT 5'),
      ),
    );
    expect(session.parameters.single, ['%@example.com']);
  });

  test('generated insert fills snowflake id and timestamps', () async {
    final session = _Session(_userRow(id: 100));
    OrmContext.setDefault(session);

    final user = await Users.insert(
      const UserInsert(
        email: 'a@example.com',
        displayName: 'Alex',
        role: Role.admin,
      ),
    );

    expect(user.id, 100);
    expect(session.statements.single, startsWith('INSERT INTO "users"'));
    expect(session.statements.single, contains('RETURNING *'));
    expect(session.parameters.single, contains(100));
    expect(session.parameters.single, contains('a@example.com'));
    expect(session.parameters.single, contains('admin'));
    expect(session.parameters.single.whereType<Role>(), isEmpty);
    expect(session.parameters.single.whereType<DateTime>(), hasLength(2));
  });

  test('nextId is exposed on the gateway', () async {
    final session = _Session(_userRow());
    OrmContext.setDefault(session);

    expect(await Users.nextId(), 100);
  });
}
