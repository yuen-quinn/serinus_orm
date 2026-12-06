import '../id/id_generator.dart';

/// Capabilities advertised by a dialect.
final class DialectCapabilities {
  final bool returning;
  final bool upsert;
  final bool skipLocked;
  final bool json;
  final bool arrays;
  final bool fullTextSearch;
  final bool lateralJoin;
  final bool windowFunctions;

  const DialectCapabilities({
    required this.returning,
    required this.upsert,
    required this.skipLocked,
    required this.json,
    required this.arrays,
    required this.fullTextSearch,
    required this.lateralJoin,
    required this.windowFunctions,
  });

  static const postgres = DialectCapabilities(
    returning: true,
    upsert: true,
    skipLocked: true,
    json: true,
    arrays: true,
    fullTextSearch: true,
    lateralJoin: true,
    windowFunctions: true,
  );
}

/// A database row addressed by column name.
final class DbRow {
  final Map<String, Object?> values;

  const DbRow(this.values);

  Object? operator [](String column) => values[column];

  bool containsKey(String column) => values.containsKey(column);

  int getInt(String column) {
    final value = values[column];
    if (value is int) return value;
    if (value is BigInt) return value.toInt();
    throw StateError('Column "$column" is not an int: $value');
  }

  int? getIntOrNull(String column) {
    final value = values[column];
    if (value == null) return null;
    if (value is int) return value;
    if (value is BigInt) return value.toInt();
    throw StateError('Column "$column" is not an int: $value');
  }

  String getString(String column) {
    final value = values[column];
    if (value is String) return value;
    throw StateError('Column "$column" is not a String: $value');
  }

  String? getStringOrNull(String column) {
    final value = values[column];
    if (value == null) return null;
    if (value is String) return value;
    throw StateError('Column "$column" is not a String: $value');
  }

  bool getBool(String column) {
    final value = values[column];
    if (value is bool) return value;
    throw StateError('Column "$column" is not a bool: $value');
  }

  bool? getBoolOrNull(String column) {
    final value = values[column];
    if (value == null) return null;
    if (value is bool) return value;
    throw StateError('Column "$column" is not a bool: $value');
  }

  double getDouble(String column) {
    final value = values[column];
    if (value is double) return value;
    if (value is int) return value.toDouble();
    throw StateError('Column "$column" is not a double: $value');
  }

  double? getDoubleOrNull(String column) {
    final value = values[column];
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    throw StateError('Column "$column" is not a double: $value');
  }

  DateTime getDateTime(String column) {
    final value = values[column];
    if (value is DateTime) return value;
    if (value is String) return DateTime.parse(value);
    throw StateError('Column "$column" is not a DateTime: $value');
  }

  DateTime? getDateTimeOrNull(String column) {
    final value = values[column];
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is String) return DateTime.parse(value);
    throw StateError('Column "$column" is not a DateTime: $value');
  }

  List<Object?>? getListOrNull(String column) {
    final value = values[column];
    if (value == null) return null;
    if (value is List) return value.cast<Object?>();
    throw StateError('Column "$column" is not a List: $value');
  }

  Map<String, Object?>? getMapOrNull(String column) {
    final value = values[column];
    if (value == null) return null;
    if (value is Map) return value.cast<String, Object?>();
    throw StateError('Column "$column" is not a Map: $value');
  }
}

/// Callback invoked after a SQL statement finishes.
///
/// [elapsed] includes driver round-trip time. Parameters are passed as bound,
/// so callers must avoid logging secrets.
typedef SqlLogger =
    void Function(String sql, List<Object?> parameters, Duration elapsed);

/// Result of a database statement.
final class DbResult {
  final List<DbRow> rows;
  final int affectedRows;

  const DbResult({required this.rows, required this.affectedRows});

  static const empty = DbResult(rows: [], affectedRows: 0);
}

/// A connection or transaction used by generated gateways.
abstract interface class OrmSession {
  /// Dialect name, for example `postgres`.
  String get dialect;

  /// Capabilities of the dialect.
  DialectCapabilities get capabilities;

  /// Identifier generator shared by this session.
  IdGenerator get ids;

  /// Executes already-compiled SQL. Only the ORM compiler calls this.
  Future<DbResult> execute(String sql, {List<Object?> parameters = const []});
}

/// Result of a health check.
final class OrmHealth {
  final bool ok;
  final String dialect;
  final Duration latency;
  final int poolSize;

  const OrmHealth({
    required this.ok,
    required this.dialect,
    required this.latency,
    this.poolSize = 0,
  });
}
