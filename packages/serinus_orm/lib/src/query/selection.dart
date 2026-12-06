import '../metadata/metadata.dart';
import 'predicate.dart';
import 'sql_builder.dart';

/// A projected column or aggregate in a `SELECT`.
abstract class Selection {
  const Selection();

  String get alias;

  String expressionSql(SqlBuilder builder);

  String compile(SqlBuilder builder) =>
      '${expressionSql(builder)} AS ${quoteIdentifier(alias)}';

  /// Orders the result by this selection's output alias.
  SelectionOrder asc({bool nullsLast = false}) =>
      SelectionOrder(this, descending: false, nullsLast: nullsLast);

  /// Orders the result descending by this selection's output alias.
  SelectionOrder desc({bool nullsLast = false}) =>
      SelectionOrder(this, descending: true, nullsLast: nullsLast);
}

/// A plain column selection.
final class ColumnSelection extends Selection {
  const ColumnSelection(this.column, this.alias, {this.qualifier});

  final ColumnMeta column;

  @override
  final String alias;

  /// Optional table alias or name used to qualify the column.
  final String? qualifier;

  @override
  String expressionSql(SqlBuilder builder) =>
      builder.column(column, qualifier: qualifier);
}

enum AggregateFunction { count, sum, avg, min, max }

/// An aggregate selection such as `COUNT(id) AS total`.
final class AggregateSelection extends Selection {
  const AggregateSelection(
    this.column,
    this.function, {
    required this.alias,
    this.distinct = false,
    this.qualifier,
  });

  final ColumnMeta column;
  final AggregateFunction function;
  final bool distinct;

  /// Optional table alias or name used to qualify the column.
  final String? qualifier;

  @override
  final String alias;

  @override
  String expressionSql(SqlBuilder builder) {
    final target = builder.column(column, qualifier: qualifier);
    final arguments = '${distinct ? 'DISTINCT ' : ''}$target';
    return '${function.name.toUpperCase()}($arguments)';
  }

  Predicate eq(Object? value) =>
      _AggregatePredicate(this, CompareOperator.eq, value);

  Predicate neq(Object? value) =>
      _AggregatePredicate(this, CompareOperator.neq, value);

  Predicate gt(Object? value) =>
      _AggregatePredicate(this, CompareOperator.gt, value);

  Predicate gte(Object? value) =>
      _AggregatePredicate(this, CompareOperator.gte, value);

  Predicate lt(Object? value) =>
      _AggregatePredicate(this, CompareOperator.lt, value);

  Predicate lte(Object? value) =>
      _AggregatePredicate(this, CompareOperator.lte, value);
}

final class _AggregatePredicate extends Predicate {
  const _AggregatePredicate(this.selection, this.operator, this.value);

  final AggregateSelection selection;
  final CompareOperator operator;
  final Object? value;

  @override
  String compile(SqlBuilder builder) {
    final placeholder = builder.bind(value);
    return '${selection.expressionSql(builder)} ${operator.sql} $placeholder';
  }
}

/// One projected `ORDER BY` term.
final class SelectionOrder {
  const SelectionOrder(
    this.selection, {
    this.descending = false,
    this.nullsLast = false,
  });

  final Selection selection;
  final bool descending;
  final bool nullsLast;

  String compile() {
    final direction = descending ? 'DESC' : 'ASC';
    final nulls = nullsLast ? ' NULLS LAST' : '';
    return '${quoteIdentifier(selection.alias)} $direction$nulls';
  }
}
