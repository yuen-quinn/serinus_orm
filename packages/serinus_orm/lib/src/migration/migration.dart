import '../annotations/annotations.dart';
import '../metadata/metadata.dart';
import '../query/expression.dart';
import '../query/predicate.dart';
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
  final bool primaryKey;
  final bool autoIncrement;
  final int? length;
  final Object? defaultValue;
  final ColumnType? elementType;
  final int? vectorDimensions;
  final bool vectorHalf;

  const ColumnSpec(
    this.name,
    this.type, {
    this.nullable = false,
    this.unique = false,
    this.primaryKey = false,
    this.autoIncrement = false,
    this.length,
    this.defaultValue,
    this.elementType,
    this.vectorDimensions,
    this.vectorHalf = false,
  });

  ColumnMeta toColumnMeta() => ColumnMeta(
    name: name,
    property: name,
    type: type,
    nullable: nullable,
    unique: unique,
    primaryKey: primaryKey,
    idStrategy: autoIncrement ? IdStrategy.autoIncrement : null,
    length: length,
    defaultValue: defaultValue,
    elementType: elementType,
    vectorDimensions: vectorDimensions,
    vectorHalf: vectorHalf,
  );
}

/// A generated column backed by a typed expression.
final class GeneratedColumnSpec {
  const GeneratedColumnSpec(
    this.name,
    this.type,
    this.expression, {
    this.stored = true,
    this.nullable = true,
  });

  final String name;
  final ColumnType type;
  final Expression<Object?> expression;

  /// PostgreSQL 18 supports `VIRTUAL` (computed on read, not stored).
  final bool stored;
  final bool nullable;
}

/// An index defined by columns or a typed expression.
final class IndexSpec {
  const IndexSpec({
    this.name,
    this.columns = const [],
    this.expression,
    this.unique = false,
    this.method = IndexMethod.btree,
    this.opclass,
    this.where,
    this.options = const {},
  });

  final String? name;
  final List<String> columns;
  final Expression<Object?>? expression;
  final bool unique;
  final IndexMethod method;
  final IndexOpclass? opclass;
  final Predicate? where;

  /// Index build options, for example HNSW `m` / `ef_construction`.
  final Map<String, String> options;
}

/// A table check constraint backed by a typed predicate.
final class CheckSpec {
  const CheckSpec(this.name, this.predicate);

  final String name;
  final Predicate predicate;
}

enum ForeignKeyAction {
  noAction('NO ACTION'),
  restrict('RESTRICT'),
  cascade('CASCADE'),
  setNull('SET NULL'),
  setDefault('SET DEFAULT');

  const ForeignKeyAction(this.sql);

  final String sql;
}

/// A typed foreign key.
final class ForeignKeySpec {
  const ForeignKeySpec({
    required this.name,
    required this.columns,
    required this.referencesTable,
    required this.referencedColumns,
    this.onDelete = ForeignKeyAction.cascade,
    this.onUpdate = ForeignKeyAction.noAction,
    this.referencesSchema,
  });

  final String name;
  final List<String> columns;
  final String referencesTable;
  final List<String> referencedColumns;
  final ForeignKeyAction onDelete;
  final ForeignKeyAction onUpdate;
  final String? referencesSchema;
}

/// Short constructors for migration columns.
final class Schema {
  const Schema._();

  static ColumnSpec column(
    String name,
    ColumnType type, {
    bool nullable = false,
    bool unique = false,
    bool primaryKey = false,
    bool autoIncrement = false,
    int? length,
    Object? defaultValue,
    ColumnType? elementType,
  }) {
    return ColumnSpec(
      name,
      type,
      nullable: nullable,
      unique: unique,
      primaryKey: primaryKey,
      autoIncrement: autoIncrement,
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
  }) => column(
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
    bool primaryKey = false,
    bool autoIncrement = false,
  }) => column(
    name,
    ColumnType.bigint,
    nullable: nullable,
    unique: unique,
    primaryKey: primaryKey,
    autoIncrement: autoIncrement,
  );

  static ColumnSpec integer(
    String name, {
    bool nullable = false,
    bool unique = false,
    bool primaryKey = false,
    bool autoIncrement = false,
  }) => column(
    name,
    ColumnType.integer,
    nullable: nullable,
    unique: unique,
    primaryKey: primaryKey,
    autoIncrement: autoIncrement,
  );

  static ColumnSpec boolean(
    String name, {
    bool nullable = false,
    bool unique = false,
  }) => column(name, ColumnType.boolean, nullable: nullable, unique: unique);

  static ColumnSpec timestamptz(String name, {bool nullable = false}) =>
      column(name, ColumnType.timestamptz, nullable: nullable);

  static ColumnSpec jsonb(String name, {bool nullable = false}) =>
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

  ///
  /// [primaryKey] declares a composite key as a table constraint. When it is
  /// empty the key is the first column flagged `primaryKey`.
  Future<void> createTableSpec(
    String table, {
    String? schema,
    required List<ColumnSpec> columns,
    List<String> primaryKey = const [],
    List<IndexMeta> indexes = const [],
  }) async {
    final composite = primaryKey.length > 1;
    final parts = <String>[
      for (final column in columns)
        SchemaSync.columnDefinition(
          column.toColumnMeta(),
          inlinePrimaryKey: !composite,
        ),
      if (composite)
        'PRIMARY KEY (${primaryKey.map(quoteColumn).join(', ')})',
    ];
    await session.execute(
      'CREATE TABLE IF NOT EXISTS ${quoteTable(table, schema: schema)} '
      '(${parts.join(', ')})',
    );
    for (final index in indexes) {
      await session.execute(
        SchemaSync.indexStatement(table, schema: schema, index: index),
      );
    }
  }

  /// Adds a generated column.
  Future<void> addGeneratedColumn(
    String table,
    GeneratedColumnSpec spec, {
    String? schema,
  }) async {
    final meta = ColumnSpec(
      spec.name,
      spec.type,
      nullable: spec.nullable,
    ).toColumnMeta();
    final builder = SqlBuilder(inlineLiterals: true);
    final expression = spec.expression.compile(builder);
    await session.execute(
      'ALTER TABLE ${quoteTable(table, schema: schema)} '
      'ADD COLUMN ${quoteColumn(spec.name)} ${SchemaSync.sqlType(meta)} '
      'GENERATED ALWAYS AS ($expression) '
      '${spec.stored ? 'STORED' : 'VIRTUAL'}',
    );
  }

  /// Creates an index from columns or a typed expression.
  Future<void> createIndexSpec(
    String table,
    IndexSpec spec, {
    String? schema,
  }) async {
    final name = _indexName(table, spec);
    final builder = SqlBuilder(inlineLiterals: true);

    final target = spec.expression != null
        ? '(${spec.expression!.compile(builder)})'
        : spec.columns.map(quoteColumn).join(', ');
    final opclass = spec.opclass == null ? '' : ' ${spec.opclass!.sql}';
    final where = spec.where == null
        ? ''
        : ' WHERE ${spec.where!.compile(builder)}';
    final withOptions = spec.options.isEmpty
        ? ''
        : ' WITH (${spec.options.entries.map((entry) => '${entry.key} = ${entry.value}').join(', ')})';

    await session.execute(
      'CREATE ${spec.unique ? 'UNIQUE ' : ''}'
      'INDEX IF NOT EXISTS ${quoteIdentifier(name)} '
      'ON ${quoteTable(table, schema: schema)} '
      'USING ${spec.method.name} ($target$opclass)$withOptions$where',
    );
  }

  /// Installs a PostgreSQL extension, for example `vector` or `pg_trgm`.
  Future<void> createExtension(String name) async {
    if (!RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]*$').hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'Invalid extension name');
    }
    await session.execute('CREATE EXTENSION IF NOT EXISTS $name');
  }

  /// Adds a check constraint.
  Future<void> addCheck(String table, CheckSpec check, {String? schema}) async {
    final builder = SqlBuilder(inlineLiterals: true);
    final expression = check.predicate.compile(builder);
    await session.execute(
      'ALTER TABLE ${quoteTable(table, schema: schema)} '
      'ADD CONSTRAINT ${quoteIdentifier(check.name)} '
      'CHECK ($expression)',
    );
  }

  /// Adds a foreign key constraint.
  Future<void> addForeignKey(
    String table,
    ForeignKeySpec spec, {
    String? schema,
  }) async {
    final local = spec.columns.map(quoteColumn).join(', ');
    final referenced = spec.referencedColumns.map(quoteColumn).join(', ');
    await session.execute(
      'ALTER TABLE ${quoteTable(table, schema: schema)} '
      'ADD CONSTRAINT ${quoteIdentifier(spec.name)} '
      'FOREIGN KEY ($local) '
      'REFERENCES ${quoteTable(spec.referencesTable, schema: spec.referencesSchema)} '
      '($referenced) '
      'ON DELETE ${spec.onDelete.sql} '
      'ON UPDATE ${spec.onUpdate.sql}',
    );
  }

  String _indexName(String table, IndexSpec spec) {
    if (spec.name != null) return spec.name!;
    if (spec.expression != null) {
      throw ArgumentError.value(
        spec,
        'spec',
        'Expression indexes must declare an explicit name',
      );
    }
    final raw = 'idx_${table}_${spec.columns.join('_')}';
    return raw.length <= 63 ? raw : raw.substring(0, 63);
  }

  Future<void> alterColumn(
    String table,
    ColumnSpec column, {
    String? schema,
  }) async {
    final meta = column.toColumnMeta();
    final tableSql = quoteTable(table, schema: schema);
    final columnSql = quoteColumn(column.name);
    final typeSql = SchemaSync.sqlType(meta);
    await session.execute(
      'ALTER TABLE $tableSql ALTER COLUMN $columnSql '
      'TYPE $typeSql USING $columnSql::$typeSql',
    );
    await session.execute(
      'ALTER TABLE $tableSql ALTER COLUMN $columnSql '
      '${column.nullable ? 'DROP NOT NULL' : 'SET NOT NULL'}',
    );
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

  Future<void> renameTable(String from, String to, {String? schema}) async {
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

  Future<void> dropIndex(String name, {bool ifExists = true}) async {
    final existence = ifExists ? 'IF EXISTS ' : '';
    await session.execute('DROP INDEX $existence${quoteIdentifier(name)}');
  }
}

/// Result of applying pending migrations.
final class MigrationReport {
  final List<String> applied;
  final List<String> skipped;

  const MigrationReport({required this.applied, required this.skipped});

  bool get hasChanges => applied.isNotEmpty;
}

/// Current migration state.
final class MigrationStatus {
  final List<String> applied;
  final List<String> pending;

  const MigrationStatus({required this.applied, required this.pending});

  bool get isUpToDate => pending.isEmpty;
}
