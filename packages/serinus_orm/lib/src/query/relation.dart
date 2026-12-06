import '../metadata/metadata.dart';
import '../runtime/orm_session.dart';
import 'entity_query.dart';
import 'field.dart';
import 'predicate.dart';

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
  }) : _where = where,
       _orderBy = orderBy,
       _limit = limit,
       _offset = offset,
       _includes = includes;

  final EntityMeta<T> parent;
  final EntityMeta<R> target;
  final F fields;
  final RelationKind kind;
  final String property;
  final String localKey;
  final String foreignKey;
  final Object? Function(T parent) localValue;
  final Object? Function(R target) targetValue;

  final List<Predicate> _where;
  final List<OrderBy> _orderBy;
  final int? _limit;
  final int? _offset;
  final List<RelationRef<R, dynamic, dynamic>> _includes;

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
    );
  }

  /// Loads this relation for [parents] and returns updated parent copies.
  Future<List<T>> load(OrmSession session, List<T> parents) async {
    if (parents.isEmpty) return parents;

    final values = <Object?>{for (final parent in parents) ?localValue(parent)};
    if (values.isEmpty) return parents;

    final lookupColumn = kind == RelationKind.belongsTo
        ? target.primaryKey
        : target.column(foreignKey);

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

    var rows = await query.toList();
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
