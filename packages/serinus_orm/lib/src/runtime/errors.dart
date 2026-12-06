/// Errors raised by serinus_orm.
library;

/// Base class for ORM errors.
sealed class OrmError implements Exception {
  const OrmError(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Thrown when a static gateway is used before a connection is installed.
final class OrmNotInitializedError extends OrmError {
  const OrmNotInitializedError()
      : super(
          'No ORM session is available. Call Orm.connect(...) and '
          'OrmContext.setDefault(...), or install OrmModule.forRoot(...).',
        );
}

/// Thrown when a feature is not supported by the active dialect.
final class UnsupportedCapability extends OrmError {
  const UnsupportedCapability(super.message);
}

/// Thrown when an entity insert is missing a required value.
final class OrmMappingError extends OrmError {
  const OrmMappingError(super.message);
}

/// Thrown when an update did not match a row.
final class OrmNotFoundError extends OrmError {
  const OrmNotFoundError(super.message);
}

/// Thrown when a query returns more than one row where one was expected.
final class OrmTooManyRowsError extends OrmError {
  const OrmTooManyRowsError(super.message);
}

/// Thrown when an update or delete would affect every row.
///
/// Full-table mutations must be expressed explicitly so a missing predicate is
/// a compile-time review issue rather than a production accident.
final class OrmUnsafeMutationError extends OrmError {
  const OrmUnsafeMutationError(super.message);
}

/// Thrown when an optimistic-lock update matched no row.
///
/// The entity version changed between the read and the write.
final class OrmConflictError extends OrmError {
  const OrmConflictError(super.message);
}

/// Thrown when a migration cannot be resolved or applied.
final class MigrationError extends OrmError {
  const MigrationError(super.message);
}
