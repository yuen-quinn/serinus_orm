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
- automatic schema diff and Dart migration generation
- relation loading with `include` (hasMany / hasOne / belongsTo), nested includes
- `@ManyToMany` join tables and relation counts (`withCount`)
- optimistic locking with `expectedVersion` and `OrmConflictError`
- batched `insertMany` / `upsertMany` with a parameter budget
- composite primary keys (table-level `PRIMARY KEY`, multi-column `findByPk`)
- soft delete lifecycle: `softDelete()`, `restore()`, `forceDelete()`
- composite cursors (`paginateAfter(keys: ...)`), composite join keys, chunked
  relation loading
- conditional aggregates with `countIf` (`COUNT(...) FILTER (WHERE ...)`)
- typed joins (`INNER`, `LEFT`, `RIGHT`, `FULL`, `CROSS`) with aliases
- dialect abstraction (`SqlDialect`, `PostgresDialect`) and `QueryPlan`
- `ColumnRef` for unified, alias-aware column rendering
- `ValueCodecs` value encoding/decoding registry (`encodeColumnValue`, `decodeColumnValue`)
- shared `QuerySpec` state and a single `SelectCompiler` for every `SELECT`
- `toSql()` / `toQueryPlan()` for inspecting compiled SQL
- optional SQL logging with elapsed time (`logQueries`, `queryLogger`)
- `EXISTS` / `NOT EXISTS` / `IN` subqueries sharing parameter numbering
- `whereIf` / `whereAll` / `whereAny`, `distinctOn`, typed `CASE` / `COALESCE`
- CTEs (`withCte`) and set operations (`union`, `intersect`, `except`)
- typed projections with `RowMapper` (`toTypedList`, `firstTypedOrNull`)
- projections, aggregates, GROUP BY / HAVING, window functions
- offset pagination and keyset/cursor pagination
- typed JSONB path predicates and projections
- PostgreSQL introspection and real integration tests
- `migrate up / down / status / generate` helper

Not implemented yet:

- generated `@Projection` classes (map rows with `RowMapper` instead)
- full-text search helpers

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

## Inspecting SQL and logging

Queries compile without executing, so you can inspect, log or cache the SQL:

```dart
final query = Users.where((u) => u.email.ilike('%@example.com'));

print(query.toSql());                 // SELECT * FROM "users" WHERE ...
final plan = query.toQueryPlan();     // sql + bound parameters

final page = await query.paginate(page: 1, pageSize: 20);
```

Log every statement by setting `logQueries`, or pass a custom `queryLogger`:

```dart
final config = OrmConfig.postgresFromUrl(
  env.databaseUrl,
  logQueries: true,
  queryLogger: (sql, parameters, elapsed) {
    logger.debug('${elapsed.inMicroseconds}us $sql');
  },
);
```

## Relation loading

```dart
final users = await Users
    .where((u) => u.active.eq(true))
    .include(
      Users.posts
          .where((p) => p.published.eq(true))
          .orderBy((p) => p.createdAt.desc())
          .limit(3),
    )
    .toList();

final post = await Posts
    .where((p) => p.id.eq(id))
    .include(Posts.author)
    .first();
```

An include adds one batch query per relation, not one query per parent row.
Relations can be nested; each level is still one batch:

```dart
final feed = await Users
    .include(Users.posts.include(Posts.author))
    .toList();
```

Many-to-many relations declare their join table once on the entity:

```dart
@ManyToMany(table: 'post_tags')
final List<Tag> tags;

final tags = await Posts.where((p) => p.id.eq(id)).include(Posts.tags).first();
```

Counts load as correlated subqueries, so no grouping or extra queries are
needed:

```dart
final users = await Users.query().withCount(Users.posts).toList();

final counts = await Users.query()
    .withCount(Users.posts.where((p) => p.published.eq(true)), as: 'published')
    .toCounts();
// {User(...): {'published': 12}, ...}
```

## Joins

Joins are built from relations, so the `ON` condition comes from the declared
keys and never from SQL strings.

```dart
final posts = await Posts
    .join(
      Posts.author,
      alias: 'author',
      where: (author) => author.role.eq(Role.admin),
    )
    .toList();
```

`where` filters after the join. Use `on` instead when the predicate belongs in
the `ON` clause. The joined table is filtered with its own soft-delete column
unless `withDeleted: true` is passed.

```dart
final users = await Users
    .join(
      Users.posts,
      type: JoinType.left,
      where: (post) => post.published.eq(true),
    )
    .distinct()
    .toList();
```

Following a `hasMany` join repeats the parent row. Add `distinct()` when the
result is a list of parents.

Project base and joined columns with `selectJoin`:

```dart
final rows = await Posts
    .selectJoin(
      Posts.author,
      (post, author) => [
        post.title.named('title'),
        author.email.named('email'),
      ],
      alias: 'author',
    )
    .toList();
```

For self-joins or custom predicates, alias the base table and read qualified
fields:

```dart
final query = Posts
    .query()
    .alias('p')
    .join(Posts.author, alias: 'a');

final author = query.joinFields(Posts.author, alias: 'a');

final rows = await query
    .wherePredicate(author.role.eq(Role.admin))
    .orderByClause(author.email.asc())
    .toList();
```

`JoinType` provides `inner`, `left`, `right`, `full` and `cross`. `count()` uses
`COUNT(DISTINCT base.id)` only when a join could repeat base rows, so a
`belongsTo` join still compiles to `COUNT(*)`. Joins are not allowed on
`update()` or `delete()`.

## Composite keys in queries

Cursors, joins and relation loading understand composite keys:

```dart
// Composite keyset pagination.
final page = await Memberships.query().paginateAfter(
  keys: [Memberships.fields.tenantId, Memberships.fields.id],
  keyOf: (row) => [row.tenantId, row.id],
  cursor: [tenantId, id],
);

// A relation between two composite-key entities links every key column.
@HasMany()
final List<Membership> memberships;
```

`localKeys` / `foreignKeys` on `@BelongsTo` / `@HasOne` / `@HasMany` override the
inferred pairs. Relations load `IN` lists in chunks of 500 keys.

## Writes

### Optimistic locking

`update(assignments, expectedVersion: n)` filters on the `@Version` column and
refreshes it in the same statement. A stale version throws `OrmConflictError`
instead of overwriting a newer row.

```dart
try {
  await Posts.where((p) => p.id.eq(id)).update(
    (p) => [p.title.set('New title')],
    expectedVersion: post.version,
  );
} on OrmConflictError {
  // Someone else updated the row first; reload and retry.
}
```

The version column must use `@Version`, and assigning it directly together with
`expectedVersion` is rejected.

### Soft delete lifecycle

```dart
await Users.where((u) => u.id.eq(id)).softDelete();  // sets deleted_at
await Users.where((u) => u.id.eq(id)).restore();     // clears deleted_at
await Users.where((u) => u.id.eq(id)).forceDelete(); // real DELETE
```

`softDelete` and `restore` also refresh `updated_at` and bump `version`.
`restore` and `forceDelete` include soft-deleted rows, so a normal `where` can
reach a hidden row. All three require a predicate and a `@SoftDelete` column.

### Composite keys

An entity with more than one `@Id` field becomes a composite-key table. Every
key column must use `IdStrategy.assigned`, because the database cannot generate
a single value for a multi-column key.

```dart
@Table('memberships')
class Membership {
  @Id(strategy: IdStrategy.assigned)
  final int tenantId;

  @Id(strategy: IdStrategy.assigned)
  final int id;
}
```

DDL emits one table constraint, `PRIMARY KEY ("tenant_id", "id")`. Migrations
declare it with `createTableSpec(..., primaryKey: ['tenant_id', 'id'])`. Pass key
values in declaration order:

```dart
final membership = await Memberships.findByPk([tenantId, id]);
```

`insertMany` and `upsertMany` align returned rows by the full key, so composite
keys keep the input order. `paginateAfter` uses `keys: [...]` with a `List`
cursor and compares lexicographically.

### Batch writes

`insertMany` and `upsertMany` send one multi-row statement per identical column
set and split it when the bound-parameter count would exceed `maxParameters`
(default 30000, comfortably below PostgreSQL's 65535 limit).

```dart
final inserted = await Users.insertMany([
  UserInsert(email: 'a@example.com', displayName: 'A', role: Role.user),
  UserInsert(email: 'b@example.com', displayName: 'B', role: Role.user),
]);

final upserted = await Users.upsertMany(
  rows,
  conflictColumns: ['email'],
  updateAll: true,
);
```

Rows with different nullable columns form separate groups so every statement
keeps a consistent column list. `upsertMany` omits rows skipped by
`DO NOTHING`.

## Subqueries, CTEs and typed results

`whereExists`, `whereNotExists` and `whereInSubquery` embed a query without any
SQL strings. Parameters from the outer and inner statement are numbered
together, so the generated SQL is safe to log and reuse.

```dart
final adminsWithoutPosts = await Users
    .whereNotExists(
      Posts.query()
          .where((p) => p.authorId.eqExpr(Users.fields.id.expr))
          .select((p) => [p.id.named('id')]),
    )
    .toList();

final postsByAdmins = await Posts
    .whereInSubquery(
      Posts.fields.authorId,
      Users.query()
          .where((u) => u.role.eq(Role.admin))
          .select((u) => [u.id.named('id')]),
    )
    .toList();
```

Conditional filters keep one query chain readable:

```dart
final query = Users.query()
    .whereIf(!includeDeleted, (u) => u.deletedAt.isNull())
    .whereAny([
      (u) => u.email.ilike('%@example.com'),
      (u) => u.displayName.isNotNull(),
    ]);
```

`whereAll` adds predicates with `AND`; `whereAny` wraps them in `(... OR ...)`.

`distinctOn` selects the first row of each group, for example the latest post
per author:

```dart
final latest = await Posts.query()
    .distinctOn((p) => [p.authorId])
    .orderBy((p) => p.createdAt.desc())
    .orderBy((p) => p.id.desc())
    .toList();
```

CASE expressions stay typed:

```dart
final rows = await Posts.query()
    .select((p) => [
      SqlFunctions.caseWhen<String>(
        branches: [
          CaseBranch(p.published.eq(true), ValueExpression('live')),
        ],
        otherwise: ValueExpression('draft'),
      ).named('state'),
    ])
    .toList();
```

`SqlFunctions` also exposes `coalesceOf`, `greatest`, `least` and `count`.

`field.countIf(condition)` compiles to `COUNT(...) FILTER (WHERE ...)`, so one
grouped query can produce several conditional counters:

```dart
final rows = await Posts.query()
    .select((p) => [
      p.authorId.named('author_id'),
      p.id.countIf(p.published.eq(true), name: 'live'),
      p.id.countIf(p.published.eq(false), name: 'draft'),
    ])
    .groupBy((p) => [p.authorId])
    .toList();
```

```dart
final postsQuery = Posts.query()
    .where((p) => p.published.eq(true))
    .select((p) => [p.id.named('id')])
    .toQueryPlan();

final la = Posts.query().where((p) => p.title.ilike('%live%')).select(
  (p) => [p.id.named('id')],
);

final rows = await Posts.query()
    .union(
      la,
      operator: SetOperator.unionAll,
    )
    .toList();
```

`SetOperator` provides `union`, `unionAll`, `intersect`, `intersectAll`,
`except` and `exceptAll`. Both sides must declare a selection.

`WITH name AS (...)` wraps a projected query:

```dart
final admins = Users.query()
    .where((u) => u.role.eq(Role.admin))
    .select((u) => [u.id.named('id')]);

final feed = await Posts.query()
    .withCte('admins', admins)
    .where((p) => p.published.eq(true))
    .toList();
```

CTEs are emitted before the outer `SELECT` and share its parameter numbering.
A CTE cannot be nested inside `EXISTS` / `IN`; declare it on the outermost query.

Typed projections map `DbRow` into application types:

```dart
final emails = await Users.query()
    .select((u) => [u.id.named('id'), u.email.named('email')])
    .toTypedList(const UserEmailMapper());
```

Implement `RowMapper<T>` (generated projection classes do this) to control the
mapping. `firstTypedOrNull` returns `null` when nothing matched.

`EntityQuery` and `ProjectedQuery` implement `SubquerySource`, so either can be
used inside `EXISTS` or `IN`. `FOR UPDATE` is rejected inside a subquery.

## Projections and aggregates

```dart
final rows = await Users
    .where((u) => u.active.eq(true))
    .select((u) => [
      u.role.named('role'),
      u.id.count(name: 'total'),
      u.createdAt.max(name: 'latest'),
      rowNumber()
          .over(partitionBy: [u.role], orderBy: [u.createdAt.desc()])
          .named('rank'),
    ])
    .groupBy((u) => [u.role])
    .having((u) => u.id.count().gt(1))
    .orderBy((u) => u.id.count(name: 'total').desc())
    .toList();

final total = rows.first.getInt('total');
```

## Pagination

Offset pagination:

```dart
final page = await Users
    .where((u) => u.active.eq(true))
    .orderBy((u) => u.createdAt.desc())
    .paginate(page: 2, pageSize: 20);

page.items;
page.total;
page.pageCount;
page.hasNext;
page.hasPrevious;
```

Keyset/cursor pagination:

```dart
final first = await Users
    .where((u) => u.active.eq(true))
    .paginateAfter(limit: 20);

final next = await Users
    .where((u) => u.active.eq(true))
    .paginateAfter(cursor: first.nextCursor, limit: 20);
```

Cursor pagination orders by the primary key and avoids the deep `OFFSET` cost.

## Typed expressions

PostgreSQL functions and computed predicates are built from a typed AST, never
from SQL strings.

```dart
final searchText = SqlFunctions.coalesce([
  user.name.expr,
  const ValueExpression(''),
]);
final vector = SqlFunctions.toTsVector('simple', searchText);
final query = SqlFunctions.websearchToTsQuery('simple', 'dart orm');

final rows = await Users
    .where((u) => tsMatches(vector, query))
    .select((u) => [
      u.id.named('id'),
      SqlFunctions.tsRank(vector, query)
          .cast(ColumnType.doublePrecision)
          .named('rank'),
    ])
    .orderBy((u) => u.id.named('id'))
    .toList();
```

`Expression` exposes `eq`, `neq`, `gt`, `gte`, `lt`, `lte`, `inList`,
`between`, `isNull`, `isNotNull`, `like`, `ilike`, `cast`, `named` and
`asPredicate`. `SqlFunctions` currently provides `toTsVector`, `toTsQuery`,
`websearchToTsQuery`, `tsRank`, `similarity`, `concatWs`, `concat`, `length`,
`lower`, `upper`, `coalesce` and `castToText`.

## Upsert

```dart
final user = await Users.upsert(
  UserInsert(email: 'alex@example.com', displayName: 'Alex'),
  conflictColumns: ['email'],
  updateColumns: ['display_name'],
);
```

## Typed schema migrations

DDL is built from the same AST and typed specs. Migrations never contain SQL
strings.

```dart
await builder.addGeneratedColumn(
  'packages',
  GeneratedColumnSpec(
    'name_lower',
    ColumnType.text,
    SqlFunctions.lower(packages.name.expr),
    stored: false,
  ),
);

await builder.createIndexSpec(
  'packages',
  IndexSpec(
    name: 'packages_search_trgm',
    expression: packages.name.expr.cast(ColumnType.text),
    method: IndexMethod.gin,
    opclass: IndexOpclass.ginTrigram,
  ),
);

await builder.createIndexSpec(
  'chunks',
  IndexSpec(
    name: 'chunks_pending',
    columns: const ['package_id', 'id'],
    where: chunks.embeddingModel.isNull(),
  ),
);

await builder.addCheck(
  'packages',
  CheckSpec('packages_chunk_count_ck', packages.vectorChunkCount.gte(0)),
);

await builder.addForeignKey(
  'chunks',
  const ForeignKeySpec(
    name: 'chunks_document_fk',
    columns: ['document_id'],
    referencesTable: 'package_documents',
    referencedColumns: ['id'],
  ),
);
```

## JSONB paths

```dart
await Users.where(
  (u) => u.settings.jsonAt('theme').eq('dark'),
);

await Users.where(
  (u) => u.settings.jsonAt('profile').at('name').eq('Alex'),
);

await Users.select((u) => [
  u.settings.jsonAt('theme').named('theme'),
]);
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
dart run bin/migrate.dart generate --name add_user_bio
dart run bin/migrate.dart generate --name cleanup --allow-destructive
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

# PostgreSQL integration tests
ORM_TEST_DATABASE_URL='postgresql://postgres@127.0.0.1:55432/orm_test' \
  dart test test/postgres_integration_test.dart
```
