import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show Matrix4, MatrixUtils;

import '../../models/bitmap_surface.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_dab_sequence.dart';
import '../../models/canvas_point.dart';
import '../../models/cut_piece.dart';
import '../../models/guide_transform.dart';
import '../../services/brush_commit_builder.dart';
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/canvas_selection_shape.dart';
import '../../services/command.dart' show WorkAhead;
import '../../services/cut_piece_lift.dart';
import '../../services/cut_piece_stamp.dart' show buildCutPasteDab;
import '../../services/import/raster_cel_import.dart' show nothingLaid;
import '../../services/selection_clip.dart';
import '../../services/selection_lift.dart' show selectionEraseDab;
import '../../services/selection_placement.dart' show stampOnCanvas;
import '../brush/cut_into_the_hand.dart';
import 'sheet_fill.dart';
import 'sheet_ground.dart';
import 'sheet_marks_seat.dart';
import 'sheet_reads.dart';
import 'sheet_stroke_across.dart';
import 'sheet_windows.dart';

/// A cut pressed on a sheet, for the door that stands it behind the wait
/// window: what it works out [ahead] of the [step] that takes it, and the
/// windows it reads.
typedef SheetCut = ({
  WorkAhead ahead,
  void Function() step,
  Iterable<Object> reads,
});

/// THE CUT TOOL ON A SHEET: what [outline], begun at [begunAt] — both of the
/// paper's units — takes, into [hand].
///
/// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q1 · Q2): 「1.0.2는
/// 나머지까지 같은판에」 · 「그림칸 안에서 칠하는거랑 밖에서 칠하는건 나누는게 …
/// 안에서 칠하는거면 표시나 레이어나 평소처럼 캔버스에서 하듯이」 — begun in a
/// picture it is that picture's canvas's cut, and goes no further; begun on
/// the paper it takes what the paper shows, or the ink on it alone, by the
/// tool's 대상.
///
/// Null where there is nothing to cut from.
SheetCut? sheetCutOf(
  SheetMarksSeat seat,
  CanvasSelectionRegion outline, {
  required ui.Offset begunAt,
  required void Function(CutPiece piece) hand,
}) {
  final reads = seat.reads;
  if (reads == null) {
    return null;
  }
  final source = seat.tool.cutSource;
  final takeWhatItCuts = seat.tool.cutDeletesSource;
  final windows = seat.fillWindows;
  final from =
      sheetInkOwnerAt(windows, begunAt) ?? _firstUnder(windows, outline);
  if (from is SheetPictureWindow && source == CanvasReadSource.display) {
    final region = _onItsCanvas(from, outline);
    final cut = region == null
        ? null
        : reads.cutOnPicture(from, region, takeWhatItCuts: takeWhatItCuts);
    return cut == null
        ? null
        : (ahead: cut.ahead, step: cut.step, reads: [from.key]);
  }
  final paper = from == null
      ? null
      : reads
            .papers()
            .where((shown) => isSheetWindowOn(from, shown.paper))
            .firstOrNull;
  if (from == null || paper == null) {
    return null;
  }
  final under = [
    for (final (index, window) in windows.indexed)
      if (from is SheetPictureWindow
          ? window.id == from.id
          : isSheetWindowOn(window, paper.paper) &&
                (window is SheetInkWindow ||
                    source == CanvasReadSource.display))
        ?_CutWindow.under(windows, index, outline),
  ];
  final read = _SheetCutRead(
    from: from,
    paper: source == CanvasReadSource.display ? paper : null,
    under: under,
    outline: outline,
    seat: seat,
  );
  CutPiece? piece;
  return (
    ahead: (report) async => piece = await read.piece(),
    step: () {
      final cut = piece;
      cutIntoTheHand(cut, hand);
      if (cut != null && takeWhatItCuts) {
        read.takeOff();
      }
    },
    reads: [for (final window in under) window.window.key],
  );
}

/// The topmost window [outline] goes over, for one begun off them all.
SheetWindow? _firstUnder(
  List<SheetWindow> windows,
  CanvasSelectionRegion outline,
) {
  final box = outline.selectedBounds;
  final covers = ui.Rect.fromLTRB(box.left, box.top, box.right, box.bottom);
  return windows
      .where((window) => window.documentRect.overlaps(covers))
      .lastOrNull;
}

/// [outline] on the canvas [window]'s picture shows, where the paper shows
/// it.
CanvasSelectionRegion? _onItsCanvas(
  SheetPictureWindow window,
  CanvasSelectionRegion outline,
) {
  final back = Matrix4.tryInvert(window.canvasToPaper);
  final shown = CanvasSelectionRegion.combine(
    outline,
    CanvasSelectionShape([
      for (final corner in window.paperOutline)
        CanvasPoint(x: corner.dx, y: corner.dy),
    ]),
    SelectionCombineMode.intersect,
  );
  return back == null
      ? null
      : shown?.mapped((point) {
          final at = MatrixUtils.transformPoint(
            back,
            ui.Offset(point.x, point.y),
          );
          return CanvasPoint(x: at.dx, y: at.dy);
        });
}

/// A window a cut goes over: what of its cel it [keeps], and the cut's
/// outline there.
final class _CutWindow {
  _CutWindow._(this.window, this.onTheCel, this._keeps, this.region);

  static _CutWindow? under(
    List<SheetWindow> windows,
    int index,
    CanvasSelectionRegion outline,
  ) {
    final keeps = sheetInkRegionOf(windows, index);
    final onTheCel = paperOntoTheCelOf(windows[index]);
    final region = keeps == null ? null : _kept(outline, onTheCel, keeps);
    return keeps == null || region == null
        ? null
        : _CutWindow._(windows[index], onTheCel, keeps, region);
  }

  static CanvasSelectionRegion? _kept(
    CanvasSelectionRegion outline,
    GuideTransform onTheCel,
    CanvasSelectionRegion keeps,
  ) => CanvasSelectionRegion.within(outline.mapped(onTheCel.apply), keeps);

  final SheetWindow window;

  /// The paper's units onto its cel.
  final GuideTransform onTheCel;

  final CanvasSelectionRegion _keeps;

  /// The cut's outline on its cel, where it keeps what it shows.
  final CanvasSelectionRegion region;

  SelectionClip get keeps => SelectionClip.outline(_keeps);

  /// [outline], of the paper's units, on its cel as [region] is.
  CanvasSelectionRegion? regionOf(CanvasSelectionRegion outline) =>
      _kept(outline, onTheCel, _keeps);
}

/// What a cut reads of the windows [under] it, and of the [paper] they lie
/// on where it takes what is shown.
final class _SheetCutRead {
  _SheetCutRead({
    required this.from,
    required this.paper,
    required this.under,
    required this.outline,
    required this.seat,
  });

  final SheetWindow from;
  final SheetPaperShown? paper;
  final List<_CutWindow> under;
  final CanvasSelectionRegion outline;
  final SheetMarksSeat seat;

  /// What it took of each window it found anything in.
  final List<(_CutWindow, CutRead)> _taken = [];

  Future<CutPiece?> piece() async {
    for (final window in under) {
      final read = await readCutPieceAhead(
        region: window.region,
        surface: seat.celOf(window.window),
      );
      if (read != null) {
        _taken.add((window, read));
      }
    }
    if (paper case final paper?) {
      return _together(SheetGround.of(from, paper.paper), paper);
    }
    return switch (_taken) {
      [] => null,
      // One cel's own pixels, as a cut on the canvas takes them.
      [(_, final only)] => only.piece,
      _ => _together(SheetGround.of(from, _covers), null),
    };
  }

  /// The box of the paper what was taken lies in.
  ui.Rect get _covers {
    final box = outline.selectedBounds;
    return ui.Rect.fromLTRB(box.left, box.top, box.right, box.bottom);
  }

  /// All of it as one picture on [ground], under it what [paper] shows.
  Future<CutPiece?> _together(
    SheetGround ground,
    SheetPaperShown? paper,
  ) async {
    final onTheGround = outline.mapped(ground.fromPaper.apply);
    final under = paper == null
        ? nothingLaid(ground.size)
        : await sheetUnderItsInk(paper, ground: ground, cels: seat.cels);
    final read = await readCutPieceAhead(
      region: onTheGround,
      surface: await _inkOver(under, ground),
    );
    return read?.piece;
  }

  /// The windows whose ink the piece is of, and each one's cel: as it shows,
  /// its letters with it, where the paper is taken as shown, and what was
  /// taken of its drawing where the ink alone is.
  Iterable<(_CutWindow, BitmapSurface)> get _ink => paper == null
      ? [
          for (final (window, _) in _taken)
            (window, seat.celOf(window.window)),
        ]
      : [
          for (final window in under)
            (window, seat.cels.celOf(window.window)),
        ];

  /// The [_ink] over [under], a cel of [ground]. Each is
  /// taken a little past the outline, which then cuts the whole: a pixel at
  /// its edge laid between two of the ground's is whole there.
  Future<BitmapSurface> _inkOver(
    BitmapSurface under,
    SheetGround ground,
  ) async {
    final box = _covers.inflate(_pastTheOutline);
    final around = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(
        left: box.left,
        top: box.top,
        right: box.right,
        bottom: box.bottom,
      ),
    );
    final dabs = <BrushDab>[];
    for (final (window, cel) in _ink) {
      // A picture's is on the paper already, among its cut's other rows.
      if (window.window is SheetPictureWindow) {
        continue;
      }
      final region = window.regionOf(around);
      final back = window.onTheCel.back;
      final read = region == null || back == null
          ? null
          : await readCutPieceAhead(region: region, surface: cel);
      if (read != null && back != null) {
        dabs.add(
          stampOnCanvas(
            buildCutPasteDab(read.piece),
            ground.fromPaper.compose(back),
          ),
        );
      }
    }
    return dabs.isEmpty
        ? under
        : brushCommitResultForBrushDabSequenceOnBitmapSurface(
            surface: under,
            sequence: BrushDabSequence(dabs),
            layerId: from.key.layerId,
            pictureId: from.key.pictureId,
          ).afterSurface;
  }

  /// How far past the outline a window's ink is taken, in the paper's units.
  static const double _pastTheOutline = 2;

  /// What was cut leaves each cel it was cut from, as one step — one that
  /// may not be written keeps it.
  void takeOff() => seat.asOneStep(() {
    for (final (window, read) in _taken) {
      if (window.window.refusal != null || !seat.mayMark(window.window)) {
        continue;
      }
      final hole = seat.dabsLaid(window.window, [
        selectionEraseDab(
          read.lifted,
          id: 'cut-erase-${read.piece.image.id}',
        ),
      ], keeps: window.keeps);
      if (hole != null) {
        seat.put(window.window, window.keeps, hole);
      }
    }
  });
}
