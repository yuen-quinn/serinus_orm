import '../metadata/metadata.dart';
import '../runtime/errors.dart';
import '../runtime/orm_context.dart';
import 'entity_query.dart';
import 'field.dart';
import 'query_plan.dart';
import 'sql_builder.dart';

/// Table-level operations shared by generated static gateways.
final class EntityRepository<T> {
  const EntityRepository(this.meta);

  final EntityMeta<T> meta;

  EntityQuery<T> query() => EntityQuery<T>(OrmContext.session, meta);

  Future<T?> findByPk(Object id) {
    return query().where(Field<Object?>(meta.primaryKey).eq(id)).firstOrNull();
  }

  Future<T> insert(InsertValues values) async {
    final session = OrmContext.session;
    final row = await meta.prepareInsert(values.toColumnValues(), session.ids);
    final plan = _insertPlan(row);

    final result = await session.execute(plan.sql, parameters: plan.parameters);
    if (result.rows.isEmpty) {
      throw OrmMappingError('Insert into ${meta.table} returned no row');
    }
    return meta.fromRow(result.rows.first);
  }

  QueryPlan _insertPlan(Map<String, Object?> row) {
    _validateInsert(row);
    _encodeRow(row);

    final builder = SqlBuilder();
    final columns = row.keys.toList(growable: false);
    final placeholders = [
      for (final column in columns) builder.bind(row[column]),
    ];

    final sql =
        'INSERT INTO ${_table()} '
        '(${columns.map(quoteColumn).join(', ')}) '
        'VALUES (${placeholders.join(', ')}) '
        '${builder.dialect.returning('*')}';
    return QueryPlan(sql, List.unmodifiable(builder.parameters));
  }

  /// Inserts a row and applies `ON CONFLICT`.
  ///
  /// [conflictColumns] and [updateColumns] accept either column names or entity
  /// property names. When [updateAll] is true every inserted column except the
  /// conflict target, primary key and `created_at` is updated.
  ///
  /// Returns `null` when `DO NOTHING` was used and the row already existed.
  Future<T?> upsert(
    InsertValues values, {
    required List<String> conflictColumns,
    List<String> updateColumns = const [],
    bool updateAll = false,
  }) async {
    if (conflictColumns.isEmpty) {
      throw ArgumentError.value(
        conflictColumns,
        'conflictColumns',
        'At least one conflict column is required',
      );
    }

    final session = OrmContext.session;
    final row = await meta.prepareInsert(values.toColumnValues(), session.ids);
    _validateInsert(row);
    _encodeRow(row);

    final columns = row.keys.toList(growable: false);
    final conflicts = conflictColumns.map(_columnName).toSet();
    final targets = updateAll
        ? columns
              .where((name) {
                final column = meta.column(name);
                return !conflicts.contains(name) &&
                    !column.primaryKey &&
                    !column.createdAt;
              })
              .toList(growable: false)
        : updateColumns.map(_columnName).toList(growable: false);

    final builder = SqlBuilder();
    final placeholders = [
      for (final column in columns) builder.bind(row[column]),
    ];

    final suffix = targets.isEmpty
        ? 'DO NOTHING'
        : 'DO UPDATE SET ${targets.map((name) {
            final quoted = quoteColumn(name);
            return '$quoted = EXCLUDED.$quoted';
          }).join(', ')}';

    final sql =
        'INSERT INTO ${_table()} '
        '(${columns.map(quoteColumn).join(', ')}) '
        'VALUES (${placeholders.join(', ')}) '
        'ON CONFLICT (${conflicts.map(quoteColumn).join(', ')}) '
        '$suffix '
        'RETURNING *';

    final result = await session.execute(sql, parameters: builder.parameters);
    if (result.rows.isEmpty) return null;
    return meta.fromRow(result.rows.first);
  }

  void _encodeRow(Map<String, Object?> row) {
    final codecs = ValueCodecs.forDialect(OrmContext.session.dialect);
    for (final entry in row.entries.toList(growable: false)) {
      row[entry.key] = codecs.encode(meta.column(entry.key), entry.value);
    }
  }

  String _columnName(String name) {
    final byName = meta.columnByName(name);
    if (byName != null) return byName.name;
    final byProperty = meta.columnByProperty(name);
    if (byProperty != null) return byProperty.name;
    throw ArgumentError.value(name, 'name', 'Unknown column on ${meta.table}');
  }

  Future<List<T>> insertMany(List<InsertValues> values) async {
    if (values.isEmpty) return const [];

    final session = OrmContext.session;
    final rows = <Map<String, Object?>>[
      for (final value in values)
        await meta.prepareInsert(value.toColumnValues(), session.ids),
    ];

    final columns = <String>{
      for (final row in rows) ...row.keys,
    }.toList(growable: false);

    for (final row in rows) {
      for (final column in columns) {
        if (row.containsKey(column)) continue;
        final metaColumn = meta.column(column);
        if (metaColumn.nullable) {
          row[column] = null;
        } else {
          throw OrmMappingError(
            'Missing value for required column ${meta.table}.$column',
          );
        }
      }
      _validateInsert(row);
      _encodeRow(row);
    }

    final builder = SqlBuilder();
    final valueGroups = <String>[];
    for (final row in rows) {
      final placeholders = [
        for (final column in columns) builder.bind(row[column]),
      ];
      valueGroups.add('(${placeholders.join(', ')})');
    }

    final sql =
        'INSERT INTO ${_table()} '
        '(${columns.map(quoteColumn).join(', ')}) '
        'VALUES ${valueGroups.join(', ')} '
        'RETURNING *';

    final result = await session.execute(sql, parameters: builder.parameters);
    return [for (final row in result.rows) meta.fromRow(row)];
  }

  void _validateInsert(Map<String, Object?> row) {
    for (final column in meta.columns) {
      if (row.containsKey(column.name)) continue;
      if (column.nullable ||
          column.primaryKey ||
          column.createdAt ||
          column.updatedAt ||
          column.version ||
          column.defaultValue != null) {
        continue;
      }
      throw OrmMappingError(
        'Missing value for required column ${meta.table}.${column.name}',
      );
    }
  }

  String _table() => quoteTable(meta.table, schema: meta.schema);
}
