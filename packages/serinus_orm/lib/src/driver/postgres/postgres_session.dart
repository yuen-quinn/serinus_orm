import 'package:postgres/postgres.dart' as pg;

import '../../id/id_generator.dart';
import '../../runtime/orm_session.dart';

/// PostgreSQL implementation of [OrmSession].
final class PostgresSession implements OrmSession {
  PostgresSession(this._session, this.ids, {SqlLogger? logger})
    : _logger = logger;

  final pg.Session _session;
  final SqlLogger? _logger;

  @override
  final IdGenerator ids;

  @override
  String get dialect => 'postgres';

  @override
  DialectCapabilities get capabilities => DialectCapabilities.postgres;

  @override
  Future<DbResult> execute(
    String sql, {
    List<Object?> parameters = const [],
  }) async {
    final stopwatch = _logger == null ? null : (Stopwatch()..start());
    try {
      final result = await _session.execute(sql, parameters: parameters);

      return DbResult(
        rows: [for (final row in result) DbRow(row.toColumnMap())],
        affectedRows: result.affectedRows,
      );
    } finally {
      if (stopwatch != null) {
        stopwatch.stop();
        _logger?.call(sql, parameters, stopwatch.elapsed);
      }
    }
  }
}
