import '../metadata/metadata.dart';
import 'expression.dart';
import 'predicate.dart';
import 'json.dart';
import 'selection.dart';

/// A typed entity column used to build predicates and assignments.
final class Field<T> {
  const Field(this.column);

  final ColumnMeta column;

  /// Typed expression form of this column.
  Expression<T> get expr => ColumnExpression<T>(column);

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

  /// Sets the column from a typed expression, for example `attempts + 1`.
  Assignment setExpression(Expression<T> value) =>
      Assignment.expression(column, value);

  /// Adds [delta] to a numeric column in one statement.
  Assignment increment(num delta) => Assignment.expression(
        column,
        BinaryExpression<Object?>(
          ColumnExpression<Object?>(column),
          BinaryOperator.add,
          ValueExpression<Object?>(delta),
        ),
      );

  Assignment setNow() => Assignment(column, DateTime.now().toUtc());

  /// Projects this column under [name].
  Selection named(String name) => ColumnSelection(column, name);

  /// Starts a typed `jsonb` path at [key].
  JsonPath jsonAt(String key) => JsonPath(column, [key]);

  /// Starts a typed `jsonb` path.
  JsonPath jsonPath(List<String> segments) =>
      JsonPath(column, List.unmodifiable(segments));

  AggregateSelection count({String? name}) =>
      AggregateSelection(column, AggregateFunction.count, alias: name ?? 'count_${column.name}');

  AggregateSelection countDistinct({String? name}) => AggregateSelection(
        column,
        AggregateFunction.count,
        alias: name ?? 'count_distinct_${column.name}',
        distinct: true,
      );

  AggregateSelection sum({String? name}) =>
      AggregateSelection(column, AggregateFunction.sum, alias: name ?? 'sum_${column.name}');

  AggregateSelection avg({String? name}) =>
      AggregateSelection(column, AggregateFunction.avg, alias: name ?? 'avg_${column.name}');

  AggregateSelection min({String? name}) =>
      AggregateSelection(column, AggregateFunction.min, alias: name ?? 'min_${column.name}');

  AggregateSelection max({String? name}) =>
      AggregateSelection(column, AggregateFunction.max, alias: name ?? 'max_${column.name}');

  static Object? _encode(Object? value) => value is Enum ? value.name : value;
}

/// A `SET column = value` assignment.
final class Assignment {
  const Assignment(this.column, this.value) : expression = null;

  /// A `SET column = expression` assignment.
  const Assignment.expression(this.column, Expression<Object?> this.expression)
      : value = null;

  final ColumnMeta column;
  final Object? value;
  final Expression<Object?>? expression;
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
