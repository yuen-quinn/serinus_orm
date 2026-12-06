/// Describes a many-to-many join table.
///
/// Generated code supplies the key closures so the query layer never guesses
/// how a parent or target value is read.
final class ManyToManyMeta {
  const ManyToManyMeta({
    required this.table,
    required this.alias,
    required this.sourceKey,
    required this.targetKey,
    required this.sourceValue,
  });

  /// Join table name, without the global table prefix.
  final String table;

  /// Alias the join table is given in queries.
  final String alias;

  /// Join column that references the parent entity.
  final String sourceKey;

  /// Join column that references the target entity.
  final String targetKey;

  /// Reads the parent value bound to [sourceKey].
  final Object? Function(dynamic parent) sourceValue;

  /// Column name prefix used to project join columns next to the target.
  String get prefix => '__through_';
}
