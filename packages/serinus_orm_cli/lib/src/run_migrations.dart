import 'dart:io';

import 'package:args/args.dart';
import 'package:serinus_orm/serinus_orm.dart';

/// Commands supported by [runMigrations].
enum MigrationCommand { up, down, status, help }

/// Parses the first positional argument into a [MigrationCommand].
MigrationCommand parseMigrationCommand(List<String> arguments) {
  if (arguments.isEmpty) return MigrationCommand.help;
  final command = arguments.first;
  return switch (command) {
    'up' => MigrationCommand.up,
    'down' => MigrationCommand.down,
    'status' => MigrationCommand.status,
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
///   );
///   exit(code);
/// }
/// ```
Future<int> runMigrations(
  List<String> arguments, {
  required OrmConfig config,
  required List<Migration> migrations,
  MigrationStore? store,
  IOSink? out,
  IOSink? err,
}) async {
  final output = out ?? stdout;
  final errors = err ?? stderr;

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
    _ => MigrationCommand.help,
  };

  if (command == MigrationCommand.help) {
    output.writeln(_usage(parser));
    return 0;
  }

  final runner = MigrationRunner(migrations: migrations, store: store);
  Orm? orm;
  try {
    orm = await Orm.connect(config);
    switch (command) {
      case MigrationCommand.up:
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
        final version = await runner.rollbackLast(orm);
        if (version == null) {
          output.writeln('No applied migration to roll back.');
        } else {
          output.writeln('Rolled back $version');
        }
        return 0;
      case MigrationCommand.status:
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
    ..addFlag('help', abbr: 'h', negatable: false);
}

String _usage(ArgParser parser) => '''
serinus_orm migrations

Usage: dart run bin/migrate.dart <command>

Commands:
  up       Apply all pending migrations
  down     Roll back the last applied migration
  status   Show applied and pending migrations

${parser.usage}''';
