import 'dart:async';

import 'errors.dart';
import 'orm_session.dart';

/// Resolves the session used by generated static gateways.
///
/// The current session is stored in a [Zone], so transactions and request
/// scopes never leak across concurrent async work.
final class OrmContext {
  static final Object _sessionKey = Object();

  static OrmSession? _defaultSession;

  /// Installs the process-wide default session.
  ///
  /// Called by `OrmModule.forRoot` and explicitly by standalone workers.
  static void setDefault(OrmSession session) {
    _defaultSession = session;
  }

  /// Removes the process-wide default session. Primarily for tests.
  static void clearDefault() {
    _defaultSession = null;
  }

  /// The session for the current async scope.
  static OrmSession get session {
    final scoped = Zone.current[_sessionKey];
    if (scoped is OrmSession) return scoped;

    final fallback = _defaultSession;
    if (fallback != null) return fallback;

    throw const OrmNotInitializedError();
  }

  /// The session for the current async scope, if one is installed.
  static OrmSession? get maybeSession {
    final scoped = Zone.current[_sessionKey];
    if (scoped is OrmSession) return scoped;
    return _defaultSession;
  }

  /// Runs [body] with [session] as the current session.
  static R run<R>(OrmSession session, R Function() body) {
    return runZoned(body, zoneValues: {_sessionKey: session});
  }

  /// Runs an async [body] with [session] as the current session.
  static Future<R> runAsync<R>(
    OrmSession session,
    Future<R> Function() body,
  ) {
    return runZoned(body, zoneValues: {_sessionKey: session});
  }
}
