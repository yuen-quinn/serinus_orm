import 'dart:io';

import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm_example/entities.dart';
import 'package:serinus_orm_example/migrations.dart';
import 'package:test/test.dart';

void main() {
  final url = Platform.environment['ORM_TEST_DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'PostgreSQL integration',
      () {},
      skip: 'Set ORM_TEST_DATABASE_URL to run PostgreSQL integration tests.',
    );
    return;
  }

  late Orm orm;
  late MigrationRunner runner;

  setUpAll(() async {
    orm = await Orm.connect(
      OrmConfig.postgresFromUrl(
        url,
        pool: const OrmPoolConfig(maxConnections: 4),
        snowflake: const SnowflakeConfig(
          nodeId: SnowflakeNodeId.fixed(1),
        ),
      ),
    );
    OrmContext.setDefault(orm.session);

    // Keep repeated local runs deterministic. This SQL is test setup only.
    await orm.session.execute('DROP TABLE IF EXISTS "posts" CASCADE');
    await orm.session.execute('DROP TABLE IF EXISTS "users" CASCADE');
    await orm.session.execute(
      'DROP TABLE IF EXISTS "_serinus_orm_migrations" CASCADE',
    );

    runner = MigrationRunner(migrations: exampleMigrations);
    await runner.apply(orm);
  });

  tearDownAll(() async {
    try {
      await runner.rollbackLast(orm);
    } finally {
      OrmContext.clearDefault();
      await orm.close();
    }
  });

  test('migration history is recorded', () async {
    final status = await runner.status(orm);
    expect(status.applied, ['20261203_001']);
    expect(status.pending, isEmpty);
  });

  test('schema introspection matches entity metadata', () async {
    final current = await const PostgresSchemaIntrospector().read(orm.session);
    final desired = SchemaSnapshot.fromEntities([$UserMeta, $PostMeta]);
    final diff = SchemaDiffer.diff(current: current, desired: desired);

    expect(diff.isEmpty, isTrue, reason: diff.changes.toString());
  });

  test('insert, update and optimistic version', () async {
    final email = 'integration-${DateTime.now().microsecondsSinceEpoch}@x.dev';
    final created = await Users.insert(
      UserInsert(
        email: email,
        displayName: 'Integration',
        role: Role.admin,
      ),
    );

    expect(created.id, greaterThan(0));
    expect(created.version, 1);
    expect(created.role, Role.admin);

    final loaded = await Users.findByPk(created.id);
    expect(loaded?.email, email);

    final affected = await Users.where(
      (u) => u.id.eq(created.id),
    ).update((u) => [u.displayName.set('Updated')]);

    expect(affected, 1);
    final updated = await Users.findByPk(created.id);
    expect(updated?.displayName, 'Updated');
    expect(updated?.version, 2);
  });

  test('include loads hasMany and belongsTo without N+1', () async {
    final email = 'relations-${DateTime.now().microsecondsSinceEpoch}@x.dev';
    final user = await Users.insert(
      UserInsert(
        email: email,
        displayName: 'Relations',
        role: Role.user,
      ),
    );
    final first = await Posts.insert(
      PostInsert(authorId: user.id, title: 'First', published: true),
    );
    await Posts.insert(
      PostInsert(authorId: user.id, title: 'Second', published: true),
    );

    final loaded = await Users.where(
      (u) => u.id.eq(user.id),
    ).include(Users.posts.orderBy((p) => p.createdAt.asc())).first();

    expect(loaded.posts, hasLength(2));
    expect(loaded.posts.first.id, first.id);

    final post = await Posts.where(
      (p) => p.id.eq(first.id),
    ).include(Posts.author).first();

    expect(post.author?.id, user.id);
    expect(post.author?.email, email);
  });

  test('offset and cursor pagination', () async {
    final prefix = 'page-${DateTime.now().microsecondsSinceEpoch}';
    for (var i = 0; i < 5; i++) {
      await Users.insert(
        UserInsert(
          email: '$prefix-$i@x.dev',
          displayName: 'Page $i',
          role: Role.user,
        ),
      );
    }

    final offsetPage = await Users.where(
      (u) => u.email.like('$prefix%'),
    ).paginate(page: 1, pageSize: 2);

    expect(offsetPage.total, 5);
    expect(offsetPage.items, hasLength(2));
    expect(offsetPage.hasNext, isTrue);
    expect(offsetPage.hasPrevious, isFalse);

    final first = await Users.where(
      (u) => u.email.like('$prefix%'),
    ).paginateAfter(limit: 2);
    expect(first.items, hasLength(2));
    expect(first.nextCursor, isNotNull);
    expect(first.hasMore, isTrue);

    final second = await Users.where(
      (u) => u.email.like('$prefix%'),
    ).paginateAfter(cursor: first.nextCursor, limit: 2);

    expect(second.items, hasLength(2));
    expect(
      second.items.map((u) => u.id).toSet().intersection(
            first.items.map((u) => u.id).toSet(),
          ),
      isEmpty,
    );
  });

  test('projection aggregates and window functions', () async {
    final groups = await Users
        .select((u) => [
              u.role.named('role'),
              u.id.count(name: 'total'),
            ])
        .groupBy((u) => [u.role])
        .having((u) => u.id.count().gt(0))
        .toList();

    expect(groups, isNotEmpty);
    expect(
      groups.fold<int>(0, (sum, row) => sum + row.getInt('total')),
      greaterThan(0),
    );

    final ranked = await Users
        .select((u) => [
              u.id.named('id'),
              rowNumber()
                  .over(orderBy: [u.createdAt.asc()])
                  .named('rn'),
            ])
        .toList();

    expect(ranked, isNotEmpty);
    expect(
      ranked.map((row) => row.getInt('rn')).toSet().length,
      ranked.length,
    );
  });

  test('transaction rollback removes inserts', () async {
    final email = 'rollback-${DateTime.now().microsecondsSinceEpoch}@x.dev';

    await expectLater(
      orm.transaction((tx) async {
        await Users.insert(
          UserInsert(
            email: email,
            displayName: 'Rollback',
            role: Role.user,
          ),
        );
        throw StateError('rollback');
      }),
      throwsA(isA<StateError>()),
    );

    final found = await Users.where((u) => u.email.eq(email)).firstOrNull();
    expect(found, isNull);
  });
}
