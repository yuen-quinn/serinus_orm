/// Annotations used to describe entities and their database mapping.
library;

/// Marks a class as a database entity.
///
/// ```dart
/// @Table('users')
/// class User { ... }
/// ```
final class Table {
  /// Explicit table name. Defaults to the snake_case class name.
  ///
  /// Pass `null` to derive the name from the class name.
  final String? name;

  /// Optional PostgreSQL schema. Defaults to `public`.
  final String? schema;

  /// Name of the generated static gateway class.
  ///
  /// Defaults to the pluralised entity name, for example `User` -> `Users`.
  final String? gateway;

  const Table(this.name, {this.schema, this.gateway});
}

/// Primary key strategy.
enum IdStrategy {
  /// The database generates the value (`bigserial` / identity).
  autoIncrement,

  /// The ORM generates a Snowflake id before inserting.
  snowflake,

  /// The application must provide the value.
  assigned,
}

/// Marks a field as the primary key.
final class Id {
  final IdStrategy strategy;

  const Id({this.strategy = IdStrategy.autoIncrement});
}

/// Shorthand for `@Id(strategy: IdStrategy.snowflake)`.
final class SnowflakeId {
  const SnowflakeId();
}

/// Marks a field as a database column.
///
/// Fields without an annotation are ignored unless they are relations.
final class Column {
  /// Explicit column name. Defaults to snake_case of the field name.
  final String? name;

  /// Maximum length for textual columns.
  final int? length;

  /// Whether the column has a unique constraint.
  final bool unique;

  /// A constant default value. SQL expressions are not supported.
  final Object? defaultValue;

  const Column({
    this.name,
    this.length,
    this.unique = false,
    this.defaultValue,
  });
}

/// Marks a `String` field as PostgreSQL `uuid`.
final class Uuid {
  const Uuid();
}

/// Marks a `List<double>` field as a pgvector column.
///
/// Fixed dimensions map to `vector(n)`. Without dimensions the column is an
/// unconstrained `vector`; length validation is then skipped.
///
/// Set [half] to store half-precision values in `halfvec(n)`. That halves the
/// storage of both the column and its HNSW index, at the cost of precision.
final class Vector {
  final int? dimensions;

  /// When true the column is `halfvec(n)` instead of `vector(n)`.
  final bool half;

  const Vector({this.dimensions, this.half = false});
}

/// Marks a `DateTime` field as PostgreSQL `date`.
final class Date {
  const Date();
}

/// Marks a `List` or `Map` field as `jsonb`.
///
/// Without this annotation a `List<T>` maps to a PostgreSQL array. Use
/// `@Jsonb()` when the column stores a JSON array such as package topics.
final class Jsonb {
  const Jsonb();
}

/// Marks a field that is filled with the current time on insert.
final class CreatedAt {
  const CreatedAt();
}

/// Marks a field that is refreshed with the current time on every update.
final class UpdatedAt {
  const UpdatedAt();
}

/// Marks an integer field used for optimistic locking.
final class Version {
  const Version();
}

/// Marks a nullable timestamp field used for soft deletes.
final class SoftDelete {
  const SoftDelete();
}

/// Declares an index on the entity table.
///
/// Column names are schema-level identifiers; they never appear in query
/// code.
final class Index {
  final List<String> columns;
  final String? name;
  final bool unique;
  final IndexMethod method;


  /// Optional operator class for the indexed column.
  final IndexOpclass? opclass;

  /// Index build options, for example HNSW `m` / `ef_construction`.
  final Map<String, String> options;

  const Index(
    this.columns, {
    this.name,
    this.unique = false,
    this.method = IndexMethod.btree,
    this.opclass,
    this.options = const {},
  });
}

/// PostgreSQL operator classes supported by the schema generator.
enum IndexOpclass {
  ginTrigram('gin_trgm_ops'),
  gistTrigram('gist_trgm_ops'),
  jsonbPathOps('jsonb_path_ops'),
  textPatternOps('text_pattern_ops'),
  vectorCosineOps('vector_cosine_ops'),
  vectorL2Ops('vector_l2_ops'),
  vectorIpOps('vector_ip_ops'),
  halfvecCosineOps('halfvec_cosine_ops'),
  halfvecL2Ops('halfvec_l2_ops'),
  halfvecIpOps('halfvec_ip_ops');

  const IndexOpclass(this.sql);

  final String sql;
}

/// PostgreSQL index access method.
enum IndexMethod { btree, hash, gin, gist, brin, hnsw, ivfflat }

/// Declares a one-to-many relation.
///
/// The foreign key defaults to the owning entity's `BelongsTo` field.
final class HasMany {
  /// Column on the target table that references this entity.
  final String? foreignKey;

  /// Local column referenced by [foreignKey]. Defaults to the primary key.
  final String? localKey;

  /// Extra target columns for a composite relation.
  final List<String> foreignKeys;

  /// Extra local columns for a composite relation.
  final List<String> localKeys;

  const HasMany({
    this.foreignKey,
    this.localKey,
    this.foreignKeys = const [],
    this.localKeys = const [],
  });
}

/// Declares a one-to-one relation.
final class HasOne {
  final String? foreignKey;
  final String? localKey;

  /// Extra target columns for a composite relation.
  final List<String> foreignKeys;

  /// Extra local columns for a composite relation.
  final List<String> localKeys;

  const HasOne({
    this.foreignKey,
    this.localKey,
    this.foreignKeys = const [],
    this.localKeys = const [],
  });
}

/// Declares the owning side of a many-to-one relation.
final class BelongsTo {
  /// Column on this table that stores the target key.
  ///
  /// Defaults to the snake_case of the field name with an `_id` suffix.
  final String? foreignKey;

  /// Column on the target table. Defaults to its primary key.
  final String? localKey;

  /// Extra columns on this table for a composite relation.
  final List<String> foreignKeys;

  /// Extra columns on the target table for a composite relation.
  final List<String> localKeys;

  const BelongsTo({
    this.foreignKey,
    this.localKey,
    this.foreignKeys = const [],
    this.localKeys = const [],
  });
}

/// Declares a many-to-many relation through a join table.
///
/// `@ManyToMany(table: 'post_tags') final List<Tag> tags;`
///
/// The join table holds `sourceKey` (referencing this entity) and `targetKey`
/// (referencing the target entity). Column names are schema identifiers and
/// only appear in generated code.
final class ManyToMany {
  /// Join table name.
  final String table;

  /// Column in [table] that references this entity. Defaults to
  /// `<entity>_id`.
  final String? sourceKey;

  /// Column in [table] that references the target entity. Defaults to
  /// `<target>_id`.
  final String? targetKey;

  /// Entity property whose value is written to [sourceKey] when adding links.
  final String? sourceProperty;

  /// Entity property read from the target when adding links.
  final String? targetProperty;

  const ManyToMany({
    required this.table,
    this.sourceKey,
    this.targetKey,
    this.sourceProperty,
    this.targetProperty,
  });
}
