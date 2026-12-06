# serinus_orm

Type-safe, SQL-free PostgreSQL ORM for Serinus.

Application code uses generated static gateways such as `Users` and `Posts`.
It never writes SQL, table names or column names in query code.

## Status

Implemented in this first slice:

- `@Table`, `@Id`, `@SnowflakeId`, `@Column`, `@CreatedAt`, `@UpdatedAt`,
  `@Version`, `@SoftDelete`, `@Index`, `@HasMany`, `@BelongsTo`, `@HasOne`
- entity metadata and row mapping
- Snowflake id generation with node id, clock rollback and sequence handling
- `OrmContext` with Zone-scoped transactions
- PostgreSQL pool, health check and transactions
- typed query DSL: `eq`, `neq`, `gt`, `gte`, `lt`, `lte`, `inList`, `between`,
  `isNull`, `isNotNull`, `like`, `ilike`, `and`, `or`, `not`
- insert, insertMany, findByPk, update, delete, count, exists, soft delete,
  `FOR UPDATE SKIP LOCKED`
- generated `$EntityMeta`, `$EntityFields`, `EntityInsert`, `EntityQuery` and
  static gateway
- relation loading with `include` (hasMany / hasOne / belongsTo)
- typed joins (`INNER`, `LEFT`, `RIGHT`, `FULL`, `CROSS`) with aliases and
  qualified projections
- projections, aggregates, GROUP BY / HAVING, window functions
- offset pagination and keyset/cursor pagination
- typed JSONB path predicates and projections
- pgvector columns (`@Vector`), cosine/L2/inner-product distances and
  HNSW/IVFFlat indexes
- schema introspection, schema diff and Dart migration generation
- Serinus `OrmModule.forRoot` and `OrmRequestMiddleware`

Not implemented yet:

- CTEs and typed subqueries
- full-text search helpers

## Usage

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

### pgvector

```dart
@Table('items')
class Item {
  @Id()
  final int id;

  @Vector(dimensions: 768)
  final List<double> embedding;
}

final query = List<double>.filled(768, 0.1);

final nearest = await Items
    .where((i) => i.embedding.cosineDistance(query).lt(0.25))
    .orderBy((i) => i.embedding.cosineDistance(query).asc())
    .limit(20)
    .toList();
```

Migration:

```dart
await builder.createExtension('vector');
await builder.createTable($ItemMeta);
await builder.createIndexSpec(
  'items',
  IndexSpec(
    columns: const ['embedding'],
    method: IndexMethod.hnsw,
    opclass: IndexOpclass.vectorCosineOps,
    options: const {'m': '16', 'ef_construction': '64'},
  ),
);
```

`@Vector` requires `List<double>`; the column is `vector(n)` and values are
bound with an explicit `::vector` cast. Distance expressions are available as
`cosineDistance`, `l2Distance` and `innerProduct`.

Serinus module:

```dart
class AppModule extends Module {
  AppModule()
      : super(
          imports: [
            OrmModule.forRoot(
              OrmConfig.postgresFromUrl(env.databaseUrl),
            ),
          ],
        );
}
```

## Development

```bash
dart pub get
dart analyze
dart test
```

Code generation example:

```bash
cd example
dart run build_runner build --force-jit
dart test
```
