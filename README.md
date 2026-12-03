# serinus_orm

Type-safe, SQL-free PostgreSQL ORM for Serinus.

Application code uses generated static gateways such as `Users` and `Posts`.
Query code never contains SQL strings, table names or column names.

## Packages

```text
packages/
  serinus_orm/           # runtime, annotations, query DSL, Serinus integration
  serinus_orm_codegen/   # build_runner generator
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
- development schema creation via `SchemaSync`

Not implemented yet:

- migration diff + `migrate` CLI
- relation loading (`include`)
- projections, aggregates, CTEs, window functions
- JSON path helpers and full-text search helpers
- pgvector (intentionally out of scope)

## Quick start

```dart
import 'package:serinus_orm/serinus_orm.dart';

part 'user.g.dart';

@Table('users')
class User {
  @SnowflakeId()
  final int id;

  @Column(length: 255, unique: true)
  final String email;

  @Column(name: 'display_name')
  final String displayName;

  @CreatedAt()
  final DateTime createdAt;

  @UpdatedAt()
  final DateTime updatedAt;

  @Version()
  final int version;

  User({
    required this.id,
    required this.email,
    required this.displayName,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
  });
}
```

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

cd ../serinus_orm/example
dart pub get
dart run build_runner build --force-jit
dart test
```
