import 'column_ref.dart';
import 'field.dart';
import 'selection.dart';
import 'sql_builder.dart';

enum WindowKind {
  rowNumber('ROW_NUMBER'),
  rank('RANK'),
  denseRank('DENSE_RANK');

  const WindowKind(this.sql);
  final String sql;
}

/// A window function selection, e.g. `ROW_NUMBER() OVER (...)`.
final class WindowSelection extends Selection {
  WindowSelection(
    this.kind, {
    required this.alias,
    List<Object?> partitionBy = const [],
    this.orderBy = const [],
  }) : partitionBy = _refs(partitionBy);

  final WindowKind kind;

  @override
  final String alias;

  final List<ColumnRef> partitionBy;
  final List<OrderBy> orderBy;

  WindowSelection over({
    List<Object?> partitionBy = const [],
    List<OrderBy> orderBy = const [],
  }) {
    return WindowSelection(
      kind,
      alias: alias,
      partitionBy: _refs(partitionBy),
      orderBy: orderBy,
    );
  }

  WindowSelection named(String name) => WindowSelection(
    kind,
    alias: name,
    partitionBy: partitionBy,
    orderBy: orderBy,
  );

  @override
  String expressionSql(SqlBuilder builder) {
    final parts = <String>[];
    if (partitionBy.isNotEmpty) {
      parts.add(
        'PARTITION BY ${partitionBy.map((ref) => ref.sql(builder)).join(', ')}',
      );
    }
    if (orderBy.isNotEmpty) {
      parts.add(
        'ORDER BY ${orderBy.map((order) => order.compile(builder)).join(', ')}',
      );
    }
    final over = parts.isEmpty ? '' : ' OVER (${parts.join(' ')})';
    return '${kind.sql}()$over';
  }
}

/// Accepts either [Field] or [ColumnRef] values.
List<ColumnRef> _refs(List<Object?> values) => [
  for (final value in values)
    switch (value) {
      ColumnRef() => value,
      Field() => value.ref,
      _ => throw ArgumentError.value(
        value,
        'partitionBy',
        'Expected a Field or ColumnRef',
      ),
    },
];

/// `ROW_NUMBER() OVER (...)`.
WindowSelection rowNumber({String name = 'row_number'}) =>
    WindowSelection(WindowKind.rowNumber, alias: name);

/// `RANK() OVER (...)`.
WindowSelection rank({String name = 'rank'}) =>
    WindowSelection(WindowKind.rank, alias: name);

/// `DENSE_RANK() OVER (...)`.
WindowSelection denseRank({String name = 'dense_rank'}) =>
    WindowSelection(WindowKind.denseRank, alias: name);
