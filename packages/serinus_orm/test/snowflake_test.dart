import 'package:serinus_orm/serinus_orm.dart';
import 'package:test/test.dart';

void main() {
  group('SnowflakeGenerator', () {
    test('encodes node id, timestamp and sequence', () {
      final now = DateTime.utc(2026, 1, 1);
      final generator = SnowflakeGenerator(
        SnowflakeConfig(
          nodeId: const SnowflakeNodeId.fixed(7),
          epoch: _epoch,
        ),
        clock: () => now,
      );

      final id = generator.nextIdSync();

      expect((id >> 12) & 0x3FF, 7);
      expect(id & 0xFFF, 0);
      expect(id >> 22, now.millisecondsSinceEpoch - _epoch.millisecondsSinceEpoch);
    });

    test('increments the sequence within one millisecond', () {
      final now = DateTime.utc(2026, 1, 1);
      final generator = SnowflakeGenerator(
        const SnowflakeConfig(nodeId: SnowflakeNodeId.fixed(1)),
        clock: () => now,
      );

      final ids = [for (var i = 0; i < 100; i++) generator.nextIdSync()];

      expect(ids.toSet().length, 100);
      expect(ids.map((id) => id & 0xFFF).toList(), List.generate(100, (i) => i));
    });

    test('throws when the clock moves backwards in throw mode', () {
      var now = DateTime.utc(2026, 1, 1, 0, 0, 0, 10);
      final generator = SnowflakeGenerator(
        const SnowflakeConfig(
          nodeId: SnowflakeNodeId.fixed(1),
          clockBackwards: ClockBackwardsPolicy.throwError,
        ),
        clock: () => now,
      );

      generator.nextIdSync();
      now = now.subtract(const Duration(milliseconds: 5));

      expect(
        generator.nextIdSync,
        throwsA(isA<SnowflakeClockMovedBackwards>()),
      );
    });

    test('throws when the sequence overflows in sync mode', () {
      final now = DateTime.utc(2026, 1, 1);
      final generator = SnowflakeGenerator(
        const SnowflakeConfig(nodeId: SnowflakeNodeId.fixed(1)),
        clock: () => now,
      );

      for (var i = 0; i < 4096; i++) {
        generator.nextIdSync();
      }

      expect(
        generator.nextIdSync,
        throwsA(isA<SnowflakeSequenceExhausted>()),
      );
    });

    test('throws when the timestamp is outside the 41-bit window', () {
      final generator = SnowflakeGenerator(
        SnowflakeConfig(
          nodeId: const SnowflakeNodeId.fixed(1),
          epoch: DateTime.utc(2100),
        ),
        clock: () => DateTime.utc(2026),
      );

      expect(
        generator.nextIdSync,
        throwsA(isA<SnowflakeTimestampOutOfRange>()),
      );
    });

    test('node id must be within 0..1023', () {
      expect(
        () => SnowflakeGenerator(
          const SnowflakeConfig(nodeId: SnowflakeNodeId.fixed(1024)),
        ),
        throwsA(isA<RangeError>()),
      );
    });

    test('generate 10k unique ids', () {
      final generator = SnowflakeGenerator(
        const SnowflakeConfig(nodeId: SnowflakeNodeId.fixed(3)),
      );

      final ids = <int>{};
      for (var i = 0; i < 10000; i++) {
        ids.add(generator.nextIdSync());
      }

      expect(ids.length, 10000);
    });
  });
}

final _epoch = DateTime.utc(2024);
