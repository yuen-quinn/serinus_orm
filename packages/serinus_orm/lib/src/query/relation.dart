import '../metadata/metadata.dart';
import '../runtime/orm_session.dart';
import 'entity_query.dart';
import 'field.dart';
import 'many_to_many.dart';
import 'predicate.dart';

export 'many_to_many.dart';

/// A typed relation that can be loaded with [EntityQuery.include].
///
/// [include] nests relations: `Users.posts.include(Posts.author)` loads each
/// post's author in one extra batched query.
final class RelationRef<T, R, F> {
  const RelationRef({
    required this.parent,
    required this.target,
    required this.fields,
    required this.kind,
    required this.property,
    required this.localKey,
    required this.foreignKey,
    required this.localValue,
    required this.targetValue,
    List<Predicate> where = const [],
    List<OrderBy> orderBy = const [],
    int? limit,
    int? offset,
    List<RelationRef<R, dynamic, dynamic>> includes = const [],
    ManyToManyMeta? through,
    List<String> localKeys = const [],
    List<String> foreignKeys = const [],
  }) : _localKeys = localKeys,
       _foreignKeys = foreignKeys,
       _where = where,
       _orderBy = orderBy,
       _limit = limit,
       _offset = offset,
       _includes = includes,
       _through = through;

  final EntityMeta<T> parent;
  final EntityMeta<R> target;
  final F fields;
  final RelationKind kind;
  final String property;
  final String localKey;
  final String foreignKey;

  /// Extra key pairs for a composite relation.
  ///
  /// `localKeys[i]` on [parent] matches `foreignKeys[i]` on [target]; [localKey]
  /// and [foreignKey] are the first pair.
  final List<String> _localKeys;
  final List<String> _foreignKeys;

  List<String> get localKeys =>
      _localKeys.isEmpty ? [localKey] : _localKeys;

  List<String> get foreignKeys =>
      _foreignKeys.isEmpty ? [foreignKey] : _foreignKeys;
  final Object? Function(T parent) localValue;
  final Object? Function(R target) targetValue;

  /// Filters applied when this relation is loaded or counted.
  List<Predicate> get filters => _where;

  final List<Predicate> _where;
  final List<OrderBy> _orderBy;
  final int? _limit;
  final int? _offset;
  final List<RelationRef<R, dynamic, dynamic>> _includes;

  /// Join table for a many-to-many relation.
  final ManyToManyMeta? _through;

  /// True when this relation resolves through a join table.
  bool get isManyToMany => _through != null;

  /// Returns [fields] qualified with [qualifier] when the generated field set
  /// supports it.
  ///
  /// Generated `$EntityFields` classes implement [EntityFields], so joined
  /// relations can build typed predicates without leaking SQL.
  F aliasedFields(String? qualifier) {
    final current = fields;
    if (current is EntityFields) {
      return (current as EntityFields).withQualifier(qualifier) as F;
    }
    return current;
  }

  RelationRef<T, R, F> where(Predicate Function(F) predicate) =>
      _copyWith(where: [..._where, predicate(fields)]);

  RelationRef<T, R, F> orderBy(OrderBy Function(F) order) =>
      _copyWith(orderBy: [..._orderBy, order(fields)]);

  RelationRef<T, R, F> limit(int count) => _copyWith(limit: count);

  RelationRef<T, R, F> offset(int count) => _copyWith(offset: count);

  /// Loads [relation] for every row of this relation in one batched query.
  RelationRef<T, R, F> include<N, NF>(RelationRef<R, N, NF> relation) =>
      _copyWith(includes: [..._includes, relation]);

  RelationRef<T, R, F> _copyWith({
    List<Predicate>? where,
    List<OrderBy>? orderBy,
    int? limit,
    int? offset,
    List<RelationRef<R, dynamic, dynamic>>? includes,
  }) {
    return RelationRef<T, R, F>(
      parent: parent,
      target: target,
      fields: fields,
      kind: kind,
      property: property,
      localKey: localKey,
      foreignKey: foreignKey,
      localValue: localValue,
      targetValue: targetValue,
      where: where ?? _where,
      orderBy: orderBy ?? _orderBy,
      limit: limit ?? _limit,
      offset: offset ?? _offset,
      includes: includes ?? _includes,
      through: _through,
      localKeys: localKeys,
      foreignKeys: foreignKeys,
    );
  }

  /// Loads this relation for [parents] and returns updated parent copies.
  Future<List<T>> load(OrmSession session, List<T> parents) async {
    if (parents.isEmpty) return parents;

    final through = _through;
    if (through != null) {
      return _loadThrough(session, parents, through);
    }

    final values = <Object?>{for (final parent in parents) ?localValue(parent)};
    if (values.isEmpty) return parents;

    final lookupColumn = kind == RelationKind.belongsTo
        ? target.primaryKey
        : target.column(foreignKey);

    final loaded = <R>[];
    for (final chunk in _chunk(values)) {
      loaded.addAll(await _query(session, lookupColumn, chunk));
    }
    var rows = loaded;
    for (final nested in _includes) {
      rows = await nested.load(session, rows);
    }

    final grouped = <Object?, List<R>>{};
    for (final row in rows) {
      grouped.putIfAbsent(targetValue(row), () => <R>[]).add(row);
    }

    return [
      for (final parent in parents)
        _attach(parent, _slice(grouped[localValue(parent)] ?? <R>[])),
    ];
  }

  /// Loads a many-to-many relation with one join query.
  ///
  /// The join table columns are projected next to the target columns as
  /// `__through_<column>`, so each target is grouped under its parent without
  /// a second round trip.
  Future<List<T>> _loadThrough(
    OrmSession session,
    List<T> parents,
    ManyToManyMeta through,
  ) async {
    final values = <Object?>{for (final parent in parents) ?localValue(parent)};
    if (values.isEmpty) return parents;

    final linkValues = <Object?>{
      for (final parent in parents) ?through.sourceValue(parent),
    };
    if (linkValues.isEmpty) return parents;

    final targetFields = fields as EntityFields?;

    var query = EntityQuery<R>(session, target, fieldsSetter: (receive) {
      final targetFields = fields;
      if (targetFields != null) receive(targetFields);
    }).joinThrough(through, values);
    for (final predicate in _where) {
      query = query.where(predicate);
    }
    for (final order in _orderBy) {
      query = query.orderBy(order);
    }

    final rows = await query.projectThrough(through, targetFields).toList();
    final grouped = <Object?, List<R>>{};
    for (final row in rows) {
      final link = row['__through_${through.sourceKey}'];
      final entity = target.fromRow(row);
      grouped.putIfAbsent(link, () => <R>[]).add(entity);
    }

    return [
      for (final parent in parents)
        _attach(parent, _slice(grouped[through.sourceValue(parent)] ?? <R>[])),
    ];
  }

  Future<List<R>> _query(
    OrmSession session,
    ColumnMeta lookupColumn,
    Set<Object?> values,
  ) async {
    var query = EntityQuery<R>(
      session,
      target,
    ).where(Field<Object?>(lookupColumn).inList(values));
    for (final predicate in _where) {
      query = query.where(predicate);
    }
    for (final order in _orderBy) {
      query = query.orderBy(order);
    }
    return query.toList();
  }

  /// Splits lookup values so one `IN` list stays below the parameter limit.
  ///
  /// 500 keys per statement keeps the bound count far below PostgreSQL's
  /// 65535 limit even when the relation adds its own predicates.
  static Iterable<Set<Object?>> _chunk(
    Set<Object?> values, {
    int size = 500,
  }) sync* {
    final list = values.toList(growable: false);
    for (var start = 0; start < list.length; start += size) {
      final end = (start + size).clamp(0, list.length);
      yield list.sublist(start, end).toSet();
    }
  }

  List<R> _slice(List<R> rows) {
    var start = _offset ?? 0;
    if (start < 0) start = 0;
    if (start >= rows.length) return const [];
    final end = _limit == null ? rows.length : start + _limit;
    return rows.sublist(start, end > rows.length ? rows.length : end);
  }

  T _attach(T parent, List<R> rows) {
    return switch (kind) {
      RelationKind.hasMany => this.parent.attachRelations(parent, {
        property: rows,
      }),
      RelationKind.hasOne ||
      RelationKind.belongsTo => this.parent.attachRelations(parent, {
        property: rows.isEmpty ? null : rows.first,
      }),
    };
  }
}
