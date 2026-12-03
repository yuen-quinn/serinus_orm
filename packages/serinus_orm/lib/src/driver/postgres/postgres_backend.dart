import 'package:postgres/postgres.dart' as pg;

import '../../config/orm_config.dart';
import '../../id/snowflake.dart';
import '../../runtime/orm_backend.dart';
import '../../runtime/orm_context.dart';
import '../../runtime/orm_session.dart';
import 'postgres_session.dart';

/// PostgreSQL backend using a connection pool.
final class PostgresBackend implements OrmBackend {
  PostgresBackend._(this._pool, this._ids, this._maxConnections)
      : _session = PostgresSession(_pool, _ids);

  final pg.Pool<dynamic> _pool;
  final SnowflakeGenerator _ids;
  final int _maxConnections;
  final PostgresSession _session;

  @override
  OrmSession get session => _session;

  static Future<PostgresBackend> open(OrmConfig config) async {
    final settings = pg.PoolSettings(
      maxConnectionCount: config.pool.maxConnections,
      connectTimeout: config.pool.connectTimeout,
      queryTimeout: config.pool.queryTimeout,
      applicationName: config.pool.applicationName,
      sslMode: switch (config.sslMode) {
        OrmSslMode.disable => pg.SslMode.disable,
        OrmSslMode.require => pg.SslMode.require,
        OrmSslMode.verifyFull => pg.SslMode.verifyFull,
      },
    );

    final pool = pg.Pool.withEndpoints(
      [
        pg.Endpoint(
          host: config.host,
          port: config.port,
          database: config.database,
          username: config.username,
          password: config.password,
        ),
      ],
      settings: settings,
    );

    final backend = PostgresBackend._(
      pool,
      SnowflakeGenerator(config.snowflake),
      config.pool.maxConnections,
    );

    // Fail fast on bad credentials or an unreachable database.
    await pool.execute('SELECT 1');
    return backend;
  }

  @override
  Future<T> transaction<T>(Future<T> Function(OrmSession tx) action) {
    return _pool.runTx((transaction) async {
      final session = PostgresSession(transaction, _ids);
      return OrmContext.runAsync(session, () => action(session));
    });
  }

  @override
  Future<OrmHealth> health() async {
    final stopwatch = Stopwatch()..start();
    try {
      await _pool.execute('SELECT 1');
      stopwatch.stop();
      return OrmHealth(
        ok: true,
        dialect: 'postgres',
        latency: stopwatch.elapsed,
        poolSize: _maxConnections,
      );
    } catch (_) {
      stopwatch.stop();
      return OrmHealth(
        ok: false,
        dialect: 'postgres',
        latency: stopwatch.elapsed,
        poolSize: _maxConnections,
      );
    }
  }

  @override
  Future<void> close() => _pool.close();
}
