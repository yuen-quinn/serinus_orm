import '../metadata/metadata.dart';
import 'column_ref.dart';
import 'expression.dart';
import 'json.dart';
import 'predicate.dart';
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

  /// Every column in this set, in declaration order.
  ///
  /// Used to project a joined entity without writing column names.
  Map<String, String> get columnNames;
}

/// A typed entity column used to build predicates and assignments.
final class Field<T> {
  const Field(this.column, {this.qualifier});

  final ColumnMeta column;

  /// Optional table alias or name used to qualify this column.
  final String? qualifier;

  /// Column reference used by predicates, expressions and selections.
  ColumnRef get ref =>
      QualifiedColumn(column.name, qualifier: qualifier, meta: column);

  /// Returns a copy of this field with [qualifier] applied.
  Field<T> withQualifier(String? qualifier) =>
      Field<T>(column, qualifier: qualifier);

  /// Typed expression form of this column.
  Expression<T> get expr => ColumnExpression<T>(ref);

  /// Casts this column, for example `createdAt.cast(ColumnType.date)`.
  Expression<T> cast(ColumnType type) => expr.cast(type);

  Predicate eq(T value) => compareRef(ref, CompareOperator.eq, _encode(value));

  Predicate neq(T value) =>
      compareRef(ref, CompareOperator.neq, _encode(value));

  Predicate gt(T value) => compareRef(ref, CompareOperator.gt, _encode(value));

  Predicate gte(T value) =>
      compareRef(ref, CompareOperator.gte, _encode(value));

  Predicate lt(T value) => compareRef(ref, CompareOperator.lt, _encode(value));

  Predicate lte(T value) =>
      compareRef(ref, CompareOperator.lte, _encode(value));

  Predicate inList(Iterable<T> values) =>
      inRefPredicate(ref, values.map(_encode));

  Predicate between(T lower, T upper) =>
      betweenRefPredicate(ref, _encode(lower), _encode(upper));

  Predicate isNull() => nullRefPredicate(ref, isNull: true);

  Predicate isNotNull() => nullRefPredicate(ref, isNull: false);

  /// SQL `LIKE`. Intended for textual columns.
  Predicate like(String pattern) => likeRefPredicate(ref, pattern);

  /// SQL `ILIKE`. Intended for textual columns.
  Predicate ilike(String pattern) =>
      likeRefPredicate(ref, pattern, caseInsensitive: true);

  OrderBy asc({bool nullsLast = false}) =>
      OrderBy(ref, descending: false, nullsLast: nullsLast);

  OrderBy desc({bool nullsLast = false}) =>
      OrderBy(ref, descending: true, nullsLast: nullsLast);

  Assignment set(T value) => Assignment(column, _encode(value));

  /// Sets the column from a typed expression, for example `attempts + 1`.
  Assignment setExpression(Expression<T> value) =>
      Assignment.expression(column, value);

  /// Adds [delta] to a numeric column in one statement.
  Assignment increment(num delta) => Assignment.expression(
    column,
    BinaryExpression<Object?>(
      ColumnExpression<Object?>(ref),
      BinaryOperator.add,
      ValueExpression<Object?>(delta),
    ),
  );

  Assignment setNow() => Assignment(column, DateTime.now().toUtc());

  /// Projects this column under [name].
  Selection named(String name) => ColumnSelection(ref, name);

  /// Starts a typed `jsonb` path at [key].
  JsonPath jsonAt(String key) => JsonPath(ref, [key]);

  /// Starts a typed `jsonb` path.
  JsonPath jsonPath(List<String> segments) =>
      JsonPath(ref, List.unmodifiable(segments));

  AggregateSelection count({String? name}) => AggregateSelection(
    ref,
    AggregateFunction.count,
    alias: name ?? 'count_${column.name}',
  );

  AggregateSelection countDistinct({String? name}) => AggregateSelection(
    ref,
    AggregateFunction.count,
    alias: name ?? 'count_distinct_${column.name}',
    distinct: true,
  );

  /// `COUNT(col) FILTER (WHERE condition)`.
  ///
  /// Counts only rows matching [condition], which lets one grouped query
  /// produce several conditional counters.
  AggregateSelection countIf(Predicate condition, {String? name}) =>
      AggregateSelection(
        ref,
        AggregateFunction.count,
        alias: name ?? 'count_${column.name}',
        filter: condition,
      );

  AggregateSelection sum({String? name}) => AggregateSelection(
    ref,
    AggregateFunction.sum,
    alias: name ?? 'sum_${column.name}',
  );

  AggregateSelection avg({String? name}) => AggregateSelection(
    ref,
    AggregateFunction.avg,
    alias: name ?? 'avg_${column.name}',
  );

  AggregateSelection min({String? name}) => AggregateSelection(
    ref,
    AggregateFunction.min,
    alias: name ?? 'min_${column.name}',
  );

  AggregateSelection max({String? name}) => AggregateSelection(
    ref,
    AggregateFunction.max,
    alias: name ?? 'max_${column.name}',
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
    ColumnRef this.column, {
    this.descending = false,
    this.nullsLast = false,
  }) : expression = null;

  const OrderBy.expression(
    Expression<Object?> this.expression, {
    this.descending = false,
    this.nullsLast = false,
  }) : column = null;

  final ColumnRef? column;
  final Expression<Object?>? expression;
  final bool descending;
  final bool nullsLast;

  /// Compiles this order term, for example `"created_at" DESC`.
  String compile(SqlBuilder builder) {
    final target = expression != null
        ? expression!.compile(builder)
        : column!.sql(builder);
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
      ref,
      metric,
      query,
      dimensions: column.vectorDimensions,
    );
  }
}
