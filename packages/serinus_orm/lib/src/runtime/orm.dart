import '../config/orm_config.dart';
import '../driver/postgres/postgres_backend.dart';
import '../metadata/metadata.dart';
import 'errors.dart';
import 'orm_backend.dart';
import 'orm_context.dart';
import 'orm_session.dart';

/// Executes a statement against the current [OrmContext] session.
///
/// Generated code and query builders call this instead of [OrmSession.execute]
/// so a missing default session fails with [OrmNotInitializedError].
Future<DbResult> executeSql(
  String sql, {
  List<Object?> parameters = const [],
  OrmSession? session,
}) {
  return (session ?? OrmContext.session).execute(sql, parameters: parameters);
}

/// A live ORM connection.
///
/// [Orm] owns the pool and transactions. Entity access is intentionally not
/// exposed here; generated static gateways such as `Users` are the only entity
/// API.
final class Orm {
  Orm._(this._backend);

  final OrmBackend _backend;

  /// The default session for this connection.
  OrmSession get session => _backend.session;

  /// Dialect name, for example `postgres`.
  String get dialect => session.dialect;

  /// Opens a PostgreSQL pool, verifies connectivity and returns the handle.
  static Future<Orm> connect(OrmConfig config) async {
    OrmNaming.tablePrefix = config.tablePrefix;
    final backend = switch (config.dialect) {
      OrmDialect.postgres => await PostgresBackend.open(config),
    };
    return Orm._(backend);
  }

  /// Opens a connection and installs it as the process default.
  ///
  /// This is a convenience for CLI tools and single-connection services.
  /// Serinus applications should prefer `OrmModule.forRoot`.
  static Future<Orm> install(OrmConfig config) async {
    final orm = await connect(config);
    OrmContext.setDefault(orm.session);
    return orm;
  }

  /// Runs [action] inside a transaction.
  ///
  /// All generated gateways called inside [action] automatically use the
  /// transaction session.
  Future<T> transaction<T>(Future<T> Function(OrmSession tx) action) {
    return _backend.transaction(action);
  }

  /// Checks connectivity and reports pool information.
  Future<OrmHealth> health() => _backend.health();

  /// Closes the pool and releases all connections.
  Future<void> close() => _backend.close();
}
