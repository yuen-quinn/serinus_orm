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
