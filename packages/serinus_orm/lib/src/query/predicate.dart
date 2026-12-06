import '../metadata/metadata.dart';
import 'column_ref.dart';
import 'expression.dart';
import 'sql_builder.dart';

/// A boolean expression usable as an operand as well as a predicate.
///
/// Comparisons built from `Expression` return this type, so they can be combined
/// with column predicates using `and` / `or`, or filtered with `whereExists`.
abstract interface class BooleanExpr implements Predicate {
  Expression<Object?> get expression;
}

/// A boolean expression compiled into a parameterised SQL predicate.
abstract class Predicate {
  const Predicate();

  Predicate operator &(Predicate other) => _AndPredicate(this, other);

  Predicate operator |(Predicate other) => _OrPredicate(this, other);

  Predicate and(Predicate other) => this & other;

  Predicate or(Predicate other) => this | other;

  Predicate not() => _NotPredicate(this);

  String compile(SqlBuilder builder);
}

enum CompareOperator {
  eq('='),
  neq('<>'),
  gt('>'),
  gte('>='),
  lt('<'),
  lte('<=');

  const CompareOperator(this.sql);
  final String sql;
}

final class _ComparePredicate extends Predicate {
  const _ComparePredicate(this.column, this.operator, this.value);

  final ColumnRef column;
  final CompareOperator operator;
  final Object? value;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bindColumn(value, column: column);
    return '${column.sql(builder)} ${operator.sql} $placeholder';
  }
}

final class _InPredicate extends Predicate {
  const _InPredicate(this.column, this.values);

  final ColumnRef column;
  final List<Object?> values;

  @override
  String compile(SqlBuilder builder) {
    if (values.isEmpty) return 'FALSE';
    final placeholders = values
        .map((value) => builder.bindColumn(value, column: column))
        .join(', ');
    return '${column.sql(builder)} IN ($placeholders)';
  }
}

final class _BetweenPredicate extends Predicate {
  const _BetweenPredicate(this.column, this.lower, this.upper);

  final ColumnRef column;
  final Object? lower;
  final Object? upper;

  @override
  String compile(SqlBuilder builder) {
    final lowerPlaceholder = builder.bindColumn(lower, column: column);
    final upperPlaceholder = builder.bindColumn(upper, column: column);
    return '${column.sql(builder)} '
        'BETWEEN $lowerPlaceholder AND $upperPlaceholder';
  }
}

final class _NullPredicate extends Predicate {
  const _NullPredicate(this.column, {required this.isNull});

  final ColumnRef column;
  final bool isNull;

  @override
  String compile(SqlBuilder builder) =>
      '${column.sql(builder)} IS ${isNull ? '' : 'NOT '}NULL';
}

final class _LikePredicate extends Predicate {
  const _LikePredicate(
    this.column,
    this.pattern, {
    required this.caseInsensitive,
  });

  final ColumnRef column;
  final String pattern;
  final bool caseInsensitive;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bind(pattern);
    final operator = caseInsensitive ? 'ILIKE' : 'LIKE';
    return '${column.sql(builder)} $operator $placeholder';
  }
}

final class _ColumnComparePredicate extends Predicate {
  const _ColumnComparePredicate(this.left, this.right);

  final ColumnRef left;
  final ColumnRef right;

  @override
  String compile(SqlBuilder builder) =>
      '${left.sql(builder)} = ${right.sql(builder)}';
}

final class _AndPredicate extends Predicate {
  const _AndPredicate(this.left, this.right);

  final Predicate left;
  final Predicate right;

  @override
  String compile(SqlBuilder builder) {
    return '(${left.compile(builder)} AND ${right.compile(builder)})';
  }
}

final class _OrPredicate extends Predicate {
  const _OrPredicate(this.left, this.right);

  final Predicate left;
  final Predicate right;

  @override
  String compile(SqlBuilder builder) {
    return '(${left.compile(builder)} OR ${right.compile(builder)})';
  }
}

final class _NotPredicate extends Predicate {
  const _NotPredicate(this.inner);

  final Predicate inner;

  @override
  String compile(SqlBuilder builder) => '(NOT ${inner.compile(builder)})';
}

final class _ConstantPredicate extends Predicate {
  const _ConstantPredicate(this.value);

  final bool value;

  @override
  String compile(SqlBuilder builder) => value ? 'TRUE' : 'FALSE';
}

ColumnRef _ref(ColumnMeta column, String? qualifier) =>
    QualifiedColumn(column.name, qualifier: qualifier);

Predicate comparePredicate(
  ColumnMeta column,
  CompareOperator operator,
  Object? value, {
  String? qualifier,
}) {
  final ref = _ref(column, qualifier);
  if (value == null) {
    return switch (operator) {
      CompareOperator.eq => _NullPredicate(ref, isNull: true),
      CompareOperator.neq => _NullPredicate(ref, isNull: false),
      _ => throw ArgumentError(
        'Cannot compare ${column.name} with null using ${operator.name}',
      ),
    };
  }
  return _ComparePredicate(ref, operator, value);
}

Predicate inPredicate(
  ColumnMeta column,
  Iterable<Object?> values, {
  String? qualifier,
}) => _InPredicate(_ref(column, qualifier), values.toList(growable: false));

Predicate betweenPredicate(
  ColumnMeta column,
  Object? lower,
  Object? upper, {
  String? qualifier,
}) => _BetweenPredicate(_ref(column, qualifier), lower, upper);

Predicate nullPredicate(
  ColumnMeta column, {
  required bool isNull,
  String? qualifier,
}) => _NullPredicate(_ref(column, qualifier), isNull: isNull);

Predicate likePredicate(
  ColumnMeta column,
  String pattern, {
  bool caseInsensitive = false,
  String? qualifier,
}) => _LikePredicate(
  _ref(column, qualifier),
  pattern,
  caseInsensitive: caseInsensitive,
);

Predicate constantPredicate(bool value) => _ConstantPredicate(value);

/// Groups [predicates] into `(a AND b AND ...)`.
///
/// Returns [constantPredicate]`(true)` for an empty list.
Predicate andPredicate(Iterable<Predicate> predicates) {
  final list = predicates.toList(growable: false);
  if (list.isEmpty) return _ConstantPredicate(true);
  var combined = list.first;
  for (final predicate in list.skip(1)) {
    combined = combined.and(predicate);
  }
  return combined;
}

/// Groups [predicates] into `(a OR b OR ...)`.
///
/// Returns [constantPredicate]`(false)` for an empty list.
Predicate orPredicate(Iterable<Predicate> predicates) {
  final list = predicates.toList(growable: false);
  if (list.isEmpty) return _ConstantPredicate(false);
  var combined = list.first;
  for (final predicate in list.skip(1)) {
    combined = combined.or(predicate);
  }
  return combined;
}

/// Compares two columns, for example a join's foreign and primary key.
Predicate columnEquals(
  ColumnMeta left,
  ColumnMeta right, {
  String? leftQualifier,
  String? rightQualifier,
}) => _ColumnComparePredicate(
  _ref(left, leftQualifier),
  _ref(right, rightQualifier),
);

/// Compares two column references.
Predicate columnRefEquals(ColumnRef left, ColumnRef right) =>
    _ColumnComparePredicate(left, right);

Predicate compareRef(
  ColumnRef column,
  CompareOperator operator,
  Object? value,
) {
  if (value == null) {
    return switch (operator) {
      CompareOperator.eq => _NullPredicate(column, isNull: true),
      CompareOperator.neq => _NullPredicate(column, isNull: false),
      _ => throw ArgumentError(
        'Cannot compare ${column.column} with null using ${operator.name}',
      ),
    };
  }
  return _ComparePredicate(column, operator, value);
}

Predicate inRefPredicate(ColumnRef column, Iterable<Object?> values) =>
    _InPredicate(column, values.toList(growable: false));

Predicate betweenRefPredicate(ColumnRef column, Object? lower, Object? upper) =>
    _BetweenPredicate(column, lower, upper);

Predicate nullRefPredicate(ColumnRef column, {required bool isNull}) =>
    _NullPredicate(column, isNull: isNull);

Predicate likeRefPredicate(
  ColumnRef column,
  String pattern, {
  bool caseInsensitive = false,
}) => _LikePredicate(column, pattern, caseInsensitive: caseInsensitive);

/// A query that can be compiled as a subquery.
abstract interface class SubquerySource {
  /// Renders `SELECT ...` without FOR UPDATE.
  ///
  /// [outer] receives the bound parameters so a subquery shares the numbering
  /// of the statement that embeds it.
  String compileScalar([SqlBuilder? outer]);
}

final class ExistsPredicate extends Predicate {
  const ExistsPredicate(this.subquery);

  final SubquerySource subquery;

  @override
  String compile(SqlBuilder builder) =>
      'EXISTS (${subquery.compileScalar(builder)})';
}

final class NotExistsPredicate extends Predicate {
  const NotExistsPredicate(this.subquery);

  final SubquerySource subquery;

  @override
  String compile(SqlBuilder builder) =>
      'NOT EXISTS (${subquery.compileScalar(builder)})';
}

final class InSubqueryPredicate extends Predicate {
  const InSubqueryPredicate(this.column, this.subquery);

  final ColumnRef column;
  final SubquerySource subquery;

  @override
  String compile(SqlBuilder builder) =>
      '${column.sql(builder)} IN (${subquery.compileScalar(builder)})';
}
