import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';
import 'support/test_entity.dart';

void main() {
  late FakeSession session;

  setUp(() {
    session = FakeSession();
    OrmContext.setDefault(session);
  });

  tearDown(OrmContext.clearDefault);

  test('typed functions compile with bound parameters', () async {
    await testUsers
        .query()
        .where(SqlFunctions.lower(userFields.email.expr).eq('a@example.com'))
        .toList();

    expect(session.lastSql, contains('lower("email") = \$1'));
    expect(session.lastParameters, ['a@example.com']);
  });

  test('full-text predicate and rank selection compile', () async {
    final searchText = SqlFunctions.coalesce([
      userFields.name.expr,
      const ValueExpression(''),
    ]);
    final vector = SqlFunctions.toTsVector('simple', searchText);
    final query = SqlFunctions.websearchToTsQuery('simple', 'dart orm');

    await testUsers
        .query()
        .where(tsMatches(vector, query))
        .project(
          userFields,
          (fields) => [
            fields.id.named('id'),
            SqlFunctions.tsRank(vector, query)
                .cast(ColumnType.doublePrecision)
                .named('rank'),
          ],
        )
        .toList();

    expect(
      session.lastSql,
      contains('to_tsvector(\$1, coalesce("name", \$2))'),
    );
    expect(session.lastSql, contains('@@'));
    expect(session.lastSql, contains('AS "rank"'));
    expect(
      session.lastParameters,
      containsAllInOrder(['simple', '', 'simple', 'dart orm']),
    );
  });

  test('similarity predicate binds its parameter', () async {
    await testUsers
        .query()
        .where(
          SqlFunctions.similarity(
            userFields.email.expr,
            const ValueExpression('alex'),
          ).gt(0.4),
        )
        .toList();

    expect(session.lastSql, contains('similarity("email", \$1) > \$2'));
    expect(session.lastParameters, ['alex', 0.4]);
  });

  test('concat expression excludes SQL strings from application code', () async {
    final expression = concatExpressions(
      userFields.email.expr,
      const ValueExpression('@example.com'),
    );

    await testUsers.query().where(expression.ilike('%alex%')).toList();

    expect(
      session.lastSql,
      contains('("email" || \$1) ILIKE \$2'),
    );
    expect(session.lastParameters, ['@example.com', '%alex%']);
  });
}
