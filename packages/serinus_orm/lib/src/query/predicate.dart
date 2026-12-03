import '../metadata/metadata.dart';
import 'sql_builder.dart';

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

  final ColumnMeta column;
  final CompareOperator operator;
  final Object? value;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bind(value);
    return '${quoteColumn(column.name)} ${operator.sql} $placeholder';
  }
}

final class _InPredicate extends Predicate {
  const _InPredicate(this.column, this.values);

  final ColumnMeta column;
  final List<Object?> values;

  @override
  String compile(SqlBuilder builder) {
    if (values.isEmpty) return 'FALSE';
    final placeholders = values.map(builder.bind).join(', ');
    return '${quoteColumn(column.name)} IN ($placeholders)';
  }
}

final class _BetweenPredicate extends Predicate {
  const _BetweenPredicate(this.column, this.lower, this.upper);

  final ColumnMeta column;
  final Object? lower;
  final Object? upper;

  @override
  String compile(SqlBuilder builder) {
    final lowerPlaceholder = builder.bind(lower);
    final upperPlaceholder = builder.bind(upper);
    return '${quoteColumn(column.name)} BETWEEN '
        '$lowerPlaceholder AND $upperPlaceholder';
  }
}

final class _NullPredicate extends Predicate {
  const _NullPredicate(this.column, {required this.isNull});

  final ColumnMeta column;
  final bool isNull;

  @override
  String compile(SqlBuilder builder) {
    return '${quoteColumn(column.name)} IS ${isNull ? '' : 'NOT '}NULL';
  }
}

final class _LikePredicate extends Predicate {
  const _LikePredicate(
    this.column,
    this.pattern, {
    required this.caseInsensitive,
  });

  final ColumnMeta column;
  final String pattern;
  final bool caseInsensitive;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bind(pattern);
    final operator = caseInsensitive ? 'ILIKE' : 'LIKE';
    return '${quoteColumn(column.name)} $operator $placeholder';
  }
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

Predicate comparePredicate(
  ColumnMeta column,
  CompareOperator operator,
  Object? value,
) {
  if (value == null) {
    return switch (operator) {
      CompareOperator.eq => _NullPredicate(column, isNull: true),
      CompareOperator.neq => _NullPredicate(column, isNull: false),
      _ => throw ArgumentError(
          'Cannot compare ${column.name} with null using ${operator.name}',
        ),
    };
  }
  return _ComparePredicate(column, operator, value);
}

Predicate inPredicate(ColumnMeta column, Iterable<Object?> values) =>
    _InPredicate(column, values.toList(growable: false));

Predicate betweenPredicate(ColumnMeta column, Object? lower, Object? upper) =>
    _BetweenPredicate(column, lower, upper);

Predicate nullPredicate(ColumnMeta column, {required bool isNull}) =>
    _NullPredicate(column, isNull: isNull);

Predicate likePredicate(
  ColumnMeta column,
  String pattern, {
  bool caseInsensitive = false,
}) =>
    _LikePredicate(column, pattern, caseInsensitive: caseInsensitive);

Predicate constantPredicate(bool value) => _ConstantPredicate(value);
