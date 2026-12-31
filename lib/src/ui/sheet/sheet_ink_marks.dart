import 'package:flutter/foundation.dart' show Listenable;
import 'package:flutter/rendering.dart';

import '../../core/neighbour_pairs.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/cut_piece.dart';
import '../../models/drawing_guide.dart' show SymmetryShape;
import '../../models/viewport_point.dart';
import '../../services/canvas_flood_fill.dart';
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/layer_pose_matrix.dart' show placedRectBounds;
import '../../services/selection_clip.dart';
import '../canvas/content_marks.dart';
import '../canvas/shape_show.dart';
import 'sheet_colours.dart';
import 'sheet_cut.dart';
import 'sheet_fill.dart';
import 'sheet_marks_seat.dart';
import 'sheet_reads.dart' show isSheetWindowOn;
import 'sheet_selection.dart';
import 'sheet_shape_targets.dart';
import 'sheet_stage.dart';
import 'sheet_stroke_across.dart';
import 'sheet_windows.dart';

/// The points of a layer a sheet is shown on, through its panel's view.
extension SheetPoints on CanvasViewport {
  /// [position], a point of this layer, on the paper.
  Offset paperOf(Offset position) => (position - Offset(panX, panY)) / zoom;

  /// [position], a point of this layer, on [window]'s cel — the way a
  /// press there reaches its view: back through the view's laying
  /// ([SheetWindow.viewLaidBy]) and its viewport. Null where the laying
  /// has no way back.
  CanvasPoint? onTheCelOf(SheetWindow window, Offset position) {
    var inView = position;
    if (window.viewLaidBy(this) case final laid?) {
      final back = Matrix4.tryInvert(laid);
      if (back == null) {
        return null;
      }
      inView = MatrixUtils.transformPoint(back, position);
    }
    return window
        .inkViewport(this)
        .viewportToCanvas(ViewportPoint(x: inView.dx, y: inView.dy));
  }

  /// [point] of [window]'s cel on this layer — [onTheCelOf]'s way back.
  Offset shownOf(SheetWindow window, CanvasPoint point) {
    final at = window.inkViewport(this).canvasToViewport(point);
    final inView = Offset(at.x, at.y);
    return switch (window.viewLaidBy(this)) {
      final laid? => MatrixUtils.transformPoint(laid, inView),
      null => inView,
    };
  }
}

/// THE CANVAS'S OWN TOOLS ON A SHEET'S INK: what each finds there and marks
/// (F-420), over the views its windows are drawn on in.
final class SheetMarksOnTheInk implements SheetInkMarks {
  SheetMarksOnTheInk(this._seat);

  final SheetMarksSeat _seat;

  @override
  GradientRangeHold? get heldRange => _seat.heldRange;

  @override
  bool takesPressAt(Offset global) => _seat.isAPhotosPress(global);

  /// The sheet's colours, as an eyedropper takes them.
  final SheetColours _colours = SheetColours();

  @override
  int? colourAt(Offset paper, CanvasReadSource source) =>
      switch (_seat.reads) {
        final reads? => _colours.at(
          paper,
          source: source,
          reads: reads,
          cels: _seat.cels,
        ),
        null => null,
      };

  @override
  Future<void>? get coloursComing => _colours.coming;

  @override
  SheetCut? cutOf(
    CanvasSelectionRegion outline, {
    required Offset begunAt,
    required void Function(CutPiece piece) hand,
  }) => sheetCutOf(_seat, outline, begunAt: begunAt, hand: hand);

  /// What an eyedropper read is read anew: an image landed, or no
  /// eyedropper is over the sheet any more.
  void forgetColours() => _colours.forget();

  /// The range a fill pressed at [point] of [window]'s cel makes.
  Future<FillRange?> fillRangeOn(
    SheetWindow window,
    CanvasPoint point,
    SymmetryShape? symmetry,
  ) async {
    final reads = _seat.reads;
    if (reads == null) {
      return null;
    }
    if (window is SheetPictureWindow) {
      return reads.fillOnPicture(window, point, symmetry);
    }
    final paper = reads
        .papers()
        .where((shown) => isSheetWindowOn(window, shown.paper))
        .firstOrNull;
    return paper == null
        ? null
        : sheetFillRange(
            (from: window, point: point, paper: paper),
            cels: _seat.cels,
            options: _seat.tool.fillOptions,
            opacity: _seat.tool.activeOpacity,
          );
  }

  @override
  Listenable get changes => _seat.inkChanges;

  @override
  ContentTextSeat? textSeatAt(Offset global, {required bool pressed}) {
    final box = _seat.box;
    if (box == null) {
      return null;
    }
    final at = box.globalToLocal(global);
    final window = sheetInkOwnerAt(
      _seat.strokeWindows,
      _seat.viewport.paperOf(at),
    );
    if (window == null || window.refusal != null) {
      if (pressed) {
        refuseAt(at);
      }
      return null;
    }
    return pressed && !_seat.mayMark(window) ? null : _textSeatOf(window, box);
  }

  @override
  ContentTextSeat? textSeatOn(ContentPlace at) {
    final box = _seat.box;
    final window = sheetWindowAt(_seat.strokeWindows, at);
    return box == null || window == null ? null : _textSeatOf(window, box);
  }

  ContentTextSeat? _textSeatOf(SheetWindow window, RenderBox box) =>
      switch (_seat.textCelOf(window)) {
        final cel? => (
          cel: cel,
          at: window.place,
          onTheCel: (global) =>
              _seat.viewport.onTheCelOf(window, box.globalToLocal(global)),
          landIn: (land) => _seat.asOneStep(() {
            _seat.beforeLanding(
              sheetWindowAt(_seat.strokeWindows, window.place) ?? window,
            );
            land();
          }),
        ),
        null => null,
      };

  @override
  void shows(ContentHeld? held) => _seat.strokes.shows(held);

  @override
  ContentPlace? pictureAt(Offset global) => switch (_windowAt(global)) {
    final SheetPictureWindow picture => picture.place,
    _ => null,
  };

  @override
  BrushFrameKey? celAt(Offset global, {required bool pressed}) {
    final window = _windowAt(global);
    if (window?.refusal != null && pressed) {
      refuseAt(_seat.box!.globalToLocal(global));
    }
    return window == null || window.refusal != null ? null : window.key;
  }

  SheetWindow? _windowAt(Offset global) => switch (_seat.box) {
    final box? => sheetInkOwnerAt(
      _seat.strokeWindows,
      _onThePaper(global, box),
    ),
    null => null,
  };

  @override
  ContentStage? stageOn(ContentPlace? on) =>
      sheetStageOn(_seat, on, paperScale: _seat.paperScale);

  ContentSelected? Function()? _selected;

  @override
  void keepsInside(ContentSelected? Function()? selected) =>
      _selected = selected;

  /// What was last found selected, what laid it on the paper, and what it is
  /// there.
  ({ContentSelected of, Object way, SheetSelected onPaper})? _found;

  /// What is selected on the sheet, [now] ([keepsInside]) — the same object
  /// while it is the same selection, lying where it lay: a picture is laid
  /// elsewhere on the paper as the cuts before it move. Null for a
  /// picture's while that picture is up nowhere.
  SheetSelected? _onPaper(ContentSelected now) {
    final on = now.on;
    final picture = on == null ? null : sheetWindowAt(_seat.strokeWindows, on);
    if (on != null && picture == null) {
      return null;
    }
    final way = (
      switch (picture) {
        final SheetPictureWindow picture => picture.canvasToPaper,
        _ => null,
      },
      _seat.paperScale,
    );
    if (_found case final found?
        when identical(found.of.region, now.region) &&
            found.of.options == now.options &&
            found.way == way) {
      return found.onPaper;
    }
    final onPaper = (
      onPaper: now.region.mapped(
        stageOntoThePaper(picture, paperScale: _seat.paperScale).apply,
      ),
      options: now.options,
    );
    _found = (of: now, way: way, onPaper: onPaper);
    return onPaper;
  }

  final SheetKeeps _keeps = SheetKeeps();

  /// What of its cel the window at [index] of [windows] keeps of a mark
  /// made now ([SheetStrokeGround.keepsAt]) — nothing of one made while what
  /// is selected is in a picture up nowhere.
  SelectionClip? keepsAt(List<SheetWindow> windows, int index) {
    final region = sheetInkRegionOf(windows, index);
    final selected = _selected?.call();
    final onPaper = selected == null ? null : _onPaper(selected);
    if (region == null || (selected != null && onPaper == null)) {
      return null;
    }
    final window = windows[index];
    return _keeps.of(
      window,
      region,
      selected: onPaper,
      wall: () => _seat.celOf(window).pasteboard,
    );
  }

  /// What takes a mark whose press lands at [global]: first the view of the
  /// window on top there, as it would take a stroke started there, and then
  /// every other window's. None off every window, on a window that refuses
  /// the pen — which says why, as it does to a stroke — and on one whose cel
  /// may not be marked ([SheetMarksSeat.mayMark]).
  @override
  List<ContentShapeTarget> targetsAt(Offset global, {required bool pressed}) {
    final box = _seat.box;
    if (box == null) {
      return const [];
    }
    final at = box.globalToLocal(global);
    final windows = _seat.strokeWindows;
    final window = sheetInkOwnerAt(windows, _seat.viewport.paperOf(at));
    if (window != null && window.refusal != null) {
      if (pressed) {
        refuseAt(at);
      }
      return const [];
    }
    final owner = window == null || (pressed && !_seat.mayMark(window))
        ? null
        : _targetOf(windows.indexOf(window), box, pressed: pressed);
    return owner == null
        ? const []
        : [
            owner,
            for (final (index, other) in windows.indexed)
              if (other.id != window!.id && other.shows != null)
                ?_targetOf(index, box, pressed: pressed),
          ];
  }

  @override
  ContentRefusals refusals() {
    final refusing = SheetRefusals(_seat.strokeWindows, refuse: _seat.refuse);
    return (path, {required inside}) {
      final box = _seat.box;
      if (box == null) {
        return;
      }
      final paper = [
        for (final point in path) _onThePaper(point, box),
      ];
      for (final (from, to) in neighbourPairs(paper)) {
        refusing.along(from, to);
      }
      if (inside) {
        refusing.within(paper);
      }
    };
  }

  @override
  ContentShapeTarget? outlineTarget(List<Offset> outline) {
    final box = _seat.box;
    if (box == null || outline.isEmpty) {
      return null;
    }
    final paper = [
      for (final corner in outline) _onThePaper(corner, box),
    ];
    final begun = sheetInkOwnerAt(_seat.strokeWindows, paper.first);
    if (begun != null) {
      return targetsAt(outline.first, pressed: true).firstOrNull;
    }
    final covers = paper
        .skip(1)
        .fold(paper.first & Size.zero, (covers, corner) {
          return covers.expandToInclude(corner & Size.zero);
        });
    final reached = _seat.strokeWindows.reversed
        .where(
          (window) =>
              window.refusal == null && window.documentRect.overlaps(covers),
        )
        .firstOrNull;
    return reached == null || !_seat.mayMark(reached)
        ? null
        : _targetOf(_seat.strokeWindows.indexOf(reached), box, pressed: true);
  }

  Offset _onThePaper(Offset global, RenderBox box) =>
      _seat.viewport.paperOf(box.globalToLocal(global));

  /// The view of the window at [index] as the canvas's own tools mark it,
  /// this layer laid in [box] — none where no view of it is up. Whether its
  /// cel may be marked is asked once, as a mark first comes to it, and of a
  /// hand passing over not at all.
  ContentShapeTarget? _targetOf(
    int index,
    RenderBox box, {
    required bool pressed,
  }) {
    final windows = _seat.strokeWindows;
    final window = windows[index];
    final show = _seat.showOn(window);
    if (show == null) {
      return null;
    }
    final onTheCel = paperOntoTheCelOf(window);
    final shownOn = placedRectBounds(onTheCel, window.documentRect);
    late final keeps = keepsAt(windows, index);
    late final may = !pressed || _seat.mayMark(window);
    return (
      show: show,
      hold: () => _seat.holdOn(window),
      onTheCel: (global) =>
          _seat.viewport.onTheCelOf(window, box.globalToLocal(global)),
      clip: () => keeps,
      takes: (bounds) =>
          (bounds == null || shownOn.overlaps(bounds)) &&
          keeps != null &&
          may,
      cel: () => _seat.celOf(window),
    );
  }

  /// The refusal of the window a press at [position] lands on, at the
  /// cursor — the canvas's notice for a press on an empty cell it may not
  /// fill.
  void refuseAt(Offset position) {
    final at = _seat.viewport.paperOf(position);
    if (sheetInkOwnerAt(_seat.strokeWindows, at)?.refusal case final why?) {
      _seat.refuse(why);
    }
  }
}
