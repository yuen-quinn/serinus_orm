import '../metadata/metadata.dart';
import 'column_ref.dart';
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

  Predicate eq(T value) => _compare(CompareOperator.eq, value);

  Predicate neq(T value) => _compare(CompareOperator.neq, value);

  Predicate gt(T value) => _compare(CompareOperator.gt, value);

  Predicate gte(T value) => _compare(CompareOperator.gte, value);

  Predicate lt(T value) => _compare(CompareOperator.lt, value);

  Predicate lte(T value) => _compare(CompareOperator.lte, value);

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

  /// Compares this expression with another expression, for example a column.
  Predicate eqExpr(Expression<Object?> other) =>
      _ExpressionCompareExpressionPredicate(this, CompareOperator.eq, other);

  Predicate neqExpr(Expression<Object?> other) =>
      _ExpressionCompareExpressionPredicate(this, CompareOperator.neq, other);

  Predicate gtExpr(Expression<Object?> other) =>
      _ExpressionCompareExpressionPredicate(this, CompareOperator.gt, other);

  Predicate gteExpr(Expression<Object?> other) =>
      _ExpressionCompareExpressionPredicate(this, CompareOperator.gte, other);

  Predicate ltExpr(Expression<Object?> other) =>
      _ExpressionCompareExpressionPredicate(this, CompareOperator.lt, other);

  Predicate lteExpr(Expression<Object?> other) =>
      _ExpressionCompareExpressionPredicate(this, CompareOperator.lte, other);

  /// Treats this expression as a boolean predicate.
  Predicate asPredicate() => _BooleanExpressionPredicate(this);

  /// Casts the expression to [type].
  Expression<T> cast(ColumnType type) => _CastExpression<T>(this, type);

  /// Projects this expression under [alias].
  Selection named(String alias) => ExpressionSelection(this, alias: alias);

  BooleanExpr _compare(CompareOperator operator, Object? value) {
    if (value == null) {
      final isNull = operator == CompareOperator.eq;
      if (operator != CompareOperator.eq && operator != CompareOperator.neq) {
        throw ArgumentError('Cannot compare with null using ${operator.name}');
      }
      return _ExpressionNullPredicate(this, isNull: isNull);
    }
    return _ExpressionComparePredicate(this, operator, value);
  }
}

/// A column reference.
final class ColumnExpression<T> extends Expression<T> {
  const ColumnExpression(this.ref);

  final ColumnRef ref;

  @override
  String compile(SqlBuilder builder) => ref.sql(builder);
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
    this.ref,
    this.metric,
    this.query, {
    this.dimensions,
  });

  final ColumnRef ref;
  final VectorMetric metric;
  final List<double> query;

  /// Expected vector length, when declared as `vector(n)`.
  final int? dimensions;

  @override
  String compile(SqlBuilder builder) {
    final expected = dimensions;
    if (expected != null && query.length != expected) {
      throw ArgumentError.value(
        query.length,
        ref.column,
        'Expected $expected dimensions',
      );
    }
    final half = ref.meta?.vectorHalf ?? false;
    return '(${ref.sql(builder)} ${metric.sql} '
        '${builder.bindVector(query, half: half)})';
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

final class _ExpressionComparePredicate extends Predicate
    implements BooleanExpr {
  const _ExpressionComparePredicate(this.expression, this.operator, this.value);

  @override
  final Expression<Object?> expression;
  final CompareOperator operator;
  final Object? value;

  @override
  String compile(SqlBuilder builder) =>
      '${expression.compile(builder)} ${operator.sql} ${builder.bind(value)}';
}

final class _ExpressionCompareExpressionPredicate extends Predicate
    implements BooleanExpr {
  const _ExpressionCompareExpressionPredicate(
    this.expression,
    this.operator,
    this.other,
  );

  @override
  final Expression<Object?> expression;
  final CompareOperator operator;
  final Expression<Object?> other;

  @override
  String compile(SqlBuilder builder) =>
      '${expression.compile(builder)} ${operator.sql} ${other.compile(builder)}';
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

final class _ExpressionNullPredicate extends Predicate implements BooleanExpr {
  const _ExpressionNullPredicate(this.expression, {required this.isNull});

  @override
  final Expression<Object?> expression;
  final bool isNull;

  @override
  String compile(SqlBuilder builder) =>
      '${expression.compile(builder)} IS ${isNull ? '' : 'NOT '}NULL';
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

  /// `COUNT(expr)` over an arbitrary expression.
  static Expression<int> count(
    Expression<Object?> value, {
    bool distinct = false,
  }) => SqlFunction<int>('count', [value], distinct: distinct);

  /// `COALESCE(a, b, ...)` preserving the first non-null expression.
  static Expression<T> coalesceOf<T>(List<Expression<T>> values) =>
      SqlFunction<T>('coalesce', values);

  /// `CASE WHEN cond THEN then WHEN ... ELSE otherwise END`.
  ///
  /// A CASE without `ELSE` returns SQL `NULL`.
  static Expression<T> caseWhen<T>({
    required List<CaseBranch> branches,
    Expression<T>? otherwise,
  }) => CaseExpression<T>(branches: branches, otherwise: otherwise);

  /// `GREATEST(a, b, ...)`.
  static Expression<T> greatest<T>(List<Expression<T>> values) =>
      SqlFunction<T>('greatest', values);

  /// `LEAST(a, b, ...)`.
  static Expression<T> least<T>(List<Expression<T>> values) =>
      SqlFunction<T>('least', values);
}

/// One `WHEN condition THEN result` branch of a `CASE` expression.
final class CaseBranch {
  const CaseBranch(this.condition, this.result);

  final Predicate condition;
  final Expression<Object?> result;
}

/// A SQL `CASE` expression.
final class CaseExpression<T> extends Expression<T> {
  const CaseExpression({required this.branches, this.otherwise});

  final List<CaseBranch> branches;
  final Expression<T>? otherwise;

  @override
  String compile(SqlBuilder builder) {
    if (branches.isEmpty) {
      throw ArgumentError.value(branches, 'branches', 'Cannot be empty');
    }
    final buffer = StringBuffer('(CASE');
    for (final branch in branches) {
      buffer
        ..write(' WHEN ')
        ..write(branch.condition.compile(builder))
        ..write(' THEN ')
        ..write(branch.result.compile(builder));
    }
    final fallback = otherwise;
    if (fallback != null) {
      buffer
        ..write(' ELSE ')
        ..write(fallback.compile(builder));
    }
    buffer.write(' END)');
    return buffer.toString();
  }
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
