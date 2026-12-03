import 'dart:async';
import 'dart:io';

import 'id_generator.dart';

/// How the generator reacts when the system clock moves backwards.
enum ClockBackwardsPolicy {
  /// Wait until the clock catches up, up to [SnowflakeConfig.maxClockBackwards].
  wait,

  /// Fail immediately.
  throwError,
}

/// Allocates the 10-bit node identifier.
final class SnowflakeNodeId {
  final int? _fixed;
  final String? _environmentVariable;

  const SnowflakeNodeId.fixed(int value) : _fixed = value, _environmentVariable = null;

  const SnowflakeNodeId.fromEnv([
    String variable = 'SNOWFLAKE_NODE_ID',
  ])  : _fixed = null,
        _environmentVariable = variable;

  int resolve() {
    final fixed = _fixed;
    if (fixed != null) {
      _validate(fixed);
      return fixed;
    }

    final name = _environmentVariable!;
    final raw = Platform.environment[name];
    if (raw == null || raw.isEmpty) {
      throw StateError(
        'Missing Snowflake node id. Set the $name environment variable '
        'to a value between 0 and 1023.',
      );
    }

    final parsed = int.tryParse(raw);
    if (parsed == null) {
      throw StateError('$name must be an integer, got "$raw".');
    }
    _validate(parsed);
    return parsed;
  }

  static void _validate(int value) {
    if (value < 0 || value > 1023) {
      throw RangeError.range(value, 0, 1023, 'nodeId');
    }
  }
}

/// Snowflake generator configuration.
final class SnowflakeConfig {
  final SnowflakeNodeId nodeId;
  final DateTime? epoch;
  final ClockBackwardsPolicy clockBackwards;
  final Duration maxClockBackwards;

  const SnowflakeConfig({
    this.nodeId = const SnowflakeNodeId.fixed(0),
    this.epoch,
    this.clockBackwards = ClockBackwardsPolicy.wait,
    this.maxClockBackwards = const Duration(milliseconds: 5),
  });
}

/// Clock abstraction so tests can supply a deterministic time source.
typedef SnowflakeClock = DateTime Function();

/// 41-bit timestamp, 10-bit node id, 12-bit sequence.
final class SnowflakeGenerator implements IdGenerator {
  static const int nodeBits = 10;
  static const int sequenceBits = 12;
  static const int nodeShift = sequenceBits;
  static const int timestampShift = sequenceBits + nodeBits;
  static const int maxSequence = (1 << sequenceBits) - 1;
  static const int maxTimestamp = (1 << 41) - 1;

  SnowflakeGenerator(
    SnowflakeConfig config, {
    SnowflakeClock? clock,
  })  : _nodeId = config.nodeId.resolve(),
        _epochMs = (config.epoch ?? DateTime.utc(2024))
            .toUtc()
            .millisecondsSinceEpoch,
        _config = config,
        _clock = clock ?? (() => DateTime.now().toUtc());

  final int _nodeId;
  final int _epochMs;
  final SnowflakeConfig _config;
  final SnowflakeClock _clock;

  int _lastTimestamp = -1;
  int _sequence = 0;
  Future<void> _queue = Future<void>.value();

  /// The node id this generator was configured with.
  int get nodeId => _nodeId;

  @override
  Future<int> nextId() {
    final result = Completer<int>();
    _queue = _queue.then((_) async {
      try {
        result.complete(await _nextId());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }

  @override
  int nextIdSync() {
    final now = _now();
    if (now < _lastTimestamp) {
      throw SnowflakeClockMovedBackwards(
        lastTimestamp: _lastTimestamp,
        now: now,
      );
    }

    if (now == _lastTimestamp) {
      _sequence = (_sequence + 1) & maxSequence;
      if (_sequence == 0) {
        throw SnowflakeSequenceExhausted();
      }
    } else {
      _sequence = 0;
    }

    return _compose(now);
  }

  Future<int> _nextId() async {
    while (true) {
      final now = _now();

      if (now < _lastTimestamp) {
        final behind = _lastTimestamp - now;
        if (_config.clockBackwards == ClockBackwardsPolicy.throwError ||
            behind > _config.maxClockBackwards.inMilliseconds) {
          throw SnowflakeClockMovedBackwards(
            lastTimestamp: _lastTimestamp,
            now: now,
          );
        }
        await Future<void>.delayed(Duration(milliseconds: behind + 1));
        continue;
      }

      if (now == _lastTimestamp) {
        _sequence = (_sequence + 1) & maxSequence;
        if (_sequence == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
          continue;
        }
      } else {
        _sequence = 0;
      }

      return _compose(now);
    }
  }

  int _compose(int now) {
    final elapsed = now - _epochMs;
    if (elapsed < 0 || elapsed > maxTimestamp) {
      throw SnowflakeTimestampOutOfRange(
        timestamp: now,
        epoch: _epochMs,
      );
    }

    _lastTimestamp = now;
    return (elapsed << timestampShift) | (_nodeId << nodeShift) | _sequence;
  }

  int _now() => _clock().toUtc().millisecondsSinceEpoch;
}

/// Thrown when the system clock moves backwards beyond the configured limit.
final class SnowflakeClockMovedBackwards extends Error {
  final int lastTimestamp;
  final int now;

  SnowflakeClockMovedBackwards({
    required this.lastTimestamp,
    required this.now,
  });

  @override
  String toString() =>
      'SnowflakeClockMovedBackwards: last=$lastTimestamp now=$now';
}

/// Thrown when 4096 ids were generated in the same millisecond and the caller
/// used [SnowflakeGenerator.nextIdSync].
final class SnowflakeSequenceExhausted extends Error {
  SnowflakeSequenceExhausted();

  @override
  String toString() =>
      'SnowflakeSequenceExhausted: more than 4096 ids in one millisecond';
}

/// Thrown when the current time cannot be encoded in 41 bits relative to the
/// configured epoch.
final class SnowflakeTimestampOutOfRange extends Error {
  final int timestamp;
  final int epoch;

  SnowflakeTimestampOutOfRange({
    required this.timestamp,
    required this.epoch,
  });

  @override
  String toString() =>
      'SnowflakeTimestampOutOfRange: timestamp=$timestamp epoch=$epoch';
}
