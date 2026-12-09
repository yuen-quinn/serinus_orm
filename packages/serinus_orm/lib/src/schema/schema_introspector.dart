import '../annotations/annotations.dart';
import '../metadata/metadata.dart';
import '../runtime/orm_session.dart';
import 'schema_snapshot.dart';

/// Reads the current schema from a database.
abstract interface class SchemaIntrospector {
  Future<SchemaSnapshot> read(OrmSession session);
}

/// PostgreSQL implementation of [SchemaIntrospector].
final class PostgresSchemaIntrospector implements SchemaIntrospector {
  const PostgresSchemaIntrospector();

  @override
  Future<SchemaSnapshot> read(OrmSession session) async {
    final tables = <String, _MutableTable>{};

    final tableRows = await session.execute('''
SELECT table_schema, table_name
FROM information_schema.tables
WHERE table_type = 'BASE TABLE'
  AND table_schema NOT IN ('pg_catalog', 'information_schema')
ORDER BY table_schema, table_name
''');
    for (final row in tableRows.rows) {
      final schema = row.getString('table_schema');
      final name = row.getString('table_name');
      final key = SchemaSnapshot.tableKey(schema, name);
      tables[key] = _MutableTable(schema: schema, name: name);
    }

    final columnRows = await session.execute('''
SELECT table_schema, table_name, column_name, data_type, udt_name,
       is_nullable, column_default, character_maximum_length, is_identity
FROM information_schema.columns
WHERE table_schema NOT IN ('pg_catalog', 'information_schema')
ORDER BY table_schema, table_name, ordinal_position
''');
    for (final row in columnRows.rows) {
      final schema = row.getString('table_schema');
      final table = row.getString('table_name');
      final key = SchemaSnapshot.tableKey(schema, table);
      final target = tables[key];
      if (target == null) continue;

      final udtName = row.getString('udt_name');
      final dataType = row.getString('data_type');
      final (type, elementType) = _mapType(dataType, udtName);
      final columnDefault = row.getStringOrNull('column_default');
      final isIdentity = row.getStringOrNull('is_identity') == 'YES';

      target.columns[row.getString('column_name')] = ColumnSnapshot(
        name: row.getString('column_name'),
        type: type,
        elementType: elementType,
        nullable: row.getString('is_nullable') == 'YES',
        autoIncrement:
            isIdentity || (columnDefault?.startsWith('nextval(') ?? false),
        length: row.getIntOrNull('character_maximum_length'),
        vectorHalf: udtName == 'halfvec',
        defaultValue: null,
      );
    }

    final primaryRows = await session.execute('''
SELECT tc.table_schema, tc.table_name, kcu.column_name
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
  ON tc.constraint_name = kcu.constraint_name
 AND tc.table_schema = kcu.table_schema
WHERE tc.constraint_type = 'PRIMARY KEY'
  AND tc.table_schema NOT IN ('pg_catalog', 'information_schema')
''');
    for (final row in primaryRows.rows) {
      final key = SchemaSnapshot.tableKey(
        row.getString('table_schema'),
        row.getString('table_name'),
      );
      final target = tables[key];
      if (target == null) continue;
      final columnName = row.getString('column_name');
      if (target.primaryKey != columnName) {
        target.primaryKey = columnName;
      }
      if (!target.primaryKeys.contains(columnName)) {
        target.primaryKeys.add(columnName);
      }
      final column = target.columns[columnName];
      if (column != null) {
        target.columns[columnName] = ColumnSnapshot(
          name: column.name,
          type: column.type,
          nullable: false,
          primaryKey: true,
          autoIncrement: column.autoIncrement,
          unique: column.unique,
          length: column.length,
          elementType: column.elementType,
          vectorDimensions: column.vectorDimensions,
          vectorHalf: column.vectorHalf,
          defaultValue: column.defaultValue,
        );
      }
    }

    final indexRows = await session.execute('''
SELECT n.nspname AS table_schema,
       t.relname AS table_name,
       i.relname AS index_name,
       ix.indisunique AS is_unique,
       am.amname AS method,
       array_agg(a.attname::text ORDER BY k.ord) AS columns
FROM pg_index ix
JOIN pg_class i ON i.oid = ix.indexrelid
JOIN pg_class t ON t.oid = ix.indrelid
JOIN pg_namespace n ON n.oid = t.relnamespace
JOIN pg_am am ON am.oid = i.relam
JOIN LATERAL unnest(ix.indkey) WITH ORDINALITY AS k(attnum, ord) ON true
JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = k.attnum
WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
  AND ix.indisprimary = false
  AND k.attnum > 0
  AND k.ord <= ix.indnkeyatts
GROUP BY n.nspname, t.relname, i.relname, ix.indisunique, am.amname
ORDER BY n.nspname, t.relname, i.relname
''');
    for (final row in indexRows.rows) {
      final key = SchemaSnapshot.tableKey(
        row.getString('table_schema'),
        row.getString('table_name'),
      );
      final target = tables[key];
      if (target == null) continue;

      final columns = row
          .getListOrNull('columns')
          ?.map((value) => value.toString())
          .toList(growable: false);
      if (columns == null || columns.isEmpty) continue;

      final unique = row.getBool('is_unique');
      final index = IndexSnapshot(
        name: row.getString('index_name'),
        columns: columns,
        unique: unique,
        method: _indexMethod(row.getString('method')),
      );
      target.indexes.add(index);

      if (unique && columns.length == 1) {
        final column = target.columns[columns.first];
        if (column != null) {
          target.columns[columns.first] = ColumnSnapshot(
            name: column.name,
            type: column.type,
            nullable: column.nullable,
            primaryKey: column.primaryKey,
            autoIncrement: column.autoIncrement,
            unique: true,
            length: column.length,
            elementType: column.elementType,
            vectorDimensions: column.vectorDimensions,
            vectorHalf: column.vectorHalf,
            defaultValue: column.defaultValue,
          );
        }
      }
    }

    return SchemaSnapshot({
      for (final entry in tables.entries) entry.key: entry.value.freeze(),
    });
  }
}

final class _MutableTable {
  _MutableTable({required this.schema, required this.name});

  final String schema;
  final String name;
  final Map<String, ColumnSnapshot> columns = {};
  final List<IndexSnapshot> indexes = [];
  String? primaryKey;

  /// Every primary key column reported by the catalog.
  final List<String> primaryKeys = [];

  TableSnapshot freeze() => TableSnapshot(
    schema: schema,
    name: name,
    columns: Map.unmodifiable(columns),
    indexes: List.unmodifiable(indexes),
    primaryKeys: List.unmodifiable(primaryKeys),
  );
}

(ColumnType, ColumnType?) _mapType(String dataType, String udtName) {
  if (dataType == 'ARRAY' || udtName.startsWith('_')) {
    final element = _baseType(
      udtName.startsWith('_') ? udtName.substring(1) : udtName,
    );
    return (ColumnType.array, element);
  }
  return (_baseType(udtName), null);
}

ColumnType _baseType(String udtName) {
  return switch (udtName) {
    'int2' || 'int4' => ColumnType.integer,
    'int8' => ColumnType.bigint,
    'float4' || 'float8' => ColumnType.doublePrecision,
    'numeric' || 'money' => ColumnType.numeric,
    'text' || 'varchar' || 'bpchar' || 'char' => ColumnType.text,
    'bool' => ColumnType.boolean,
    'timestamptz' => ColumnType.timestamptz,
    'timestamp' => ColumnType.timestamp,
    'date' => ColumnType.date,
    'time' => ColumnType.time,
    'uuid' => ColumnType.uuid,
    'json' || 'jsonb' => ColumnType.jsonb,
    'bytea' => ColumnType.bytea,
    'vector' || 'halfvec' => ColumnType.vector,
    _ => ColumnType.text,
  };
}

IndexMethod _indexMethod(String method) {
  return switch (method) {
    'hash' => IndexMethod.hash,
    'gin' => IndexMethod.gin,
    'gist' => IndexMethod.gist,
    'brin' => IndexMethod.brin,
    'hnsw' => IndexMethod.hnsw,
    'ivfflat' => IndexMethod.ivfflat,
    _ => IndexMethod.btree,
  };
}
