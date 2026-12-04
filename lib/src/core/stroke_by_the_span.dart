import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'zero_bytes.dart';

/// What is counted of the app through a stroke ([StrokeByTheSpan]), a row
/// each, in the order the rows are written.
enum StrokeDid {
  /// A pen sample the stroke took.
  points('points'),

  /// Dabs were queued for the stroke's next step.
  queued('queued'),

  /// A step was laid.
  steps('steps'),

  /// A step was held for a frame of the canvas's pictures being drawn.
  held('held'),

  /// A frame was asked of a screen.
  asked('asked'),

  /// One asked was turned back: no surface Flutter was done reading.
  waited('waited'),

  /// One began to be drawn.
  begun('begun'),

  /// One the GPU finished was put up.
  up('up'),

  /// A frame of the app's was built.
  frames('frames'),

  /// A raster of Flutter's finished.
  rasters('raster'),

  /// A batch of what the engine alone held was copied here
  /// (`EngineTileLedger.copyHereABatch` — what a rest of the hand asks).
  copied('copied'),

  /// A batch of tiles was folded (`EngineTileLedger.foldABatch` — what a
  /// rest of the hand asks).
  folded('folded'),

  /// The stroke's overlay came to show none of the tiles it showed
  /// (`ActiveStrokeOverlayModel.showStaged` · `reset`).
  cleared('cleared');

  const StrokeDid(this.row);

  /// What its row is headed by.
  final String row;
}

/// 🔬WHAT THE APP DID THROUGH THE NEWEST STROKE, COUNTED BY THE SPAN: from
/// its press, [spans] spans of [spanMicros] each, and in each how many pen
/// samples it took, how many times dabs were queued, steps laid and held,
/// screens' frames asked for, turned back, begun and put up, frames of the
/// app's built and rasters of Flutter's finished, batches copied here and
/// folded at rest, and the overlay emptied ([StrokeDid]).
///
/// 🚨COUNTED ALWAYS — the debug window up or not; the window only writes
/// it down, opened after the fact.
/// 🔬검증/서피스 2026-12-01 21:38 (card the-first-stroke-on-a-cel-just-moved-
/// to-stalls-a-fifth-of-a-second; a Surface Pro 11, a release build of
/// 88f35a9bf): eight strokes of 0.6 s, the debug window never opened, each
/// grew to a quarter of its line and stood there till the pen lifted, the
/// rest up at once 45 ms after — and with the window opened, four of four
/// were on time. Every instrument of a stroke's steps counted only while
/// that window is up (`StrokeSteps`, `PointerClock`, `FrameStats`): the
/// stall was gone wherever anything read it. Read by the code alone, five
/// places could hold a line so — the step held for a frame being drawn,
/// the screen's turn of surfaces, Flutter's raster, the pen's samples not
/// come, the line's own steadying — and each stands or falls by which row
/// is empty in the spans the line stood.
/// 🗣️유저 2026-11-23 (card the-galaxy-tab-canvas-went-slow-on-build-1095):
/// 「몇번을 임시빌드로 테스트하게 만드는거냐고 … 모든가능성 철저하게 검사해서
/// 디버그화면 만들면되지」.
///
/// What a count costs: the wall's clock read, and an add.
abstract final class StrokeByTheSpan {
  /// How long a span is: three frames of 60 Hz.
  static const int spanMicros = 50000;

  /// How many spans are counted from a press: 2.4 s — a short stroke and
  /// what stands after its lift, and a shape held still past its drag.
  /// 🔬F-642 (검증/서피스 2026-12-04 04:2x, a Surface Pro 11, a profile
  /// build of effe43ffb): a rectangle dragged 0.45 s and held went from
  /// the screen at its press +1.26–1.33 s, six of six — past the last of
  /// 24 spans, so nothing counted said what came then; with the rows of
  /// what comes at rest ([StrokeDid.copied] · [StrokeDid.folded]) and of
  /// the overlay emptied ([StrokeDid.cleared]). ↩️24 (1.2 s) till then.
  static const int spans = 48;

  /// The wall's clock, in microseconds: the one a raster's finish is told
  /// by after the fact (`FramePhase.rasterFinishWallTime`).
  static int _wall() => DateTime.now().microsecondsSinceEpoch;

  /// The clock the spans are counted by — a test's own where it says one.
  @visibleForTesting
  static int Function()? debugMicros;

  static int _micros() => debugMicros?.call() ?? _wall();

  /// When the newest stroke was pressed ([_micros]) — none till one is.
  static int? _pressedAt;

  /// How long after its press the pen lifted — none till it does.
  static int? _liftedAfter;

  /// What was counted: a row of [spans] for each [StrokeDid], one after
  /// another.
  static final Int32List _counted = Int32List(StrokeDid.values.length * spans);

  /// The spans of [what], the first first.
  static Int32List _row(StrokeDid what) {
    final from = what.index * spans;
    return Int32List.sublistView(_counted, from, from + spans);
  }

  /// A stroke was pressed: counted anew from here.
  static void pressed() {
    forget();
    _pressedAt = _micros();
  }

  /// The pen lifted from the stroke.
  static void lifted() {
    if (_pressedAt case final at?) {
      _liftedAfter = _micros() - at;
    }
  }

  /// [what] happened now, [times] over.
  static void did(StrokeDid what, [int times = 1]) =>
      didAt(what, _micros(), times);

  /// The stroke's overlay came to show none of the tiles it showed
  /// ([StrokeDid.cleared]) — the first time since the press kept with who
  /// emptied it, the calls it came down nearest first, in rows no wider
  /// than a row of the counts ([lines]).
  /// 🔬F-642 (검증/서피스 2026-12-04 09:3x, a Surface Pro 11, a profile
  /// build of 9ba0eac82): a rectangle dragged 0.45 s and held went from the
  /// screen as the overlay emptied at its press +1150–1200 ms, six of six,
  /// a rest's copies here just before it — and in a widget test held as
  /// long, nothing emptied it till it landed.
  static void emptied() {
    did(StrokeDid.cleared);
    final at = _pressedAt;
    if (at != null && _emptiedRows == null) {
      _emptiedRows = _rowsOf(
        '$_emptiedHead+${(_micros() - at) ~/ 1000} ms  ',
        _membersOf(StackTrace.current).skip(2),
      );
    }
  }

  /// What the rows of [emptied] start with ([lines]): the first, and each
  /// after it.
  static const String _emptiedHead = ' emptied by ';
  static const String _emptiedGoesOn = '   < ';

  /// How many rows [emptied] is written in ([lines]).
  /// 🔬F-642 (검증/서피스 2026-12-04 14:2x, a Surface Pro 11, a profile
  /// build of 880c9c149): one row said 「reset < resetOverlay」 six of six
  /// — the call that asked for it was named past what the row held, and
  /// eleven calls ask it. ↩️One till then.
  static const int _emptiedRowCount = 2;

  /// How wide a row is written ([lines]) — the debug window's column holds
  /// it whole on the Galaxy Tab (`the_debug_window_fits_the_galaxy_tab_
  /// test.dart`), and the rows of [emptied] keep within it.
  static const int _rowWidth = 1 + 7 + spans;

  /// The rows of [emptied], once the overlay emptied since the press.
  static List<String>? _emptiedRows;

  /// The calls [trace] came down, nearest first, by their members' names.
  static List<String> _membersOf(StackTrace trace) => [
    for (final frame in trace.toString().split('\n'))
      if (RegExp(r'^#\d+\s+(.+?) \(').firstMatch(frame) case final named?)
        named.group(1)!.split('.').last,
  ];

  /// [head], then [names] — each whole, one at least a row — in as many of
  /// [_emptiedRowCount] rows as they take, none wider than [_rowWidth] but
  /// for a name that is, each after the first begun [_emptiedGoesOn].
  static List<String> _rowsOf(String head, Iterable<String> names) {
    final rows = <String>[];
    var row = head;
    var named = false;
    for (final name in names) {
      final more = named ? '$row < $name' : '$row$name';
      if (!named || more.length <= _rowWidth) {
        row = more;
        named = true;
        continue;
      }
      rows.add(row);
      if (rows.length == _emptiedRowCount) {
        return rows;
      }
      row = '$_emptiedGoesOn$name';
    }
    return [...rows, row];
  }

  /// [what] happened at [micros] of the wall's clock, [times] over:
  /// counted in the span it fell in — nothing of what came before the
  /// press, past the last span, or with no stroke pressed yet.
  static void didAt(StrokeDid what, int micros, [int times = 1]) {
    final at = _pressedAt;
    if (at == null || micros < at) {
      return;
    }
    final span = (micros - at) ~/ spanMicros;
    if (span < spans) {
      _row(what)[span] += times;
    }
  }

  /// How many of [what] were counted in each span, the first first.
  static List<int> counted(StrokeDid what) =>
      List.unmodifiable(_row(what));

  /// The rows as the debug window writes them: when the pen lifted, then
  /// a row each ([StrokeDid]) — a character a span, `.` where none was
  /// counted, the count to nine, `+` past it. Each row is there whatever
  /// was counted.
  static List<String> lines() => [
    'STROKE  by ${spanMicros ~/ 1000} ms  '
        'lift ${_liftedAfter == null ? '—' : '${_liftedAfter! ~/ 1000} ms'}',
    for (final what in StrokeDid.values)
      ' ${what.row.padRight(7)}${_row(what).map(_mark).join()}',
    for (var row = 0; row < _emptiedRowCount; row += 1)
      _emptiedRows?.elementAtOrNull(row) ?? (row == 0 ? '$_emptiedHead—' : ''),
  ];

  static String _mark(int count) => switch (count) {
    0 => '.',
    < 10 => '$count',
    _ => '+',
  };

  /// No stroke pressed yet.
  static void forget() {
    _pressedAt = null;
    _liftedAfter = null;
    _emptiedRows = null;
    zeroBytes(_counted.buffer.asUint8List());
  }
}
