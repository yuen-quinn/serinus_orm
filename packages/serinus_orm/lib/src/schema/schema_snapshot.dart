import '../annotations/annotations.dart';
import '../metadata/metadata.dart';
import '../query/predicate.dart';
import '../migration/migration.dart';
import 'schema_sync.dart';

/// A database schema as seen by the ORM.
final class SchemaSnapshot {
  final Map<String, TableSnapshot> tables;

  const SchemaSnapshot(this.tables);

  factory SchemaSnapshot.fromEntities(Iterable<EntityMeta<Object?>> entities) {
    return SchemaSnapshot({
      for (final entity in entities)
        tableKey(entity.schema, OrmNaming.table(entity.table)):
            TableSnapshot.fromEntity(entity),
    });
  }

  static String tableKey(String? schema, String table) =>
      '${schema == null || schema.isEmpty ? 'public' : schema}.$table';
}

/// One table in a [SchemaSnapshot].
final class TableSnapshot {
  final String? schema;
  final String name;
  final Map<String, ColumnSnapshot> columns;
  final List<IndexSnapshot> indexes;
  /// Primary key columns, in declaration order.
  final List<String> primaryKeys;

  const TableSnapshot({
    required this.name,
    required this.columns,
    this.schema,
    this.indexes = const [],
    this.primaryKeys = const [],
  });

  factory TableSnapshot.fromEntity(EntityMeta<Object?> entity) {
    return TableSnapshot(
      schema: entity.schema,
      name: OrmNaming.table(entity.table),
      primaryKeys: [for (final column in entity.primaryKeys) column.name],
      columns: {
        for (final column in entity.columns)
          column.name: ColumnSnapshot.fromMeta(column),
      },
      indexes: [
        for (final index in entity.indexes)
          IndexSnapshot(
            name: index.name ?? SchemaSync.indexName(entity.table, index),
            columns: index.columns,
            unique: index.unique,
            method: index.method,
            where: index.where,
          ),
      ],
    );
  }

  ColumnSpec? columnSpec(String column) => columns[column]?.toSpec();
}

/// One column in a [TableSnapshot].
final class ColumnSnapshot {
  final String name;
  final ColumnType type;
  final bool nullable;
  final bool primaryKey;
  final bool autoIncrement;
  final bool unique;
  final int? length;
  final ColumnType? elementType;
  final int? vectorDimensions;
  final bool vectorHalf;
  final Object? defaultValue;

  const ColumnSnapshot({
    required this.name,
    required this.type,
    this.nullable = false,
    this.primaryKey = false,
    this.autoIncrement = false,
    this.unique = false,
    this.length,
    this.elementType,
    this.vectorDimensions,
    this.vectorHalf = false,
    this.defaultValue,
  });

  factory ColumnSnapshot.fromMeta(ColumnMeta column) => ColumnSnapshot(
    name: column.name,
    type: column.type,
    nullable: column.nullable,
    primaryKey: column.primaryKey,
    autoIncrement: column.isAutoIncrement,
    unique: column.unique,
    length: column.length,
    elementType: column.elementType,
    vectorDimensions: column.vectorDimensions,
    vectorHalf: column.vectorHalf,
    defaultValue: column.defaultValue,
  );

  ColumnSpec toSpec() => ColumnSpec(
    name,
    type,
    nullable: nullable,
    unique: unique,
    primaryKey: primaryKey,
    autoIncrement: autoIncrement,
    length: length,
    defaultValue: defaultValue,
    elementType: elementType,
    vectorDimensions: vectorDimensions,
    vectorHalf: vectorHalf,
  );

  bool sameShape(ColumnSnapshot other) =>
      type == other.type &&
      nullable == other.nullable &&
      length == other.length &&
      elementType == other.elementType &&
      vectorDimensions == other.vectorDimensions &&
      vectorHalf == other.vectorHalf;
}

/// One index in a [TableSnapshot].
final class IndexSnapshot {
  final String name;
  final List<String> columns;
  final bool unique;
  final IndexMethod method;

  /// Partial index predicate, when the index is declared `WHERE ...`.
  final Predicate? where;

  const IndexSnapshot({
    required this.name,
    required this.columns,
    this.unique = false,
    this.method = IndexMethod.btree,
    this.where,
  });

  String get signature => '${columns.join(',')}|$unique|${method.name}';

  IndexMeta toMeta() => IndexMeta(
    columns: columns,
    name: name,
    unique: unique,
    method: method,
    where: where,
  );
}
