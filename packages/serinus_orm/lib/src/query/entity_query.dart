import '../dialect/dialect_registry.dart';
import '../dialect/sql_dialect.dart';
import '../metadata/metadata.dart';
import '../runtime/errors.dart';
import '../runtime/orm_session.dart';
import 'column_ref.dart';
import 'field.dart';
import 'page.dart';
import 'predicate.dart';
import 'query_plan.dart';
import 'relation.dart';
import 'selection.dart';
import 'sql_builder.dart';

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
  });

  final RelationRef<dynamic, dynamic, dynamic> relation;
  final EntityMeta<dynamic> target;
  final String alias;
  final JoinType type;
  final List<Predicate> on;

  /// Qualified typed fields for [target].
  final dynamic fields;
}

/// A lazy query over one entity table.
final class EntityQuery<T> {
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
  }) : _where = where,
       _orderBy = orderBy,
       _limit = limit,
       _offset = offset,
       _forUpdate = forUpdate,
       _skipLocked = skipLocked,
       _withDeleted = withDeleted,
       _includes = includes,
       _alias = alias,
       _joins = joins,
       _distinct = distinct;

  final OrmSession session;
  final EntityMeta<T> meta;

  final List<Predicate> _where;
  final List<OrderBy> _orderBy;
  final int? _limit;
  final int? _offset;
  final bool _forUpdate;
  final bool _skipLocked;
  final bool _withDeleted;
  final List<RelationRef<T, dynamic, dynamic>> _includes;

  /// Optional alias for the base table.
  final String? _alias;
  final List<JoinSpec> _joins;
  final bool _distinct;

  EntityQuery<T> where(Predicate predicate) =>
      _copyWith(where: [..._where, predicate]);

  EntityQuery<T> orderBy(OrderBy order) =>
      _copyWith(orderBy: [..._orderBy, order]);

  EntityQuery<T> limit(int count) => _copyWith(limit: count);

  EntityQuery<T> offset(int count) => _copyWith(offset: count);

  EntityQuery<T> forUpdate({bool skipLocked = false}) =>
      _copyWith(forUpdate: true, skipLocked: skipLocked);

  /// Includes rows marked as soft-deleted.
  EntityQuery<T> withDeleted() => _copyWith(withDeleted: true);

  /// Aliases the base table, for example `FROM "posts" AS "p"`.
  EntityQuery<T> alias(String alias) {
    if (alias.isEmpty) {
      throw ArgumentError.value(alias, 'alias', 'Must not be empty');
    }
    return _copyWith(alias: alias);
  }

  /// Selects distinct base rows.
  ///
  /// Useful when a `hasMany` join would otherwise repeat the parent row.
  EntityQuery<T> distinct() => _copyWith(distinct: true);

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
    if (_joins.any((join) => join.alias == joinAlias)) {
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
        for (final column in relation.target.columns) {
          if (!column.softDelete) continue;
          conditions.add(
            nullPredicate(column, isNull: true, qualifier: joinAlias),
          );
        }
      }
      if (on != null) conditions.add(on(qualified));
    }

    final extraWhere = <Predicate>[
      ..._where,
      if (where != null) where(qualified),
    ];

    return _copyWith(
      where: extraWhere,
      joins: [
        ..._joins,
        JoinSpec(
          relation: relation,
          target: relation.target,
          alias: joinAlias,
          type: type,
          on: conditions,
          fields: qualified,
        ),
      ],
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
    for (final join in _joins) {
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

  List<Predicate> _relationPredicates(
    RelationRef<T, dynamic, dynamic> relation,
    String joinAlias,
  ) {
    final baseAlias = _baseQualifier;
    late final ColumnMeta left;
    late final ColumnMeta right;
    if (relation.kind == RelationKind.belongsTo) {
      left = meta.column(relation.foreignKey);
      right = relation.target.column(relation.localKey);
    } else {
      left = meta.column(relation.localKey);
      right = relation.target.column(relation.foreignKey);
    }
    return [
      columnEquals(
        left,
        right,
        leftQualifier: baseAlias,
        rightQualifier: joinAlias,
      ),
    ];
  }

  /// Loads [relation] after the parent rows are fetched.
  ///
  /// Each include adds one batch query per relation, never one query per row.
  EntityQuery<T> include<R, F>(RelationRef<T, R, F> relation) =>
      _copyWith(includes: [..._includes, relation]);

  EntityQuery<T> _copyWith({
    List<Predicate>? where,
    List<OrderBy>? orderBy,
    int? limit,
    int? offset,
    bool? forUpdate,
    bool? skipLocked,
    bool? withDeleted,
    List<RelationRef<T, dynamic, dynamic>>? includes,
    String? alias,
    List<JoinSpec>? joins,
    bool? distinct,
  }) {
    return EntityQuery<T>(
      session,
      meta,
      where: where ?? _where,
      orderBy: orderBy ?? _orderBy,
      limit: limit ?? _limit,
      offset: offset ?? _offset,
      forUpdate: forUpdate ?? _forUpdate,
      skipLocked: skipLocked ?? _skipLocked,
      withDeleted: withDeleted ?? _withDeleted,
      includes: includes ?? _includes,
      alias: alias ?? _alias,
      joins: joins ?? _joins,
      distinct: distinct ?? _distinct,
    );
  }

  /// Compiles this query without executing it.
  QueryPlan toQueryPlan({int? limitOverride}) {
    final builder = SqlBuilder(
      dialect: _dialect,
      defaultQualifier: _baseFieldQualifier,
    );
    return QueryPlan(
      _selectSql(builder, limitOverride: limitOverride),
      List.unmodifiable(builder.parameters),
    );
  }

  /// Compiled SQL for this query.
  String toSql() => toQueryPlan().sql;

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
  Future<CursorPage<T>> paginateAfter({
    required Field<Object?> key,
    required Object? Function(T item) keyOf,
    Object? cursor,
    int limit = 20,
    bool ascending = true,
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be >= 1');
    }

    final predicates = <Predicate>[..._where];
    if (cursor != null) {
      predicates.add(ascending ? key.gt(cursor) : key.lt(cursor));
    }

    final query = EntityQuery<T>(
      session,
      meta,
      where: predicates,
      orderBy: [ascending ? key.asc() : key.desc()],
      limit: limit + 1,
      forUpdate: _forUpdate,
      skipLocked: _skipLocked,
      withDeleted: _withDeleted,
      includes: _includes,
      alias: _alias,
      joins: _joins,
      distinct: _distinct,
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

  Future<int> count() async {
    final builder = SqlBuilder(
      dialect: _dialect,
      defaultQualifier: _baseFieldQualifier,
    );
    final dialect = builder.dialect;
    final buffer = StringBuffer('SELECT ');
    if (_swappable) {
      // A join does not change the number of base rows when it is a
      // primary-key lookup, so COUNT(*) is enough.
      buffer.write('COUNT(*)');
    } else {
      buffer.write(
        'COUNT(DISTINCT ${_baseQualifierSql(dialect)}'
        '.${dialect.quoteIdentifier(meta.primaryKey.name)})',
      );
    }
    buffer
      ..write(' AS "count" FROM ')
      ..write(_fromTable(dialect))
      ..write(_joinClause(builder));
    final where = _compileWhere(builder);
    if (where != null) buffer.write(' WHERE $where');

    final result = await session.execute(
      buffer.toString(),
      parameters: builder.parameters,
    );
    return result.rows.first.getInt('count');
  }

  Future<bool> exists() async {
    final builder = SqlBuilder(
      dialect: _dialect,
      defaultQualifier: _baseFieldQualifier,
    );
    final buffer = StringBuffer('SELECT 1 AS "exists" FROM ')
      ..write(_fromTable(builder.dialect))
      ..write(_joinClause(builder));
    final where = _compileWhere(builder);
    if (where != null) buffer.write(' WHERE $where');
    buffer.write(builder.dialect.limitOffset(limit: 1));

    final result = await session.execute(
      buffer.toString(),
      parameters: builder.parameters,
    );
    return result.rows.isNotEmpty;
  }

  /// True when joining cannot multiply rows: no join, or every join is an
  /// inner `belongsTo` / `hasOne` join on a unique target column.
  bool get _swappable {
    if (_joins.isEmpty) return true;
    for (final join in _joins) {
      if (join.type != JoinType.inner) return false;
      final relation = join.relation;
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
  /// `updated_at` is refreshed automatically and `version` is incremented for
  /// entities that declare those columns.
  Future<int> update(List<Assignment> assignments) async {
    _rejectMutationsWithJoins('update');
    if (assignments.isEmpty) {
      throw ArgumentError.value(assignments, 'assignments', 'Cannot be empty');
    }
    if (_where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to update every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = SqlBuilder(
      dialect: _dialect,
      defaultQualifier: _baseFieldQualifier,
    );
    final sets = <String>[];
    final assigned = <String>{};
    final dialect = builder.dialect;

    for (final assignment in assignments) {
      final name = assignment.column.name;
      assigned.add(name);
      final expression = assignment.expression;
      if (expression != null) {
        sets.add(
          '${dialect.quoteColumn(name)} = ${expression.compile(builder)}',
        );
        continue;
      }
      final value = ValueCodecs.forDialect(
        session.dialect,
      ).encode(meta.column(name), assignment.value);
      sets.add('${dialect.quoteColumn(name)} = ${builder.bind(value)}');
    }

    for (final column in meta.columns) {
      if (!column.updatedAt || assigned.contains(column.name)) continue;
      sets.add(
        '${dialect.quoteColumn(column.name)} = '
        '${builder.bind(DateTime.now().toUtc())}',
      );
    }

    final versionColumn = meta.versionColumn;
    if (versionColumn != null && !assigned.contains(versionColumn.name)) {
      sets.add(
        '${dialect.quoteColumn(versionColumn.name)} = '
        '${dialect.quoteColumn(versionColumn.name)} + 1',
      );
    }

    final where = _compileWhere(builder);
    final sql = 'UPDATE ${_table()} SET ${sets.join(', ')} WHERE $where';
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.affectedRows;
  }

  /// Deletes matching rows and returns the number of affected rows.
  Future<int> delete() async {
    _rejectMutationsWithJoins('delete');
    if (_where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to delete every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = SqlBuilder(
      dialect: _dialect,
      defaultQualifier: _baseFieldQualifier,
    );
    final where = _compileWhere(builder);
    final sql = 'DELETE FROM ${_table()} WHERE $where';
    final result = await session.execute(sql, parameters: builder.parameters);
    return result.affectedRows;
  }

  String _selectSql(SqlBuilder builder, {int? limitOverride}) {
    if (_forUpdate && _joins.isNotEmpty) {
      throw UnsupportedError('FOR UPDATE cannot be combined with joins');
    }

    final dialect = builder.dialect;
    final buffer = StringBuffer('SELECT ');
    if (_distinct) buffer.write('DISTINCT ');
    if (_joins.isEmpty && _alias == null) {
      buffer.write('*');
    } else {
      buffer.write(_baseStar(dialect));
    }
    buffer
      ..write(' FROM ')
      ..write(_fromTable(dialect))
      ..write(_joinClause(builder));
    final where = _compileWhere(builder);
    if (where != null) buffer.write(' WHERE $where');

    if (_orderBy.isNotEmpty) {
      buffer.write(
        ' ORDER BY ${_orderBy.map((order) => order.compile(builder)).join(', ')}',
      );
    }

    final limit = limitOverride ?? _limit;
    buffer.write(dialect.limitOffset(limit: limit, offset: _offset));

    if (_forUpdate) {
      buffer.write(dialect.forUpdate(skipLocked: _skipLocked));
    }

    return buffer.toString();
  }

  String? _compileWhere(SqlBuilder builder) {
    final predicates = <Predicate>[..._where];
    if (!_withDeleted) {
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

  String get _baseQualifier => _alias ?? OrmNaming.table(meta.table);

  SqlDialect get _dialect => dialectFor(session.dialect);

  String _baseQualifierSql([SqlDialect? dialect]) =>
      (dialect ?? _dialect).quoteIdentifier(_baseQualifier);

  String _baseStar([SqlDialect? dialect]) => '${_baseQualifierSql(dialect)}.*';

  /// The qualifier applied to unqualified base fields.
  ///
  /// Plain queries leave columns bare. Joined or aliased queries qualify them
  /// so the base table stays unambiguous.
  String? get _baseFieldQualifier {
    if (_joins.isEmpty && _alias == null) return null;
    return _baseQualifier;
  }

  String _joinClause(SqlBuilder builder) {
    final buffer = StringBuffer();
    for (final join in _joins) {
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

  void _rejectMutationsWithJoins(String operation) {
    if (_joins.isEmpty && _alias == null) return;
    throw UnsupportedError(
      '$operation() cannot be combined with joins or a base table alias. '
      'Filter the base rows first and run the mutation on a plain query.',
    );
  }

  String _table() => _dialect.quoteTable(meta.table, schema: meta.schema);

  String _fromTable([SqlDialect? dialect]) {
    final target = dialect ?? _dialect;
    final table = target.quoteTable(meta.table, schema: meta.schema);
    if (_alias == null) return table;
    return '$table AS ${target.quoteIdentifier(_alias)}';
  }
}

/// A query that returns selected columns and aggregates.
final class ProjectedQuery<T, F> {
  ProjectedQuery(
    this._source,
    this.fields,
    this._selections, {
    List<ColumnRef> groupBy = const [],
    List<Predicate> having = const [],
    List<SelectionOrder> orderBy = const [],
    int? limit,
    int? offset,
  }) : _groupBy = groupBy,
       _having = having,
       _orderBy = orderBy,
       _limit = limit,
       _offset = offset;

  final EntityQuery<T> _source;
  final F fields;
  final List<Selection> _selections;
  final List<ColumnRef> _groupBy;
  final List<Predicate> _having;
  final List<SelectionOrder> _orderBy;
  final int? _limit;
  final int? _offset;

  ProjectedQuery<T, F> groupBy(List<Field<Object?>> Function(F fields) group) {
    return _copyWith(
      groupBy: [..._groupBy, ...group(fields).map((field) => field.ref)],
    );
  }

  ProjectedQuery<T, F> having(Predicate Function(F fields) predicate) {
    return _copyWith(having: [..._having, predicate(fields)]);
  }

  ProjectedQuery<T, F> orderBy(SelectionOrder Function(F fields) order) {
    return _copyWith(orderBy: [..._orderBy, order(fields)]);
  }

  ProjectedQuery<T, F> limit(int count) => _copyWith(limit: count);

  ProjectedQuery<T, F> offset(int count) => _copyWith(offset: count);

  /// Compiles this projected query without executing it.
  QueryPlan toQueryPlan({int? limitOverride}) {
    final builder = SqlBuilder(
      dialect: _source._dialect,
      defaultQualifier: _source._baseFieldQualifier,
    );
    return QueryPlan(
      _sql(builder, limitOverride: limitOverride),
      List.unmodifiable(builder.parameters),
    );
  }

  /// Compiled SQL for this projected query.
  String toSql() => toQueryPlan().sql;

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

  ProjectedQuery<T, F> _copyWith({
    List<ColumnRef>? groupBy,
    List<Predicate>? having,
    List<SelectionOrder>? orderBy,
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
    if (_source._forUpdate &&
        (_source._joins.isNotEmpty ||
            _groupBy.isNotEmpty ||
            _selections.any((selection) => selection is AggregateSelection))) {
      throw UnsupportedError(
        'FOR UPDATE cannot be combined with joins, aggregates or GROUP BY',
      );
    }

    final dialect = builder.dialect;
    final buffer = StringBuffer('SELECT ');
    if (_source._distinct) buffer.write('DISTINCT ');
    buffer
      ..write(
        _selections.map((selection) => selection.compile(builder)).join(', '),
      )
      ..write(' FROM ')
      ..write(_source._fromTable(dialect))
      ..write(_source._joinClause(builder));

    final where = _source._compileWhere(builder);
    if (where != null) buffer.write(' WHERE $where');

    if (_groupBy.isNotEmpty) {
      buffer.write(
        ' GROUP BY '
        '${_groupBy.map((ref) => ref.sql(builder)).join(', ')}',
      );
    }

    if (_having.isNotEmpty) {
      buffer.write(
        ' HAVING ${_having.map((predicate) => predicate.compile(builder)).join(' AND ')}',
      );
    }

    final orders = [
      ..._source._orderBy.map((order) => order.compile(builder)),
      ..._orderBy.map((order) => order.compile()),
    ];
    if (orders.isNotEmpty) {
      buffer.write(' ORDER BY ${orders.join(', ')}');
    }

    final limit = limitOverride ?? _limit ?? _source._limit;
    buffer.write(
      dialect.limitOffset(limit: limit, offset: _offset ?? _source._offset),
    );

    if (_source._forUpdate) {
      buffer.write(dialect.forUpdate(skipLocked: _source._skipLocked));
    }

    return buffer.toString();
  }
}
