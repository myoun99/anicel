@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/native_scratch.dart' show withNativeBytes;
import 'package:anicel/src/native/qa_cel_compressor.dart';

/// The zstd doors driven against the real engine ([_compressor]): what
/// [QaCelCompressor] compresses it decompresses byte for byte, and a frame
/// that is not zstd comes back null rather than as bytes.
///
/// ↩️Real-binary-or-skip until the connection round (connection-round-
/// checklist H): the compressor was the C engine's, found by a path. It is
/// the engine's own now, in the code asset every run builds, so nothing
/// here skips.
void main() {
  Uint8List patterned(int length, int seed) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i += 1) {
      bytes[i] = (i * seed + (i >> 5)) & 0xFF;
    }
    return bytes;
  }

  /// What [frame] holds, copied out of the block taken and that given back.
  Uint8List? back(Uint8List frame) {
    final taken = QaCelCompressor.takeFrame(frame);
    if (taken == null) {
      return null;
    }
    try {
      return Uint8List.fromList(taken.block.asTypedList(taken.length));
    } finally {
      malloc.free(taken.block);
    }
  }

  test('compress then decompress is the identity', () {
    for (final seed in [1, 37, 91]) {
      final bytes = patterned(64 * 64 * 4, seed);
      final frame = QaCelCompressor.compress(bytes);
      expect(frame, isNotNull, reason: '$_compressor wrote no frame');
      expect(frame!.length, lessThan(bytes.length));
      expect(back(frame), bytes);
    }
  });

  test('🎯come in pieces, it is the frame of the whole — past what the '
      'engine keeps of it, too', () {
    // Past two windows and a block (native/compress's `Press`).
    final bytes = patterned(9 << 20, 91);
    // Some of it pressing to nothing smaller, so there is a frame to take
    // before the end.
    final random = math.Random(5);
    for (var at = 1 << 20; at < 4 << 20; at += 1) {
      bytes[at] = random.nextInt(256);
    }
    final press = QaCelPress.open(bytes.length)!;
    var at = 0;
    for (var piece = 1; at < bytes.length; piece = piece * 3 % 300007 + 1) {
      final next = Uint8List.sublistView(
        bytes,
        at,
        math.min(at + piece, bytes.length),
      );
      withNativeBytes(next, (data) => press.add(data, next.length));
      at += next.length;
    }
    final pieces = press.close();

    expect(pieces, hasLength(greaterThan(1)), reason: '⛔premise');
    expect(
      [for (final piece in pieces) ...piece],
      QaCelCompressor.compress(bytes),
    );
    expect(QaCelPress.debugHeld, 0);
  });

  test('🚨more than was said to come, or less, is no frame', () {
    void add(QaCelPress press, int count) => withNativeBytes(
      Uint8List(count),
      (data) => press.add(data, count),
    );
    final over = QaCelPress.open(100)!;
    add(over, 60);
    expect(() => add(over, 41), throwsStateError);
    over.letGo();

    final under = QaCelPress.open(100)!;
    add(under, 99);
    expect(under.close, throwsStateError);
    expect(QaCelPress.debugHeld, 0);
  });

  test('the last byte in is the last byte out', () {
    // A copy-in that stops short, or a copy-out that reads one byte less,
    // both show at the tail — so the tail is pinned on its own.
    final bytes = patterned(4097, 5);
    bytes[4096] = 0xAB;
    final frame = QaCelCompressor.compress(bytes)!;
    final taken = back(frame)!;
    expect(taken.length, 4097);
    expect(taken[4096], 0xAB);
  });

  test('a frame that is not zstd decompresses to null, not to bytes', () {
    for (final notZstd in [patterned(64, 3), Uint8List(0)]) {
      expect(QaCelCompressor.takeFrame(notZstd), isNull);
    }
    expect(QaCelCompressor.compress(Uint8List(0)), isNull);
  });

  test('🧪a forced refusal answers null, which is what writes deflate', () {
    QaCelCompressor.debugForceRefusal = true;
    addTearDown(() => QaCelCompressor.debugForceRefusal = false);
    expect(QaCelCompressor.compress(patterned(4096, 7)), isNull);
  });
}

/// The compressor these ask — named as a path, so a lane that changed only
/// the engine's compressor runs this file (`affected_tests` picks a test by
/// the paths it writes out, 보드/인프라 2026-11-08 05:35).
const _compressor = 'packages/gpu_engine/rust/native/compress';
