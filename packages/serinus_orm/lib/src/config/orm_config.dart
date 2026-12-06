import '../id/snowflake.dart';
import '../runtime/orm_session.dart' show SqlLogger;

/// Supported database dialects.
///
/// Only PostgreSQL is implemented in v1. The enum exists so configuration and
/// diagnostics stay dialect-aware when another backend is added.
enum OrmDialect { postgres }

/// TLS mode used when connecting to PostgreSQL.
enum OrmSslMode { disable, require, verifyFull }

/// Connection pool settings.
final class OrmPoolConfig {
  final int maxConnections;
  final Duration? connectTimeout;
  final Duration? queryTimeout;
  final String? applicationName;

  const OrmPoolConfig({
    this.maxConnections = 10,
    this.connectTimeout,
    this.queryTimeout,
    this.applicationName,
  });
}

/// Configuration for a Serinus ORM connection.
///
/// Create it with a dialect factory so adding another database later does not
/// change the public API:
///
/// ```dart
/// OrmConfig.postgresFromUrl(env.databaseUrl)
/// ```
final class OrmConfig {
  final OrmDialect dialect;
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final OrmSslMode sslMode;
  final OrmPoolConfig pool;
  final SnowflakeConfig snowflake;
  final bool logQueries;

  /// Optional SQL logger. When null and [logQueries] is true, statements are
  /// printed with their elapsed time.
  final SqlLogger? queryLogger;

  /// Prefix applied to every entity table (for example `tb_`).
  final String tablePrefix;

  const OrmConfig._({
    required this.dialect,
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
    required this.pool,
    required this.snowflake,
    required this.logQueries,
    this.queryLogger,
    this.tablePrefix = '',
  });

  factory OrmConfig.postgres({
    String host = 'localhost',
    int port = 5432,
    required String database,
    String username = 'postgres',
    String password = '',
    OrmSslMode sslMode = OrmSslMode.disable,
    OrmPoolConfig pool = const OrmPoolConfig(),
    SnowflakeConfig snowflake = const SnowflakeConfig(),
    bool logQueries = false,
    SqlLogger? queryLogger,
    String tablePrefix = '',
  }) {
    return OrmConfig._(
      dialect: OrmDialect.postgres,
      host: host,
      port: port,
      database: database,
      username: username,
      password: password,
      sslMode: sslMode,
      pool: pool,
      snowflake: snowflake,
      logQueries: logQueries,
      queryLogger: queryLogger,
      tablePrefix: tablePrefix,
    );
  }

  factory OrmConfig.postgresFromUrl(
    String url, {
    OrmPoolConfig pool = const OrmPoolConfig(),
    SnowflakeConfig snowflake = const SnowflakeConfig(),
    bool logQueries = false,
    SqlLogger? queryLogger,
    String tablePrefix = '',
  }) {
    final uri = Uri.parse(url.trim());
    if (uri.scheme != 'postgres' && uri.scheme != 'postgresql') {
      throw ArgumentError.value(
        url,
        'url',
        'Expected a postgres:// or postgresql:// URL',
      );
    }

    final userParts = uri.userInfo.split(':');
    final username = userParts.isEmpty || userParts.first.isEmpty
        ? 'postgres'
        : Uri.decodeComponent(userParts.first);
    final password = userParts.length > 1
        ? Uri.decodeComponent(userParts.sublist(1).join(':'))
        : '';
    final database = uri.pathSegments.isEmpty
        ? 'postgres'
        : Uri.decodeComponent(uri.pathSegments.first);

    return OrmConfig.postgres(
      host: uri.host.isEmpty ? 'localhost' : uri.host,
      port: uri.hasPort ? uri.port : 5432,
      database: database,
      username: username,
      password: password,
      sslMode: _parseSslMode(uri.queryParameters['sslmode']),
      pool: pool,
      snowflake: snowflake,
      logQueries: logQueries,
      queryLogger: queryLogger,
      tablePrefix: tablePrefix,
    );
  }

  static OrmSslMode _parseSslMode(String? value) {
    return switch (value) {
      'require' => OrmSslMode.require,
      'verify-full' || 'verify_full' => OrmSslMode.verifyFull,
      _ => OrmSslMode.disable,
    };
  }
}
