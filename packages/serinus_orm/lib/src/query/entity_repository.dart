import '../metadata/metadata.dart';
import '../runtime/errors.dart';
import '../runtime/orm_context.dart';
import '../runtime/orm_session.dart' show DbRow;
import 'entity_query.dart';
import 'field.dart';
import 'query_plan.dart';
import 'sql_builder.dart';

/// Table-level operations shared by generated static gateways.
final class EntityRepository<T> {
  const EntityRepository(this.meta);

  final EntityMeta<T> meta;

  EntityQuery<T> query() => EntityQuery<T>(OrmContext.session, meta);

  /// Finds one row by its primary key.
  ///
  /// For a composite key pass the values in [EntityMeta.primaryKeys] order,
  /// for example `findByPk([tenantId, id])`.
  Future<T?> findByPk(Object id) {
    var builder = query();
    for (final entry in meta.keyValues(id).entries) {
      builder = builder.where(
        Field<Object?>(meta.column(entry.key)).eq(entry.value),
      );
    }
    return builder.firstOrNull();
  }

  Future<T> insert(InsertValues values) async {
    final session = OrmContext.session;
    final row = await meta.prepareInsert(values.toColumnValues(), session.ids);
    final plan = _insertPlan([row]);

    final result = await session.execute(plan.sql, parameters: plan.parameters);
    if (result.rows.isEmpty) {
      throw OrmMappingError('Insert into ${meta.table} returned no row');
    }
    return meta.fromRow(result.rows.first);
  }

  /// Inserts every row in as few statements as possible.
  ///
  /// Rows are grouped by their column set and each group is sent as one
  /// multi-row `INSERT`, chunked so the parameter count stays below
  /// [maxParameters]. Insert order is preserved in the returned list.
  Future<List<T>> insertMany(
    List<InsertValues> values, {
    int maxParameters = 30000,
  }) async {
    if (values.isEmpty) return const [];

    final session = OrmContext.session;
    final rows = <({int index, Map<String, Object?> values})>[];
    for (var i = 0; i < values.length; i++) {
      final row = await meta.prepareInsert(
        values[i].toColumnValues(),
        session.ids,
      );
      _validateInsert(row);
      _encodeRow(row);
      rows.add((index: i, values: row));
    }

    final groups = <String, List<({int index, Map<String, Object?> values})>>{};
    for (final row in rows) {
      final columns = row.values.keys.join(',');
      groups.putIfAbsent(columns, () => []).add(row);
    }

    final inserted = <int, T>{};
    for (final group in groups.values) {
      final columns = group.first.values.keys.toList(growable: false);
      final perRow = columns.length;
      final chunkSize = perRow == 0
          ? group.length
          : (maxParameters ~/ perRow).clamp(1, group.length);

      for (var start = 0; start < group.length; start += chunkSize) {
        final chunk = group.skip(start).take(chunkSize).toList(growable: false);
        final plan = _insertPlan(
          [for (final row in chunk) row.values],
          columns: columns,
        );
        final result = await session.execute(
          plan.sql,
          parameters: plan.parameters,
        );
        final keys = meta.primaryKeys.map((column) => column.name).toList();
        for (final row in result.rows) {
          final entity = meta.fromRow(row);
          final index = _matchKey(chunk, keys, row);
          inserted[index] = entity;
        }
      }
    }

    // Rows are matched to entities by primary key, so a mocked or partial
    // result simply leaves the remaining entities out instead of crashing.
    return [
      for (var i = 0; i < values.length; i++)
        if (inserted[i] != null) inserted[i] as T,
    ];
  }

  /// Inserts rows and applies `ON CONFLICT`.
  ///
  /// Uses one multi-row statement per identical column set. A conflict target
  /// is required. When [updateAll] is true every inserted column except the
  /// conflict target, primary key and `created_at` is updated.
  ///
  /// Returns the upserted rows; rows skipped by `DO NOTHING` are omitted.
  Future<List<T>> upsertMany(
    List<InsertValues> values, {
    required List<String> conflictColumns,
    List<String> updateColumns = const [],
    bool updateAll = false,
    int maxParameters = 30000,
  }) async {
    if (values.isEmpty) return const [];
    if (conflictColumns.isEmpty) {
      throw ArgumentError.value(
        conflictColumns,
        'conflictColumns',
        'At least one conflict column is required',
      );
    }

    final session = OrmContext.session;
    final conflicts = conflictColumns.map(_columnName).toSet();
    final explicitTargets = updateColumns.map(_columnName).toList(
      growable: false,
    );

    final rows = <({int index, Map<String, Object?> values})>[];
    for (var i = 0; i < values.length; i++) {
      final row = await meta.prepareInsert(
        values[i].toColumnValues(),
        session.ids,
      );
      _validateInsert(row);
      _encodeRow(row);
      rows.add((index: i, values: row));
    }

    final groups = <String, List<({int index, Map<String, Object?> values})>>{};
    for (final row in rows) {
      final columns = row.values.keys.join(',');
      groups.putIfAbsent(columns, () => []).add(row);
    }

    final upserted = <int, T>{};
    for (final group in groups.values) {
      final columns = group.first.values.keys.toList(growable: false);
      final targets = updateAll
          ? columns
                .where((name) {
                  final column = meta.column(name);
                  return !conflicts.contains(name) &&
                      !column.primaryKey &&
                      !column.createdAt;
                })
                .toList(growable: false)
          : explicitTargets;
      final suffix = targets.isEmpty
          ? 'DO NOTHING'
          : 'DO UPDATE SET ${targets.map((name) {
              final quoted = quoteColumn(name);
              return '$quoted = EXCLUDED.$quoted';
            }).join(', ')}';

      final perRow = columns.length;
      final chunkSize = perRow == 0
          ? group.length
          : (maxParameters ~/ perRow).clamp(1, group.length);

      for (var start = 0; start < group.length; start += chunkSize) {
        final chunk = group.skip(start).take(chunkSize).toList(growable: false);
        final builder = SqlBuilder();
        final valueGroups = [
          for (final row in chunk)
            '(${[for (final column in columns) builder.bind(row.values[column])].join(', ')})',
        ];
        final sql =
            'INSERT INTO ${_table()} '
            '(${columns.map(quoteColumn).join(', ')}) '
            'VALUES ${valueGroups.join(', ')} '
            'ON CONFLICT (${conflicts.map(quoteColumn).join(', ')}) '
            '$suffix'
            '${builder.dialect.returning('*')}';
        final result = await session.execute(
          sql,
          parameters: builder.parameters,
        );
        final keys = meta.primaryKeys.map((column) => column.name).toList();
        for (final row in result.rows) {
          final index = _matchKey(chunk, keys, row);
          upserted[index] = meta.fromRow(row);
        }
      }
    }

    return [
      for (var i = 0; i < values.length; i++)
        if (upserted[i] != null) upserted[i] as T,
    ];
  }

  QueryPlan _insertPlan(
    List<Map<String, Object?>> rows, {
    List<String>? columns,
  }) {
    final builder = SqlBuilder();
    final names = columns ?? rows.first.keys.toList(growable: false);
    final valueGroups = [
      for (final row in rows)
        '(${[for (final column in names) builder.bind(row[column])].join(', ')})',
    ];

    final sql =
        'INSERT INTO ${_table()} '
        '(${names.map(quoteColumn).join(', ')}) '
        'VALUES ${valueGroups.join(', ')} '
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
        '$suffix'
        '${builder.dialect.returning('*')}';

    final result = await session.execute(sql, parameters: builder.parameters);
    if (result.rows.isEmpty) return null;
    return meta.fromRow(result.rows.first);
  }

  /// Finds the chunk index whose key matches [row].
  ///
  /// Matching on the full key keeps composite-key rows aligned. A row that does
  /// not carry every key column falls back to the first chunk entry.
  int _matchKey(
    List<({int index, Map<String, Object?> values})> chunk,
    List<String> keys,
    DbRow row,
  ) {
    for (final candidate in chunk) {
      final matches = keys.every(
        (key) =>
            candidate.values[key] == row[key] ||
            candidate.values[key]?.toString() == row[key]?.toString(),
      );
      if (matches) return candidate.index;
    }
    return chunk.first.index;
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
