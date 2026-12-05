import 'dart:io';

import 'package:args/args.dart';
import 'package:serinus_orm/serinus_orm.dart';

/// Commands supported by [runMigrations].
enum MigrationCommand { up, down, status, generate, help }

/// Parses the first positional argument into a [MigrationCommand].
MigrationCommand parseMigrationCommand(List<String> arguments) {
  if (arguments.isEmpty) return MigrationCommand.help;
  final command = arguments.first;
  return switch (command) {
    'up' => MigrationCommand.up,
    'down' => MigrationCommand.down,
    'status' => MigrationCommand.status,
    'generate' => MigrationCommand.generate,
    'help' || '--help' || '-h' => MigrationCommand.help,
    _ => throw FormatException('Unknown migration command "$command".'),
  };
}

/// Runs a migration command against [config].
///
/// Call this from an application-owned `bin/migrate.dart`:
///
/// ```dart
/// Future<void> main(List<String> args) async {
///   final code = await runMigrations(
///     args,
///     config: OrmConfig.postgresFromUrl(env.databaseUrl),
///     migrations: appMigrations,
///     entities: appOrmEntities,
///     migrationsDirectory: 'lib/migrations',
///   );
///   exit(code);
/// }
/// ```
Future<int> runMigrations(
  List<String> arguments, {
  required OrmConfig config,
  List<Migration> migrations = const [],
  List<EntityMeta<Object?>> entities = const [],
  String? migrationsDirectory,
  MigrationStore? store,
  IOSink? out,
  IOSink? err,
}) async {
  final output = out ?? stdout;
  final errors = err ?? stderr;
  OrmNaming.tablePrefix = config.tablePrefix;

  final parser = _buildParser();
  late final ArgResults results;
  try {
    results = parser.parse(arguments);
  } on FormatException catch (error) {
    errors.writeln(error.message);
    errors.writeln(parser.usage);
    return 2;
  }

  final command = switch (results.command?.name) {
    'up' => MigrationCommand.up,
    'down' => MigrationCommand.down,
    'status' => MigrationCommand.status,
    'generate' => MigrationCommand.generate,
    _ => MigrationCommand.help,
  };

  if (command == MigrationCommand.help) {
    output.writeln(_usage(parser));
    return 0;
  }

  Orm? orm;
  try {
    orm = await Orm.connect(config);
    switch (command) {
      case MigrationCommand.up:
        final runner = MigrationRunner(migrations: migrations, store: store);
        final report = await runner.apply(orm);
        if (report.applied.isEmpty) {
          output.writeln('Already up to date.');
        } else {
          for (final version in report.applied) {
            output.writeln('Applied $version');
          }
        }
        return 0;
      case MigrationCommand.down:
        final runner = MigrationRunner(migrations: migrations, store: store);
        final version = await runner.rollbackLast(orm);
        if (version == null) {
          output.writeln('No applied migration to roll back.');
        } else {
          output.writeln('Rolled back $version');
        }
        return 0;
      case MigrationCommand.status:
        final runner = MigrationRunner(migrations: migrations, store: store);
        final status = await runner.status(orm);
        output.writeln('Applied:');
        if (status.applied.isEmpty) output.writeln('  (none)');
        for (final version in status.applied) {
          output.writeln('  $version');
        }
        output.writeln('Pending:');
        if (status.pending.isEmpty) output.writeln('  (none)');
        for (final version in status.pending) {
          output.writeln('  $version');
        }
        return 0;
      case MigrationCommand.generate:
        if (entities.isEmpty) {
          errors.writeln(
            'generate requires the application entity metadata. '
            'Pass entities: appOrmEntities to runMigrations.',
          );
          return 2;
        }
        final directory = Directory(
          results.command?.option('dir') ??
              migrationsDirectory ??
              'migrations',
        );
        await directory.create(recursive: true);

        final introspector = const PostgresSchemaIntrospector();
        final current = await introspector.read(orm.session);
        final desired = SchemaSnapshot.fromEntities(entities);
        final diff = SchemaDiffer.diff(
          current: current,
          desired: desired,
          allowDestructive:
              results.command?.flag('allow-destructive') ?? false,
        );
        if (diff.isEmpty) {
          output.writeln('No schema changes.');
          return 0;
        }

        final name = results.command?.option('name') ?? 'auto_schema';
        final version = _timestampVersion();
        final code = const MigrationCodeGenerator().generate(
          version: version,
          name: name,
          diff: diff,
        );
        final file = File(
          '${directory.path}/${version}_${_safeFileName(name)}.dart',
        );
        await file.writeAsString(code);
        output.writeln('Generated ${file.path}');
        output.writeln(
          'Add ${_className(version)}() to your appMigrations list.',
        );
        return 0;
      case MigrationCommand.help:
        output.writeln(_usage(parser));
        return 0;
    }
  } on Object catch (error) {
    errors.writeln('Migration failed: $error');
    return 1;
  } finally {
    await orm?.close();
  }
}

ArgParser _buildParser() {
  return ArgParser()
    ..addCommand('up', ArgParser())
    ..addCommand('down', ArgParser())
    ..addCommand('status', ArgParser())
    ..addCommand(
      'generate',
      ArgParser()
        ..addOption('name', abbr: 'n', defaultsTo: 'auto_schema')
        ..addOption('dir', abbr: 'd')
        ..addFlag('allow-destructive', negatable: false),
    )
    ..addFlag('help', abbr: 'h', negatable: false);
}

String _usage(ArgParser parser) => '''
serinus_orm migrations

Usage: dart run bin/migrate.dart <command>

Commands:
  up         Apply all pending migrations
  down       Roll back the last applied migration
  status     Show applied and pending migrations
  generate   Compare entities with the live schema and write a Dart migration
             Options: --name, --dir, --allow-destructive

${parser.usage}''';

String _timestampVersion() {
  final now = DateTime.now().toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  final date = '${now.year}${two(now.month)}${two(now.day)}';
  final time = '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  final millis = now.millisecond.toString().padLeft(3, '0');
  return '${date}_${time}_$millis';
}

String _safeFileName(String value) =>
    value.replaceAll(RegExp('[^a-zA-Z0-9]+'), '_');

String _className(String version) =>
    'Migration${version.replaceAll(RegExp('[^a-zA-Z0-9]'), '')}';
