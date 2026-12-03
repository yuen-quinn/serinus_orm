import 'package:serinus/serinus.dart';

import '../runtime/orm.dart';

/// Opens one transaction per request and binds it to the request's async
/// scope.
///
/// Generated static gateways automatically use the request transaction.
final class OrmRequestMiddleware extends Middleware {
  const OrmRequestMiddleware(this.orm);

  final Orm orm;

  @override
  Future<void> use(ExecutionContext context, NextFunction next) {
    return orm.transaction((_) => next());
  }
}
