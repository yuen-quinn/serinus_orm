import 'package:postgres/postgres.dart' as pg;

import '../../id/id_generator.dart';
import '../../runtime/orm_session.dart';

/// PostgreSQL implementation of [OrmSession].
final class PostgresSession implements OrmSession {
  PostgresSession(this._session, this.ids);

  final pg.Session _session;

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
    final result = await _session.execute(
      sql,
      parameters: parameters,
    );

    return DbResult(
      rows: [
        for (final row in result) DbRow(row.toColumnMap()),
      ],
      affectedRows: result.affectedRows,
    );
  }
}
