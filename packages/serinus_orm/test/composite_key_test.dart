import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/test_entity.dart';

final class Membership {
  const Membership({
    required this.tenantId,
    required this.id,
    required this.role,
  });

  final int tenantId;
  final int id;
  final String role;
}

final EntityMeta<Membership> membershipMeta = EntityMeta<Membership>(
  type: Membership,
  table: 'memberships',
  columns: const [
    ColumnMeta(
      name: 'tenant_id',
      property: 'tenantId',
      type: ColumnType.bigint,
      primaryKey: true,
    ),
    ColumnMeta(
      name: 'id',
      property: 'id',
      type: ColumnType.bigint,
      primaryKey: true,
    ),
    ColumnMeta(name: 'role', property: 'role', type: ColumnType.text),
  ],
  fromRow: (row) => Membership(
    tenantId: row.getInt('tenant_id'),
    id: row.getInt('id'),
    role: row.getString('role'),
  ),
);

DbRow _row(int tenantId, int id) =>
    DbRow({'tenant_id': tenantId, 'id': id, 'role': 'member'});

void main() {
  test('composite key renders a table constraint', () {
    final sql = SchemaSync.createStatements(membershipMeta).first;

    expect(sql, contains('PRIMARY KEY ("tenant_id", "id")'));
    expect(sql, isNot(contains('"tenant_id" bigint NOT NULL PRIMARY KEY')));
  });

  test('migration DSL renders a composite key constraint', () async {
    final session = FakeSession();
    OrmContext.setDefault(session);

    await MigrationBuilder(session).createTableSpec(
      'memberships_prefixed',
      columns: const [
        ColumnSpec('tenant_id', ColumnType.bigint, primaryKey: true),
        ColumnSpec('id', ColumnType.bigint, primaryKey: true),
        ColumnSpec('role', ColumnType.text),
      ],
      primaryKey: const ['tenant_id', 'id'],
    );

    expect(session.lastSql, contains('PRIMARY KEY ("tenant_id", "id")'));
    expect(
      session.lastSql,
      isNot(contains('"tenant_id" bigint NOT NULL PRIMARY KEY')),
    );
  });

  test('single key still renders an inline primary key', () {
    final sql = SchemaSync.createStatements(testUserMeta).first;

    expect(sql, contains('"id" bigint NOT NULL PRIMARY KEY'));
    expect(sql, isNot(contains('PRIMARY KEY (')));
  });

  test('findByPk builds a predicate for every key column', () async {
    final session = FakeSession();
    OrmContext.setDefault(session);

    await EntityRepository(membershipMeta).findByPk([7, 42]);

    expect(session.lastSql, contains('"tenant_id" = \$1'));
    expect(session.lastSql, contains('"id" = \$2'));
    expect(session.lastParameters, [7, 42]);
  });

  test('findByPk rejects a wrong number of key values', () {
    expect(
      () => EntityRepository(membershipMeta).findByPk([7]),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => EntityRepository(membershipMeta).findByPk(7),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('keyValues maps values to column names', () {
    expect(membershipMeta.keyValues([7, 42]), {'tenant_id': 7, 'id': 42});
    expect(membershipMeta.hasCompositeKey, isTrue);
  });

  test('paginateAfter supports a composite cursor', () async {
    final session = FakeSession();
    session.result = DbResult(
      rows: [_row(1, 11), _row(1, 12), _row(2, 21)],
      affectedRows: 3,
    );
    OrmContext.setDefault(session);

    final page = await EntityRepository(membershipMeta).query().paginateAfter(
      keys: [
        Field<Object?>(membershipMeta.column('tenant_id')),
        Field<Object?>(membershipMeta.column('id')),
      ],
      keyOf: (row) => [row.tenantId, row.id],
      cursor: [1, 10],
      limit: 2,
    );

    expect(page.items.map((row) => '${row.tenantId}/${row.id}'), [
      '1/11',
      '1/12',
    ]);
    expect(page.nextCursor, [1, 12]);
    expect(page.hasMore, isTrue);
    expect(
      session.lastSql,
      contains(
        'WHERE ("tenant_id" > \$1 OR ("tenant_id" = \$2 AND "id" > \$3))',
      ),
    );
    expect(session.lastSql, contains('ORDER BY "tenant_id" ASC, "id" ASC'));
    expect(session.lastParameters, [1, 1, 10]);
  });

  test('composite cursor rejects the wrong value count', () {
    expect(
      () => EntityRepository(membershipMeta).query().paginateAfter(
        keys: [
          Field<Object?>(membershipMeta.column('tenant_id')),
          Field<Object?>(membershipMeta.column('id')),
        ],
        keyOf: (row) => [row.tenantId, row.id],
        cursor: [1],
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('insertMany keeps composite-key rows aligned', () async {
    final session = FakeSession();
    session.enqueue(
      DbResult(rows: [_row(2, 20), _row(1, 10)], affectedRows: 2),
    );
    OrmContext.setDefault(session);

    final inserted = await EntityRepository(membershipMeta).insertMany([
      _MembershipInsert(tenantId: 1, id: 10, role: 'member'),
      _MembershipInsert(tenantId: 2, id: 20, role: 'member'),
    ]);

    expect(inserted.map((row) => '${row.tenantId}/${row.id}'), [
      '1/10',
      '2/20',
    ]);
  });
}

final class _MembershipInsert implements InsertValues {
  const _MembershipInsert({
    required this.tenantId,
    required this.id,
    required this.role,
  });

  final int tenantId;
  final int id;
  final String role;

  @override
  Map<String, Object?> toColumnValues() => {
    'tenant_id': tenantId,
    'id': id,
    'role': role,
  };
}
