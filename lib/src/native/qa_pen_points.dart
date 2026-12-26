// The engine's Rust library carries the book of the points the OS saw
// (rust/native/pen/src/points.rs), and its names are found in that code
// asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:convert' show utf8;
import 'dart:ffi';
import 'dart:ui' show PointerDeviceKind;

import 'package:ffi/ffi.dart' show malloc, using;
import 'package:flutter/foundation.dart';

import '../services/persistence/app_support_path.dart';
import 'gpu_engine_asset.dart';

/// One point the OS saw of a contact (H56): where in the view's physical
/// pixels, when on the clock Flutter stamps that platform's pointer data
/// by, and what a pointer datum carries of the pen in a datum's own units —
/// null where the reader gives none, and the message's own datum says it —
/// and what the tablet driver's packet said of the pen at its moment
/// ([DriverReading]), where the reader paired a pen's or a mouse's point
/// with the driver's packet (points.rs `Point::driven`) — and whether the
/// pen's place is one of its tablet's own reports' (`Placed::ByReports`).
typedef OsPoint = ({
  double x,
  double y,
  Duration at,
  double? pressure,
  double? tilt,
  double? orientation,
  DriverReading? driven,
  bool byReport,
});

/// What the tablet driver's packet that put the pen at a point said of it
/// (points.rs `Driven`): its pressure, 0..1; its lean — the pen top's
/// compass bearing in degrees and its altitude as a part of a right angle,
/// as a Wintab packet's orientation reads (qa_tablet_bridge.dart) — where
/// the device declares an orientation; and its twist about the barrel in
/// degrees, where it declares one.
typedef DriverReading = ({
  double pressure,
  ({double bearing, double altitude})? lean,
  double? twist,
});

@Native<Int32 Function()>(symbol: 'qa_pen_points_start')
external int _start();

@Native<Int32 Function(Int32, Double, Double, Int64)>(
  symbol: 'qa_pen_points_take',
)
external int _take(int kind, double x, double y, int micros);

@Native<Size Function(Pointer<Double>, Size)>(symbol: 'qa_pen_points_taken')
external int _taken(Pointer<Double> out, int room);

@Native<Int64 Function()>(symbol: 'qa_pen_points_passed')
external int _passed();

@Native<Size Function(Pointer<Uint64>, Size)>(symbol: 'qa_pen_points_lost')
external int _lost(Pointer<Uint64> out, int room);

@Native<Size Function(Pointer<Uint64>, Size)>(symbol: 'qa_pen_points_placed')
external int _placed(Pointer<Uint64> out, int room);

@Native<Size Function(Pointer<Uint64>, Size)>(symbol: 'qa_pen_points_late')
external int _late(Pointer<Uint64> out, int room);

@Native<Void Function(Int32)>(symbol: 'qa_pen_points_by_reports')
external void _goByReports(int on);

@Native<Void Function(Pointer<Uint8>, Size)>(
  symbol: 'qa_pen_points_keep_forms_in',
)
external void _keepFormsIn(Pointer<Uint8> file, int length);

@Native<Void Function(Int32)>(symbol: 'qa_pen_cursor_along')
external void _goAlong(int on);

@Native<Size Function(Pointer<Uint64>, Size)>(symbol: 'qa_pen_points_reports')
external int _reports(Pointer<Uint64> out, int room);

/// Where what is found of a tablet's own reports is kept from run to run
/// (own_kept.rs): which bits of them are the pen, and nothing it drew.
String penFormsFile() =>
    testRedirectedAppSupportPath('pen-forms.txt', sandbox: 'pen');

/// THE POINTS THE OS SAW (H56) — the book a platform's reader writes each
/// message's points into before Flutter hears of the message, read here by
/// where the message's datum is handed and when.
///
/// ⚠️A channel could not carry this, for the pen ledger's reason
/// ([QaPenLedger]): a channel message and a pointer event travel two queues
/// with no order between them.
abstract final class QaPenPoints {
  /// The numbers a point is handed as (points.rs `POINT_WORDS`).
  static const int _words = 11;

  static bool _started = false;

  /// Replaces the native book in tests — the test binding runs on no
  /// platform that writes one.
  @visibleForTesting
  static List<OsPoint>? Function(
    PointerDeviceKind kind,
    double x,
    double y,
    Duration stamped,
  )?
  debugTake;

  /// Starts the platform's reader once there is a window to read
  /// (Windows: the Flutter view's subclass): asked at each datum till it
  /// answers.
  static void start() {
    if (_started || debugTake != null) {
      return;
    }
    _started = _start() != 0;
  }

  /// Whether a pen's points are laid by its tablet's own reports from here
  /// on, where its driver says the pen some reports late (own_reports.rs):
  /// Windows' alone. Set again for nothing.
  ///
  /// What is found of a tablet's reports is kept in [penFormsFile] for the
  /// next run, whose first stroke goes by it (own_kept.rs).
  static bool get byReports => _byReports;
  static bool _byReports = false;
  static set byReports(bool on) {
    if (on != _byReports) {
      _byReports = on;
      if (on) {
        _keepForms(penFormsFile());
      }
      _goByReports(on ? 1 : 0);
    }
  }

  static void _keepForms(String file) => using((arena) {
    final named = utf8.encode(file);
    final bytes = arena<Uint8>(named.length);
    bytes.asTypedList(named.length).setAll(0, named);
    _keepFormsIn(bytes, named.length);
  });

  /// Whether the cursor goes along with a pen from the point it came down at
  /// from here on (cursor_along.rs): Windows' alone. Set again for nothing.
  static bool get cursorAlong => _cursorAlong;
  static bool _cursorAlong = false;
  static set cursorAlong(bool on) {
    if (on != _cursorAlong) {
      _cursorAlong = on;
      _goAlong(on ? 1 : 0);
    }
  }

  /// What became of those reports since they were turned to: the strokes
  /// heard of, how many began by them, and the times one went over to the
  /// driver's words and came back — and how far a pen drawn by those words
  /// got with its reports (own_reports.rs `Counts`): how many were heard and
  /// how many words of the driver's, how many times their form was looked
  /// for and what the last look missed ([missing]), the words told their
  /// report, and the times a form was found and let go of. Null while they
  /// are not.
  static ({
    int strokes,
    int byThem,
    int wentOver,
    int cameBack,
    int heard,
    int words,
    int looks,
    int missing,
    int beside,
    int found,
    int lost,
  })?
  get reports => switch (_byReports ? _counts(_reports, 11) : const <int>[]) {
    [
      final strokes,
      final heard,
      final words,
      final looks,
      final missing,
      final beside,
      final found,
      final lost,
      final byThem,
      final wentOver,
      final cameBack,
    ] =>
      (
        strokes: strokes,
        byThem: byThem,
        wentOver: wentOver,
        cameBack: cameBack,
        heard: heard,
        words: words,
        looks: looks,
        missing: missing,
        beside: beside,
        found: found,
        lost: lost,
      ),
    _ => null,
  };

  /// What a look for the form of a tablet's reports may miss, the nearer to
  /// all of it the later (own_reports.rs `Missing`) — nothing first.
  static const List<String> missing = [
    'nothing',
    'across',
    'down',
    'pressure',
    'tip',
  ];

  /// [reports] as the strip and the log say them.
  ///
  /// 🚨HOW FAR IT GOT IS SAID WITH IT (유저's forty strokes of 2026-12-26):
  /// not one had gone by its tablet's reports, and nothing written of them
  /// told whether none were heard or none understood.
  static String? reportsSaid() => switch (reports) {
    final reports? =>
      '${reports.byThem} of ${reports.strokes} strokes, '
          'over ${reports.wentOver} back ${reports.cameBack}; '
          'heard ${reports.heard} and ${reports.words} words, '
          'looks ${reports.looks} missing ${missing[reports.missing]}, '
          'beside ${reports.beside}, '
          'found ${reports.found} lost ${reports.lost}',
    null => null,
  };

  /// The points of the datum of [kind] Flutter was handed at ([x], [y]) —
  /// in the shape the embedder hands it — and [stamped], the oldest first;
  /// null where no reader wrote its message's, and the datum's own point is
  /// all there is.
  ///
  /// 🚨Of its own [kind] alone (H61): on Windows the cursor that follows a
  /// pen writes its batches on the pen's pixels (points.rs `Kind`).
  static List<OsPoint>? take(
    PointerDeviceKind kind,
    double x,
    double y,
    Duration stamped,
  ) {
    final override = debugTake;
    if (override != null) {
      return override(kind, x, y, stamped);
    }
    final count = _take(_numberOf(kind), x, y, stamped.inMicroseconds);
    if (count < 0) {
      return null;
    }
    if (count == 0) {
      return const [];
    }
    // As many as the batch has, however many: the book keeps every point.
    final out = malloc<Double>(count * _words);
    try {
      final read = _taken(out, count);
      return pointsOf(out.asTypedList(read * _words));
    } finally {
      malloc.free(out);
    }
  }

  /// The number the book names [kind] by (points.rs `Kind`): a pen's two
  /// ends one kind — the crate holds these numbers to its own.
  static int _numberOf(PointerDeviceKind kind) => switch (kind) {
    PointerDeviceKind.touch => 0,
    PointerDeviceKind.mouse => 1,
    PointerDeviceKind.stylus || PointerDeviceKind.invertedStylus => 2,
    PointerDeviceKind.trackpad => 3,
    PointerDeviceKind.unknown => 4,
  };

  /// The points [words] hand, [_words] numbers each as the book writes them
  /// (points.rs `Point::words`): x, y, the time in microseconds, the
  /// pressure, the tilt, the orientation, and the driver's pressure,
  /// bearing, altitude and twist — NaN read as none — and whether its place
  /// is a report's.
  @visibleForTesting
  static List<OsPoint> pointsOf(List<double> words) {
    double? given(double word) => word.isNaN ? null : word;
    return [
      for (var at = 0; at + _words <= words.length; at += _words)
        (
          x: words[at],
          y: words[at + 1],
          at: Duration(microseconds: words[at + 2].toInt()),
          pressure: given(words[at + 3]),
          tilt: given(words[at + 4]),
          orientation: given(words[at + 5]),
          driven: _drivenAt(words, at + 6),
          byReport: words[at + 10] == 1,
        ),
    ];
  }

  /// What the driver's packet said at a point, from its four numbers at
  /// [at] (points.rs `Driven`): none where no packet gave a pressure.
  static DriverReading? _drivenAt(List<double> words, int at) {
    final pressure = words[at];
    if (pressure.isNaN) {
      return null;
    }
    final (bearing, altitude, twist) = (
      words[at + 1],
      words[at + 2],
      words[at + 3],
    );
    return (
      pressure: pressure,
      lean: bearing.isNaN || altitude.isNaN
          ? null
          : (bearing: bearing, altitude: altitude),
      twist: twist.isNaN ? null : twist,
    );
  }

  /// How many messages' points no datum was paired with — each a message
  /// whose points no stroke got. Null where nobody counts them: no reader
  /// writes the book on macOS and Linux (points.rs `WRITTEN`).
  static int? get passed {
    final passed = debugTake != null ? 0 : _passed();
    return passed < 0 ? null : passed;
  }

  /// How many messages' points did not all reach the book, by why
  /// (points.rs `Lost`): the mouse's history [full], a history [unread]
  /// — each a stretch of a line the OS saw and no stroke got (H59 법 A:
  /// counted first). The book itself keeps every point a reader writes.
  /// Null where nobody counts them, as [passed] is.
  static ({int full, int unread})? get lost =>
      switch (_counts(_lost, _losses)) {
        [final full, final unread] => (full: full, unread: unread),
        _ => null,
      };

  /// How many points the app took, by who told their place (points.rs
  /// `Placed`): the OS itself, a [finer] teller within a pixel of the OS's
  /// — or one [refused], further from it than that, and the point left at
  /// the OS's (F-749: a line through whole pixels is a staircase, and a
  /// device whose every finer place is refused draws one yet) — or the
  /// tablet's own report ([byReports]). Null where nobody counts them, as
  /// [passed] is.
  static ({int byTheOs, int finer, int refused, int byReports})? get placed =>
      switch (_counts(_placed, _placers)) {
        [final byTheOs, final finer, final refused, final byReports] => (
          byTheOs: byTheOs,
          finer: finer,
          refused: refused,
          byReports: byReports,
        ),
        _ => null,
      };

  /// How many messages of a pen on its tablet were heard how late: within
  /// each of [lateWithin] milliseconds of the driver's own stamp, and past
  /// them all last (points.rs `Book::heard`). Windows' alone.
  static List<int> get late => _counts(_late, lateWithin.length + 1);

  /// points.rs `LATE_WITHIN`.
  static const List<int> lateWithin = [1, 2, 4, 8, 16, 32, 64];

  /// The ways a message's points are lost (points.rs `LOSSES`), and the
  /// tellers of a point's place (`PLACERS`).
  static const int _losses = 2;
  static const int _placers = 4;

  /// The counts [read] writes, [many] at most — each a nought while a test
  /// plays the book.
  static List<int> _counts(
    int Function(Pointer<Uint64> out, int room) read,
    int many,
  ) {
    if (debugTake != null) {
      return List.filled(many, 0);
    }
    final out = malloc<Uint64>(many);
    try {
      final count = read(out, many);
      return [for (var at = 0; at < count; at += 1) out[at]];
    } finally {
      malloc.free(out);
    }
  }
}
