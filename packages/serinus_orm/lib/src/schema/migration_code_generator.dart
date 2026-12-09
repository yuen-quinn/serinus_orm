import 'schema_differ.dart';
import 'schema_snapshot.dart';

/// Generates a Dart migration class from a [SchemaDiff].
final class MigrationCodeGenerator {
  const MigrationCodeGenerator();

  String generate({
    required String version,
    required String name,
    required SchemaDiff diff,
  }) {
    final className = _className(version);
    final buffer = StringBuffer()
      ..writeln("import 'package:serinus_orm/serinus_orm.dart';")
      ..writeln()
      ..writeln('final class $className extends Migration {')
      ..writeln('  @override')
      ..writeln("  String get version => '${_escape(version)}';")
      ..writeln()
      ..writeln('  @override')
      ..writeln("  String get name => '${_escape(name)}';")
      ..writeln()
      ..writeln('  @override')
      ..writeln('  Future<void> up(MigrationBuilder builder) async {')
      ..writeln(_writeChanges(diff.changes, reverse: false))
      ..writeln('  }')
      ..writeln()
      ..writeln('  @override')
      ..writeln('  Future<void> down(MigrationBuilder builder) async {')
      ..writeln(_writeChanges(diff.changes, reverse: true))
      ..writeln('  }')
      ..writeln('}')
      ..writeln()
      ..writeln('// Add this migration to your appMigrations list:')
      ..writeln('// $className()');
    return buffer.toString();
  }

  String _writeChanges(List<SchemaChange> changes, {required bool reverse}) {
    final buffer = StringBuffer();
    final ordered = reverse ? changes.reversed : changes;
    for (final change in ordered) {
      final code = reverse ? _downCode(change) : _upCode(change);
      for (final line in code.split('\n')) {
        buffer.writeln('    $line');
      }
    }
    if (buffer.isEmpty) buffer.writeln('    // no schema changes');
    return buffer.toString();
  }

  String _upCode(SchemaChange change) {
    return switch (change) {
      CreateTableChange(:final table) => _createTable(table),
      DropTableChange(:final table) =>
        "await builder.dropTable('${_escape(table.name)}'${_schemaArg(table)});",
      AddColumnChange(:final table, :final column) =>
        "await builder.addColumn('${_escape(table.name)}', ${_column(column)}${_schemaArg(table)});",
      DropColumnChange(:final table, :final column) =>
        "await builder.dropColumn('${_escape(table.name)}', '${_escape(column.name)}'${_schemaArg(table)});",
      AlterColumnChange(:final table, :final to) =>
        "await builder.alterColumn('${_escape(table.name)}', ${_column(to)}${_schemaArg(table)});",
      CreateIndexChange(:final table, :final index) =>
        "await builder.createIndex('${_escape(table.name)}', ${_index(index)}${_schemaArg(table)});",
      DropIndexChange(:final index) =>
        "await builder.dropIndex('${_escape(index.name)}');",
    };
  }

  String _downCode(SchemaChange change) {
    return switch (change) {
      CreateTableChange(:final table) =>
        "await builder.dropTable('${_escape(table.name)}'${_schemaArg(table)});",
      DropTableChange(:final table) => _createTable(table),
      AddColumnChange(:final table, :final column) =>
        "await builder.dropColumn('${_escape(table.name)}', '${_escape(column.name)}'${_schemaArg(table)});",
      DropColumnChange(:final table, :final column) =>
        "await builder.addColumn('${_escape(table.name)}', ${_column(column)}${_schemaArg(table)});",
      AlterColumnChange(:final table, :final from) =>
        "await builder.alterColumn('${_escape(table.name)}', ${_column(from)}${_schemaArg(table)});",
      CreateIndexChange(:final index) =>
        "await builder.dropIndex('${_escape(index.name)}');",
      DropIndexChange(:final table, :final index) =>
        "await builder.createIndex('${_escape(table.name)}', ${_index(index)}${_schemaArg(table)});",
    };
  }

  String _createTable(TableSnapshot table) {
    final columns = table.columns.values.map(_column).join(',\n          ');
    final schema = _schemaArg(table);
    final buffer = StringBuffer()
      ..writeln('await builder.createTableSpec(')
      ..writeln("      '${_escape(table.name)}'$schema,")
      ..writeln('      columns: [')
      ..writeln('          $columns,')
      ..writeln('      ],');
    if (table.indexes.isNotEmpty) {
      final indexes = table.indexes.map(_index).join(',\n          ');
      buffer
        ..writeln('      indexes: [')
        ..writeln('          $indexes,')
        ..writeln('      ],');
    }
    buffer.writeln('    );');
    return buffer.toString();
  }

  String _schemaArg(TableSnapshot table) {
    final schema = table.schema;
    if (schema == null || schema.isEmpty || schema == 'public') return '';
    return ", schema: '${_escape(schema)}'";
  }

  String _column(ColumnSnapshot column) {
    final args = <String>[
      "Schema.column('${_escape(column.name)}', ColumnType.${column.type.name}",
      if (column.nullable) 'nullable: true',
      if (column.unique) 'unique: true',
      if (column.primaryKey) 'primaryKey: true',
      if (column.autoIncrement) 'autoIncrement: true',
      if (column.length != null) 'length: ${column.length}',
      if (column.elementType != null)
        'elementType: ColumnType.${column.elementType!.name}',
      if (column.vectorDimensions != null)
        'vectorDimensions: ${column.vectorDimensions}',
      if (column.vectorHalf) 'vectorHalf: true',
      if (column.defaultValue != null)
        'defaultValue: ${_literal(column.defaultValue!)}',
    ];
    return '${args.join(', ')})';
  }

  String _index(IndexSnapshot index) {
    final args = <String>[
      "IndexMeta(columns: [${index.columns.map((c) => "'${_escape(c)}'").join(', ')}]",
      "name: '${_escape(index.name)}'",
      if (index.unique) 'unique: true',
      'method: IndexMethod.${index.method.name}',
    ];
    return '${args.join(', ')})';
  }

  String _literal(Object value) {
    if (value is String) return "'${_escape(value)}'";
    if (value is num || value is bool) return value.toString();
    throw ArgumentError.value(
      value,
      'value',
      'Unsupported migration default value',
    );
  }

  String _className(String version) {
    final sanitized = version.replaceAll(RegExp('[^a-zA-Z0-9]'), '');
    return 'Migration$sanitized';
  }

  String _escape(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
}
