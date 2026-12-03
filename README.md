# serinus_orm

Type-safe, SQL-free PostgreSQL ORM for Serinus.

Application code uses generated static gateways such as `Users` and `Posts`.
Query code and migrations never contain SQL strings.

## Packages

```text
packages/
  serinus_orm/           # runtime, annotations, query DSL, migrations, Serinus integration
  serinus_orm_codegen/   # build_runner generator
  serinus_orm_cli/       # migration CLI helpers
```

## Status

Implemented:

- annotations and runtime metadata
- Snowflake ids generated before insert
- typed query DSL and PostgreSQL execution
- insert / insertMany / findByPk / update / delete / count / exists
- soft delete, optimistic version, `FOR UPDATE SKIP LOCKED`
- generated static gateways (`Users`, `Posts`, ...)
- `OrmContext` Zone-scoped transactions
- `OrmModule.forRoot` and `OrmRequestMiddleware`
- typed migrations: create/drop table, add/drop/rename column, create/drop index
- migration runner with history table
- `migrate up / down / status` helper

Not implemented yet:

- automatic schema diff / migration generation
- relation loading (`include`)
- projections, aggregates, CTEs, window functions
- JSON path helpers and full-text search helpers
- pgvector (intentionally out of scope)

## Query example

```dart
final users = await Users
    .where((u) => u.email.ilike('%@example.com'))
    .orderBy((u) => u.createdAt.desc())
    .limit(20)
    .toList();

final created = await Users.insert(
  UserInsert(email: 'alex@example.com', displayName: 'Alex'),
);
```

## Migration example

```dart
final class CreateUsers extends Migration {
  @override
  String get version => '20261203_001';

  @override
  Future<void> up(MigrationBuilder builder) async {
    await builder.createTable($UserMeta);
    await builder.addColumn(
      'users',
      Schema.text('bio', nullable: true),
    );
  }

  @override
  Future<void> down(MigrationBuilder builder) async {
    await builder.dropTable('users');
  }
}
```

Application-owned entrypoint:

```dart
// bin/migrate.dart
Future<void> main(List<String> args) async {
  final code = await runMigrations(
    args,
    config: OrmConfig.postgresFromUrl(
      Platform.environment['DATABASE_URL']!,
    ),
    migrations: appMigrations,
  );
  exit(code);
}
```

```bash
dart run bin/migrate.dart status
dart run bin/migrate.dart up
dart run bin/migrate.dart down
```

## Development

Each package is resolved independently.

```bash
cd packages/serinus_orm
dart pub get
dart analyze
dart test

cd ../serinus_orm_codegen
dart pub get
dart analyze

cd ../serinus_orm_cli
dart pub get
dart analyze
dart test

cd ../serinus_orm/example
dart pub get
dart run build_runner build --force-jit
dart test
```
