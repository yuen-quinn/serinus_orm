import '../dialect/dialect_registry.dart';
import '../dialect/sql_dialect.dart';
import '../metadata/metadata.dart';
import 'column_ref.dart';
import 'entity_query.dart' show JoinSpec, JoinType, SetOperation;
import 'field.dart' show OrderBy;
import 'predicate.dart';
import 'selection.dart';
import 'sql_builder.dart';
import 'typed_query.dart';

/// Immutable query state shared by [EntityQuery] and [ProjectedQuery].
///
/// Keeping the state in one place lets the SELECT, COUNT and mutation
/// compilers read the same FROM/JOIN/WHERE fragment without copying rules.
final class QuerySpec<T> {
  QuerySpec({
    required this.session,
    required this.meta,
    this.where = const [],
    this.orderBy = const [],
    this.limit,
    this.offset,
    this.forUpdate = false,
    this.skipLocked = false,
    this.withDeleted = false,
    this.alias,
    this.joins = const [],
    this.distinct = false,
    this.distinctOn = const [],
    this.ctes = const [],
    this.setOperations = const [],
    this.output,
  });

  final Object session;
  final EntityMeta<T> meta;
  final List<Predicate> where;
  final List<OrderBy> orderBy;
  final int? limit;
  final int? offset;
  final bool forUpdate;
  final bool skipLocked;
  final bool withDeleted;

  /// Optional alias for the base table.
  final String? alias;
  final List<JoinSpec> joins;
  final bool distinct;

  /// Columns for PostgreSQL `DISTINCT ON`.
  final List<ColumnRef> distinctOn;

  /// Common table expressions emitted before the query.
  final List<Cte> ctes;

  /// UNION / INTERSECT / EXCEPT chained after the query.
  final List<SetOperation> setOperations;

  /// Explicit projection used by [EntityQuery.select] and set operations.
  final Selection? output;

  SqlDialect get dialect => dialectFor((session as dynamic).dialect as String);

  bool get hasJoins => joins.isNotEmpty;

  /// True when the base table must be qualified in SQL.
  bool get qualifiesBase => hasJoins || alias != null;

  String get baseQualifier => alias ?? OrmNaming.table(meta.table);

  /// The qualifier applied to unqualified base fields.
  ///
  /// Plain queries leave columns bare. Joined or aliased queries qualify them
  /// so the base table stays unambiguous.
  String? get baseFieldQualifier => qualifiesBase ? baseQualifier : null;

  /// Builds a dialect-aware builder preconfigured for this query.
  ///
  /// [embeddedIn] links a subquery to the outer statement so bound values share
  /// one numbering and land on the outer parameter list.
  ///
  /// When [embeddedIn] is null the builder keeps its own parameter list, which
  /// the surrounding CTE then copies into the outer statement.
  SqlBuilder createBuilder({SqlBuilder? embeddedIn}) => embeddedIn == null
      ? SqlBuilder(dialect: dialect, defaultQualifier: baseFieldQualifier)
      : SqlBuilder(
          dialect: dialect,
          defaultQualifier: baseFieldQualifier,
          nestedIn: embeddedIn,
        );

  String fromTable([SqlBuilder? builder]) {
    final target = builder?.dialect ?? dialect;
    final table = target.quoteTable(meta.table, schema: meta.schema);
    if (alias == null) return table;
    return '$table AS ${target.quoteIdentifier(alias!)}';
  }

  String baseStar([SqlBuilder? builder]) =>
      '${(builder?.dialect ?? dialect).quoteIdentifier(baseQualifier)}.*';

  String table() => dialect.quoteTable(meta.table, schema: meta.schema);

  String joinClause(SqlBuilder builder) {
    final buffer = StringBuffer();
    for (final join in joins) {
      final through = join.through;
      if (through != null) {
        buffer
          ..write(' ${join.type.sql} ')
          ..write(builder.dialect.quoteTable(through.table))
          ..write(' AS ')
          ..write(builder.dialect.quoteIdentifier(through.alias))
          ..write(' ON ')
          ..write(builder.dialect.quoteColumn(through.targetKey,
              qualifier: through.alias))
          ..write(' = ')
          ..write(builder.dialect.quoteColumn(
            join.target.primaryKey.name,
            qualifier: baseQualifier,
          ));
        continue;
      }
      buffer
        ..write(' ${join.type.sql} ')
        ..write(
          builder.dialect.quoteTable(
            join.target.table,
            schema: join.target.schema,
          ),
        )
        ..write(' AS ')
        ..write(builder.dialect.quoteIdentifier(join.alias));
      if (join.type == JoinType.cross) continue;
      final on = join.on
          .map((predicate) => predicate.compile(builder))
          .join(' AND ');
      buffer.write(' ON $on');
    }
    return buffer.toString();
  }

  /// Compiles the WHERE clause, including the implicit soft-delete filter.
  ///
  /// [includeDeleted] ignores both the query's `withDeleted()` flag and the
  /// implicit soft-delete filter, which `restore` and `forceDelete` need.
  String? compileWhere(SqlBuilder builder, {bool includeDeleted = false}) {
    final predicates = <Predicate>[...where];
    if (!includeDeleted && !withDeleted) {
      final softDelete = meta.softDeleteColumn;
      if (softDelete != null) {
        predicates.add(nullPredicate(softDelete, isNull: true));
      }
    }
    if (predicates.isEmpty) return null;
    return predicates
        .map((predicate) => predicate.compile(builder))
        .join(' AND ');
  }

  /// `FROM ... [JOIN ...] [WHERE ...]`
  String fromWhere(SqlBuilder builder) {
    final buffer = StringBuffer(fromTable(builder))..write(joinClause(builder));
    final where = compileWhere(builder);
    if (where != null) buffer.write(' WHERE $where');
    return buffer.toString();
  }

  QuerySpec<T> copyWith({
    List<Predicate>? where,
    List<OrderBy>? orderBy,
    int? limit,
    int? offset,
    bool? forUpdate,
    bool? skipLocked,
    bool? withDeleted,
    String? alias,
    List<JoinSpec>? joins,
    bool? distinct,
    List<ColumnRef>? distinctOn,
    List<Cte>? ctes,
    List<SetOperation>? setOperations,
    Selection? output,
  }) {
    return QuerySpec<T>(
      session: session,
      meta: meta,
      where: where ?? this.where,
      orderBy: orderBy ?? this.orderBy,
      limit: limit ?? this.limit,
      offset: offset ?? this.offset,
      forUpdate: forUpdate ?? this.forUpdate,
      skipLocked: skipLocked ?? this.skipLocked,
      withDeleted: withDeleted ?? this.withDeleted,
      alias: alias ?? this.alias,
      joins: joins ?? this.joins,
      distinct: distinct ?? this.distinct,
      distinctOn: distinctOn ?? this.distinctOn,
      ctes: ctes ?? this.ctes,
      setOperations: setOperations ?? this.setOperations,
      output: output ?? this.output,
    );
  }
}
