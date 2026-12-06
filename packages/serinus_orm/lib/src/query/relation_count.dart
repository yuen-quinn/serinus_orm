import '../metadata/metadata.dart';
import 'relation.dart';
import 'sql_builder.dart';

/// A correlated `COUNT` subquery selected next to an entity's columns.
///
/// Built by `EntityQuery.withCount`. The subquery references the outer base
/// table by name, so the outer query needs no grouping and the result stays one
/// row per entity.
final class RelationCount {
  const RelationCount(this.relation, this.alias);

  final RelationRef<dynamic, dynamic, dynamic> relation;

  /// Output alias, for example `posts_count`.
  final String alias;

  /// Property name without the `_count` suffix.
  String get property =>
      alias.endsWith('_count')
      ? alias.substring(0, alias.length - '_count'.length)
      : alias;

  String compile(SqlBuilder builder) {
    final target = relation.target;
    final subquery = builder.nested();
    final targetTable = subquery.dialect.quoteTable(
      target.table,
      schema: target.schema,
    );

    final predicates = <String>[
      _linkPredicate(subquery, targetTable),
      _softDelete(subquery, targetTable),
      for (final predicate in relation.filters) predicate.compile(subquery),
    ];

    return '(SELECT COUNT(*) FROM $targetTable '
        'WHERE ${predicates.join(' AND ')})';
  }

  String _linkPredicate(SqlBuilder builder, String targetTable) {
    final base =
        builder.defaultQualifier ?? OrmNaming.table(relation.parent.table);
    final targetColumn = relation.kind == RelationKind.belongsTo
        ? relation.localKey
        : relation.foreignKey;
    final baseColumn = relation.kind == RelationKind.belongsTo
        ? relation.foreignKey
        : relation.localKey;
    // The subquery targets a single table, so its columns need no qualifier
    // and would otherwise be quoted twice.
    final targetRef = builder.dialect.quoteColumn(targetColumn);
    final baseRef = builder.dialect.quoteColumn(baseColumn, qualifier: base);
    return '$targetRef = $baseRef';
  }

  String _softDelete(SqlBuilder builder, String targetTable) {
    final column = relation.target.softDeleteColumn;
    if (column == null) return 'TRUE';
    final ref = builder.dialect.quoteColumn(column.name, qualifier: targetTable);
    return '$ref IS NULL';
  }
}
