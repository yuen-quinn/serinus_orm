/// Identifier generation contracts.
library;

/// Generates primary keys before an insert.
abstract interface class IdGenerator {
  /// Returns the next identifier.
  Future<int> nextId();

  /// Synchronous variant used by tests and bulk import paths.
  ///
  /// Throws when the generator would need to wait for the next millisecond.
  int nextIdSync();
}
