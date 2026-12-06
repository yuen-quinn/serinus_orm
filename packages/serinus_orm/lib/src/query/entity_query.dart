import '../metadata/metadata.dart';
import '../runtime/errors.dart';
import '../runtime/orm_session.dart';
import 'column_ref.dart';
import 'expression.dart';
import 'field.dart';
import 'page.dart';
import 'predicate.dart';
import 'query_plan.dart';
import 'query_spec.dart';
import 'relation.dart' show ManyToManyMeta, RelationRef;
import 'relation_count.dart';
import 'select_compiler.dart';
import 'selection.dart';
import 'sql_builder.dart';
import 'typed_query.dart';

/// SQL join kinds supported by [EntityQuery.join].
enum JoinType {
  inner('INNER JOIN'),
  left('LEFT JOIN'),
  right('RIGHT JOIN'),
  full('FULL JOIN'),
  cross('CROSS JOIN');

  const JoinType(this.sql);

  final String sql;
}

/// One joined table with its alias and `ON` conditions.
final class JoinSpec {
  const JoinSpec({
    required this.relation,
    required this.target,
    required this.alias,
    required this.type,
    required this.on,
    required this.fields,
  }) : through = null;

  final RelationRef<dynamic, dynamic, dynamic>? relation;
  final EntityMeta<dynamic> target;
  final String alias;
  final JoinType type;
  final List<Predicate> on;

  /// Qualified typed fields for [target].
  final dynamic fields;

  /// Join table for a many-to-many relation, when [relation] is null.
  final ManyToManyMeta? through;

  /// Builds a join-table `INNER JOIN` for a many-to-many relation.
  JoinSpec.through({required ManyToManyMeta this.through, required this.target})
    : relation = null,
      alias = through.alias,
      type = JoinType.inner,
      on = const [],
      fields = null;
}

/// A lazy query over one entity table.
final class EntityQuery<T> implements SubquerySource, CteSource {
  EntityQuery(
    this.session,
    this.meta, {
    List<Predicate> where = const [],
    List<OrderBy> orderBy = const [],
    int? limit,
    int? offset,
    bool forUpdate = false,
    bool skipLocked = false,
    bool withDeleted = false,
    List<RelationRef<T, dynamic, dynamic>> includes = const [],
    String? alias,
    List<JoinSpec> joins = const [],
    bool distinct = false,
    List<ColumnRef> distinctOn = const [],
    List<Cte> ctes = const [],
    List<SetOperation> setOperations = const [],
    Selection? output,
    List<RelationCount> relationCounts = const [],
    void Function(void Function(dynamic fields) receive)? fieldsSetter,
  }) : _relationCounts = relationCounts,
       _fieldsSetter = fieldsSetter,
       _spec = QuerySpec<T>(
         session: session,
         meta: meta,
         where: where,
         orderBy: orderBy,
         limit: limit,
         offset: offset,
         forUpdate: forUpdate,
         skipLocked: skipLocked,
         withDeleted: withDeleted,
         alias: alias,
         joins: joins,
         distinct: distinct,
         distinctOn: distinctOn,
         ctes: ctes,
         setOperations: setOperations,
         output: output,
       ),
       _includes = includes {
    assert(
      output == null || setOperations.isEmpty,
      'A query with a custom output cannot take part in a set operation',
    );
  }

  final OrmSession session;

  /// Entity metadata used to render table names and map rows.
  final EntityMeta<T> meta;

  final QuerySpec<T> _spec;
  final List<RelationRef<T, dynamic, dynamic>> _includes;

  /// Correlated `COUNT` subqueries selected next to the entity columns.
  final List<RelationCount> _relationCounts;

  /// Installs the typed field set, so [select] works from a plain query.
  ///
  /// Generated gateways pass this closure, and every derived query keeps it.
  final void Function(void Function(dynamic fields) receive)? _fieldsSetter;

  EntityQuery<T> where(Predicate predicate) =>
      _withSpec(_spec.copyWith(where: [..._spec.where, predicate]));

  EntityQuery<T> orderBy(OrderBy order) =>
      _withSpec(_spec.copyWith(orderBy: [..._spec.orderBy, order]));

  EntityQuery<T> limit(int count) => _withSpec(_spec.copyWith(limit: count));

  EntityQuery<T> offset(int count) => _withSpec(_spec.copyWith(offset: count));

  EntityQuery<T> forUpdate({bool skipLocked = false}) =>
      _withSpec(_spec.copyWith(forUpdate: true, skipLocked: skipLocked));

  /// Includes rows marked as soft-deleted.
  EntityQuery<T> withDeleted() => _withSpec(_spec.copyWith(withDeleted: true));

  /// Aliases the base table, for example `FROM "posts" AS "p"`.
  EntityQuery<T> alias(String alias) {
    if (alias.isEmpty) {
      throw ArgumentError.value(alias, 'alias', 'Must not be empty');
    }
    return _withSpec(_spec.copyWith(alias: alias));
  }

  /// Filters on `EXISTS (subquery)`.
  EntityQuery<T> whereExists(SubquerySource subquery) =>
      where(ExistsPredicate(subquery));

  /// Filters on `NOT EXISTS (subquery)`.
  EntityQuery<T> whereNotExists(SubquerySource subquery) =>
      where(NotExistsPredicate(subquery));

  /// Adds [predicate] only when [condition] is true.
  EntityQuery<T> whereIf(bool condition, Predicate predicate) =>
      condition ? where(predicate) : this;

  /// Adds one predicate per item, joined with `AND`.
  EntityQuery<T> whereAll(Iterable<Predicate> predicates) {
    var query = this;
    for (final predicate in predicates) {
      query = query.where(predicate);
    }
    return query;
  }

  /// Adds `(a OR b OR ...)` as a single predicate.
  EntityQuery<T> whereAny(Iterable<Predicate> predicates) =>
      where(orPredicate(predicates));

  /// Selects the first row of each group of [fields].
  ///
  /// Compiles to PostgreSQL `DISTINCT ON (...)`.
  EntityQuery<T> distinctOn(List<Field<Object?>> fields) {
    if (fields.isEmpty) {
      throw ArgumentError.value(fields, 'fields', 'Must not be empty');
    }
    return _withSpec(
      _spec.copyWith(distinctOn: fields.map((field) => field.ref).toList()),
    );
  }

  /// Selects how many related rows each entity has.
  ///
  /// The count is a correlated subquery, so it works without grouping and
  /// respects the relation's own filters. The value is returned as
  /// `"<as>_count"`.
  ///
  /// ```dart
  /// final users = await Users.query()
  ///     .withCount(Users.posts)
  ///     .toList();
  /// final counts = await Users.query().withCount(Users.posts).toCounts();
  /// ```
  EntityQuery<T> withCount<R, F>(RelationRef<T, R, F> relation, {String? as}) {
    if (relation.isManyToMany) {
      throw UnsupportedError('withCount does not support many-to-many relations');
    }
    final name = as ?? relation.property;
    if (_relationCounts.any((count) => count.alias == '${name}_count')) {
      throw ArgumentError.value(name, 'as', 'A count with this name exists');
    }
    return _copyWith(
      relationCounts: [
        ..._relationCounts,
        RelationCount(relation, '${name}_count'),
      ],
    );
  }

  /// Returns the `withCount` values keyed by entity.
  ///
  /// Only rows that declared at least one count are present.
  Future<Map<T, Map<String, int>>> toCounts() async {
    if (_relationCounts.isEmpty) {
      throw StateError('toCounts() needs at least one withCount(...) call');
    }
    final plan = toQueryPlan();
    final result = await session.execute(plan.sql, parameters: plan.parameters);
    return {
      for (final row in result.rows)
        meta.fromRow(row): {
          for (final count in _relationCounts)
            count.property: row.getInt(count.alias),
        },
    };
  }

  /// Selects distinct base rows.
  ///
  /// Useful when a `hasMany` join would otherwise repeat the parent row.
  EntityQuery<T> distinct() => _withSpec(_spec.copyWith(distinct: true));

  /// Adds an `INNER`, `LEFT`, `RIGHT`, `FULL` or `CROSS` join.
  ///
  /// The `ON` condition is derived from [relation]'s keys. [on] adds extra join
  /// conditions, while [where] filters rows after the join.
  ///
  /// ```dart
  /// final posts = await Posts
  ///     .join(
  ///       Posts.author,
  ///       alias: 'author',
  ///       where: (author) => author.role.eq(Role.admin),
  ///     )
  ///     .toList();
  /// ```
  EntityQuery<T> join<R, F>(
    RelationRef<T, R, F> relation, {
    JoinType type = JoinType.inner,
    String? alias,
    Predicate Function(F fields)? on,
    Predicate Function(F fields)? where,
    bool withDeleted = false,
  }) {
    if (type == JoinType.cross && on != null) {
      throw ArgumentError('A CROSS JOIN does not accept an ON condition');
    }

    final joinAlias = alias ?? OrmNaming.table(relation.target.table);
    if (_spec.joins.any((join) => join.alias == joinAlias)) {
      throw ArgumentError.value(
        joinAlias,
        'alias',
        'A join with this alias already exists',
      );
    }

    final qualified = relation.aliasedFields(joinAlias);
    final conditions = <Predicate>[];
    if (type != JoinType.cross) {
      conditions.addAll(_relationPredicates(relation, joinAlias));
      if (!withDeleted) {
        final softDelete = relation.target.softDeleteColumn;
        if (softDelete != null) {
          conditions.add(
            nullPredicate(softDelete, isNull: true, qualifier: joinAlias),
          );
        }
      }
      if (on != null) conditions.add(on(qualified));
    }

    return _withSpec(
      _spec.copyWith(
        where: [..._spec.where, if (where != null) where(qualified)],
        joins: [
          ..._spec.joins,
          JoinSpec(
            relation: relation,
            target: relation.target,
            alias: joinAlias,
            type: type,
            on: conditions,
            fields: qualified,
          ),
        ],
      ),
    );
  }

  /// Returns the qualified field set for a join added with [join].
  F fields<R, F>(RelationRef<T, R, F> relation, {String? alias}) =>
      _findJoin(relation, alias).fields as F;

  /// Creates a projection that can select columns from the base entity and a
  /// joined relation.
  ///
  /// The join must be added first with [join].
  ProjectedQuery<T, B> projectWith<B, R, F>(
    B fields,
    RelationRef<T, R, F> relation, {
    String? alias,
    required List<Selection> Function(B base, F joined) selections,
  }) {
    final joined = _findJoin(relation, alias).fields as F;
    return ProjectedQuery<T, B>(this, fields, selections(fields, joined));
  }

  JoinSpec _findJoin<R, F>(RelationRef<T, R, F> relation, String? alias) {
    final targetAlias = alias ?? OrmNaming.table(relation.target.table);
    for (final join in _spec.joins) {
      if (join.alias == targetAlias &&
          identical(join.target, relation.target)) {
        return join;
      }
    }
    throw StateError(
      'No join on ${relation.target.table} with alias "$targetAlias". '
      'Call join(${relation.property}) first.',
    );
  }

  /// Builds the `ON` conditions for every key pair of [relation].
  ///
  /// Composite relations declare extra pairs with `localKeys` / `foreignKeys`;
  /// the pairs are combined with `AND`.
  List<Predicate> _relationPredicates(
    RelationRef<T, dynamic, dynamic> relation,
    String joinAlias,
  ) {
    final belongsTo = relation.kind == RelationKind.belongsTo;
    final baseKeys = belongsTo ? relation.foreignKeys : relation.localKeys;
    final targetKeys = belongsTo ? relation.localKeys : relation.foreignKeys;
    return [
      for (var i = 0; i < baseKeys.length; i++)
        columnEquals(
          meta.column(baseKeys[i]),
          relation.target.column(targetKeys[i]),
          leftQualifier: _spec.baseQualifier,
          rightQualifier: joinAlias,
        ),
    ];
  }

  /// Loads [relation] after the parent rows are fetched.
  ///
  /// Each include adds one batch query per relation, never one query per row.
  EntityQuery<T> include<R, F>(RelationRef<T, R, F> relation) =>
      _copyWith(includes: [..._includes, relation]);

  EntityQuery<T> _withSpec(QuerySpec<T> spec) => _copyWith(spec: spec);

  EntityQuery<T> _copyWith({
    QuerySpec<T>? spec,
    List<RelationRef<T, dynamic, dynamic>>? includes,
    List<RelationCount>? relationCounts,
  }) {
    final next = spec ?? _spec;
    return EntityQuery<T>(
      session,
      meta,
      where: next.where,
      orderBy: next.orderBy,
      limit: next.limit,
      offset: next.offset,
      forUpdate: next.forUpdate,
      skipLocked: next.skipLocked,
      withDeleted: next.withDeleted,
      includes: includes ?? _includes,
      alias: next.alias,
      joins: next.joins,
      distinct: next.distinct,
      distinctOn: next.distinctOn,
      ctes: next.ctes,
      setOperations: next.setOperations,
      output: next.output,
      relationCounts: relationCounts ?? _relationCounts,
      fieldsSetter: _fieldsSetter,
    );
  }

  /// Compiles this query without executing it.
  QueryPlan toQueryPlan({int? limitOverride}) {
    final builder = _spec.createBuilder();
    return QueryPlan(
      _selectSql(builder, limitOverride: limitOverride),
      List.unmodifiable(builder.parameters),
    );
  }

  /// Compiled SQL for this query.
  String toSql() => toQueryPlan().sql;

  /// Filters on `column IN (subquery)`.
  EntityQuery<T> whereInSubquery(
    Field<Object?> column,
    SubquerySource subquery,
  ) => where(InSubqueryPredicate(column.ref, subquery));

  /// Declares `WITH name AS (subquery)` in front of this query.
  ///
  /// The subquery must be a projected query, so the CTE exposes named columns.
  EntityQuery<T> withCte(String name, CteSource subquery) {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Must not be empty');
    }
    return _withSpec(
      _spec.copyWith(ctes: [..._spec.ctes, Cte(name, subquery)]),
    );
  }

  /// Combines this query with another using a set operator.
  ///
  /// Both queries must declare an explicit selection. The result keeps this
  /// query's mapping.
  EntityQuery<T> union(
    SubquerySource other, {
    SetOperator operator = SetOperator.union,
  }) => _withSpec(
    _spec.copyWith(
      setOperations: [..._spec.setOperations, SetOperation(operator, other)],
    ),
  );

  /// Starts a typed projection using the generated field set.
  ///
  /// Hand-written queries pass fields explicitly with [project].
  ProjectedQuery<T, F> select<F>(
    List<Selection> Function(F fields) selections,
  ) {
    final setter = _fieldsSetter;
    if (setter == null) {
      throw StateError(
        'select() needs a generated field set. Use project(fields, selections) '
        'for hand-written metadata.',
      );
    }
    dynamic captured;
    setter((fields) => captured = fields);
    final fields = captured as F;
    return ProjectedQuery<T, F>(this, fields, selections(fields));
  }

  /// Adds the join-table `INNER JOIN` used by a many-to-many relation.
  EntityQuery<T> joinThrough(ManyToManyMeta through, Set<Object?> values) {
    final targetMeta = meta;
    return _withSpec(
      _spec.copyWith(
        joins: [
          ..._spec.joins,
          JoinSpec.through(through: through, target: targetMeta),
        ],
      ),
    ).where(Field<Object?>(targetMeta.primaryKey).inList(values));
  }

  /// Projects the target columns plus the join key as `__through_*`.
  ProjectedQuery<T, F> projectThrough<F>(
    ManyToManyMeta through,
    EntityFields<dynamic>? fields,
  ) {
    final typed = fields;
    final selections = <Selection>[
      if (typed == null)
        for (final column in meta.columns)
          Field<Object?>(column).named(column.name)
      else
        for (final entry in typed.columnNames.entries)
          Field<Object?>(meta.column(entry.value)).named(entry.value),
      ColumnSelection(
        ColumnRef(through.sourceKey, qualifier: through.alias),
        '${through.prefix}${through.sourceKey}',
      ),
    ];
    return ProjectedQuery<T, F>(this, fields as F, selections);
  }

  /// Compiles the row query for `WITH name AS (...)`.
  @override
  String compileCte(SqlBuilder outer) =>
      _selectSql(_spec.createBuilder(embeddedIn: outer));

  /// Compiles this query as a subquery, without FOR UPDATE.
  ///
  /// Used by `whereExists`, `whereNotExists` and `whereInSubquery`. The
  /// subquery gets its own builder so it never inherits the outer default
  /// qualifier.
  @override
  String compileScalar([SqlBuilder? outer]) {
    if (_spec.forUpdate) {
      throw UnsupportedError('FOR UPDATE cannot be used inside a subquery');
    }
    if (_spec.ctes.isNotEmpty) {
      throw UnsupportedError('A CTE cannot be nested inside another subquery');
    }
    return _selectSql(_spec.createBuilder(embeddedIn: outer));
  }

  Future<List<T>> toList() async {
    final plan = toQueryPlan();
    final result = await session.execute(plan.sql, parameters: plan.parameters);
    final rows = [for (final row in result.rows) meta.fromRow(row)];
    return _applyIncludes(rows);
  }

  Future<T?> firstOrNull() async {
    final plan = toQueryPlan(limitOverride: 1);
    final result = await session.execute(plan.sql, parameters: plan.parameters);
    if (result.rows.isEmpty) return null;
    final rows = await _applyIncludes([meta.fromRow(result.rows.first)]);
    return rows.firstOrNull;
  }

  Future<List<T>> _applyIncludes(List<T> rows) async {
    var current = rows;
    for (final relation in _includes) {
      current = await relation.load(session, current);
    }
    return current;
  }

  /// Starts a projected query over this entity.
  ProjectedQuery<T, F> project<F>(
    F fields,
    List<Selection> Function(F fields) selections,
  ) => ProjectedQuery<T, F>(this, fields, selections(fields));

  Future<T> first() async {
    final value = await firstOrNull();
    if (value == null) {
      throw OrmNotFoundError('No ${meta.type} row matched the query');
    }
    return value;
  }

  /// Returns one offset-based page.
  ///
  /// This executes a COUNT query and a SELECT query.
  Future<Page<T>> paginate({int page = 1, int pageSize = 20}) async {
    if (page < 1) {
      throw ArgumentError.value(page, 'page', 'Must be >= 1');
    }
    if (pageSize < 1) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be >= 1');
    }

    final total = await count();
    final items = await limit(pageSize).offset((page - 1) * pageSize).toList();
    return Page(items: items, page: page, pageSize: pageSize, total: total);
  }

  /// Returns one keyset page ordered by [key].
  ///
  /// [keyOf] reads the key from an entity so the next cursor can be returned.
  ///
  /// Pass [keys] and a `List` [cursor] to page over a composite key. The cursor
  /// is compared lexicographically: later key columns only break ties on equal
  /// earlier columns.
  Future<CursorPage<T>> paginateAfter({
    Field<Object?>? key,
    List<Field<Object?>> keys = const [],
    required Object? Function(T item) keyOf,
    Object? cursor,
    int limit = 20,
    bool ascending = true,
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be >= 1');
    }

    final order = keys.isNotEmpty ? keys : [?key];
    if (order.isEmpty) {
      throw ArgumentError('paginateAfter needs a key or keys');
    }

    final predicates = <Predicate>[..._spec.where];
    if (cursor != null) {
      final cursorValues = cursor is List ? cursor : [cursor];
      if (cursorValues.length != order.length) {
        throw ArgumentError.value(
          cursor,
          'cursor',
          'Expected ${order.length} cursor values',
        );
      }
      predicates.add(
        order.length == 1
            ? (ascending
                  ? order.first.gt(cursorValues.first)
                  : order.first.lt(cursorValues.first))
            : _keysetPredicate(order, cursorValues, ascending: ascending),
      );
    }

    final query = _withSpec(
      _spec.copyWith(
        where: predicates,
        orderBy: [
          for (final field in order) ascending ? field.asc() : field.desc(),
        ],
        limit: limit + 1,
      ),
    );
    final rows = await query.toList();
    final hasMore = rows.length > limit;
    final items = hasMore ? rows.sublist(0, limit) : rows;
    return CursorPage(
      items: items,
      nextCursor: hasMore && items.isNotEmpty ? keyOf(items.last) : null,
      hasMore: hasMore,
    );
  }

  /// `(k1 > c1) OR (k1 = c1 AND k2 > c2) OR ...` for [keys] ascending, with `>`
  /// replaced by `<` when [ascending] is false.
  Predicate _keysetPredicate(
    List<Field<Object?>> keys,
    List<Object?> cursor, {
    required bool ascending,
  }) {
    final branches = <Predicate>[];
    for (var i = 0; i < keys.length; i++) {
      final conditions = <Predicate>[
        for (var j = 0; j < i; j++) keys[j].eq(cursor[j]),
        ascending ? keys[i].gt(cursor[i]) : keys[i].lt(cursor[i]),
      ];
      branches.add(andPredicate(conditions));
    }
    return orPredicate(branches);
  }

  Future<int> count() async {
    final builder = _spec.createBuilder();
    final distinct = !_swappable;
    final target = SelectCompiler.count(
      builder,
      _countKey(builder),
      distinct: distinct,
    );
    final sql = SelectCompiler.compile(
      builder,
      target: target,
      distinct: false,
      fromWhere: _spec.fromWhere(builder),
      ctes: _spec.ctes,
    );
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.rows.first.getInt('count');
  }

  String _countKey(SqlBuilder builder) =>
      '${builder.dialect.quoteIdentifier(_spec.baseQualifier)}'
      '.${builder.dialect.quoteIdentifier(meta.primaryKey.name)}';

  Future<bool> exists() async {
    final builder = _spec.createBuilder();
    final sql = SelectCompiler.compile(
      builder,
      target: '1 AS ${builder.dialect.quoteIdentifier('exists')}',
      distinct: false,
      fromWhere: _spec.fromWhere(builder),
      limit: 1,
      ctes: _spec.ctes,
    );
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.rows.isNotEmpty;
  }

  /// True when joining cannot multiply rows: no join, or every join is an
  /// inner `belongsTo` / `hasOne` join on a unique target column.
  bool get _swappable {
    if (!_spec.hasJoins) return true;
    for (final join in _spec.joins) {
      if (join.type != JoinType.inner) return false;
      final relation = join.relation;
      if (relation == null) return false;
      if (relation.kind == RelationKind.hasMany) return false;
      if (relation.kind == RelationKind.hasOne) continue;
      final uniqueTarget = relation.target.columns.any(
        (column) =>
            column.name == relation.localKey &&
            (column.primaryKey || column.unique),
      );
      if (!uniqueTarget) return false;
    }
    return true;
  }

  /// Applies the assignments and returns the number of affected rows.
  ///
  /// When [expectedVersion] is set the update is an optimistic-lock write: the
  /// version column is filtered with `WHERE version = expectedVersion` and
  /// refreshed only when the row still holds that version. A mismatch throws
  /// [OrmConflictError] instead of silently overwriting a newer row.
  Future<int> update(
    List<Assignment> assignments, {
    Object? expectedVersion,
  }) async {
    _rejectMutationsWithJoins('update');
    if (assignments.isEmpty) {
      throw ArgumentError.value(assignments, 'assignments', 'Cannot be empty');
    }
    if (_spec.where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to update every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = _spec.createBuilder();
    final versionColumn = meta.versionColumn;
    final lockVersion = expectedVersion != null;
    if (lockVersion) {
      if (versionColumn == null) {
        throw StateError(
          'expectedVersion requires a @Version column on ${meta.type}',
        );
      }
      if (assignments.any((a) => a.column.name == versionColumn.name)) {
        throw ArgumentError.value(
          assignments,
          'assignments',
          'Do not assign ${versionColumn.property} together with '
          'expectedVersion',
        );
      }
    }

    final sets = _updateAssignments(
      builder,
      assignments,
      versionOverride: lockVersion ? expectedVersion : null,
    );

    var where = _spec.compileWhere(builder);
    if (lockVersion) {
      final quoted = builder.column(versionColumn!);
      where = '($where) AND $quoted = ${builder.bind(expectedVersion)}';
    }
    final sql = 'UPDATE ${_spec.table()} SET $sets WHERE $where';
    final result = await session.execute(sql, parameters: builder.parameters);
    if (lockVersion && result.affectedRows == 0) {
      throw OrmConflictError(
        '${meta.type} row version $expectedVersion is stale or missing',
      );
    }
    return result.affectedRows;
  }

  /// Renders `col = $n, col = $n, ...` with the automatic timestamp and
  /// version handling applied.
  ///
  /// [versionOverride] turns the version bump into
  /// `version = override + 1`, used by optimistic-lock updates.
  String _updateAssignments(
    SqlBuilder builder,
    List<Assignment> assignments, {
    Object? versionOverride,
  }) {
    final sets = <String>[];
    final assigned = <String>{};

    for (final assignment in assignments) {
      final name = assignment.column.name;
      assigned.add(name);
      final expression = assignment.expression;
      if (expression != null) {
        sets.add(
          '${builder.column(assignment.column)} = '
          '${expression.compile(builder)}',
        );
        continue;
      }
      final column = meta.column(name);
      final value = builder.bindColumn(
        assignment.value,
        column: ColumnRef(name, meta: column),
      );
      sets.add('${builder.column(assignment.column)} = $value');
    }

    final updatedAt = meta.updatedAtColumn;
    if (updatedAt != null && !assigned.contains(updatedAt.name)) {
      sets.add(
        '${builder.column(updatedAt)} = ${builder.bind(DateTime.now().toUtc())}',
      );
    }

    final versionColumn = meta.versionColumn;
    if (versionColumn != null && !assigned.contains(versionColumn.name)) {
      final quoted = builder.column(versionColumn);
      sets.add(
        versionOverride == null
            ? '$quoted = $quoted + 1'
            : '$quoted = ${builder.bind(versionOverride)}::int + 1',
      );
    }
    return sets.join(', ');
  }

  /// Deletes matching rows and returns the number of affected rows.
  Future<int> delete() async {
    _rejectMutationsWithJoins('delete');
    if (_spec.where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to delete every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = _spec.createBuilder();
    final sql =
        'DELETE FROM ${_spec.table()} WHERE ${_spec.compileWhere(builder)}';
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.affectedRows;
  }

  /// Marks matching rows as soft-deleted and returns the number of rows.
  ///
  /// Requires a `@SoftDelete` column. The timestamp is set in the same
  /// statement, and every query hides those rows unless `withDeleted()` is
  /// used.
  Future<int> softDelete() async {
    _rejectMutationsWithJoins('softDelete');
    final column = meta.softDeleteColumn;
    if (column == null) {
      throw StateError('${meta.type} has no @SoftDelete column');
    }
    if (_spec.where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to soft-delete every ${meta.type} row. Add a where(...) '
        'clause.',
      );
    }

    final builder = _spec.createBuilder();
    final assignments = <Assignment>[
      Assignment(column, DateTime.now().toUtc()),
    ];
    final sql =
        'UPDATE ${_spec.table()} '
        'SET ${_updateAssignments(builder, assignments)} '
        'WHERE ${_spec.compileWhere(builder)}';
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.affectedRows;
  }

  /// Clears the soft-delete timestamp of matching rows.
  ///
  /// The query runs with soft-deleted rows included, so a normal `where` can
  /// select a row that was hidden by [softDelete].
  Future<int> restore() async {
    _rejectMutationsWithJoins('restore');
    final column = meta.softDeleteColumn;
    if (column == null) {
      throw StateError('${meta.type} has no @SoftDelete column');
    }
    if (_spec.where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to restore every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = _spec.createBuilder();
    final sets = _updateAssignments(builder, [
      Assignment(column, null),
    ]);
    final sql =
        'UPDATE ${_spec.table()} SET $sets '
        'WHERE ${_spec.compileWhere(builder, includeDeleted: true)}';
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.affectedRows;
  }

  /// Permanently deletes matching rows, including soft-deleted ones.
  Future<int> forceDelete() async {
    _rejectMutationsWithJoins('forceDelete');
    if (_spec.where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to delete every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = _spec.createBuilder();
    final sql =
        'DELETE FROM ${_spec.table()} '
        'WHERE ${_spec.compileWhere(builder, includeDeleted: true)}';
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.affectedRows;
  }

  String _selectSql(SqlBuilder builder, {int? limitOverride}) {
    if (_spec.forUpdate && _spec.hasJoins) {
      throw UnsupportedError('FOR UPDATE cannot be combined with joins');
    }
    if (_spec.forUpdate && _spec.setOperations.isNotEmpty) {
      throw UnsupportedError(
        'FOR UPDATE cannot be combined with UNION/INTERSECT/EXCEPT',
      );
    }
    if (_spec.distinct && _spec.distinctOn.isNotEmpty) {
      throw StateError('distinct() and distinctOn() cannot be combined');
    }

    return SelectCompiler.compile(
      builder,
      target: _targetSql(builder),
      distinct: _spec.distinct,
      distinctOn: _spec.distinctOn.isEmpty
          ? null
          : SelectCompiler.columns(builder, _spec.distinctOn),
      fromWhere: _spec.fromWhere(builder),
      orderBy: [for (final order in _spec.orderBy) order.compile(builder)],
      limit: limitOverride ?? _spec.limit,
      offset: _spec.offset,
      forUpdate: _spec.forUpdate,
      skipLocked: _spec.skipLocked,
      ctes: _spec.ctes,
      setOperations: _spec.setOperations,
    );
  }

  String _targetSql(SqlBuilder builder) {
    final output = _spec.output;
    if (output != null) return output.compile(builder);
    final base = _spec.qualifiesBase ? _spec.baseStar(builder) : '*';
    if (_relationCounts.isEmpty) return base;
    final counts = [
      for (final count in _relationCounts)
        '${count.compile(builder)} '
            'AS ${builder.dialect.quoteIdentifier(count.alias)}',
    ];
    return [base, ...counts].join(', ');
  }

  void _rejectMutationsWithJoins(String operation) {
    if (!_spec.hasJoins && _spec.alias == null) return;
    throw UnsupportedError(
      '$operation() cannot be combined with joins or a base table alias. '
      'Filter the base rows first and run the mutation on a plain query.',
    );
  }
}

/// A query that returns selected columns and aggregates.
final class ProjectedQuery<T, F> implements SubquerySource, CteSource {
  ProjectedQuery(
    this._source,
    this.fields,
    this._selections, {
    List<ColumnRef> groupBy = const [],
    List<Predicate> having = const [],
    List<SelectionOrder> orderBy = const [],
    List<OrderBy> orderByFields = const [],
    List<String Function(SqlBuilder)> groupByExpressions = const [],
    int? limit,
    int? offset,
  }) : _groupBy = groupBy,
       _groupByExpressions = groupByExpressions,
       _having = having,
       _orderBy = orderBy,
       _orderByFields = orderByFields,
       _limit = limit,
       _offset = offset;

  final EntityQuery<T> _source;
  final F fields;
  final List<Selection> _selections;
  final List<ColumnRef> _groupBy;
  final List<Predicate> _having;
  final List<SelectionOrder> _orderBy;
  final List<OrderBy> _orderByFields;

  /// Grouping expressions rendered with the statement's builder.
  final List<String Function(SqlBuilder)> _groupByExpressions;
  final int? _limit;
  final int? _offset;

  QuerySpec<T> get _spec => _source._spec;

  ProjectedQuery<T, F> groupBy(List<Field<Object?>> Function(F fields) group) {
    return _copyWith(
      groupBy: [..._groupBy, ...group(fields).map((field) => field.ref)],
    );
  }

  /// Groups by expressions such as `f.createdAt.cast(ColumnType.date)`.
  ProjectedQuery<T, F> groupByExpressions(
    List<Expression<Object?>> Function(F fields) group,
  ) {
    return _copyWith(
      groupByExpressions: [
        ..._groupByExpressions,
        ...group(fields).map((expression) => expression.compile),
      ],
    );
  }

  ProjectedQuery<T, F> having(Predicate Function(F fields) predicate) {
    return _copyWith(having: [..._having, predicate(fields)]);
  }

  ProjectedQuery<T, F> orderBy(SelectionOrder Function(F fields) order) {
    return _copyWith(orderBy: [..._orderBy, order(fields)]);
  }

  /// Orders by columns or expressions, for example `f.createdAt.asc()`.
  ProjectedQuery<T, F> orderByField(OrderBy order) {
    return _copyWith(orderByFields: [..._orderByFields, order]);
  }

  ProjectedQuery<T, F> limit(int count) => _copyWith(limit: count);

  ProjectedQuery<T, F> offset(int count) => _copyWith(offset: count);

  /// Compiles this projected query without executing it.
  QueryPlan toQueryPlan({int? limitOverride}) {
    final builder = _spec.createBuilder();
    return QueryPlan(
      _sql(builder, limitOverride: limitOverride),
      List.unmodifiable(builder.parameters),
    );
  }

  /// Compiled SQL for this projected query.
  String toSql() => toQueryPlan().sql;

  /// Compiles the query used by `WITH name AS (...)`.
  @override
  String compileCte(SqlBuilder outer) =>
      _sql(_spec.createBuilder(embeddedIn: outer));

  @override
  String compileScalar([SqlBuilder? outer]) {
    if (_spec.forUpdate) {
      throw UnsupportedError('FOR UPDATE cannot be used inside a subquery');
    }
    if (_spec.ctes.isNotEmpty) {
      throw UnsupportedError('A CTE cannot be nested inside another subquery');
    }
    return _sql(_spec.createBuilder(embeddedIn: outer));
  }

  Future<List<DbRow>> toList() async {
    final plan = toQueryPlan();
    final result = await _source.session.execute(
      plan.sql,
      parameters: plan.parameters,
    );
    return result.rows;
  }

  Future<DbRow?> firstOrNull() async {
    final plan = toQueryPlan(limitOverride: 1);
    final result = await _source.session.execute(
      plan.sql,
      parameters: plan.parameters,
    );
    if (result.rows.isEmpty) return null;
    return result.rows.first;
  }

  /// Maps every row to [R], for example a generated projection class.
  Future<List<R>> toTypedList<R>(RowMapper<R> mapper) async {
    final rows = await toList();
    return [for (final row in rows) mapper.fromRow(row)];
  }

  /// Maps the first row to [R], or returns `null`.
  Future<R?> firstTypedOrNull<R>(RowMapper<R> mapper) async {
    final row = await firstOrNull();
    return row == null ? null : mapper.fromRow(row);
  }

  ProjectedQuery<T, F> _copyWith({
    List<ColumnRef>? groupBy,
    List<Predicate>? having,
    List<SelectionOrder>? orderBy,
    List<OrderBy>? orderByFields,
    List<String Function(SqlBuilder)>? groupByExpressions,
    int? limit,
    int? offset,
  }) {
    return ProjectedQuery<T, F>(
      _source,
      fields,
      _selections,
      groupBy: groupBy ?? _groupBy,
      having: having ?? _having,
      orderBy: orderBy ?? _orderBy,
      orderByFields: orderByFields ?? _orderByFields,
      groupByExpressions:
          groupByExpressions ?? _groupByExpressions,
      limit: limit ?? _limit,
      offset: offset ?? _offset,
    );
  }

  String _sql(SqlBuilder builder, {int? limitOverride}) {
    if (_selections.isEmpty) {
      throw ArgumentError.value(
        _selections,
        'selections',
        'At least one selection is required',
      );
    }
    final addingAggregate =
        _groupBy.isNotEmpty ||
        _having.isNotEmpty ||
        _selections.any((selection) => selection is AggregateSelection);
    if (_spec.forUpdate && (_spec.hasJoins || addingAggregate)) {
      throw UnsupportedError(
        'FOR UPDATE cannot be combined with joins, aggregates or GROUP BY',
      );
    }

    return SelectCompiler.compile(
      builder,
      target: SelectCompiler.selections(builder, _selections),
      distinct: _spec.distinct,
      fromWhere: _spec.fromWhere(builder),
      groupBy: _groupBy.isEmpty && _groupByExpressions.isEmpty
          ? null
          : [
              SelectCompiler.columns(builder, _groupBy),
              for (final expression in _groupByExpressions) expression(builder),
            ].where((part) => part.isNotEmpty).join(', '),
      having: _having.isEmpty
          ? null
          : SelectCompiler.predicates(builder, _having),
      orderBy: [
        for (final order in _spec.orderBy) order.compile(builder),
        for (final order in _orderBy) order.compile(builder),
        for (final order in _orderByFields) order.compile(builder),
      ],
      limit: limitOverride ?? _limit ?? _spec.limit,
      offset: _offset ?? _spec.offset,
      forUpdate: _spec.forUpdate,
      skipLocked: _spec.skipLocked,
      ctes: _spec.ctes,
      setOperations: _spec.setOperations,
    );
  }
}

/// One set operation chained after a query.
final class SetOperation {
  const SetOperation(this.operator, this.query);

  final SetOperator operator;
  final SubquerySource query;
}
