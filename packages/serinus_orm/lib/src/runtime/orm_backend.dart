import 'orm_session.dart';

/// Internal contract implemented by each database backend.
abstract interface class OrmBackend {
  OrmSession get session;

  Future<T> transaction<T>(Future<T> Function(OrmSession tx) action);

  Future<OrmHealth> health();

  Future<void> close();
}
