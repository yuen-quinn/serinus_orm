import 'schema_snapshot.dart';

/// One schema change produced by [SchemaDiffer].
sealed class SchemaChange {
  const SchemaChange();
}

final class CreateTableChange extends SchemaChange {
  const CreateTableChange(this.table);

  final TableSnapshot table;
}

final class DropTableChange extends SchemaChange {
  const DropTableChange(this.table);

  final TableSnapshot table;
}

final class AddColumnChange extends SchemaChange {
  const AddColumnChange(this.table, this.column);

  final TableSnapshot table;
  final ColumnSnapshot column;
}

final class DropColumnChange extends SchemaChange {
  const DropColumnChange(this.table, this.column);

  final TableSnapshot table;
  final ColumnSnapshot column;
}

final class AlterColumnChange extends SchemaChange {
  const AlterColumnChange(this.table, this.from, this.to);

  final TableSnapshot table;
  final ColumnSnapshot from;
  final ColumnSnapshot to;
}

final class CreateIndexChange extends SchemaChange {
  const CreateIndexChange(this.table, this.index);

  final TableSnapshot table;
  final IndexSnapshot index;
}

final class DropIndexChange extends SchemaChange {
  const DropIndexChange(this.table, this.index);

  final TableSnapshot table;
  final IndexSnapshot index;
}

/// Result of comparing the live schema with the entity metadata.
final class SchemaDiff {
  final List<SchemaChange> changes;

  const SchemaDiff(this.changes);

  bool get isEmpty => changes.isEmpty;

  bool get isNotEmpty => changes.isNotEmpty;
}

/// Compares a live schema snapshot with the schema declared by entities.
final class SchemaDiffer {
  const SchemaDiffer._();

  static SchemaDiff diff({
    required SchemaSnapshot current,
    required SchemaSnapshot desired,
    bool allowDestructive = false,
  }) {
    final changes = <SchemaChange>[];

    for (final entry in desired.tables.entries) {
      final wanted = entry.value;
      final existing = current.tables[entry.key];

      if (existing == null) {
        changes.add(CreateTableChange(wanted));
        continue;
      }

      _diffColumns(
        table: wanted,
        current: existing,
        changes: changes,
        allowDestructive: allowDestructive,
      );
      _diffIndexes(
        table: wanted,
        current: existing,
        changes: changes,
        allowDestructive: allowDestructive,
      );
    }

    if (allowDestructive) {
      for (final entry in current.tables.entries) {
        if (!desired.tables.containsKey(entry.key)) {
          changes.add(DropTableChange(entry.value));
        }
      }
    }

    return SchemaDiff(List.unmodifiable(changes));
  }

  static void _diffColumns({
    required TableSnapshot table,
    required TableSnapshot current,
    required List<SchemaChange> changes,
    required bool allowDestructive,
  }) {
    for (final entry in table.columns.entries) {
      final wanted = entry.value;
      final existing = current.columns[entry.key];

      if (existing == null) {
        changes.add(AddColumnChange(table, wanted));
      } else if (!existing.sameShape(wanted)) {
        changes.add(AlterColumnChange(table, existing, wanted));
      }
    }

    if (allowDestructive) {
      for (final entry in current.columns.entries) {
        if (!table.columns.containsKey(entry.key)) {
          changes.add(DropColumnChange(table, entry.value));
        }
      }
    }
  }

  static void _diffIndexes({
    required TableSnapshot table,
    required TableSnapshot current,
    required List<SchemaChange> changes,
    required bool allowDestructive,
  }) {
    final currentSignatures = {
      for (final index in current.indexes) index.signature,
    };
    final desiredSignatures = {
      for (final index in table.indexes) index.signature,
    };

    for (final index in table.indexes) {
      if (!currentSignatures.contains(index.signature)) {
        changes.add(CreateIndexChange(table, index));
      }
    }

    if (!allowDestructive) return;

    final desiredNames = table.indexes.map((index) => index.name).toSet();
    for (final index in current.indexes) {
      if (desiredSignatures.contains(index.signature)) continue;
      if (!index.name.startsWith('idx_') && !desiredNames.contains(index.name)) {
        continue;
      }
      changes.add(DropIndexChange(table, index));
    }
  }
}
