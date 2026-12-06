import '../metadata/metadata.dart';
import 'sql_builder.dart';

/// A reference to one column, optionally qualified with a table name or alias.
///
/// Predicates, expressions, selections and window terms store a [ColumnRef]
/// instead of a `(column, qualifier)` pair so a column can be rendered the same
/// way everywhere.
base class ColumnRef {
  const ColumnRef(this.column, {this.qualifier, this.meta});

  /// Creates a reference from a bare column name.
  const ColumnRef.named(this.column, {this.qualifier}) : meta = null;

  /// Column name.
  final String column;

  /// Optional table alias or name used to qualify [column].
  final String? qualifier;

  /// Column metadata, when the reference came from an entity field.
  ///
  /// Typed references are already encoded by `Field`, so binding them does not
  /// run the codec again.
  final ColumnMeta? meta;

  /// Returns a copy of this reference with [qualifier] applied.
  ///
  /// Returning [ColumnRef] keeps the qualifier independent from the builder, so
  /// comparing keys is not affected by the statement it is compiled into.
  ColumnRef withQualifier(String? qualifier) =>
      ColumnRef(column, qualifier: qualifier);

  /// Renders `"table"."column"`, or `"column"` when no qualifier is set.
  String sql(SqlBuilder builder) =>
      builder.dialect.quoteColumn(column, qualifier: qualifier);

  /// Renders `"table"."column"` when no builder is available.
  String toSql() => sql(SqlBuilder());

  @override
  bool operator ==(Object other) =>
      other is ColumnRef &&
      other.column == column &&
      other.qualifier == qualifier;

  @override
  int get hashCode => Object.hash(column, qualifier);

  @override
  String toString() => qualifier == null ? column : '$qualifier.$column';
}

/// A [ColumnRef] whose rendered qualifier follows [SqlBuilder.defaultQualifier].
///
/// Fields and expressions created without an explicit qualifier use this so a
/// joined statement can qualify base columns without changing the field. Keys
/// created during eager builds keep [ColumnRef.withQualifier] semantics.
final class QualifiedColumn extends ColumnRef {
  const QualifiedColumn(
    super.column, {
    super.qualifier,
    super.meta,
  });

  @override
  String sql(SqlBuilder builder) {
    final resolved = qualifier ?? builder.defaultQualifier;
    return builder.dialect.quoteColumn(column, qualifier: resolved);
  }
}
