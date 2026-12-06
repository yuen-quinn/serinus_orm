/// Runtime metadata emitted by the code generator.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:postgres/postgres.dart' show UndecodedBytes;

import '../annotations/annotations.dart';
import '../id/id_generator.dart';
import '../runtime/orm_session.dart' show DbRow;

/// Global table naming configuration.
///
/// Generated metadata stores the unprefixed table name (`packages`). SQL is
/// emitted through [quoteTable], which prepends [tablePrefix]. Set it from
/// [OrmConfig.tablePrefix] before any query or migration runs.
final class OrmNaming {
  OrmNaming._();

  /// Prefix applied to every entity table, for example `tb_`.
  static String tablePrefix = '';

  /// Returns [name] with [tablePrefix] applied once.
  static String table(String name) {
    if (tablePrefix.isEmpty || name.startsWith(tablePrefix)) return name;
    return '$tablePrefix$name';
  }
}

/// PostgreSQL column types supported by the runtime.
enum ColumnType {
  integer,
  bigint,
  doublePrecision,
  numeric,
  text,
  boolean,
  timestamptz,
  timestamp,
  date,
  time,
  uuid,
  jsonb,
  bytea,
  array,
  vector,
}

/// Describes one entity column.
final class ColumnMeta {
  final String name;
  final String property;
  final ColumnType type;
  final bool nullable;
  final bool primaryKey;
  final IdStrategy? idStrategy;
  final bool createdAt;
  final bool updatedAt;
  final bool version;
  final bool softDelete;
  final bool unique;
  final int? length;
  final Object? defaultValue;

  /// Element type for [ColumnType.array].
  final ColumnType? elementType;

  /// Fixed dimensions for [ColumnType.vector], when declared as `vector(n)`.
  final int? vectorDimensions;

  const ColumnMeta({
    required this.name,
    required this.property,
    required this.type,
    this.nullable = false,
    this.primaryKey = false,
    this.idStrategy,
    this.createdAt = false,
    this.updatedAt = false,
    this.version = false,
    this.softDelete = false,
    this.unique = false,
    this.length,
    this.defaultValue,
    this.elementType,
    this.vectorDimensions,
  });

  bool get isSnowflake => idStrategy == IdStrategy.snowflake;
  bool get isAutoIncrement => idStrategy == IdStrategy.autoIncrement;
}

/// Relation kinds understood by the query planner.
enum RelationKind { belongsTo, hasOne, hasMany }

/// Describes a relation between two entities.
final class RelationMeta {
  final RelationKind kind;
  final String property;
  final Type target;
  final String? foreignKey;
  final String? localKey;

  const RelationMeta({
    required this.kind,
    required this.property,
    required this.target,
    this.foreignKey,
    this.localKey,
  });
}

/// Describes an index declared on an entity.
final class IndexMeta {
  final String? name;
  final List<String> columns;
  final bool unique;
  final IndexMethod method;

  /// Optional operator class for the indexed column.
  final IndexOpclass? opclass;

  /// Index build options, for example HNSW `m` / `ef_construction`.
  final Map<String, String> options;

  const IndexMeta({
    required this.columns,
    this.name,
    this.unique = false,
    this.method = IndexMethod.btree,
    this.opclass,
    this.options = const {},
  });
}

/// Describes an entity and knows how to materialise rows.
final class EntityMeta<T> {
  final Type type;
  final String table;
  final String? schema;
  final List<ColumnMeta> columns;
  final List<RelationMeta> relations;
  final List<IndexMeta> indexes;
  final T Function(DbRow row) fromRow;

  /// Rebuilds an entity with loaded relations attached.
  ///
  /// Generated metadata supplies this closure. Manual metadata may omit it when
  /// relation loading is not used.
  final T Function(T entity, Map<String, Object?> relations)? applyRelations;

  EntityMeta({
    required this.type,
    required this.table,
    required this.columns,
    required this.fromRow,
    this.schema,
    this.relations = const [],
    this.indexes = const [],
    this.applyRelations,
  });

  /// Returns a copy of [entity] with the given relation values.
  T attachRelations(T entity, Map<String, Object?> relations) {
    final apply = applyRelations;
    if (apply == null) {
      throw StateError(
        'Entity $type does not support relation loading. '
        'Regenerate its metadata with serinus_orm_codegen.',
      );
    }
    return apply(entity, relations);
  }

  late final Map<String, ColumnMeta> _byName = {
    for (final column in columns) column.name: column,
  };

  late final Map<String, ColumnMeta> _byProperty = {
    for (final column in columns) column.property: column,
  };

  /// Cached primary key column.
  late final ColumnMeta primaryKey = columns.firstWhere(
    (column) => column.primaryKey,
  );

  /// All primary key columns. Today entities have exactly one.
  late final List<ColumnMeta> primaryKeys = List.unmodifiable(
    columns.where((column) => column.primaryKey),
  );

  /// Cached soft-delete column, if the entity declares one.
  late final ColumnMeta? softDeleteColumn = columns
      .where((column) => column.softDelete)
      .firstOrNull;

  /// Cached `updated_at` column, if the entity declares one.
  late final ColumnMeta? updatedAtColumn = columns
      .where((column) => column.updatedAt)
      .firstOrNull;

  /// Cached optimistic-lock `version` column, if the entity declares one.
  late final ColumnMeta? versionColumn = columns
      .where((column) => column.version)
      .firstOrNull;

  /// Cached `created_at` column, if the entity declares one.
  late final ColumnMeta? createdAtColumn = columns
      .where((column) => column.createdAt)
      .firstOrNull;

  bool get hasSoftDelete => softDeleteColumn != null;

  ColumnMeta? columnByName(String name) => _byName[name];

  ColumnMeta? columnByProperty(String property) => _byProperty[property];

  ColumnMeta column(String name) {
    final column = _byName[name];
    if (column == null) {
      throw ArgumentError.value(name, 'name', 'Unknown column on $table');
    }
    return column;
  }

  ColumnMeta property(String property) {
    final column = _byProperty[property];
    if (column == null) {
      throw ArgumentError.value(
        property,
        'property',
        'Unknown property on $table',
      );
    }
    return column;
  }

  /// Fills generated columns (ids, timestamps, version, defaults) before an
  /// insert.
  Future<Map<String, Object?>> prepareInsert(
    Map<String, Object?> values,
    IdGenerator ids,
  ) async {
    final result = <String, Object?>{...values};
    final now = DateTime.now().toUtc();

    for (final column in columns) {
      if (result.containsKey(column.name)) {
        continue;
      }
      switch (column.idStrategy) {
        case IdStrategy.snowflake:
          result[column.name] = await ids.nextId();
        case IdStrategy.autoIncrement:
          // The database generates the value.
          break;
        case IdStrategy.assigned:
          throw StateError(
            'Missing value for assigned primary key '
            '${type.toString()}.${column.property}',
          );
        case null:
          if (column.createdAt || column.updatedAt) {
            result[column.name] = now;
          } else if (column.version) {
            result[column.name] = 1;
          } else if (column.defaultValue != null) {
            result[column.name] = column.defaultValue;
          }
      }
    }

    return result;
  }

  /// Adds automatic `updated_at` and `version` assignments to an update.
  Map<String, Object?> prepareUpdate(Map<String, Object?> values) {
    final result = <String, Object?>{...values};
    for (final column in columns) {
      if (column.updatedAt && !result.containsKey(column.name)) {
        result[column.name] = DateTime.now().toUtc();
      }
    }
    return result;
  }
}

/// Implemented by generated insert DTOs.
abstract interface class InsertValues {
  Map<String, Object?> toColumnValues();
}

/// Encodes a Dart value for its PostgreSQL column.
///
/// The `postgres` driver infers `List` as an array, so JSONB arrays and maps
/// must be sent as JSON text and let PostgreSQL cast them to `jsonb`.
/// Vectors are sent as pgvector's text form and bound with an explicit
/// `::vector` cast by [SqlBuilder].
Object? encodeColumnValue(ColumnMeta column, Object? value) {
  if (column.type == ColumnType.jsonb && (value is List || value is Map)) {
    return jsonEncode(value);
  }
  if (column.type == ColumnType.vector) {
    if (value == null) return null;
    if (value is! List) {
      throw ArgumentError.value(
        value,
        column.property,
        'Vector columns require List<double>',
      );
    }
    final vector = [
      for (final item in value)
        if (item is num)
          item.toDouble()
        else
          throw ArgumentError.value(
            item,
            column.property,
            'Vector elements must be numeric',
          ),
    ];
    final dimensions = column.vectorDimensions;
    if (dimensions != null && vector.length != dimensions) {
      throw ArgumentError.value(
        vector.length,
        column.property,
        'Expected $dimensions dimensions',
      );
    }
    return VectorParameter(vector);
  }
  return value;
}

/// A vector value ready to be bound as `$n::vector`.
final class VectorParameter {
  const VectorParameter(this.values);

  final List<double> values;

  String get text => '[${values.join(',')}]';
}

/// Parses a pgvector text value such as `[0.1,0.2]`.
List<double>? parseVector(Object? value) {
  if (value == null) return null;
  if (value is UndecodedBytes) {
    if (!value.isBinary) return parseVector(value.asString);
    final data = ByteData.sublistView(value.bytes);
    final dimensions = data.getUint16(0);
    return [for (var i = 0; i < dimensions; i++) data.getFloat32(4 + i * 4)];
  }
  if (value is List) {
    return [
      for (final item in value)
        if (item is num) item.toDouble() else double.parse(item.toString()),
    ];
  }
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  final body = text.startsWith('[') && text.endsWith(']')
      ? text.substring(1, text.length - 1)
      : text;
  if (body.trim().isEmpty) return const [];
  return [for (final part in body.split(',')) double.parse(part.trim())];
}

/// pgvector distance operators.
enum VectorMetric {
  /// Cosine distance: `<=>`.
  cosine('<=>'),

  /// Euclidean distance: `<->`.
  l2('<->'),

  /// Negative inner product: `<#>`.
  innerProduct('<#>');

  const VectorMetric(this.sql);

  final String sql;
}
