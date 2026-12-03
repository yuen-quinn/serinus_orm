import 'dart:io';

import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm_cli/serinus_orm_cli.dart';
import 'package:serinus_orm_example/entities.dart';
import 'package:serinus_orm_example/migrations.dart';

Future<void> main(List<String> arguments) async {
  final databaseUrl = Platform.environment['DATABASE_URL'];
  if (databaseUrl == null || databaseUrl.isEmpty) {
    stderr.writeln('DATABASE_URL is required.');
    exit(2);
  }

  final code = await runMigrations(
    arguments,
    config: OrmConfig.postgresFromUrl(databaseUrl),
    migrations: exampleMigrations,
    entities: [$UserMeta, $PostMeta],
    migrationsDirectory: 'lib/migrations',
  );
  exit(code);
}
