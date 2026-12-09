import 'dart:convert';
import 'dart:typed_data';

import 'package:postgres/postgres.dart' show UndecodedBytes;
import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm/src/query/sql_builder.dart';
import 'package:test/test.dart';

void main() {
  const embeddingRef = ColumnRef('embedding');

  const embedding = ColumnMeta(
    name: 'embedding',
    property: 'embedding',
    type: ColumnType.vector,
    vectorDimensions: 3,
  );

  const halfEmbedding = ColumnMeta(
    name: 'embedding',
    property: 'embedding',
    type: ColumnType.vector,
    vectorDimensions: 3,
    vectorHalf: true,
  );

  test('renders vector(n) and rejects dimension drift', () {
    expect(SchemaSync.sqlType(embedding), 'vector(3)');
    expect(() => encodeColumnValue(embedding, [1, 2]), throwsArgumentError);
    final encoded = encodeColumnValue(embedding, [1, 2, 3]);
    expect(encoded, isA<VectorParameter>());
    expect((encoded as VectorParameter).text, '[1.0,2.0,3.0]');
  });

  test('binds vectors with an explicit pgvector cast', () {
    final builder = SqlBuilder();
    final placeholder = builder.bindVector([1, 2, 3]);
    expect(placeholder, '\$1::vector');
    expect(builder.parameters, ['[1.0,2.0,3.0]']);

    final encodedBuilder = SqlBuilder();
    final encoded = encodedBuilder.bind(
      encodeColumnValue(embedding, [0.1, 0.2, 0.3]),
    );
    expect(encoded, '\$1::vector');
  });

  test('renders halfvec(n) and binds an explicit halfvec cast', () {
    expect(SchemaSync.sqlType(halfEmbedding), 'halfvec(3)');
    final encoded = encodeColumnValue(halfEmbedding, [1, 2, 3]);
    expect(encoded, isA<VectorParameter>());
    expect((encoded as VectorParameter).half, isTrue);
    expect(encoded.text, '[1.0,2.0,3.0]');

    final builder = SqlBuilder();
    expect(builder.bind(encoded), '\$1::halfvec');
  });

  test('decodes halfvec binary values by payload length', () {
    // pgvector sends an int16 dimension, two padding bytes, then one
    // big-endian binary16 per element: 1.0, 0.0, -2.0.
    final bytes = ByteData(4 + 2 * 3);
    bytes.setUint16(0, 3);
    bytes.setUint16(4, 0x3C00);
    bytes.setUint16(6, 0x0000);
    bytes.setUint16(8, 0xC000);
    final value = UndecodedBytes(
      typeOid: 0,
      isBinary: true,
      bytes: bytes.buffer.asUint8List(),
      encoding: utf8,
    );
    expect(parseVector(value), [1.0, 0.0, -2.0]);
  });

  test('uses a halfvec cast for a halfvec column reference', () {
    const ref = ColumnRef('embedding', meta: halfEmbedding);
    final builder = SqlBuilder();
    final sql =
        VectorDistanceExpression(ref, VectorMetric.cosine, [1, 0, 0])
            .compile(builder);
    expect(sql, '("embedding" <=> \$1::halfvec)');
  });

  test('compiles cosine, l2 and inner-product distances', () {
    final query = [1.0, 0.0, 0.0];
    for (final entry in {
      VectorMetric.cosine: '<=>',
      VectorMetric.l2: '<->',
      VectorMetric.innerProduct: '<#>',
    }.entries) {
      final builder = SqlBuilder();
      final sql = VectorDistanceExpression(
        embeddingRef,
        entry.key,
        query,
      ).compile(builder);
      expect(sql, '("embedding" ${entry.value} \$1::vector)');
      expect(builder.parameters, ['[1.0,0.0,0.0]']);
    }
  });

  test('orders by a distance expression', () {
    final builder = SqlBuilder();
    final order = VectorDistanceExpression(embeddingRef, VectorMetric.cosine, [
      1,
      2,
      3,
    ]).asc();
    expect(order.compile(builder), '("embedding" <=> \$1::vector) ASC');
    expect(builder.parameters, ['[1.0,2.0,3.0]']);
  });

  test('renders an HNSW index with opclass and options', () {
    final sql = SchemaSync.indexStatement(
      'items',
      index: const IndexMeta(
        name: 'items_embedding_hnsw',
        columns: ['embedding'],
        method: IndexMethod.hnsw,
        opclass: IndexOpclass.vectorCosineOps,
        options: {'m': '16', 'ef_construction': '64'},
      ),
    );
    expect(
      sql,
      'CREATE INDEX IF NOT EXISTS "items_embedding_hnsw" '
      'ON "items" USING hnsw ("embedding" vector_cosine_ops) '
      'WITH (m = 16, ef_construction = 64)',
    );
  });
}
