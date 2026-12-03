import '../metadata/metadata.dart';
import 'predicate.dart';

/// A typed entity column used to build predicates and assignments.
final class Field<T> {
  const Field(this.column);

  final ColumnMeta column;

  Predicate eq(T value) =>
      comparePredicate(column, CompareOperator.eq, _encode(value));

  Predicate neq(T value) =>
      comparePredicate(column, CompareOperator.neq, _encode(value));

  Predicate gt(T value) =>
      comparePredicate(column, CompareOperator.gt, _encode(value));

  Predicate gte(T value) =>
      comparePredicate(column, CompareOperator.gte, _encode(value));

  Predicate lt(T value) =>
      comparePredicate(column, CompareOperator.lt, _encode(value));

  Predicate lte(T value) =>
      comparePredicate(column, CompareOperator.lte, _encode(value));

  Predicate inList(Iterable<T> values) =>
      inPredicate(column, values.map(_encode));

  Predicate between(T lower, T upper) =>
      betweenPredicate(column, _encode(lower), _encode(upper));

  Predicate isNull() => nullPredicate(column, isNull: true);

  Predicate isNotNull() => nullPredicate(column, isNull: false);

  /// SQL `LIKE`. Intended for textual columns.
  Predicate like(String pattern) => likePredicate(column, pattern);

  /// SQL `ILIKE`. Intended for textual columns.
  Predicate ilike(String pattern) =>
      likePredicate(column, pattern, caseInsensitive: true);

  OrderBy asc({bool nullsLast = false}) =>
      OrderBy(column, descending: false, nullsLast: nullsLast);

  OrderBy desc({bool nullsLast = false}) =>
      OrderBy(column, descending: true, nullsLast: nullsLast);

  Assignment set(T value) => Assignment(column, _encode(value));

  Assignment setNow() => Assignment(column, DateTime.now().toUtc());

  static Object? _encode(Object? value) => value is Enum ? value.name : value;
}

/// A `SET column = value` assignment.
final class Assignment {
  const Assignment(this.column, this.value);

  final ColumnMeta column;
  final Object? value;
}

/// One `ORDER BY` term.
final class OrderBy {
  const OrderBy(
    this.column, {
    this.descending = false,
    this.nullsLast = false,
  });

  final ColumnMeta column;
  final bool descending;
  final bool nullsLast;

  String compile() {
    final direction = descending ? 'DESC' : 'ASC';
    final nulls = nullsLast ? ' NULLS LAST' : '';
    return '${_quote(column.name)} $direction$nulls';
  }

  static String _quote(String identifier) {
    final escaped = identifier.replaceAll('"', '""');
    return '"$escaped"';
  }
}
