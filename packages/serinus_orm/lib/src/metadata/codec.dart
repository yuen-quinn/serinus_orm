/// Value encoding and decoding shared by the query builder, the repository and
/// generated row mappers.
///
/// A codec is chosen per [ColumnType] and dialect, so PostgreSQL-specific
/// handling such as pgvector text parsing lives here instead of being spread
/// across the runtime and generated code.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:postgres/postgres.dart' show UndecodedBytes;

import '../metadata/metadata.dart';

/// Converts a Dart value to the form the driver expects.
abstract interface class ValueEncoder {
  Object? encode(ColumnMeta column, Object? value);
}

/// Converts a driver value to the Dart type of [column].
abstract interface class ValueDecoder {
  Object? decode(ColumnMeta column, Object? value);
}

/// A PostgreSQL value ready to be bound with an explicit `::vector` cast.
final class VectorParameter {
  const VectorParameter(this.values);

  final List<double> values;

  String get text => '[${values.join(',')}]';
}

/// Encoders and decoders for one SQL dialect.
final class ValueCodecs {
  const ValueCodecs._(this.encoders, this.decoders);

  final Map<ColumnType, ValueEncoder> encoders;
  final Map<ColumnType, ValueDecoder> decoders;

  /// PostgreSQL codecs.
  ///
  /// The `postgres` driver infers `List` as an array, so JSONB arrays and maps
  /// are sent as JSON text and let PostgreSQL cast them to `jsonb`.
  static final postgres = ValueCodecs._(_postgresEncoders, _postgresDecoders);

  /// Returns the codec table for [dialect].
  static ValueCodecs forDialect(String dialect) => switch (dialect) {
    'postgres' => postgres,
    _ => throw UnsupportedError('Unsupported SQL dialect "$dialect"'),
  };

  Object? encode(ColumnMeta column, Object? value) {
    if (value == null) return null;
    final encoder = encoders[column.type];
    return encoder == null ? value : encoder.encode(column, value);
  }

  Object? decode(ColumnMeta column, Object? value) {
    if (value == null) return null;
    final decoder = decoders[column.type];
    return decoder == null ? value : decoder.decode(column, value);
  }
}

final Map<ColumnType, ValueEncoder> _postgresEncoders = {
  ColumnType.jsonb: const _JsonbEncoder(),
  ColumnType.vector: const _VectorEncoder(),
};

final Map<ColumnType, ValueDecoder> _postgresDecoders = {
  ColumnType.vector: const _VectorDecoder(),
};

final class _JsonbEncoder implements ValueEncoder {
  const _JsonbEncoder();

  @override
  Object? encode(ColumnMeta column, Object? value) {
    if (value is List || value is Map) return jsonEncode(value);
    return value;
  }
}

final class _VectorEncoder implements ValueEncoder {
  const _VectorEncoder();

  @override
  Object? encode(ColumnMeta column, Object? value) {
    if (value is! List) {
      throw ArgumentError.value(
        value,
        column.property,
        'Vector columns require List<double>',
      );
    }
    final vector = [
      for (final item in value)
        if (item is num)
          item.toDouble()
        else
          throw ArgumentError.value(
            item,
            column.property,
            'Vector elements must be numeric',
          ),
    ];
    final dimensions = column.vectorDimensions;
    if (dimensions != null && vector.length != dimensions) {
      throw ArgumentError.value(
        vector.length,
        column.property,
        'Expected $dimensions dimensions',
      );
    }
    return VectorParameter(vector);
  }
}

final class _VectorDecoder implements ValueDecoder {
  const _VectorDecoder();

  @override
  Object? decode(ColumnMeta column, Object? value) => parseVector(value);
}

/// Parses a pgvector text or binary value such as `[0.1,0.2]`.
List<double>? parseVector(Object? value) {
  if (value == null) return null;
  if (value is UndecodedBytes) {
    if (!value.isBinary) return parseVector(value.asString);
    final data = ByteData.sublistView(value.bytes);
    final dimensions = data.getUint16(0);
    return [for (var i = 0; i < dimensions; i++) data.getFloat32(4 + i * 4)];
  }
  if (value is List) {
    return [
      for (final item in value)
        if (item is num) item.toDouble() else double.parse(item.toString()),
    ];
  }
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  final body = text.startsWith('[') && text.endsWith(']')
      ? text.substring(1, text.length - 1)
      : text;
  if (body.trim().isEmpty) return const [];
  return [for (final part in body.split(',')) double.parse(part.trim())];
}

/// Encodes [value] for its PostgreSQL [column].
Object? encodeColumnValue(ColumnMeta column, Object? value) =>
    ValueCodecs.postgres.encode(column, value);

/// Maps a row value to the Dart type declared by [column].
///
/// Generated `fromRow` closures call this so column-type handling stays in one
/// place. [DbRow] accessors remain available for hand-written metadata.
Object? decodeColumnValue(ColumnMeta column, Object? value) =>
    ValueCodecs.postgres.decode(column, value);
