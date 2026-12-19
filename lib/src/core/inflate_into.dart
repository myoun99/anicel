import 'dart:io' show ZLibDecoder;
import 'dart:math' as math;
import 'dart:typed_data';

/// [deflated] — a zlib stream — inflated into [into], a piece at a time:
/// how many bytes it holds, those past [into]'s length counted and not
/// written. What of [into] it does not reach stands as it was.
///
/// Throws [FormatException] for bytes that are no such stream.
///
/// 🚨ONE COPY, INTO WHERE THEY GO (card opening-a-clip-stalls-the-ui-at-its-
/// two-ends, 2026-12-20): a list inflated whole (`ZLibDecoder().convert`)
/// is its pieces, then one list of them, then a third where its reader
/// copies it into its place — each the collector's to free, and every
/// isolate of the app stands while it does (`ReadBlock` has what that was
/// measured to cost). Three readers of a stream whose length they know
/// wrote it so: CLIP STUDIO's blocks, Photoshop's planes and TVPaint's
/// records.
int inflateInto(Uint8List deflated, Uint8List into) {
  final sink = _Into(into);
  ZLibDecoder().startChunkedConversion(sink)
    ..add(deflated)
    ..close();
  return sink.length;
}

final class _Into implements Sink<List<int>> {
  _Into(this.into);

  final Uint8List into;
  int length = 0;

  @override
  void add(List<int> piece) {
    final room = math.min(piece.length, into.length - length);
    if (room > 0) {
      into.setRange(length, length + room, piece);
    }
    length += piece.length;
  }

  @override
  void close() {}
}
