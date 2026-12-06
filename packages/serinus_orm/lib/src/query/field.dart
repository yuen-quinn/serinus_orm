import '../metadata/metadata.dart';
import 'expression.dart';
import 'predicate.dart';
import 'json.dart';
import 'selection.dart';
import 'sql_builder.dart';

/// Generated field sets implement this interface so joined queries can build a
/// qualified copy of the same typed fields.
abstract interface class EntityFields<F extends EntityFields<F>> {
  EntityMeta<dynamic> get meta;

  /// Table alias or name used to qualify every field in this set.
  String? get qualifier;

  /// Returns a copy of this field set with [qualifier] applied.
  F withQualifier(String? qualifier);
}

/// A typed entity column used to build predicates and assignments.
final class Field<T> {
  const Field(this.column, {this.qualifier});

  final ColumnMeta column;

  /// Optional table alias or name used to qualify this column.
  final String? qualifier;

  /// Returns a copy of this field with [qualifier] applied.
  Field<T> withQualifier(String? qualifier) =>
      Field<T>(column, qualifier: qualifier);

  /// Typed expression form of this column.
  Expression<T> get expr => ColumnExpression<T>(column, qualifier: qualifier);

  Predicate eq(T value) => comparePredicate(
    column,
    CompareOperator.eq,
    _encode(value),
    qualifier: qualifier,
  );

  Predicate neq(T value) => comparePredicate(
    column,
    CompareOperator.neq,
    _encode(value),
    qualifier: qualifier,
  );

  Predicate gt(T value) => comparePredicate(
    column,
    CompareOperator.gt,
    _encode(value),
    qualifier: qualifier,
  );

  Predicate gte(T value) => comparePredicate(
    column,
    CompareOperator.gte,
    _encode(value),
    qualifier: qualifier,
  );

  Predicate lt(T value) => comparePredicate(
    column,
    CompareOperator.lt,
    _encode(value),
    qualifier: qualifier,
  );

  Predicate lte(T value) => comparePredicate(
    column,
    CompareOperator.lte,
    _encode(value),
    qualifier: qualifier,
  );

  Predicate inList(Iterable<T> values) =>
      inPredicate(column, values.map(_encode), qualifier: qualifier);

  Predicate between(T lower, T upper) => betweenPredicate(
    column,
    _encode(lower),
    _encode(upper),
    qualifier: qualifier,
  );

  Predicate isNull() =>
      nullPredicate(column, isNull: true, qualifier: qualifier);

  Predicate isNotNull() =>
      nullPredicate(column, isNull: false, qualifier: qualifier);

  /// SQL `LIKE`. Intended for textual columns.
  Predicate like(String pattern) =>
      likePredicate(column, pattern, qualifier: qualifier);

  /// SQL `ILIKE`. Intended for textual columns.
  Predicate ilike(String pattern) => likePredicate(
    column,
    pattern,
    caseInsensitive: true,
    qualifier: qualifier,
  );

  OrderBy asc({bool nullsLast = false}) => OrderBy(
    column,
    descending: false,
    nullsLast: nullsLast,
    qualifier: qualifier,
  );

  OrderBy desc({bool nullsLast = false}) => OrderBy(
    column,
    descending: true,
    nullsLast: nullsLast,
    qualifier: qualifier,
  );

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
  Selection named(String name) =>
      ColumnSelection(column, name, qualifier: qualifier);

  /// Starts a typed `jsonb` path at [key].
  JsonPath jsonAt(String key) => JsonPath(column, [key], qualifier: qualifier);

  /// Starts a typed `jsonb` path.
  JsonPath jsonPath(List<String> segments) =>
      JsonPath(column, List.unmodifiable(segments), qualifier: qualifier);

  AggregateSelection count({String? name}) => AggregateSelection(
    column,
    AggregateFunction.count,
    alias: name ?? 'count_${column.name}',
    qualifier: qualifier,
  );

  AggregateSelection countDistinct({String? name}) => AggregateSelection(
    column,
    AggregateFunction.count,
    alias: name ?? 'count_distinct_${column.name}',
    distinct: true,
    qualifier: qualifier,
  );

  AggregateSelection sum({String? name}) => AggregateSelection(
    column,
    AggregateFunction.sum,
    alias: name ?? 'sum_${column.name}',
    qualifier: qualifier,
  );

  AggregateSelection avg({String? name}) => AggregateSelection(
    column,
    AggregateFunction.avg,
    alias: name ?? 'avg_${column.name}',
    qualifier: qualifier,
  );

  AggregateSelection min({String? name}) => AggregateSelection(
    column,
    AggregateFunction.min,
    alias: name ?? 'min_${column.name}',
    qualifier: qualifier,
  );

  AggregateSelection max({String? name}) => AggregateSelection(
    column,
    AggregateFunction.max,
    alias: name ?? 'max_${column.name}',
    qualifier: qualifier,
  );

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
///
/// Either a plain [column] or an [expression] such as a vector distance.
final class OrderBy {
  const OrderBy(
    ColumnMeta this.column, {
    this.descending = false,
    this.nullsLast = false,
    this.qualifier,
  }) : expression = null;

  const OrderBy.expression(
    Expression<Object?> this.expression, {
    this.descending = false,
    this.nullsLast = false,
  }) : column = null,
       qualifier = null;

  final ColumnMeta? column;
  final Expression<Object?>? expression;
  final bool descending;
  final bool nullsLast;

  /// Optional table alias or name used to qualify [column].
  final String? qualifier;

  String compile([SqlBuilder? builder]) {
    final sqlBuilder = builder ?? SqlBuilder();
    final target = expression != null
        ? expression!.compile(sqlBuilder)
        : sqlBuilder.column(column!, qualifier: qualifier);
    final direction = descending ? 'DESC' : 'ASC';
    final nulls = nullsLast ? ' NULLS LAST' : '';
    return '$target $direction$nulls';
  }
}

/// Orders by an expression, for example a vector distance.
extension ExpressionOrdering<T> on Expression<T> {
  OrderBy asc({bool nullsLast = false}) =>
      OrderBy.expression(this, descending: false, nullsLast: nullsLast);

  OrderBy desc({bool nullsLast = false}) =>
      OrderBy.expression(this, descending: true, nullsLast: nullsLast);
}

/// pgvector helpers for a `List<double>` column declared with `@Vector`.
extension VectorField on Field<List<double>> {
  Expression<double> cosineDistance(List<double> query) =>
      _distance(VectorMetric.cosine, query);

  Expression<double> l2Distance(List<double> query) =>
      _distance(VectorMetric.l2, query);

  Expression<double> innerProduct(List<double> query) =>
      _distance(VectorMetric.innerProduct, query);

  Expression<double> _distance(VectorMetric metric, List<double> query) {
    if (column.type != ColumnType.vector) {
      throw StateError(
        'Column "${column.name}" is not a vector; add @Vector(...)',
      );
    }
    return VectorDistanceExpression(
      column,
      metric,
      query,
      qualifier: qualifier,
    );
  }
}
