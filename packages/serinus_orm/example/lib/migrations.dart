import 'package:serinus_orm/serinus_orm.dart';

import 'entities.dart';

final class CreateExampleTables extends Migration {
  @override
  String get version => '20261203_001';

  @override
  String get name => 'create_example_tables';

  @override
  Future<void> up(MigrationBuilder builder) async {
    await builder.createTable($UserMeta);
    await builder.createTable($PostMeta);
  }

  @override
  Future<void> down(MigrationBuilder builder) async {
    await builder.dropTable('posts');
    await builder.dropTable('users');
  }
}

final List<Migration> exampleMigrations = [CreateExampleTables()];
