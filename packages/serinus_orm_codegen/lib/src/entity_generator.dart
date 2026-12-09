// ignore_for_file: prefer_single_quotes

import 'dart:async';

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:serinus_orm/serinus_orm.dart' show Table;
import 'package:source_gen/source_gen.dart';

/// Generates metadata, field tokens, insert DTOs, typed queries and static
/// gateways for classes annotated with `@Table`.
final class SerinusOrmGenerator extends GeneratorForAnnotation<Table> {
  SerinusOrmGenerator() : super(inPackage: 'serinus_orm');

  final _formatter = DartFormatter(
    languageVersion: DartFormatter.latestLanguageVersion,
  );

  @override
  Future<String> generateForAnnotatedElement(
    Element element,
    ConstantReader annotation,
    BuildStep buildStep,
  ) async {
    if (element is! ClassElement) return '';
    if (element.isAbstract) {
      throw InvalidGenerationSourceError(
        '@Table can only be used on concrete classes.',
        element: element,
      );
    }

    final context = _EntityContext.from(element, annotation);
    final code = _writeEntity(context);
    return _formatter.format(code);
  }

  String _writeEntity(_EntityContext context) {
    final className = context.className;
    final gateway = context.gateway;
    final metaName = '\$${className}Meta';
    final fieldsClass = '\$${className}Fields';
    final fieldsInstance = '\$${_lowerFirst(className)}Fields';
    final insertName = '${className}Insert';
    final queryName = '${className}Query';

    final buffer = StringBuffer();

    buffer.writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.');
    buffer.writeln();
    buffer.writeln(
      'final EntityMeta<$className> $metaName = EntityMeta<$className>(',
    );
    buffer.writeln('  type: $className,');
    buffer.writeln("  table: '${_escape(context.table)}',");
    if (context.schema != null) {
      buffer.writeln("  schema: '${_escape(context.schema!)}',");
    }
    buffer.writeln('  columns: const [');
    for (final column in context.columns) {
      buffer.writeln('    ${_columnMeta(column)},');
    }
    buffer.writeln('  ],');
    if (context.relations.isNotEmpty) {
      buffer.writeln('  relations: const [');
      for (final relation in context.relations) {
        buffer.writeln('    ${_relationMeta(relation)},');
      }
      buffer.writeln('  ],');
    }
    if (context.indexes.isNotEmpty) {
      buffer.writeln('  indexes: const [');
      for (final index in context.indexes) {
        buffer.writeln('    ${_indexMeta(index)},');
      }
      buffer.writeln('  ],');
    }
    buffer.writeln('  fromRow: (row) => $className(');
    for (final column in context.columns) {
      buffer.writeln('    ${column.property}: ${_readExpression(column)},');
    }
    buffer.writeln('  ),');
    buffer.writeln('  applyRelations: (entity, relations) => $className(');
    for (final column in context.columns) {
      buffer.writeln('    ${column.property}: entity.${column.property},');
    }
    for (final relation in context.relations) {
      final cast = relation.isList
          ? 'List<${relation.target}>'
          : relation.target;
      buffer.writeln(
        "    ${relation.property}: "
        "(relations['${relation.property}'] as $cast?) ?? "
        "entity.${relation.property},",
      );
    }
    buffer.writeln('  ),');
    buffer.writeln(');');
    buffer.writeln();

    buffer.writeln(
      'final $fieldsClass $fieldsInstance = '
      '$fieldsClass($metaName);',
    );
    buffer.writeln();
    buffer.writeln(
      'final class $fieldsClass implements EntityFields<$fieldsClass> {',
    );
    buffer.writeln('  $fieldsClass(this.meta, {this.qualifier})');
    for (var i = 0; i < context.columns.length; i++) {
      final column = context.columns[i];
      final prefix = i == 0 ? '      :' : '       ';
      final suffix = i == context.columns.length - 1 ? ';' : ',';
      buffer.writeln(
        "$prefix ${column.property} = "
        "Field(meta.column('${column.name}'), qualifier: qualifier)$suffix",
      );
    }
    buffer.writeln('  @override');
    buffer.writeln('  final EntityMeta<$className> meta;');
    buffer.writeln();
    buffer.writeln('  @override');
    buffer.writeln('  final String? qualifier;');
    buffer.writeln();
    buffer.writeln('  @override');
    buffer.writeln(
      '  $fieldsClass withQualifier(String? qualifier) => '
      '$fieldsClass(meta, qualifier: qualifier);',
    );
    buffer.writeln();
    buffer.writeln('  @override');
    buffer.writeln(
      '  Map<String, String> get columnNames => const {',
    );
    for (final column in context.columns) {
      buffer.writeln(
        "        '${column.property}': '${column.name}',",
      );
    }
    buffer.writeln('      };');
    buffer.writeln();
    for (final column in context.columns) {
      buffer.writeln('  final Field<${column.dartType}> ${column.property};');
    }
    buffer.writeln('}');
    buffer.writeln();

    _writeInsert(buffer, context, insertName);
    _writeQuery(
      buffer,
      context,
      queryName,
      fieldsClass,
      fieldsInstance,
      metaName,
    );
    _writeGateway(
      buffer,
      context,
      gateway,
      queryName,
      fieldsClass,
      fieldsInstance,
      metaName,
      insertName,
    );

    return buffer.toString();
  }

  void _writeInsert(
    StringBuffer buffer,
    _EntityContext context,
    String insertName,
  ) {
    final insertable = context.columns
        .where((column) {
          final generatedPrimaryKey =
              column.primaryKey && column.idStrategy != 'assigned';
          return !generatedPrimaryKey &&
              !column.createdAt &&
              !column.updatedAt &&
              !column.version;
        })
        .toList(growable: false);

    buffer.writeln('final class $insertName implements InsertValues {');
    if (insertable.isEmpty) {
      buffer.writeln('  const $insertName();');
    } else {
      buffer.write('  const $insertName({');
      final params = <String>[];
      for (final column in insertable) {
        if (column.nullable) {
          params.add('this.${column.property}');
        } else {
          params.add('required this.${column.property}');
        }
      }
      buffer.write(params.join(', '));
      buffer.writeln('});');
    }
    for (final column in insertable) {
      buffer.writeln('  final ${column.dartType} ${column.property};');
    }
    buffer.writeln();
    buffer.writeln('  @override');
    buffer.writeln('  Map<String, Object?> toColumnValues() => {');
    for (final column in insertable) {
      final encoded = column.enumName == null
          ? column.property
          : '${column.property}.name';
      final value = "'${column.name}': $encoded";
      if (column.nullable) {
        buffer.writeln('        if (${column.property} != null) $value,');
      } else {
        buffer.writeln('        $value,');
      }
    }
    buffer.writeln('      };');
    buffer.writeln('}');
    buffer.writeln();
  }

  void _writeQuery(
    StringBuffer buffer,
    _EntityContext context,
    String queryName,
    String fieldsClass,
    String fieldsInstance,
    String metaName,
  ) {
    final className = context.className;
    final primaryKey = context.columns.firstWhere(
      (column) => column.primaryKey,
    );
    buffer.writeln('final class $queryName {');
    buffer.writeln('  $queryName(this._query);');
    buffer.writeln();
    buffer.writeln('  final EntityQuery<$className> _query;');
    buffer.writeln();
    buffer.writeln(
      '  $queryName where(Predicate Function($fieldsClass) predicate) =>',
    );
    buffer.writeln(
      '      $queryName(_query.where(predicate($fieldsInstance)));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName orderBy(OrderBy Function($fieldsClass) order) =>',
    );
    buffer.writeln('      $queryName(_query.orderBy(order($fieldsInstance)));');
    buffer.writeln();
    buffer.writeln(
      '  $queryName limit(int count) => $queryName(_query.limit(count));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName offset(int count) => $queryName(_query.offset(count));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName withDeleted() => $queryName(_query.withDeleted());',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName include<R, F>(RelationRef<$className, R, F> relation) =>\n'
      '      $queryName(_query.include(relation));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName join<R, F>(\n'
      '    RelationRef<$className, R, F> relation, {\n'
      '    JoinType type = JoinType.inner,\n'
      '    String? alias,\n'
      '    Predicate Function(F fields)? on,\n'
      '    Predicate Function(F fields)? where,\n'
      '    bool withDeleted = false,\n'
      '  }) =>\n'
      '      $queryName(_query.join(\n'
      '        relation,\n'
      '        type: type,\n'
      '        alias: alias,\n'
      '        on: on,\n'
      '        where: where,\n'
      '        withDeleted: withDeleted,\n'
      '      ));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName alias(String alias) => $queryName(_query.alias(alias));',
    );
    buffer.writeln();
    buffer.writeln('  $queryName distinct() => $queryName(_query.distinct());');
    buffer.writeln();
    buffer.writeln(
      '  $queryName distinctOn(List<Field<Object?>> Function($fieldsClass) '
      'fields) =>\n'
      '      $queryName(_query.distinctOn(fields($fieldsInstance)));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName whereExists(SubquerySource subquery) =>\n'
      '      $queryName(_query.whereExists(subquery));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName whereNotExists(SubquerySource subquery) =>\n'
      '      $queryName(_query.whereNotExists(subquery));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName whereAny(\n'
      '    Iterable<Predicate Function($fieldsClass)> predicates,\n'
      '  ) =>\n'
      '      $queryName(\n'
      '        _query.whereAny([\n'
      '          for (final predicate in predicates) predicate($fieldsInstance),\n'
      '        ]),\n'
      '      );',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName whereIf(\n'
      '    bool condition,\n'
      '    Predicate Function($fieldsClass) predicate,\n'
      '  ) =>\n'
      '      $queryName(_query.whereIf(condition, predicate($fieldsInstance)));',
    );
    buffer.writeln();
    buffer.writeln(
      '  F joinFields<R, F>(RelationRef<$className, R, F> relation, '
      '{String? alias}) =>\n'
      '      _query.fields(relation, alias: alias);',
    );
    buffer.writeln();
    buffer.writeln(
      '  ProjectedQuery<$className, $fieldsClass> selectJoin<R, F>(\n'
      '    RelationRef<$className, R, F> relation,\n'
      '    List<Selection> Function($fieldsClass base, F joined) selections, {\n'
      '    String? alias,\n'
      '  }) =>\n'
      '      _query.projectWith(\n'
      '        $fieldsInstance,\n'
      '        relation,\n'
      '        alias: alias,\n'
      '        selections: selections,\n'
      '      );',
    );
    buffer.writeln();
    buffer.writeln(
      '  ProjectedQuery<$className, $fieldsClass> select(\n'
      '          List<Selection> Function($fieldsClass) selections) =>\n'
      '      _query.select<$fieldsClass>(selections);',
    );
    buffer.writeln();
    buffer.writeln();
    buffer.writeln(
      '  $queryName forUpdate({bool skipLocked = false}) =>\n'
      '      $queryName(_query.forUpdate(skipLocked: skipLocked));',
    );
    buffer.writeln();
    buffer.writeln(
      '  Future<Page<$className>> paginate({int page = 1, int pageSize = 20}) =>\n'
      '      _query.paginate(page: page, pageSize: pageSize);',
    );
    buffer.writeln();
    buffer.writeln(
      '  Future<CursorPage<$className>> paginateAfter({\n'
      '    Object? cursor,\n'
      '    int limit = 20,\n'
      '    bool ascending = true,\n'
      '  }) =>\n'
      '      _query.paginateAfter(\n'
      '        key: $fieldsInstance.${primaryKey.property},\n'
      '        keyOf: (entity) => entity.${primaryKey.property},\n'
      '        cursor: cursor,\n'
      '        limit: limit,\n'
      '        ascending: ascending,\n'
      '      );',
    );
    buffer.writeln();
    buffer.writeln('  Future<List<$className>> toList() => _query.toList();');
    buffer.writeln();
    buffer.writeln(
      '  Future<$className?> firstOrNull() => _query.firstOrNull();',
    );
    buffer.writeln();
    buffer.writeln('  Future<$className> first() => _query.first();');
    buffer.writeln();
    buffer.writeln('  Future<int> count() => _query.count();');
    buffer.writeln();
    buffer.writeln('  String toSql() => _query.toSql();');
    buffer.writeln();
    buffer.writeln('  Future<bool> exists() => _query.exists();');
    buffer.writeln();
    buffer.writeln(
      '  Future<int> softDelete() => _query.softDelete();',
    );
    buffer.writeln();
    buffer.writeln('  Future<int> restore() => _query.restore();');
    buffer.writeln();
    buffer.writeln('  Future<int> forceDelete() => _query.forceDelete();');
    buffer.writeln();
    buffer.writeln('  Future<int> delete() => _query.delete();');
    buffer.writeln();
    buffer.writeln(
      '  $queryName withCte(String name, CteSource subquery) =>\n'
      '      $queryName(_query.withCte(name, subquery));',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName withCount<R, F>(\n'
      '    RelationRef<$className, R, F> relation, {\n'
      '    String? as,\n'
      '  }) =>\n'
      '      $queryName(_query.withCount(relation, as: as));',
    );
    buffer.writeln();
    buffer.writeln(
      '  Future<Map<$className, Map<String, int>>> toCounts() => _query.toCounts();',
    );
    buffer.writeln();
    buffer.writeln(
      '  $queryName union(\n'
      '    SubquerySource other, {\n'
      '    SetOperator operator = SetOperator.union,\n'
      '  }) =>\n'
      '      $queryName(_query.union(other, operator: operator));',
    );
    buffer.writeln();
    buffer.writeln(
      '  Future<int> update(\n'
      '    List<Assignment> Function($fieldsClass) assignments, {\n'
      '    Object? expectedVersion,\n'
      '  }) =>\n'
      '      _query.update(\n'
      '        assignments($fieldsInstance),\n'
      '        expectedVersion: expectedVersion,\n'
      '      );',
    );
    buffer.writeln('}');
    buffer.writeln();
  }

  void _writeGateway(
    StringBuffer buffer,
    _EntityContext context,
    String gateway,
    String queryName,
    String fieldsClass,
    String fieldsInstance,
    String metaName,
    String insertName,
  ) {
    final className = context.className;
    buffer.writeln('final class $gateway {');
    buffer.writeln('  const $gateway._();');
    buffer.writeln();
    buffer.writeln(
      '  static final EntityRepository<$className> _repository = '
      'EntityRepository($metaName);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static String toSql(Predicate Function($fieldsClass) predicate) => '
      'where(predicate).toSql();',
    );
    for (final relation in context.relations) {
      buffer.writeln(
        '  static final RelationRef<$className, ${relation.target}, '
        '${relation.targetFieldsClass}> ${relation.property} = '
        'RelationRef<$className, ${relation.target}, '
        '${relation.targetFieldsClass}>(',
      );
      buffer.writeln('    parent: $metaName,');
      buffer.writeln('    target: ${relation.targetMeta},');
      buffer.writeln('    fields: ${relation.targetFields},');
      buffer.writeln('    kind: RelationKind.${relation.kind},');
      buffer.writeln("    property: '${_escape(relation.property)}',");
      buffer.writeln("    localKey: '${_escape(relation.localKey)}',");
      buffer.writeln("    foreignKey: '${_escape(relation.foreignKey)}',");
      if (relation.localKeys.length > 1) {
        buffer.writeln(
          '    localKeys: const ['
          '${relation.localKeys.map((key) => "'${_escape(key)}'").join(', ')}],',
        );
        buffer.writeln(
          '    foreignKeys: const ['
          '${relation.foreignKeys.map((key) => "'${_escape(key)}'").join(', ')}],',
        );
      }
      buffer.writeln(
        '    localValue: (entity) => entity.${relation.parentValueProperty},',
      );
      buffer.writeln(
        '    targetValue: (entity) => entity.${relation.targetValueProperty},',
      );
      final through = relation.throughTable;
      if (through != null) {
        final sourceProperty =
            relation.sourceKeyProperty ?? relation.parentValueProperty;
        buffer.writeln('    through: ManyToManyMeta(');
        buffer.writeln("      table: '${_escape(through)}',");
        buffer.writeln("      alias: '${_escape(through)}',");
        buffer.writeln(
          "      sourceKey: '${_escape(relation.throughSourceKey!)}',",
        );
        buffer.writeln(
          "      targetKey: '${_escape(relation.throughTargetKey!)}',",
        );
        buffer.writeln(
          '      sourceValue: (entity) => entity.$sourceProperty,',
        );
        buffer.writeln('    ),');
      }
      buffer.writeln('  );');
      buffer.writeln();
    }
    buffer.writeln(
      '  static $queryName query() => $queryName(_query());',
    );
    buffer.writeln();
    buffer.writeln(
      '  static EntityQuery<$className> _query() => EntityQuery<$className>(\n'
      '    OrmContext.session,\n'
      '    $metaName,\n'
      '    fieldsSetter: (fields) => fields($fieldsClass($metaName)),\n'
      '  );',
    );
    buffer.writeln();
    buffer.writeln(
      '  static $queryName where('
      'Predicate Function($fieldsClass) predicate) => '
      'query().where(predicate);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static $queryName join<R, F>(\n'
      '    RelationRef<$className, R, F> relation, {\n'
      '    JoinType type = JoinType.inner,\n'
      '    String? alias,\n'
      '    Predicate Function(F fields)? on,\n'
      '    Predicate Function(F fields)? where,\n'
      '    bool withDeleted = false,\n'
      '  }) =>\n'
      '      query().join(\n'
      '        relation,\n'
      '        type: type,\n'
      '        alias: alias,\n'
      '        on: on,\n'
      '        where: where,\n'
      '        withDeleted: withDeleted,\n'
      '      );',
    );
    buffer.writeln();
    buffer.writeln(
      '  static $queryName alias(String alias) => query().alias(alias);',
    );
    buffer.writeln();
    buffer.writeln('  static $queryName distinct() => query().distinct();');
    buffer.writeln();
    buffer.writeln(
      '  static ProjectedQuery<$className, $fieldsClass> selectJoin<R, F>(\n'
      '    RelationRef<$className, R, F> relation,\n'
      '    List<Selection> Function($fieldsClass base, F joined) selections, {\n'
      '    JoinType type = JoinType.inner,\n'
      '    String? alias,\n'
      '    Predicate Function(F fields)? on,\n'
      '    Predicate Function(F fields)? where,\n'
      '    bool withDeleted = false,\n'
      '  }) =>\n'
      '      query()\n'
      '          .join(\n'
      '            relation,\n'
      '            type: type,\n'
      '            alias: alias,\n'
      '            on: on,\n'
      '            where: where,\n'
      '            withDeleted: withDeleted,\n'
      '          )\n'
      '          .selectJoin(relation, selections, alias: alias);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static Future<$className?> findByPk(Object id) => '
      '_repository.findByPk(id);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static Future<$className> insert($insertName values) => '
      '_repository.insert(values);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static Future<List<$className>> insertMany(\n'
      '    List<$insertName> values, {\n'
      '    int maxParameters = 30000,\n'
      '  }) =>\n'
      '      _repository.insertMany(values, maxParameters: maxParameters);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static Future<$className?> upsert(\n'
      '    $insertName values, {\n'
      '    required List<String> conflictColumns,\n'
      '    List<String> updateColumns = const [],\n'
      '    bool updateAll = false,\n'
      '  }) =>\n'
      '      _repository.upsert(\n'
      '        values,\n'
      '        conflictColumns: conflictColumns,\n'
      '        updateColumns: updateColumns,\n'
      '        updateAll: updateAll,\n'
      '      );',
    );
    buffer.writeln();
    buffer.writeln(
      '  static Future<List<$className>> upsertMany(\n'
      '    List<$insertName> values, {\n'
      '    required List<String> conflictColumns,\n'
      '    List<String> updateColumns = const [],\n'
      '    bool updateAll = false,\n'
      '    int maxParameters = 30000,\n'
      '  }) =>\n'
      '      _repository.upsertMany(\n'
      '        values,\n'
      '        conflictColumns: conflictColumns,\n'
      '        updateColumns: updateColumns,\n'
      '        updateAll: updateAll,\n'
      '        maxParameters: maxParameters,\n'
      '      );',
    );
    buffer.writeln();
    buffer.writeln(
      '  static ProjectedQuery<$className, $fieldsClass> select(\n'
      '          List<Selection> Function($fieldsClass) selections) =>\n'
      '      query().select(selections);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static Future<Page<$className>> paginate({\n'
      '    int page = 1,\n'
      '    int pageSize = 20,\n'
      '  }) => query().paginate(page: page, pageSize: pageSize);',
    );
    buffer.writeln();
    buffer.writeln(
      '  static Future<CursorPage<$className>> paginateAfter({\n'
      '    Object? cursor,\n'
      '    int limit = 20,\n'
      '    bool ascending = true,\n'
      '  }) => query().paginateAfter(\n'
      '        cursor: cursor,\n'
      '        limit: limit,\n'
      '        ascending: ascending,\n'
      '      );',
    );
    buffer.writeln();
    buffer.writeln('  static Future<int> count() => query().count();');
    buffer.writeln();
    buffer.writeln(
      '  static Future<int> nextId() => OrmContext.session.ids.nextId();',
    );
    buffer.writeln('}');
    buffer.writeln();
  }

  String _columnMeta(_ColumnSpec column) {
    final args = <String>[
      "name: '${_escape(column.name)}'",
      "property: '${_escape(column.property)}'",
      'type: ColumnType.${column.type}',
    ];
    if (column.nullable) args.add('nullable: true');
    if (column.primaryKey) args.add('primaryKey: true');
    if (column.idStrategy != null) {
      args.add('idStrategy: IdStrategy.${column.idStrategy}');
    }
    if (column.createdAt) args.add('createdAt: true');
    if (column.updatedAt) args.add('updatedAt: true');
    if (column.version) args.add('version: true');
    if (column.softDelete) args.add('softDelete: true');
    if (column.unique) args.add('unique: true');
    if (column.length != null) args.add('length: ${column.length}');
    if (column.elementType != null) {
      args.add('elementType: ColumnType.${column.elementType}');
    }
    if (column.defaultValue != null) {
      args.add('defaultValue: ${_literal(column.defaultValue!)}');
    }
    if (column.vectorDimensions != null) {
      args.add('vectorDimensions: ${column.vectorDimensions}');
    }
    if (column.vectorHalf) args.add('vectorHalf: true');
    return 'ColumnMeta(${args.join(', ')})';
  }

  String _relationMeta(_RelationSpec relation) {
    final args = <String>[
      'kind: RelationKind.${relation.kind}',
      "property: '${_escape(relation.property)}'",
      'target: ${relation.target}',
      "foreignKey: '${_escape(relation.foreignKey)}'",
      "localKey: '${_escape(relation.localKey)}'",
    ];
    return 'RelationMeta(${args.join(', ')})';
  }

  String _indexMeta(_IndexSpec index) {
    final columnList = index.columns.map((c) => "'${_escape(c)}'").join(', ');
    final args = <String>[
      'columns: [$columnList]',
      if (index.unique) 'unique: true',
      'method: IndexMethod.${index.method}',
    ];
    if (index.name != null) {
      args.insert(1, "name: '${_escape(index.name!)}'");
    }
    if (index.opclass != null) {
      args.add('opclass: IndexOpclass.${index.opclass}');
    }
    if (index.options.isNotEmpty) {
      final entries = index.options.entries
          .map((entry) => "'${_escape(entry.key)}': '${_escape(entry.value)}'")
          .join(', ');
      args.add('options: const {$entries}');
    }
    return 'IndexMeta(${args.join(', ')})';
  }

  String _readExpression(_ColumnSpec column) {
    final name = column.name;
    final nullable = column.nullable;
    switch (column.type) {
      case 'bigint':
      case 'integer':
        if (column.dartType.startsWith('BigInt')) {
          return nullable
              ? "row.getIntOrNull('$name') == null ? null : BigInt.from(row.getInt('$name'))"
              : "BigInt.from(row.getInt('$name'))";
        }
        return nullable ? "row.getIntOrNull('$name')" : "row.getInt('$name')";
      case 'doublePrecision':
        return nullable
            ? "row.getDoubleOrNull('$name')"
            : "row.getDouble('$name')";
      case 'boolean':
        return nullable ? "row.getBoolOrNull('$name')" : "row.getBool('$name')";
      case 'timestamptz':
      case 'date':
      case 'time':
        return nullable
            ? "row.getDateTimeOrNull('$name')"
            : "row.getDateTime('$name')";
      case 'jsonb':
        final isList = column.dartType.startsWith('List');
        if (isList) {
          final element = column.elementDartType ?? 'Object?';
          final base = "row.getListOrNull('$name')";
          return nullable
              ? '$base?.cast<$element>()'
              : '$base!.cast<$element>()';
        }
        return nullable
            ? "row.getMapOrNull('$name')"
            : "row.getMapOrNull('$name')!";
      case 'bytea':
        return nullable
            ? "row['$name'] as Uint8List?"
            : "row['$name'] as Uint8List";
      case 'array':
        final elementType = column.elementDartType!;
        return nullable
            ? "row.getListOrNull('$name')?.cast<$elementType>()"
            : "row.getListOrNull('$name')!.cast<$elementType>()";
      case 'vector':
        return nullable
            ? "parseVector(row['$name'])"
            : "parseVector(row['$name'])!";
      case 'text':
      case 'uuid':
        if (column.enumName != null) {
          final enumName = column.enumName!;
          if (nullable) {
            return "row.getStringOrNull('$name') == null "
                "? null "
                ": $enumName.values.byName(row.getString('$name'))";
          }
          return "$enumName.values.byName(row.getString('$name'))";
        }
        return nullable
            ? "row.getStringOrNull('$name')"
            : "row.getString('$name')";
      default:
        throw InvalidGenerationSourceError(
          'Unsupported column type ${column.type} for ${column.property}.',
        );
    }
  }
}

final class _EntityContext {
  _EntityContext({
    required this.className,
    required this.table,
    required this.gateway,
    required this.columns,
    required this.relations,
    required this.indexes,
    this.schema,
  });

  final String className;
  final String table;
  final String? schema;
  final String gateway;
  final List<_ColumnSpec> columns;
  final List<_RelationSpec> relations;
  final List<_IndexSpec> indexes;

  static _EntityContext from(ClassElement clazz, ConstantReader annotation) {
    final className = clazz.displayName;
    final table = annotation.peek('name')?.stringValue ?? _snake(className);
    final schema = annotation.peek('schema')?.stringValue;
    final gateway =
        annotation.peek('gateway')?.stringValue ?? _pluralize(className);

    final columns = <_ColumnSpec>[];
    final relations = <_RelationSpec>[];
    final fields = clazz.fields
        .where((field) => !field.isStatic)
        .toList(growable: false);

    for (final field in fields) {
      final hasMany = _annotation(field, 'HasMany');
      final hasOne = _annotation(field, 'HasOne');
      final belongsTo = _annotation(field, 'BelongsTo');
      final manyToMany = _annotation(field, 'ManyToMany');
      if (hasMany != null ||
          hasOne != null ||
          belongsTo != null ||
          manyToMany != null) {
        relations.add(
          _relationFrom(
            field,
            currentClass: clazz,
            hasMany: hasMany,
            hasOne: hasOne,
            belongsTo: belongsTo,
            manyToMany: manyToMany,
          ),
        );
        continue;
      }

      final id = _annotation(field, 'Id');
      final snowflake = _annotation(field, 'SnowflakeId');
      final column = _annotation(field, 'Column');
      final createdAt = _annotation(field, 'CreatedAt');
      final updatedAt = _annotation(field, 'UpdatedAt');
      final version = _annotation(field, 'Version');
      final softDelete = _annotation(field, 'SoftDelete');
      final jsonb = _annotation(field, 'Jsonb');
      final uuid = _annotation(field, 'Uuid');
      final date = _annotation(field, 'Date');
      final vector = _annotation(field, 'Vector');

      columns.add(
        _ColumnSpec.from(
          field,
          clazz: clazz,
          id: id,
          snowflake: snowflake,
          column: column,
          createdAt: createdAt,
          updatedAt: updatedAt,
          version: version,
          softDelete: softDelete,
          jsonb: jsonb,
          uuid: uuid,
          date: date,
          vector: vector,
        ),
      );
    }

    final primaryKeys = columns.where((column) => column.primaryKey).toList();
    if (primaryKeys.isEmpty) {
      throw InvalidGenerationSourceError(
        'Entity $className must declare at least one @Id field.',
        element: clazz,
      );
    }
    if (primaryKeys.length > 1) {
      final generated = primaryKeys.where(
        (column) => column.idStrategy != null &&
            column.idStrategy != 'assigned',
      );
      if (generated.isNotEmpty) {
        throw InvalidGenerationSourceError(
          'Entity $className uses a composite key, so every @Id field must use '
          'IdStrategy.assigned.',
          element: clazz,
        );
      }
    }

    final indexes = <_IndexSpec>[];
    for (final metadata in clazz.metadata.annotations) {
      final value = metadata.computeConstantValue();
      if (value?.type?.getDisplayString() != 'Index') continue;
      final reader = ConstantReader(value);
      final columnsReader = reader.peek('columns')?.listValue ?? const [];
      final optionsReader = reader.peek('options');
      final options = <String, String>{};
      if (optionsReader != null && optionsReader.isMap) {
        for (final entry in optionsReader.mapValue.entries) {
          options[ConstantReader(entry.key).stringValue] = ConstantReader(
            entry.value,
          ).stringValue;
        }
      }
      final columnNames = columnsReader
          .map((value) => ConstantReader(value).stringValue)
          .whereType<String>()
          .toList(growable: false);
      indexes.add(
        _IndexSpec(
          // `@Index` accepts entity properties; the DDL needs column names.
          columns: [
            for (final name in columnNames)
              _resolveIndexColumn(columns, name),
          ],
          name: reader.peek('name')?.stringValue,
          unique: reader.peek('unique')?.boolValue ?? false,
          method: _enumName(reader.peek('method'), 'btree'),
          opclass: _optionalEnumName(reader.peek('opclass')),
          options: options,
        ),
      );
    }

    return _EntityContext(
      className: className,
      table: table,
      schema: schema,
      gateway: gateway,
      columns: columns,
      relations: relations,
      indexes: indexes,
    );
  }

  static _RelationSpec _relationFrom(
    FieldElement field, {
    required ClassElement currentClass,
    required DartObject? hasMany,
    required DartObject? hasOne,
    required DartObject? belongsTo,
    required DartObject? manyToMany,
  }) {
    final annotation = manyToMany ?? hasMany ?? hasOne ?? belongsTo!;
    final kind = manyToMany != null
        ? 'manyToMany'
        : hasMany != null
        ? 'hasMany'
        : hasOne != null
        ? 'hasOne'
        : 'belongsTo';
    final reader = ConstantReader(annotation);

    final targetType = hasMany != null || manyToMany != null
        ? (field.type is InterfaceType &&
                  (field.type as InterfaceType).typeArguments.isNotEmpty
              ? (field.type as InterfaceType).typeArguments.first
              : field.type)
        : field.type;
    final targetClass = _classOf(targetType);
    if (targetClass == null) {
      throw InvalidGenerationSourceError(
        'Relation ${field.displayName} must target an entity class.',
        element: field,
      );
    }

    final currentPk = _primaryKeyField(currentClass, field);
    final targetPk = _primaryKeyField(targetClass, field);
    final currentKeys = _idColumnNames(currentClass);
    final targetKeys = _idColumnNames(targetClass);
    final target = targetClass.displayName;

    if (kind == 'manyToMany') {
      return _manyToManyRelation(
        field: field,
        reader: reader,
        currentClass: currentClass,
        targetClass: targetClass,
        currentPk: currentPk,
        targetPk: targetPk,
      );
    }

    late final String foreignKey;
    late final String localKey;
    late final String parentValueProperty;
    late final String targetValueProperty;

    if (kind == 'belongsTo') {
      foreignKey =
          reader.peek('foreignKey')?.stringValue ??
          '${_snake(field.displayName)}_id';
      localKey =
          reader.peek('localKey')?.stringValue ??
          _columnName(targetClass, targetPk.displayName, field);
      parentValueProperty = _columnProperty(currentClass, foreignKey);
      targetValueProperty = targetPk.displayName;
    } else {
      final inverse = _findBelongsTo(targetClass, currentClass.displayName);
      String? inferredForeignKey;
      if (inverse != null) {
        final inverseAnnotation = _annotation(inverse, 'BelongsTo');
        inferredForeignKey = inverseAnnotation == null
            ? null
            : ConstantReader(inverseAnnotation).peek('foreignKey')?.stringValue;
        inferredForeignKey ??= '${_snake(inverse.displayName)}_id';
      }
      foreignKey =
          reader.peek('foreignKey')?.stringValue ??
          inferredForeignKey ??
          '${_snake(currentClass.displayName)}_id';
      localKey =
          reader.peek('localKey')?.stringValue ??
          _columnName(currentClass, currentPk.displayName, field);
      parentValueProperty = currentPk.displayName;
      targetValueProperty = _columnProperty(targetClass, foreignKey);
    }

    final explicitLocal =
        reader.peek('localKeys')?.listValue
            .map((value) => ConstantReader(value).stringValue)
            .whereType<String>()
            .toList() ??
        const <String>[];
    final explicitForeign =
        reader.peek('foreignKeys')?.listValue
            .map((value) => ConstantReader(value).stringValue)
            .whereType<String>()
            .toList() ??
        const <String>[];

    // A relation between two composite-key entities links every key column
    // unless the annotation lists the pairs explicitly.
    final composite =
        kind != 'manyToMany' &&
        currentKeys.length > 1 &&
        targetKeys.length == currentKeys.length;
    final localKeys = explicitLocal.isNotEmpty
        ? explicitLocal
        : composite
        ? (kind == 'belongsTo' ? targetKeys : currentKeys)
        : <String>[];
    final foreignKeys = explicitForeign.isNotEmpty
        ? explicitForeign
        : composite
        ? (kind == 'belongsTo' ? currentKeys : targetKeys)
        : <String>[];

    return _RelationSpec(
      kind: kind,
      property: field.displayName,
      target: target,
      targetMeta: '\$${target}Meta',
      targetFieldsClass: '\$${target}Fields',
      targetFields: '\$${_lowerFirst(target)}Fields',
      foreignKey: localKeys.isEmpty ? foreignKey : localKeys.first,
      localKey: foreignKeys.isEmpty ? localKey : foreignKeys.first,
      parentValueProperty: parentValueProperty,
      targetValueProperty: targetValueProperty,
      isList: kind == 'hasMany',
      localKeys: localKeys,
      foreignKeys: foreignKeys,
    );
  }

  static _RelationSpec _manyToManyRelation({
    required FieldElement field,
    required ConstantReader reader,
    required ClassElement currentClass,
    required ClassElement targetClass,
    required FieldElement currentPk,
    required FieldElement targetPk,
  }) {
    final target = targetClass.displayName;
    final table = reader.peek('table')?.stringValue;
    if (table == null || table.trim().isEmpty) {
      throw InvalidGenerationSourceError(
        '@ManyToMany on ${field.displayName} needs an explicit table name.',
        element: field,
      );
    }
    final sourceKey =
        reader.peek('sourceKey')?.stringValue ??
        '${_snake(currentClass.displayName)}_id';
    final targetKey =
        reader.peek('targetKey')?.stringValue ??
        '${_snake(targetClass.displayName)}_id';
    final sourceProperty = reader.peek('sourceProperty')?.stringValue;
    final targetProperty = reader.peek('targetProperty')?.stringValue;

    return _RelationSpec(
      kind: 'manyToMany',
      property: field.displayName,
      target: target,
      targetMeta: '\$${target}Meta',
      targetFieldsClass: '\$${target}Fields',
      targetFields: '\$${_lowerFirst(target)}Fields',
      foreignKey: targetKey,
      localKey: sourceKey,
      parentValueProperty: currentPk.displayName,
      targetValueProperty: targetPk.displayName,
      isList: true,
      throughTable: table,
      throughSourceKey: sourceKey,
      throughTargetKey: targetKey,
      sourceKeyProperty: sourceProperty,
      targetKeyProperty: targetProperty,
    );
  }
}

final class _ColumnSpec {
  _ColumnSpec({
    required this.property,
    required this.name,
    required this.type,
    required this.dartType,
    required this.nullable,
    required this.primaryKey,
    required this.idStrategy,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    required this.softDelete,
    required this.unique,
    required this.length,
    required this.defaultValue,
    required this.enumName,
    required this.elementType,
    required this.elementDartType,
    this.vectorDimensions,
    this.vectorHalf = false,
  });

  final String property;
  final String name;
  final String type;
  final String dartType;
  final bool nullable;
  final bool primaryKey;
  final String? idStrategy;
  final bool createdAt;
  final bool updatedAt;
  final bool version;
  final bool softDelete;
  final bool unique;
  final int? length;
  final Object? defaultValue;
  final String? enumName;
  final String? elementType;
  final String? elementDartType;
  final int? vectorDimensions;
  final bool vectorHalf;

  static _ColumnSpec from(
    FieldElement field, {
    required ClassElement clazz,
    required DartObject? id,
    required DartObject? snowflake,
    required DartObject? column,
    required DartObject? createdAt,
    required DartObject? updatedAt,
    required DartObject? version,
    required DartObject? softDelete,
    DartObject? jsonb,
    DartObject? uuid,
    DartObject? date,
    DartObject? vector,
  }) {
    final columnReader = column == null ? null : ConstantReader(column);
    final idReader = id == null ? null : ConstantReader(id);
    final dartType = field.type.getDisplayString();
    final nullable = field.type.nullabilitySuffix == NullabilitySuffix.question;

    final property = field.displayName;
    final name = columnReader?.peek('name')?.stringValue ?? _snake(property);

    final isPrimary = id != null || snowflake != null;
    final strategy = snowflake != null
        ? 'snowflake'
        : id == null
        ? null
        : _enumName(idReader?.peek('strategy'), 'autoIncrement');

    String type;
    String? enumName;
    String? elementType;
    String? elementDartType;

    if (createdAt != null || updatedAt != null || softDelete != null) {
      type = 'timestamptz';
    } else if (version != null) {
      type = 'integer';
    } else if (_isEnum(field.type)) {
      type = 'text';
      enumName = _typeName(field.type);
    } else if (_isList(field.type)) {
      final element = (field.type as InterfaceType).typeArguments.first;
      final base = _typeInfo(element);
      type = 'array';
      elementType = base.$1;
      elementDartType = _typeName(element);
    } else {
      final info = _typeInfo(field.type);
      type = info.$1;
      enumName = info.$2;
    }

    if (jsonb != null && type == 'array') {
      type = 'jsonb';
    }
    if (uuid != null) {
      type = 'uuid';
    }
    if (date != null) {
      type = 'date';
    }
    int? vectorDimensions;
    var vectorHalf = false;
    if (vector != null) {
      if (!_isList(field.type)) {
        throw InvalidGenerationSourceError(
          '@Vector requires a List<double> field (${field.displayName}).',
          element: field,
        );
      }
      final reader = ConstantReader(vector);
      type = 'vector';
      vectorDimensions = reader.peek('dimensions')?.intValue;
      vectorHalf = reader.peek('half')?.boolValue ?? false;
    }

    return _ColumnSpec(
      property: property,
      name: name,
      type: type,
      dartType: dartType,
      nullable: nullable,
      primaryKey: isPrimary,
      idStrategy: strategy,
      createdAt: createdAt != null,
      updatedAt: updatedAt != null,
      version: version != null,
      softDelete: softDelete != null,
      unique: columnReader?.peek('unique')?.boolValue ?? false,
      length: columnReader?.peek('length')?.intValue,
      defaultValue: columnReader?.peek('defaultValue')?.objectValue,
      enumName: enumName,
      elementType: elementType,
      elementDartType: elementDartType,
      vectorDimensions: vectorDimensions,
      vectorHalf: vectorHalf,
    );
  }
}

final class _RelationSpec {
  const _RelationSpec({
    required this.kind,
    required this.property,
    required this.target,
    required this.targetMeta,
    required this.targetFieldsClass,
    required this.targetFields,
    required this.foreignKey,
    required this.localKey,
    required this.parentValueProperty,
    required this.targetValueProperty,
    required this.isList,
    this.throughTable,
    this.throughSourceKey,
    this.throughTargetKey,
    this.sourceKeyProperty,
    this.targetKeyProperty,
    this.localKeys = const [],
    this.foreignKeys = const [],
  });

  final String kind;
  final String property;
  final String target;
  final String targetMeta;
  final String targetFieldsClass;
  final String targetFields;
  final String foreignKey;
  final String localKey;
  final String parentValueProperty;
  final String targetValueProperty;
  final bool isList;

  /// Join table for a many-to-many relation.
  final String? throughTable;
  final String? throughSourceKey;
  final String? throughTargetKey;

  /// Property names on the entity used to populate the join keys.
  final String? sourceKeyProperty;
  final String? targetKeyProperty;

  /// Composite relation key pairs; empty for single-column relations.
  final List<String> localKeys;
  final List<String> foreignKeys;
}

final class _IndexSpec {
  const _IndexSpec({
    required this.columns,
    required this.method,
    this.name,
    this.unique = false,
    this.opclass,
    this.options = const {},
  });

  final List<String> columns;
  final String? name;
  final bool unique;
  final String method;
  final String? opclass;
  final Map<String, String> options;
}

ClassElement? _classOf(DartType type) {
  if (type is InterfaceType && type.element is ClassElement) {
    return type.element as ClassElement;
  }
  return null;
}

FieldElement _fieldByName(ClassElement clazz, String name, Element context) {
  for (final field in clazz.fields) {
    if (!field.isStatic && field.displayName == name) return field;
  }
  throw InvalidGenerationSourceError(
    'Field $name not found on ${clazz.displayName}.',
    element: context,
  );
}

FieldElement _primaryKeyField(ClassElement clazz, Element context) {
  for (final field in clazz.fields) {
    if (field.isStatic) continue;
    if (_annotation(field, 'Id') != null ||
        _annotation(field, 'SnowflakeId') != null) {
      return field;
    }
  }
  for (final field in clazz.fields) {
    if (!field.isStatic && field.displayName == 'id') return field;
  }
  throw InvalidGenerationSourceError(
    'Entity ${clazz.displayName} must declare an @Id field.',
    element: context,
  );
}

String _columnName(ClassElement clazz, String property, Element context) {
  final field = _fieldByName(clazz, property, context);
  final column = _annotation(field, 'Column');
  return column == null
      ? _snake(property)
      : ConstantReader(column).peek('name')?.stringValue ?? _snake(property);
}

String _columnProperty(ClassElement clazz, String columnName) {
  for (final field in clazz.fields) {
    if (field.isStatic) continue;
    final column = _annotation(field, 'Column');
    final name = column == null
        ? _snake(field.displayName)
        : ConstantReader(column).peek('name')?.stringValue ??
              _snake(field.displayName);
    if (name == columnName) return field.displayName;
  }
  return _camel(columnName);
}

/// Maps an `@Index` entry to a column name.
///
/// Entries may be either the column name or the Dart property; property names
/// are translated so generated DDL never quotes a property as a column.
String _resolveIndexColumn(List<_ColumnSpec> columns, String name) {
  for (final column in columns) {
    if (column.name == name) return name;
    if (column.property == name) return column.name;
  }
  return name;
}

/// Column names of every `@Id` field, in declaration order.
List<String> _idColumnNames(ClassElement clazz) {
  return [
    for (final field in clazz.fields)
      if (!field.isStatic &&
          (_annotation(field, 'Id') != null ||
              _annotation(field, 'SnowflakeId') != null))
        _columnName(clazz, field.displayName, field),
  ];
}

FieldElement? _findBelongsTo(ClassElement target, String currentClassName) {
  for (final field in target.fields) {
    if (field.isStatic) continue;
    if (_annotation(field, 'BelongsTo') == null) continue;
    if (_typeName(field.type) == currentClassName) return field;
  }
  return null;
}

String _camel(String value) {
  final parts = value.split('_');
  if (parts.isEmpty) return value;
  final buffer = StringBuffer(parts.first);
  for (final part in parts.skip(1)) {
    if (part.isEmpty) continue;
    buffer.write(part[0].toUpperCase());
    buffer.write(part.substring(1));
  }
  return buffer.toString();
}

(String, String?) _typeInfo(DartType type) {
  if (type.isDartCoreInt) return ('bigint', null);
  if (type.isDartCoreDouble) return ('doublePrecision', null);
  if (type.isDartCoreNum) return ('doublePrecision', null);
  if (type.isDartCoreString) return ('text', null);
  if (type.isDartCoreBool) return ('boolean', null);

  final name = _typeName(type);
  if (name == 'DateTime') return ('timestamptz', null);
  if (name == 'Uint8List') return ('bytea', null);
  if (name == 'BigInt') return ('bigint', null);
  if (_isMap(type)) return ('jsonb', null);
  if (_isEnum(type)) return ('text', null);
  if (_isList(type)) return ('array', null);
  throw InvalidGenerationSourceError(
    'Unsupported field type ${type.getDisplayString()}.',
  );
}

bool _isEnum(DartType type) =>
    type is InterfaceType && type.element is EnumElement;

bool _isList(DartType type) =>
    type is InterfaceType && type.element.name == 'List';

bool _isMap(DartType type) =>
    type is InterfaceType && type.element.name == 'Map';

DartObject? _annotation(Element element, String typeName) {
  for (final metadata in element.metadata.annotations) {
    final value = metadata.computeConstantValue();
    if (value?.type?.getDisplayString() == typeName) return value;
  }
  return null;
}

String _enumName(ConstantReader? reader, String fallback) {
  return _optionalEnumName(reader) ?? fallback;
}

String? _optionalEnumName(ConstantReader? reader) {
  if (reader == null || reader.isNull) return null;
  final revived = reader.revive();
  final accessor = revived.accessor;
  final dot = accessor.lastIndexOf('.');
  return dot == -1 ? accessor : accessor.substring(dot + 1);
}

String _typeName(DartType type) {
  final display = type.getDisplayString();
  return display.endsWith('?')
      ? display.substring(0, display.length - 1)
      : display;
}

String _lowerFirst(String value) {
  if (value.isEmpty) return value;
  return value[0].toLowerCase() + value.substring(1);
}

String _snake(String value) {
  final buffer = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final char = value[i];
    final isUpper = char.toUpperCase() == char && char.toLowerCase() != char;
    if (isUpper && i > 0) buffer.write('_');
    buffer.write(char.toLowerCase());
  }
  return buffer.toString();
}

String _pluralize(String name) {
  if (name.endsWith('y') &&
      !name.endsWith('ay') &&
      !name.endsWith('ey') &&
      !name.endsWith('oy')) {
    return '${name.substring(0, name.length - 1)}ies';
  }
  if (name.endsWith('s') ||
      name.endsWith('x') ||
      name.endsWith('z') ||
      name.endsWith('ch') ||
      name.endsWith('sh')) {
    return '${name}es';
  }
  return '${name}s';
}

String _escape(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

String _literal(Object value) {
  if (value is String) return "'${_escape(value)}'";
  if (value is num || value is bool) return value.toString();
  throw InvalidGenerationSourceError(
    'Unsupported default value type ${value.runtimeType}.',
  );
}
