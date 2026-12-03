import 'package:serinus_orm/serinus_orm.dart';

final class FakeIdGenerator implements IdGenerator {
  FakeIdGenerator([this._next = 1]);

  int _next;

  @override
  Future<int> nextId() async => nextIdSync();

  @override
  int nextIdSync() => _next++;
}

final class QueryCall {
  QueryCall(this.sql, this.parameters);

  final String sql;
  final List<Object?> parameters;

  @override
  String toString() => '$sql $parameters';
}

final class FakeSession implements OrmSession {
  FakeSession({DbResult? result}) : _result = result ?? DbResult.empty;

  DbResult _result;
  final List<DbResult> _queue = [];
  final List<QueryCall> calls = [];
  @override
  final FakeIdGenerator ids = FakeIdGenerator();

  set result(DbResult value) => _result = value;

  void enqueue(DbResult value) => _queue.add(value);

  String get lastSql => calls.last.sql;
  List<Object?> get lastParameters => calls.last.parameters;

  @override
  String get dialect => 'postgres';

  @override
  DialectCapabilities get capabilities => DialectCapabilities.postgres;

  @override
  Future<DbResult> execute(
    String sql, {
    List<Object?> parameters = const [],
  }) async {
    calls.add(QueryCall(sql, parameters));
    if (_queue.isNotEmpty) return _queue.removeAt(0);
    return _result;
  }
}
