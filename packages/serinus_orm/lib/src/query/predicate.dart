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
  const _ComparePredicate(
    this.column,
    this.operator,
    this.value, {
    this.qualifier,
  });

  final ColumnMeta column;
  final CompareOperator operator;
  final Object? value;
  final String? qualifier;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bind(value);
    final target = builder.column(column, qualifier: qualifier);
    return '$target ${operator.sql} $placeholder';
  }
}

final class _InPredicate extends Predicate {
  const _InPredicate(this.column, this.values, {this.qualifier});

  final ColumnMeta column;
  final List<Object?> values;
  final String? qualifier;

  @override
  String compile(SqlBuilder builder) {
    if (values.isEmpty) return 'FALSE';
    final placeholders = values.map(builder.bind).join(', ');
    final target = builder.column(column, qualifier: qualifier);
    return '$target IN ($placeholders)';
  }
}

final class _BetweenPredicate extends Predicate {
  const _BetweenPredicate(
    this.column,
    this.lower,
    this.upper, {
    this.qualifier,
  });

  final ColumnMeta column;
  final Object? lower;
  final Object? upper;
  final String? qualifier;

  @override
  String compile(SqlBuilder builder) {
    final lowerPlaceholder = builder.bind(lower);
    final upperPlaceholder = builder.bind(upper);
    final target = builder.column(column, qualifier: qualifier);
    return '$target BETWEEN $lowerPlaceholder AND $upperPlaceholder';
  }
}

final class _NullPredicate extends Predicate {
  const _NullPredicate(this.column, {required this.isNull, this.qualifier});

  final ColumnMeta column;
  final bool isNull;
  final String? qualifier;

  @override
  String compile(SqlBuilder builder) {
    final target = builder.column(column, qualifier: qualifier);
    return '$target IS ${isNull ? '' : 'NOT '}NULL';
  }
}

final class _LikePredicate extends Predicate {
  const _LikePredicate(
    this.column,
    this.pattern, {
    required this.caseInsensitive,
    this.qualifier,
  });

  final ColumnMeta column;
  final String pattern;
  final bool caseInsensitive;
  final String? qualifier;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bind(pattern);
    final operator = caseInsensitive ? 'ILIKE' : 'LIKE';
    final target = builder.column(column, qualifier: qualifier);
    return '$target $operator $placeholder';
  }
}

final class _ColumnComparePredicate extends Predicate {
  const _ColumnComparePredicate(
    this.left,
    this.right, {
    this.leftQualifier,
    this.rightQualifier,
  });

  final ColumnMeta left;
  final ColumnMeta right;
  final String? leftQualifier;
  final String? rightQualifier;

  @override
  String compile(SqlBuilder builder) {
    final leftSql = builder.column(left, qualifier: leftQualifier);
    final rightSql = builder.column(right, qualifier: rightQualifier);
    return '$leftSql = $rightSql';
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
  Object? value, {
  String? qualifier,
}) {
  if (value == null) {
    return switch (operator) {
      CompareOperator.eq => _NullPredicate(
        column,
        isNull: true,
        qualifier: qualifier,
      ),
      CompareOperator.neq => _NullPredicate(
        column,
        isNull: false,
        qualifier: qualifier,
      ),
      _ => throw ArgumentError(
        'Cannot compare ${column.name} with null using ${operator.name}',
      ),
    };
  }
  return _ComparePredicate(column, operator, value, qualifier: qualifier);
}

Predicate inPredicate(
  ColumnMeta column,
  Iterable<Object?> values, {
  String? qualifier,
}) =>
    _InPredicate(column, values.toList(growable: false), qualifier: qualifier);

Predicate betweenPredicate(
  ColumnMeta column,
  Object? lower,
  Object? upper, {
  String? qualifier,
}) => _BetweenPredicate(column, lower, upper, qualifier: qualifier);

Predicate nullPredicate(
  ColumnMeta column, {
  required bool isNull,
  String? qualifier,
}) => _NullPredicate(column, isNull: isNull, qualifier: qualifier);

Predicate likePredicate(
  ColumnMeta column,
  String pattern, {
  bool caseInsensitive = false,
  String? qualifier,
}) => _LikePredicate(
  column,
  pattern,
  caseInsensitive: caseInsensitive,
  qualifier: qualifier,
);

Predicate constantPredicate(bool value) => _ConstantPredicate(value);

/// Compares two columns, for example a join's foreign and primary key.
Predicate columnEquals(
  ColumnMeta left,
  ColumnMeta right, {
  String? leftQualifier,
  String? rightQualifier,
}) => _ColumnComparePredicate(
  left,
  right,
  leftQualifier: leftQualifier,
  rightQualifier: rightQualifier,
);
