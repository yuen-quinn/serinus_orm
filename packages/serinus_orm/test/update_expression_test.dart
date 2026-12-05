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

  test('update supports expressions and increments', () async {
    session.result = const DbResult(rows: [], affectedRows: 1);

    await testUsers
        .query()
        .where(userFields.email.eq('a@example.com'))
        .update([
          userFields.version.increment(1),
          userFields.name.setExpression(
            SqlFunctions.lower(userFields.email.expr),
          ),
        ]);

    expect(
      session.lastSql,
      contains('"version" = ("version" + \$1)'),
    );
    expect(
      session.lastSql,
      contains('"name" = lower("email")'),
    );
    expect(session.lastSql, contains('"updated_at" = \$2'));
    expect(session.lastParameters.first, 1);
  });
}
