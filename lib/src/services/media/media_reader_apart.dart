import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/on_a_worker.dart';
import '../../native/qa_media_span.dart';
import '../persistence/media_blob_codec.dart' show mediaBlockBytes;

/// A medium's bytes read a window at a time (`MediaWindowReader`) from the
/// isolate the app is drawn on, which waits for the disk nowhere: the file
/// is opened, measured and read off it. A cloud file comes down INSIDE a
/// read, and a document read from there (PDFium's windows, asked through
/// pdfrx) must not stand the app still while it does
/// (decoder-reads-skip-the-percent, 11-24).
///
/// 🚨A KIND OF ITS OWN, with no read that could be waited for here (card
/// opening-a-project-opens-its-file-on-the-screens-thread, 2026-12-27; 유저
/// 「멈칫은 최대한 근본적으로 해결되면 좋겠어」). ↩️It was
/// `MediaWindowReader`'s other verb: a PDF's windows were awaited, and what
/// came before the first of them was not — its length asked, its file
/// opened, and opened again as `dart:io` awaits it. 🔬The user's app stood
/// 0.75, 0.92 and 0.71 s in one afternoon (12-26) as PDFs were opened.
abstract interface class MediaReaderApart {
  /// How many bytes the medium has.
  int get length;

  /// Fills [buffer] with up to [size] bytes from [position], and answers how
  /// many landed.
  Future<int> readInto(Uint8List buffer, int position, int size);

  void close();
}

/// How much of [size] from [position] lies inside [length].
int withinMedium(int? length, int position, int size) {
  if (position < 0 || size <= 0 || (length != null && position >= length)) {
    return 0;
  }
  return length == null || size < length - position ? size : length - position;
}

/// A [MediaReaderApart] of a file, or of a stretch of one — on `dart:io`'s
/// own file, whose awaited verbs wait on threads of its own and hold
/// nobody's list.
final class FileReaderApart implements MediaReaderApart {
  FileReaderApart._(this._file, this.base, this.length);

  static Future<FileReaderApart> open(
    String path, {
    int base = 0,
    int? length,
  }) async {
    final file = await File(path).open();
    try {
      return FileReaderApart._(file, base, length ?? await file.length());
    } on Object {
      await file.close();
      rethrow;
    }
  }

  final RandomAccessFile _file;
  final int base;

  @override
  final int length;

  @override
  Future<int> readInto(Uint8List buffer, int position, int size) async {
    final wanted = withinMedium(length, position, size);
    if (wanted == 0) {
      return 0;
    }
    await _file.setPosition(base + position);
    return _file.readInto(buffer, 0, wanted);
  }

  @override
  void close() => _file.closeSync();
}

/// A [MediaReaderApart] of a medium kept compressed in blocks: a worker
/// reads one, and the windows in it are answered of that one till another
/// is asked for — as the engine's reader keeps the one block it decoded, so
/// windows of a few hundred bytes send no worker each.
///
/// ↩️Read here until 2026-12-27, 「the bytes they read are the project's own
/// — never a user's file on the cloud」: a project is the user's file, and
/// the drive it lies on holds its reads as it holds any
/// (the-app-halts-for-two-seconds-just-after-the-pen-is-down).
final class SpanReaderApart implements MediaReaderApart {
  SpanReaderApart(QaMediaSpanElsewhere this._span) : length = _span.size;

  /// Null once closed.
  QaMediaSpanElsewhere? _span;

  @override
  final int length;

  /// The block read last, by its number.
  (int, Uint8List)? _kept;

  /// The reads asked for so far, each after the one before: the engine's
  /// reader is one worker's at a time.
  Future<void> _reads = Future<void>.value();

  /// Whether a worker is reading: what is closed meanwhile is closed as it
  /// is done.
  bool _onAWorker = false;

  @override
  Future<int> readInto(Uint8List buffer, int position, int size) async {
    final wanted = withinMedium(length, position, size);
    var read = 0;
    while (read < wanted) {
      final (number, block) = await _blockAt(position + read);
      final from = position + read - number * mediaBlockBytes;
      final count = math.min(wanted - read, block.length - from);
      if (count <= 0) {
        break;
      }
      buffer.setRange(read, read + count, block, from);
      read += count;
    }
    return read;
  }

  Future<(int, Uint8List)> _blockAt(int position) async {
    final number = position ~/ mediaBlockBytes;
    final turn = _reads.then((_) async {
      final span = _span;
      if (span == null) {
        throw StateError('read from a closed media span');
      }
      if (_kept case final kept? when kept.$1 == number) {
        return kept;
      }
      _onAWorker = true;
      try {
        return _kept = (number, await onAWorker(_blockOf(span, number)));
      } finally {
        _onAWorker = false;
        if (_span == null) {
          QaMediaSpan.handedOver(span).close();
        }
      }
    });
    _reads = turn.then<void>((_) {}, onError: (_) {});
    return turn;
  }

  /// The block [number] of the medium in [span], read on a worker.
  static Uint8List Function() _blockOf(QaMediaSpanElsewhere span, int number) =>
      () {
        final held = QaMediaSpan.handedOver(span);
        final from = number * mediaBlockBytes;
        final block = Uint8List(math.min(mediaBlockBytes, span.size - from));
        try {
          final read = held.readInto(block, from, block.length);
          return Uint8List.sublistView(block, 0, read);
        } finally {
          held.handOver();
        }
      };

  @override
  void close() {
    final span = _span;
    _span = null;
    _kept = null;
    if (span != null && !_onAWorker) {
      QaMediaSpan.handedOver(span).close();
    }
  }
}
