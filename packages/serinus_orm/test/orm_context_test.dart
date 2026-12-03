import 'dart:async';

import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

void main() {
  tearDown(OrmContext.clearDefault);

  test('throws when no session is installed', () {
    expect(() => OrmContext.session, throwsA(isA<OrmNotInitializedError>()));
  });

  test('uses the default session', () {
    final session = FakeSession();
    OrmContext.setDefault(session);

    expect(OrmContext.session, same(session));
  });

  test('zone session overrides the default', () {
    final defaultSession = FakeSession();
    final scopedSession = FakeSession();
    OrmContext.setDefault(defaultSession);

    final resolved = OrmContext.run(scopedSession, () => OrmContext.session);

    expect(resolved, same(scopedSession));
    expect(OrmContext.session, same(defaultSession));
  });

  test('async zones do not leak across concurrent work', () async {
    final first = FakeSession();
    final second = FakeSession();

    final results = await Future.wait([
      OrmContext.runAsync(first, () async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return OrmContext.session;
      }),
      OrmContext.runAsync(second, () async {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        return OrmContext.session;
      }),
    ]);

    expect(results[0], same(first));
    expect(results[1], same(second));
  });
}
