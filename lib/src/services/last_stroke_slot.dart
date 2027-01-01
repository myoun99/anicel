import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/brush_stamp_image.dart';
import '../native/engine_stamp_pictures.dart';
import 'brush_stroke_commit_data.dart';
import 'cut_piece_slot.dart';

/// A stroke as it landed, in [box] of a sheet — null on the canvas.
typedef LandedStroke = ({String? box, BrushStrokeCommitData stroke});

/// A sheet a stroke was drawn on, which lays it there again.
abstract interface class LaysAStrokeAgain {
  /// Whether a box the stroke was kept in still stands.
  bool get canLayAgain;

  void layAgain();
}

/// The last drawing action, held so 확정 can lay it down again.
///
/// 🗣️유저 2026-09-24 (confirm-button-Q2): 「일반상태=마지막 스트로크 재입력」,
/// and how: 「그냥 브러시로 다시 그린다기보단 **그린걸 픽셀 보관해서 덮는게**
/// 가장 쉽고 깔끔하고 가벼운 근본적인 방법」. So this holds what a drawing
/// verb LANDED — the brush, the eraser, the bucket and a shape fill, which
/// come down the stroke funnel, and the cut tool's stamp, which lands
/// through the piece door (F-293) — with the blend it landed with, so an
/// erase lays down as an erase. Laying it down again is one step and one
/// undo.
///
/// Lifetime (유저 08-27): until the app closes. It survives cuts and
/// projects, like [CutPieceSlot] and for the same reason: it holds dabs and
/// pixels, nothing that belongs to the project it came from.
///
/// A stroke drawn on a sheet is laid again on that sheet ([LaysAStrokeAgain])
/// for as long as its ink stands, and on nothing after: the canvas is not
/// where it was drawn.
///
/// 🚨ONE STEP OF THE HISTORY IS ONE DRAWING ACTION
/// (`HistoryGestures.stepUnderWay`): a shape's inside and the stroke over
/// it, a sheet's stroke in every box it ran on into. ↩️Each that landed took
/// the place of the last, and 확정 laid the line of a filled shape alone.
///
/// ↩️Only the canvas's were held, so Enter after a
/// stroke on the conte's paper laid the canvas's last one, on a picture the
/// hand was not on (검증/서피스 2026-12-31, card enter-on-the-conte-paper-
/// lays-the-canvas-stroke-again).
class LastStrokeSlot extends ChangeNotifier {
  LastStrokeSlot() {
    census.add(this);
  }

  /// Every slot alive — one per app — for [allStrokeBytes].
  static final Set<LastStrokeSlot> census = <LastStrokeSlot>{};

  /// What every held stroke costs, read by the memory census directly —
  /// counted once, like the cut piece and for its reason
  /// ([CutPieceSlot.allPieceBytes]).
  static int get allStrokeBytes {
    var total = 0;
    for (final slot in census) {
      total += slot.strokeBytes;
    }
    return total;
  }

  /// The pictures every held stroke stamps ([_stamps]) — counted on this
  /// row, so on no other (`EngineTileLedger.recordsHold`).
  static Iterable<BrushStampImage> get allStamps => [
    for (final slot in census) ..._stamps(slot._strokes),
  ];

  /// What landed, in its order — each with the box of the sheet it landed
  /// in, where it was drawn on one.
  List<LandedStroke> _held = const [];

  Iterable<BrushStrokeCommitData> get _strokes =>
      _held.map((landed) => landed.stroke);

  /// The step of the history they landed in — weakly: a step holds what it
  /// takes to undo it.
  WeakReference<Object>? _step;

  /// The sheet they were drawn on — null for the canvas's.
  LaysAStrokeAgain? _sheet;

  /// What landed on [sheet] — null for the canvas —, where the last was
  /// drawn there.
  List<LandedStroke> heldOn(LaysAStrokeAgain? sheet) =>
      identical(_sheet, sheet) ? _held : const [];

  /// Remembers [stroke] as the last drawing action — with what landed before
  /// it in the same [step], where it landed in one. On the canvas, or in
  /// [box] of [sheet].
  ///
  /// ⛔Without its promotion. Those tiles were blended against the cel the
  /// stroke landed on, so they could never be laid down anywhere else — and
  /// holding them would keep that cel's pictures alive for as long as the
  /// app runs.
  ///
  /// With its selection: what landed was cut there, where it landed, and is
  /// cut there again (2026-11-14 — ↩️the dabs came here cut on the CPU).
  void hold(
    BrushStrokeCommitData stroke, {
    required Object? step,
    LaysAStrokeAgain? sheet,
    String? box,
  }) {
    final goesOn =
        step != null &&
        identical(_step?.target, step) &&
        identical(_sheet, sheet);
    _held = [
      if (goesOn) ..._held,
      (box: box, stroke: stroke.withoutPromotion()),
    ];
    _step = step == null ? null : WeakReference(step);
    _sheet = sheet;
    notifyListeners();
  }

  /// Whether [sheet] can lay its stroke again changed: its boxes come and
  /// go with its pages.
  void standsOtherwise(LaysAStrokeAgain sheet) {
    if (identical(_sheet, sheet)) {
      _tellLater();
    }
  }

  /// [sheet]'s ink stands no more: what was drawn there last is laid
  /// nowhere again.
  void letGoOf(LaysAStrokeAgain sheet) {
    if (identical(_sheet, sheet)) {
      _held = const [];
      _sheet = null;
      _tellLater();
    }
  }

  /// What the held stroke costs resident: its rasterized pixels and what
  /// is here of the pictures its dabs stamp (a bucket fill or a cut piece
  /// is one dab carrying the whole picture). Each picture counts once,
  /// however many dabs stamp it — and the cut slot's own picture not
  /// here: the cut tool stamps that slot's piece itself, the one object,
  /// counted on its own row ([CutPieceSlot.allPieceBytes]).
  ///
  /// ↩️By each picture's size till 2026-12-01 (F-627 — 🗣️유저 「RAM에
  /// 남는 그림 항목? 아직 뭐가 있는지 확인하고」): a stamp the engine
  /// carried, its bytes never read here, was counted as RAM it did not
  /// hold, and a cut piece stamped was counted here and on its slot's
  /// row both.
  int get strokeBytes {
    var bytes = 0;
    for (final stroke in _strokes) {
      bytes += stroke.strokePixels?.lengthInBytes ?? 0;
    }
    for (final stamp in _stamps(_strokes)) {
      if (CutPieceSlot.census.any(
        (slot) => identical(slot.piece?.image, stamp),
      )) {
        continue;
      }
      // What is here for it, asked without its bytes: a picture the engine
      // carried holds them there, and counting must not be what reads
      // them back — a fill's piece keeps its coverage here.
      bytes += EngineStampPictures.bytesHere(stamp);
    }
    return bytes;
  }

  /// The pictures the dabs of [strokes] stamp, each once — by identity: two
  /// pictures alike are held twice, and the stamp's `==` reads both.
  static Set<BrushStampImage> _stamps(
    Iterable<BrushStrokeCommitData> strokes,
  ) => Set<BrushStampImage>.identity()..addAll([
        for (final stroke in strokes)
          for (final dab in stroke.sourceDabs) ?dab.stamp,
      ]);

  /// Installed by the mounted canvas panel, which is the only thing that
  /// can reach a cel to lay the stroke on. Null while no canvas is up — the
  /// same channel shape [CutPieceSlot.pasteAtOriginHandler] has.
  void Function()? get reinputHandler => _reinputHandler;
  void Function()? _reinputHandler;

  /// ⚠️It changes [canReinput], so it is news — sent a microtask later,
  /// because a panel installs it from its own lifecycle, inside a build.
  set reinputHandler(void Function()? handler) {
    if (identical(handler, _reinputHandler)) {
      return;
    }
    _reinputHandler = handler;
    _tellLater();
  }

  void _tellLater() => scheduleMicrotask(() {
    if (!_disposed) {
      notifyListeners();
    }
  });

  bool _disposed = false;

  /// Whether there is a stroke to lay down, and a canvas or its sheet to
  /// lay it on.
  bool get canReinput => switch (_sheet) {
    final sheet? => sheet.canLayAgain,
    null => _held.isNotEmpty && _reinputHandler != null,
  };

  /// Lays it down again, where there is one to lay ([canReinput]).
  void reinput() {
    if (!canReinput) {
      return;
    }
    if (_sheet case final sheet?) {
      sheet.layAgain();
    } else {
      _reinputHandler?.call();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    census.remove(this);
    super.dispose();
  }
}
