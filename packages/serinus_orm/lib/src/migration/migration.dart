import '../metadata/metadata.dart';
import '../query/sql_builder.dart';
import '../runtime/orm_session.dart';
import '../schema/schema_sync.dart';

/// A schema change written in Dart and compiled by the ORM.
///
/// Migrations contain no SQL strings. Every operation goes through
/// [MigrationBuilder].
abstract class Migration {
  /// Stable, sortable version. Use an ISO-like timestamp prefix:
  /// `20261203_001_add_user_bio`.
  String get version;

  /// Human-readable name used in migration logs.
  String get name => runtimeType.toString();

  Future<void> up(MigrationBuilder builder);

  Future<void> down(MigrationBuilder builder);
}

/// A column definition used by migrations.
final class ColumnSpec {
  final String name;
  final ColumnType type;
  final bool nullable;
  final bool unique;
  final int? length;
  final Object? defaultValue;
  final ColumnType? elementType;

  const ColumnSpec(
    this.name,
    this.type, {
    this.nullable = false,
    this.unique = false,
    this.length,
    this.defaultValue,
    this.elementType,
  });

  ColumnMeta toColumnMeta() => ColumnMeta(
        name: name,
        property: name,
        type: type,
        nullable: nullable,
        unique: unique,
        length: length,
        defaultValue: defaultValue,
        elementType: elementType,
      );
}

/// Short constructors for migration columns.
final class Schema {
  const Schema._();

  static ColumnSpec column(
    String name,
    ColumnType type, {
    bool nullable = false,
    bool unique = false,
    int? length,
    Object? defaultValue,
    ColumnType? elementType,
  }) {
    return ColumnSpec(
      name,
      type,
      nullable: nullable,
      unique: unique,
      length: length,
      defaultValue: defaultValue,
      elementType: elementType,
    );
  }

  static ColumnSpec text(
    String name, {
    bool nullable = false,
    bool unique = false,
    int? length,
  }) =>
      column(
        name,
        ColumnType.text,
        nullable: nullable,
        unique: unique,
        length: length,
      );

  static ColumnSpec bigint(
    String name, {
    bool nullable = false,
    bool unique = false,
  }) =>
      column(name, ColumnType.bigint, nullable: nullable, unique: unique);

  static ColumnSpec integer(
    String name, {
    bool nullable = false,
    bool unique = false,
  }) =>
      column(name, ColumnType.integer, nullable: nullable, unique: unique);

  static ColumnSpec boolean(
    String name, {
    bool nullable = false,
    bool unique = false,
  }) =>
      column(name, ColumnType.boolean, nullable: nullable, unique: unique);

  static ColumnSpec timestamptz(
    String name, {
    bool nullable = false,
  }) =>
      column(name, ColumnType.timestamptz, nullable: nullable);

  static ColumnSpec jsonb(
    String name, {
    bool nullable = false,
  }) =>
      column(name, ColumnType.jsonb, nullable: nullable);
}

/// Typed DDL operations available inside a migration.
final class MigrationBuilder {
  const MigrationBuilder(this.session);

  final OrmSession session;

  Future<void> createTable(EntityMeta<Object?> entity) async {
    for (final statement in SchemaSync.createStatements(entity)) {
      await session.execute(statement);
    }
  }

  Future<void> dropTable(
    String table, {
    String? schema,
    bool ifExists = true,
  }) async {
    final existence = ifExists ? 'IF EXISTS ' : '';
    await session.execute(
      'DROP TABLE $existence${quoteTable(table, schema: schema)}',
    );
  }

  Future<void> addColumn(
    String table,
    ColumnSpec column, {
    String? schema,
  }) async {
    await session.execute(
      'ALTER TABLE ${quoteTable(table, schema: schema)} '
      'ADD COLUMN ${SchemaSync.columnDefinition(column.toColumnMeta())}',
    );
  }

  Future<void> dropColumn(
    String table,
    String column, {
    String? schema,
    bool ifExists = true,
  }) async {
    final existence = ifExists ? 'IF EXISTS ' : '';
    await session.execute(
      'ALTER TABLE ${quoteTable(table, schema: schema)} '
      'DROP COLUMN $existence${quoteColumn(column)}',
    );
  }

  Future<void> renameColumn(
    String table,
    String from,
    String to, {
    String? schema,
  }) async {
    await session.execute(
      'ALTER TABLE ${quoteTable(table, schema: schema)} '
      'RENAME COLUMN ${quoteColumn(from)} TO ${quoteColumn(to)}',
    );
  }

  Future<void> renameTable(
    String from,
    String to, {
    String? schema,
  }) async {
    await session.execute(
      'ALTER TABLE ${quoteTable(from, schema: schema)} '
      'RENAME TO ${quoteIdentifier(to)}',
    );
  }

  Future<void> createIndex(
    String table,
    IndexMeta index, {
    String? schema,
  }) async {
    await session.execute(
      SchemaSync.indexStatement(table, schema: schema, index: index),
    );
  }

  Future<void> dropIndex(
    String name, {
    bool ifExists = true,
  }) async {
    final existence = ifExists ? 'IF EXISTS ' : '';
    await session.execute('DROP INDEX $existence${quoteIdentifier(name)}');
  }
}

/// Result of applying pending migrations.
final class MigrationReport {
  final List<String> applied;
  final List<String> skipped;

  const MigrationReport({
    required this.applied,
    required this.skipped,
  });

  bool get hasChanges => applied.isNotEmpty;
}

/// Current migration state.
final class MigrationStatus {
  final List<String> applied;
  final List<String> pending;

  const MigrationStatus({
    required this.applied,
    required this.pending,
  });

  bool get isUpToDate => pending.isEmpty;
}
