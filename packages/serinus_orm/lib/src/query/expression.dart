import '../metadata/metadata.dart';
import 'predicate.dart';
import 'selection.dart';
import 'sql_builder.dart';

/// A typed SQL expression.
///
/// Expressions are built from columns, bound values, casts and typed function
/// calls. They never contain a full SQL statement.
abstract class Expression<T> {
  const Expression();

  String compile(SqlBuilder builder);

  Predicate eq(T value) =>
      _ExpressionComparePredicate(this, CompareOperator.eq, value);

  Predicate neq(T value) =>
      _ExpressionComparePredicate(this, CompareOperator.neq, value);

  Predicate gt(T value) =>
      _ExpressionComparePredicate(this, CompareOperator.gt, value);

  Predicate gte(T value) =>
      _ExpressionComparePredicate(this, CompareOperator.gte, value);

  Predicate lt(T value) =>
      _ExpressionComparePredicate(this, CompareOperator.lt, value);

  Predicate lte(T value) =>
      _ExpressionComparePredicate(this, CompareOperator.lte, value);

  Predicate inList(Iterable<T> values) =>
      _ExpressionInPredicate(this, values.toList(growable: false));

  Predicate between(T lower, T upper) =>
      _ExpressionBetweenPredicate(this, lower, upper);

  Predicate isNull() => _ExpressionNullPredicate(this, isNull: true);

  Predicate isNotNull() => _ExpressionNullPredicate(this, isNull: false);

  Predicate like(String pattern) =>
      _ExpressionLikePredicate(this, pattern, caseInsensitive: false);

  Predicate ilike(String pattern) =>
      _ExpressionLikePredicate(this, pattern, caseInsensitive: true);

  /// Treats this expression as a boolean predicate.
  Predicate asPredicate() => _BooleanExpressionPredicate(this);

  /// Casts the expression to [type].
  Expression<T> cast(ColumnType type) => _CastExpression<T>(this, type);

  /// Projects this expression under [alias].
  Selection named(String alias) => ExpressionSelection(this, alias: alias);
}

/// A column reference.
final class ColumnExpression<T> extends Expression<T> {
  const ColumnExpression(this.column, {this.qualifier});

  final ColumnMeta column;

  /// Optional table alias or name used to qualify the column.
  final String? qualifier;

  @override
  String compile(SqlBuilder builder) =>
      builder.column(column, qualifier: qualifier);
}

/// A bound literal value.
final class ValueExpression<T> extends Expression<T> {
  const ValueExpression(this.value);

  final T value;

  @override
  String compile(SqlBuilder builder) => builder.bind(value);
}

/// A typed function call such as `to_tsvector('simple', search_text)`.
final class SqlFunction<T> extends Expression<T> {
  const SqlFunction(this.name, this.arguments, {this.distinct = false});

  final String name;
  final List<Expression<Object?>> arguments;
  final bool distinct;

  @override
  String compile(SqlBuilder builder) {
    final args = arguments
        .map((argument) => argument.compile(builder))
        .join(', ');
    return '$name(${distinct ? 'DISTINCT ' : ''}$args)';
  }
}

/// A binary operator between two expressions.
enum BinaryOperator {
  concat('||'),
  add('+'),
  subtract('-'),
  multiply('*'),
  divide('/'),
  match('@@'),
  eq('='),
  neq('<>'),
  gt('>'),
  gte('>='),
  lt('<'),
  lte('<=');

  const BinaryOperator(this.sql);

  final String sql;
}

final class BinaryExpression<T> extends Expression<T> {
  const BinaryExpression(this.left, this.operator, this.right);

  final Expression<Object?> left;
  final BinaryOperator operator;
  final Expression<Object?> right;

  @override
  String compile(SqlBuilder builder) =>
      '(${left.compile(builder)} ${operator.sql} ${right.compile(builder)})';
}

/// pgvector distance between a column and a query vector.
///
/// Compiles to `("embedding" <=> $1::vector)` for cosine, `<->` for L2 and
/// `<#>` for the negative inner product. Use [Expression.lt]/[Expression.lte]
/// to filter by distance and [ExpressionOrdering] to order by it.
final class VectorDistanceExpression extends Expression<double> {
  const VectorDistanceExpression(
    this.column,
    this.metric,
    this.query, {
    this.qualifier,
  });

  final ColumnMeta column;
  final VectorMetric metric;
  final List<double> query;

  /// Optional table alias or name used to qualify the column.
  final String? qualifier;

  @override
  String compile(SqlBuilder builder) {
    final dimensions = column.vectorDimensions;
    if (dimensions != null && query.length != dimensions) {
      throw ArgumentError.value(
        query.length,
        column.property,
        'Expected $dimensions dimensions',
      );
    }
    final target = builder.column(column, qualifier: qualifier);
    return '($target ${metric.sql} ${builder.bindVector(query)})';
  }
}

final class _CastExpression<T> extends Expression<T> {
  const _CastExpression(this.inner, this.type);

  final Expression<T> inner;
  final ColumnType type;

  @override
  String compile(SqlBuilder builder) =>
      '(${inner.compile(builder)})::${_castType(type)}';
}

String _castType(ColumnType type) => switch (type) {
  ColumnType.integer => 'integer',
  ColumnType.bigint => 'bigint',
  ColumnType.doublePrecision => 'double precision',
  ColumnType.numeric => 'numeric',
  ColumnType.text => 'text',
  ColumnType.boolean => 'boolean',
  ColumnType.timestamptz => 'timestamptz',
  ColumnType.timestamp => 'timestamp',
  ColumnType.date => 'date',
  ColumnType.time => 'time',
  ColumnType.uuid => 'uuid',
  ColumnType.jsonb => 'jsonb',
  ColumnType.bytea => 'bytea',
  ColumnType.array => 'text[]',
  ColumnType.vector => 'vector',
};

final class _ExpressionComparePredicate extends Predicate {
  const _ExpressionComparePredicate(this.left, this.operator, this.value);

  final Expression<Object?> left;
  final CompareOperator operator;
  final Object? value;

  @override
  String compile(SqlBuilder builder) {
    if (value == null) {
      final isNull = operator == CompareOperator.eq;
      return '${left.compile(builder)} IS ${isNull ? '' : 'NOT '}NULL';
    }
    return '${left.compile(builder)} ${operator.sql} ${builder.bind(value)}';
  }
}

final class _ExpressionInPredicate extends Predicate {
  const _ExpressionInPredicate(this.left, this.values);

  final Expression<Object?> left;
  final List<Object?> values;

  @override
  String compile(SqlBuilder builder) {
    if (values.isEmpty) return 'FALSE';
    final placeholders = values.map(builder.bind).join(', ');
    return '${left.compile(builder)} IN ($placeholders)';
  }
}

final class _ExpressionBetweenPredicate extends Predicate {
  const _ExpressionBetweenPredicate(this.left, this.lower, this.upper);

  final Expression<Object?> left;
  final Object? lower;
  final Object? upper;

  @override
  String compile(SqlBuilder builder) =>
      '${left.compile(builder)} BETWEEN '
      '${builder.bind(lower)} AND ${builder.bind(upper)}';
}

final class _ExpressionNullPredicate extends Predicate {
  const _ExpressionNullPredicate(this.left, {required this.isNull});

  final Expression<Object?> left;
  final bool isNull;

  @override
  String compile(SqlBuilder builder) =>
      '${left.compile(builder)} IS ${isNull ? '' : 'NOT '}NULL';
}

final class _ExpressionLikePredicate extends Predicate {
  const _ExpressionLikePredicate(
    this.left,
    this.pattern, {
    required this.caseInsensitive,
  });

  final Expression<Object?> left;
  final String pattern;
  final bool caseInsensitive;

  @override
  String compile(SqlBuilder builder) {
    final operator = caseInsensitive ? 'ILIKE' : 'LIKE';
    return '${left.compile(builder)} $operator ${builder.bind(pattern)}';
  }
}

final class _BooleanExpressionPredicate extends Predicate {
  const _BooleanExpressionPredicate(this.expression);

  final Expression<Object?> expression;

  @override
  String compile(SqlBuilder builder) => '(${expression.compile(builder)})';
}

/// A selected expression such as `ts_rank(...) AS text_rank`.
final class ExpressionSelection extends Selection {
  const ExpressionSelection(this.expression, {required this.alias});

  final Expression<Object?> expression;

  @override
  final String alias;

  @override
  String expressionSql(SqlBuilder builder) => expression.compile(builder);
}

/// Typed PostgreSQL function helpers.
///
/// Only the functions the application needs are exposed. This keeps query code
/// free of SQL strings while still allowing full-text search and similarity.
final class SqlFunctions {
  const SqlFunctions._();

  static Expression<String> toTsVector(
    String config,
    Expression<Object?> value,
  ) => SqlFunction<String>('to_tsvector', [ValueExpression(config), value]);

  static Expression<String> toTsQuery(String config, String query) =>
      SqlFunction<String>('to_tsquery', [
        ValueExpression(config),
        ValueExpression(query),
      ]);

  static Expression<String> websearchToTsQuery(String config, String query) =>
      SqlFunction<String>('websearch_to_tsquery', [
        ValueExpression(config),
        ValueExpression(query),
      ]);

  static Expression<double> tsRank(
    Expression<Object?> vector,
    Expression<Object?> query,
  ) => SqlFunction<double>('ts_rank', [vector, query]);

  static Expression<double> similarity(
    Expression<Object?> left,
    Expression<Object?> right,
  ) => SqlFunction<double>('similarity', [left, right]);

  static Expression<String> concatWs(
    String separator,
    List<Expression<Object?>> values,
  ) =>
      SqlFunction<String>('concat_ws', [ValueExpression(separator), ...values]);

  static Expression<String> concat(List<Expression<Object?>> values) =>
      SqlFunction<String>('concat', values);

  static Expression<int> length(Expression<Object?> value) =>
      SqlFunction<int>('length', [value]);

  static Expression<String> lower(Expression<Object?> value) =>
      SqlFunction<String>('lower', [value]);

  static Expression<String> upper(Expression<Object?> value) =>
      SqlFunction<String>('upper', [value]);

  static Expression<String> coalesce(List<Expression<Object?>> values) =>
      SqlFunction<String>('coalesce', values);

  static Expression<Object?> castToText(Expression<Object?> value) =>
      value.cast(ColumnType.text);
}

/// Concatenates two expressions with the SQL `||` operator.
Expression<String> concatExpressions(
  Expression<Object?> left,
  Expression<Object?> right,
) => BinaryExpression<String>(left, BinaryOperator.concat, right);

/// Matches a `tsvector` expression against a `tsquery` expression.
Predicate tsMatches(Expression<Object?> vector, Expression<Object?> query) =>
    BinaryExpression<bool>(vector, BinaryOperator.match, query).asPredicate();

/// Compares two expressions, for example two columns.
Predicate compareExpressions(
  Expression<Object?> left,
  BinaryOperator operator,
  Expression<Object?> right,
) => BinaryExpression<bool>(left, operator, right).asPredicate();
