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

  test('expectedVersion round-trips through the generated gateway', () async {
    final session = _Session([const DbResult(rows: [], affectedRows: 0)]);
    OrmContext.setDefault(session);

    await expectLater(
      Users.where((u) => u.id.eq(5)).update(
        (fields) => [fields.displayName.set('Alex')],
        expectedVersion: 2,
      ),
      throwsA(isA<OrmConflictError>()),
    );

    final sql = session.statements.single;
    expect(sql, contains('"version" = \$3::int + 1'));
    expect(sql, contains('AND "version" = \$5'));
  });

  test('insertMany sends one statement for a single column set', () async {
    final session = _Session([const DbResult(rows: [], affectedRows: 2)]);
    OrmContext.setDefault(session);

    await Users.insertMany([
      const UserInsert(
        email: 'a@example.com',
        displayName: 'A',
        role: Role.user,
      ),
      const UserInsert(
        email: 'b@example.com',
        displayName: 'B',
        role: Role.user,
      ),
    ]);

    expect(session.statements, hasLength(1));
    expect(session.statements.single, contains('), ('));
  });

  test('upsertMany keeps ON CONFLICT and chunks large batches', () async {
    final session = _Session([
      const DbResult(rows: [], affectedRows: 0),
      const DbResult(rows: [], affectedRows: 0),
    ]);
    OrmContext.setDefault(session);

    await Users.upsertMany(
      [
        const UserInsert(
          email: 'a@example.com',
          displayName: 'A',
          role: Role.user,
        ),
        const UserInsert(
          email: 'b@example.com',
          displayName: 'B',
          role: Role.user,
        ),
      ],
      conflictColumns: ['email'],
      updateAll: true,
      maxParameters: 4,
    );

    expect(session.statements, hasLength(2));
    expect(session.statements.first, contains('ON CONFLICT ("email")'));
    expect(session.statements.first, contains('DO UPDATE SET'));
  });
}
