/// Runtime metadata emitted by the code generator.
library;

import '../annotations/annotations.dart';
import '../id/id_generator.dart';
import '../query/predicate.dart' show Predicate;
import '../runtime/orm_session.dart' show DbRow;

export 'codec.dart';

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

  /// Whether a [ColumnType.vector] column stores half-precision values
  /// (`halfvec(n)` instead of `vector(n)`).
  final bool vectorHalf;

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
    this.vectorHalf = false,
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

  /// Partial index predicate, compiled as `WHERE ...`.
  final Predicate? where;

  const IndexMeta({
    required this.columns,
    this.name,
    this.unique = false,
    this.method = IndexMethod.btree,
    this.opclass,
    this.options = const {},
    this.where,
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

  /// First primary key column.
  ///
  /// Together with [primaryKeys] this defines the composite key. Use
  /// [compositeKey] when the entity may have more than one key column.
  late final ColumnMeta primaryKey = columns.firstWhere(
    (column) => column.primaryKey,
  );

  /// Every primary key column, in declaration order.
  late final List<ColumnMeta> primaryKeys = List.unmodifiable(
    columns.where((column) => column.primaryKey),
  );

  /// True when the entity key spans more than one column.
  bool get hasCompositeKey => primaryKeys.length > 1;

  /// Maps a full key to its column values.
  ///
  /// Accepts a `Record` for entity keys, or a single value for single-column
  /// keys.
  Map<String, Object?> keyValues(Object key) {
    final keys = primaryKeys;
    if (keys.length == 1) return {keys.first.name: key};

    if (key is! List) {
      throw ArgumentError.value(
        key,
        'key',
        '$type uses a composite key of '
        '${keys.map((c) => c.property).join(', ')}; pass a List of values',
      );
    }
    if (key.length != keys.length) {
      throw ArgumentError.value(
        key,
        'key',
        'Expected ${keys.length} key values, got ${key.length}',
      );
    }
    return {
      for (var i = 0; i < keys.length; i++) keys[i].name: key[i],
    };
  }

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
