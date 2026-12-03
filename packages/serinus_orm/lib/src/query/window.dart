import '../metadata/metadata.dart';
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
  const WindowSelection(
    this.kind, {
    required this.alias,
    this.partitionBy = const [],
    this.orderBy = const [],
  });

  final WindowKind kind;

  @override
  final String alias;

  final List<ColumnMeta> partitionBy;
  final List<OrderBy> orderBy;

  WindowSelection over({
    List<Field<Object?>> partitionBy = const [],
    List<OrderBy> orderBy = const [],
  }) {
    return WindowSelection(
      kind,
      alias: alias,
      partitionBy: partitionBy.map((field) => field.column).toList(),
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
        'PARTITION BY '
        '${partitionBy.map((column) => quoteColumn(column.name)).join(', ')}',
      );
    }
    if (orderBy.isNotEmpty) {
      parts.add(
        'ORDER BY ${orderBy.map((order) => order.compile()).join(', ')}',
      );
    }
    final over = parts.isEmpty ? '' : ' OVER (${parts.join(' ')})';
    return '${kind.sql}()$over';
  }
}

/// `ROW_NUMBER() OVER (...)`.
WindowSelection rowNumber({String name = 'row_number'}) =>
    WindowSelection(WindowKind.rowNumber, alias: name);

/// `RANK() OVER (...)`.
WindowSelection rank({String name = 'rank'}) =>
    WindowSelection(WindowKind.rank, alias: name);

/// `DENSE_RANK() OVER (...)`.
WindowSelection denseRank({String name = 'dense_rank'}) =>
    WindowSelection(WindowKind.denseRank, alias: name);
