import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/test_entity.dart';

void main() {
  final desired = SchemaSnapshot.fromEntities([testUserMeta]);

  test('detects a missing table', () {
    final diff = SchemaDiffer.diff(
      current: const SchemaSnapshot({}),
      desired: desired,
    );

    expect(diff.changes, hasLength(1));
    expect(diff.changes.single, isA<CreateTableChange>());
  });

  test('detects a missing column', () {
    final current = _snapshotFor(
      columns: {
        for (final column in testUserMeta.columns)
          if (column.name != 'name') column.name: ColumnSnapshot.fromMeta(column),
      },
    );

    final diff = SchemaDiffer.diff(current: current, desired: desired);
    final change = diff.changes.whereType<AddColumnChange>().single;

    expect(change.column.name, 'name');
  });

  test('detects a changed column shape', () {
    final columns = {
      for (final column in testUserMeta.columns)
        column.name: column.name == 'name'
            ? const ColumnSnapshot(
                name: 'name',
                type: ColumnType.text,
              )
            : ColumnSnapshot.fromMeta(column),
    };
    final current = _snapshotFor(columns: columns);

    final diff = SchemaDiffer.diff(current: current, desired: desired);
    final change = diff.changes.whereType<AlterColumnChange>().single;

    expect(change.from.name, 'name');
    expect(change.from.nullable, isFalse);
    expect(change.to.nullable, isTrue);
  });

  test('detects a missing index', () {
    final current = _snapshotFor(
      columns: {
        for (final column in testUserMeta.columns)
          column.name: ColumnSnapshot.fromMeta(column),
      },
      indexes: const [],
    );

    final diff = SchemaDiffer.diff(current: current, desired: desired);

    expect(
      diff.changes.whereType<CreateIndexChange>(),
      isNotEmpty,
    );
  });

  test('destructive changes require the flag', () {
    final current = _snapshotFor(
      columns: {
        for (final column in testUserMeta.columns)
          column.name: ColumnSnapshot.fromMeta(column),
        'obsolete': const ColumnSnapshot(
          name: 'obsolete',
          type: ColumnType.text,
        ),
      },
      indexes: const [
        IndexSnapshot(name: 'idx_users_obsolete', columns: ['obsolete']),
      ],
    );
    final safe = SchemaDiffer.diff(current: current, desired: desired);
    expect(safe.changes.whereType<DropColumnChange>(), isEmpty);

    final destructive = SchemaDiffer.diff(
      current: current,
      desired: desired,
      allowDestructive: true,
    );
    expect(
      destructive.changes.whereType<DropColumnChange>().single.column.name,
      'obsolete',
    );
    expect(
      destructive.changes.whereType<DropIndexChange>().single.index.name,
      'idx_users_obsolete',
    );
  });

  test('generates a Dart migration', () {
    final diff = SchemaDiffer.diff(
      current: const SchemaSnapshot({}),
      desired: desired,
    );

    final code = const MigrationCodeGenerator().generate(
      version: '20261203_001',
      name: 'create_users',
      diff: diff,
    );

    expect(code, contains("import 'package:serinus_orm/serinus_orm.dart';"));
    expect(code, contains('final class Migration20261203001 extends Migration'));
    expect(code, contains('builder.createTableSpec'));
    expect(code, contains("Schema.column('id', ColumnType.bigint"));
    expect(code, contains("IndexMeta(columns: ['email']"));
    expect(code, contains('Future<void> up(MigrationBuilder builder)'));
    expect(code, contains('Future<void> down(MigrationBuilder builder)'));
  });
}

SchemaSnapshot _snapshotFor({
  required Map<String, ColumnSnapshot> columns,
  List<IndexSnapshot>? indexes,
}) {
  return SchemaSnapshot({
    'public.users': TableSnapshot(
      name: 'users',
      primaryKeys: const ['id'],
      columns: columns,
      indexes: indexes ??
          [
            for (final index in testUserMeta.indexes)
              IndexSnapshot(
                name: index.name ?? 'idx_users_${index.columns.join('_')}',
                columns: index.columns,
                unique: index.unique,
                method: index.method,
              ),
          ],
    ),
  });
}
