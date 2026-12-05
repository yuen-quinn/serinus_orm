import '../metadata/metadata.dart';
import '../runtime/errors.dart';
import '../runtime/orm_session.dart';
import 'field.dart';
import 'page.dart';
import 'predicate.dart';
import 'relation.dart';
import 'selection.dart';
import 'sql_builder.dart';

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
  })  : _where = where,
        _orderBy = orderBy,
        _limit = limit,
        _offset = offset,
        _forUpdate = forUpdate,
        _skipLocked = skipLocked,
        _withDeleted = withDeleted,
        _includes = includes;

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

  EntityQuery<T> where(Predicate predicate) => _copyWith(
        where: [..._where, predicate],
      );

  EntityQuery<T> orderBy(OrderBy order) => _copyWith(
        orderBy: [..._orderBy, order],
      );

  EntityQuery<T> limit(int count) => _copyWith(limit: count);

  EntityQuery<T> offset(int count) => _copyWith(offset: count);

  EntityQuery<T> forUpdate({bool skipLocked = false}) => _copyWith(
        forUpdate: true,
        skipLocked: skipLocked,
      );

  /// Includes rows marked as soft-deleted.
  EntityQuery<T> withDeleted() => _copyWith(withDeleted: true);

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
    );
  }

  Future<List<T>> toList() async {
    final builder = SqlBuilder();
    final sql = _selectSql(builder);
    final result = await session.execute(sql, parameters: builder.parameters);
    final rows = [for (final row in result.rows) meta.fromRow(row)];
    return _applyIncludes(rows);
  }

  Future<T?> firstOrNull() async {
    final builder = SqlBuilder();
    final sql = _selectSql(builder, limitOverride: 1);
    final result = await session.execute(sql, parameters: builder.parameters);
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
  ) =>
      ProjectedQuery<T, F>(this, fields, selections(fields));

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
    final items = await limit(pageSize)
        .offset((page - 1) * pageSize)
        .toList();
    return Page(
      items: items,
      page: page,
      pageSize: pageSize,
      total: total,
    );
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
    final builder = SqlBuilder();
    final where = _compileWhere(builder);
    final buffer = StringBuffer('SELECT COUNT(*) AS "count" FROM ')
      ..write(_table());
    if (where != null) buffer.write(' WHERE $where');

    final result = await session.execute(
      buffer.toString(),
      parameters: builder.parameters,
    );
    return result.rows.first.getInt('count');
  }

  Future<bool> exists() async {
    final builder = SqlBuilder();
    final where = _compileWhere(builder);
    final buffer = StringBuffer('SELECT 1 AS "exists" FROM ')..write(_table());
    if (where != null) buffer.write(' WHERE $where');
    buffer.write(' LIMIT 1');

    final result = await session.execute(
      buffer.toString(),
      parameters: builder.parameters,
    );
    return result.rows.isNotEmpty;
  }

  /// Applies the assignments and returns the number of affected rows.
  ///
  /// `updated_at` is refreshed automatically and `version` is incremented for
  /// entities that declare those columns.
  Future<int> update(List<Assignment> assignments) async {
    if (assignments.isEmpty) {
      throw ArgumentError.value(assignments, 'assignments', 'Cannot be empty');
    }
    if (_where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to update every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = SqlBuilder();
    final sets = <String>[];
    final assigned = <String>{};

    for (final assignment in assignments) {
      final name = assignment.column.name;
      assigned.add(name);
      final expression = assignment.expression;
      if (expression != null) {
        sets.add('${quoteColumn(name)} = ${expression.compile(builder)}');
        continue;
      }
      final value = encodeColumnValue(meta.column(name), assignment.value);
      sets.add('${quoteColumn(name)} = ${builder.bind(value)}');
    }

    for (final column in meta.columns) {
      if (!column.updatedAt || assigned.contains(column.name)) continue;
      sets.add(
        '${quoteColumn(column.name)} = '
        '${builder.bind(DateTime.now().toUtc())}',
      );
    }

    final versionColumns = meta.columns
        .where((column) => column.version)
        .toList(growable: false);
    final versionColumn =
        versionColumns.isEmpty ? null : versionColumns.first;
    if (versionColumn != null && !assigned.contains(versionColumn.name)) {
      sets.add(
        '${quoteColumn(versionColumn.name)} = '
        '${quoteColumn(versionColumn.name)} + 1',
      );
    }

    final where = _compileWhere(builder);
    final sql = 'UPDATE ${_table()} SET ${sets.join(', ')} WHERE $where';
    final result = await session.execute(
      sql,
      parameters: builder.parameters,
    );
    return result.affectedRows;
  }

  /// Deletes matching rows and returns the number of affected rows.
  Future<int> delete() async {
    if (_where.isEmpty) {
      throw OrmUnsafeMutationError(
        'Refusing to delete every ${meta.type} row. Add a where(...) clause.',
      );
    }

    final builder = SqlBuilder();
    final where = _compileWhere(builder);
    final sql = 'DELETE FROM ${_table()} WHERE $where';
    final result = await session.execute(
      sql,
      parameters: builder.parameters,
    );
    return result.affectedRows;
  }

  String _selectSql(SqlBuilder builder, {int? limitOverride}) {
    final where = _compileWhere(builder);
    final buffer = StringBuffer('SELECT * FROM ${_table()}');
    if (where != null) buffer.write(' WHERE $where');

    if (_orderBy.isNotEmpty) {
      buffer.write(
        ' ORDER BY ${_orderBy.map((order) => order.compile()).join(', ')}',
      );
    }

    final limit = limitOverride ?? _limit;
    if (limit != null) buffer.write(' LIMIT $limit');
    if (_offset != null) buffer.write(' OFFSET $_offset');

    if (_forUpdate) {
      buffer.write(' FOR UPDATE');
      if (_skipLocked) buffer.write(' SKIP LOCKED');
    }

    return buffer.toString();
  }

  String? _compileWhere(SqlBuilder builder) {
    final predicates = <Predicate>[..._where];
    if (!_withDeleted) {
      final softDeleteColumns = meta.columns
          .where((column) => column.softDelete)
          .toList(growable: false);
      if (softDeleteColumns.isNotEmpty) {
        predicates.add(nullPredicate(softDeleteColumns.first, isNull: true));
      }
    }

    if (predicates.isEmpty) return null;
    return predicates.map((predicate) => predicate.compile(builder)).join(
          ' AND ',
        );
  }

  String _table() => quoteTable(meta.table, schema: meta.schema);
}


/// A query that returns selected columns and aggregates.
final class ProjectedQuery<T, F> {
  ProjectedQuery(
    this._source,
    this.fields,
    this._selections, {
    List<ColumnMeta> groupBy = const [],
    List<Predicate> having = const [],
    List<SelectionOrder> orderBy = const [],
    int? limit,
    int? offset,
  })  : _groupBy = groupBy,
        _having = having,
        _orderBy = orderBy,
        _limit = limit,
        _offset = offset;

  final EntityQuery<T> _source;
  final F fields;
  final List<Selection> _selections;
  final List<ColumnMeta> _groupBy;
  final List<Predicate> _having;
  final List<SelectionOrder> _orderBy;
  final int? _limit;
  final int? _offset;

  ProjectedQuery<T, F> groupBy(
    List<Field<Object?>> Function(F fields) group,
  ) {
    return _copyWith(
      groupBy: [
        ..._groupBy,
        ...group(fields).map((field) => field.column),
      ],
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

  Future<List<DbRow>> toList() async {
    final builder = SqlBuilder();
    final sql = _sql(builder);
    final result = await _source.session.execute(
      sql,
      parameters: builder.parameters,
    );
    return result.rows;
  }

  Future<DbRow?> firstOrNull() async {
    final builder = SqlBuilder();
    final sql = _sql(builder, limitOverride: 1);
    final result = await _source.session.execute(
      sql,
      parameters: builder.parameters,
    );
    if (result.rows.isEmpty) return null;
    return result.rows.first;
  }

  ProjectedQuery<T, F> _copyWith({
    List<ColumnMeta>? groupBy,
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
        (_groupBy.isNotEmpty ||
            _selections.any((selection) => selection is AggregateSelection))) {
      throw UnsupportedError(
        'FOR UPDATE cannot be combined with aggregates or GROUP BY',
      );
    }

    final buffer = StringBuffer('SELECT ')
      ..write(
        _selections.map((selection) => selection.compile(builder)).join(', '),
      )
      ..write(' FROM ${_source._table()}');

    final where = _source._compileWhere(builder);
    if (where != null) buffer.write(' WHERE $where');

    if (_groupBy.isNotEmpty) {
      buffer.write(
        ' GROUP BY '
        '${_groupBy.map((column) => quoteColumn(column.name)).join(', ')}',
      );
    }

    if (_having.isNotEmpty) {
      buffer.write(
        ' HAVING ${_having.map((predicate) => predicate.compile(builder)).join(' AND ')}',
      );
    }

    final orders = [
      ..._source._orderBy.map((order) => order.compile()),
      ..._orderBy.map((order) => order.compile()),
    ];
    if (orders.isNotEmpty) {
      buffer.write(' ORDER BY ${orders.join(', ')}');
    }

    final limit = limitOverride ?? _limit ?? _source._limit;
    if (limit != null) buffer.write(' LIMIT $limit');
    final offset = _offset ?? _source._offset;
    if (offset != null) buffer.write(' OFFSET $offset');

    if (_source._forUpdate) {
      buffer.write(' FOR UPDATE');
      if (_source._skipLocked) buffer.write(' SKIP LOCKED');
    }

    return buffer.toString();
  }
}
