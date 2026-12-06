import 'package:serinus_orm/serinus_orm.dart';
import 'package:serinus_orm/src/query/sql_builder.dart';
import 'package:test/test.dart';

void main() {
  group('encodeColumnValue', () {
    test('JSONB maps and lists are sent as JSON text', () {
      expect(encodeColumnValue(pointMeta, {'a': 1}), '{"a":1}');
      expect(encodeColumnValue(tagsMeta, ['a', 'b']), '["a","b"]');
    });

    test('plain values pass through', () {
      expect(encodeColumnValue(nameMeta, 'alex'), 'alex');
      expect(encodeColumnValue(nameMeta, null), isNull);
    });
  });

  group('decodeColumnValue', () {
    test('vector columns decode pgvector text', () {
      expect(decodeColumnValue(embeddingMeta, '[0.1,0.2]'), [0.1, 0.2]);
      expect(decodeColumnValue(embeddingMeta, null), isNull);
    });
  });

  group('ValueCodecs', () {
    test('exposes the PostgreSQL codec table', () {
      final codecs = ValueCodecs.forDialect('postgres');
      expect(codecs.encode(tagsMeta, ['a']), '["a"]');
      expect(codecs.decode(embeddingMeta, [1, 2]), [1.0, 2.0]);
    });

    test('rejects unknown dialects', () {
      expect(
        () => ValueCodecs.forDialect('mysql'),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('encodes assignment values through the column type', () {
      final builder = SqlBuilder();
      final encoded = builder.bindColumn(
        {'a': 1},
        column: ColumnRef(
          'metadata',
          meta: const ColumnMeta(
            name: 'metadata',
            property: 'metadata',
            type: ColumnType.jsonb,
          ),
        ),
      );

      expect(encoded, '\$1');
      expect(builder.parameters.single, '{"a":1}');
    });
  });
}

const tagsMeta = ColumnMeta(
  name: 'tags',
  property: 'tags',
  type: ColumnType.jsonb,
);

const pointMeta = ColumnMeta(
  name: 'metadata',
  property: 'metadata',
  type: ColumnType.jsonb,
);

const nameMeta = ColumnMeta(
  name: 'name',
  property: 'name',
  type: ColumnType.text,
);

const embeddingMeta = ColumnMeta(
  name: 'embedding',
  property: 'embedding',
  type: ColumnType.vector,
  vectorDimensions: 3,
);
