import 'dart:io' show RawZLibFilter, ZLibDecoder;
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

/// A zlib stream inflated as it is asked for, front to back: what of it
/// is in memory is a piece, however much it holds.
final class InflatedRun {
  InflatedRun(this._deflated);

  final Uint8List _deflated;
  final RawZLibFilter _filter = RawZLibFilter.inflateFilter();

  /// How much of the stream goes in at a time.
  static const int _feed = 1 << 16;
  int _fed = 0;
  List<int> _piece = const [];
  int _taken = 0;

  /// The next bytes of it, [into] full of them — zero past its end.
  ///
  /// Throws [FormatException] for bytes that are no such stream.
  void next(Uint8List into) {
    var at = 0;
    while (at < into.length) {
      if (_taken == _piece.length && !_inflate()) {
        into.fillRange(at, into.length, 0);
        return;
      }
      final count = math.min(into.length - at, _piece.length - _taken);
      into.setRange(at, at + count, _piece, _taken);
      at += count;
      _taken += count;
    }
  }

  /// Whether there was another piece of it.
  bool _inflate() {
    while (true) {
      final piece = _filter.processed(end: _fed == _deflated.length);
      if (piece != null && piece.isNotEmpty) {
        _piece = piece;
        _taken = 0;
        return true;
      }
      if (_fed == _deflated.length) {
        return false;
      }
      final end = math.min(_fed + _feed, _deflated.length);
      _filter.process(_deflated, _fed, end);
      _fed = end;
    }
  }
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
