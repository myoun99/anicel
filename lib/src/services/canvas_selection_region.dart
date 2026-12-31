import 'dart:math' as math;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/point_bounds.dart';
import '../models/canvas_point.dart';
import '../models/dirty_region.dart';
import '../native/engine_selection_masks.dart';
import 'canvas_selection_shape.dart';
import 'pixel_run_contours.dart';

/// How a freshly drawn marquee/lasso combines with the region already
/// selected (R26 #16 — CSP's four selection modes; 유저 원문
/// "갱신/추가/삭제/선택중", 기본값 = 추가).
///
/// [replace] 갱신 · [add] 추가 · [subtract] 삭제 · [intersect] 선택중
/// (the intersection — "선택 중에서 다시 고른다").
enum SelectionCombineMode {
  replace,
  add,
  subtract,
  intersect;

  /// The default the user asked for: a new drag ADDS to what is already
  /// selected instead of throwing it away.
  static const SelectionCombineMode defaultMode = SelectionCombineMode.add;

  /// The English label.
  ///
  /// ja followed the PS/CSP Japanese terms and ko the user's own words (the
  /// same rule the brush blend labels follow); other languages keep the
  /// shared English vocabulary. ↩️Every language has its own words now
  /// (유저 2026-09-15, blend-mode-names-language-Q1: 「블렌드 모드도 모든
  /// 언어로 번역」), keyed by `name` in the string tables — the ko rows are
  /// still the user's words — through `SelectionCombineModeWords` in
  /// `ui/text/model_vocabulary.dart`, which a service cannot import.
  String get label => switch (this) {
    replace => 'Replace',
    add => 'Add',
    subtract => 'Subtract',
    intersect => 'Intersect',
  };

  String toJson() => name;

  static SelectionCombineMode fromJson(Object? value) =>
      SelectionCombineMode.values.firstWhere(
        (mode) => mode.name == value,
        orElse: () => SelectionCombineMode.defaultMode,
      );

  /// Whether a step under this mode can only take coverage AWAY — 삭제
  /// cuts and 선택중 narrows. 갱신 and 추가 are the two that can add.
  bool get _onlyRemoves => this == subtract || this == intersect;

  /// Membership through one step: [inside] is the fold so far, [hit] the
  /// operand's own answer.
  ///
  /// ⛔THE ONE TABLE. The point test folds by it and the engine's mask by
  /// the same (region.wgsl's `op`, from the mode's [Enum.index]), so a mode
  /// cannot mean one thing to the hit test and another to the lift.
  bool _fold(bool inside, bool hit) => switch (this) {
    replace => hit,
    add => inside || hit,
    subtract => inside && !hit,
    intersect => inside && hit,
  };
}

/// One step of a composite selection: an OPERAND folded in under a [mode].
///
/// The operand is usually ONE polygon ([CanvasSelectionCopies]). A symmetry
/// guide makes a single drag draw several, and those copies are one step
/// rather than several: they are one act, so the mode applies to them
/// TOGETHER (their union), undo takes them back together, and every reader
/// folds them as a unit.
///
/// 🚨That union is the whole reason a step can hold a list. Folding the
/// copies as separate steps gives the right answer for replace/add/subtract
/// and the WRONG one for intersect — narrowing to copy A and then to copy B
/// leaves their overlap, which for a plain left/right mirror is nothing at
/// all. "∩ (A ∪ B)" has to be one step or it cannot be said.
///
/// ↩️The step list could not nest when that was written, so the union had
/// nowhere else to live. It can now: an operand may be a whole selection
/// ([CanvasSelectionNested], I-23's inverse). The copies stay a list all the
/// same — they are one act, which a nested selection is not.
///
/// ⛔Every reader asks the OPERAND, never its kind: the hit, the path, the
/// coverage and its spelling for the engine are each subtype's to answer,
/// and the fold over them is written once, in [CanvasSelectionRegion].
sealed class CanvasSelectionStep {
  /// One polygon.
  factory CanvasSelectionStep(
    CanvasSelectionShape shape,
    SelectionCombineMode mode,
  ) => CanvasSelectionCopies([shape], mode);

  CanvasSelectionStep._(this.mode);

  /// The copies one guided act drew, folded as their union.
  factory CanvasSelectionStep.copies(
    List<CanvasSelectionShape> shapes,
    SelectionCombineMode mode,
  ) = CanvasSelectionCopies;

  /// A whole selection folded in as ONE operand.
  factory CanvasSelectionStep.region(
    CanvasSelectionRegion region,
    SelectionCombineMode mode,
  ) = CanvasSelectionNested;

  final SelectionCombineMode mode;

  /// Whether [point] is inside the operand — before [mode] applies.
  bool hits(CanvasPoint point);

  /// The operand as ONE path in [map]'s space.
  ui.Path _pathIn(ui.Offset Function(CanvasPoint) map);

  /// Points whose box holds everything the operand can select.
  Iterable<ui.Offset> get _coverage;

  /// Whether folding this step can leave less than the coverage box says:
  /// a mode that takes coverage away, or an operand whose own box is only a
  /// superset of what it selects.
  bool get _shrinksFold;

  /// The operand when it IS one polygon; null otherwise.
  CanvasSelectionShape? get _loneShape;

  /// The operand with each of its outlines through [map], a ring at a time
  /// ([CanvasSelectionRegion.ringsThrough]).
  CanvasSelectionStep ringsThrough(
    List<CanvasPoint> Function(List<CanvasPoint> ring) map,
  );

  /// The operand cut at [wall], as a step under [mode] — null when nothing
  /// of it is left inside ([CanvasSelectionRegion.clippedTo] reads that as
  /// the empty set).
  CanvasSelectionStep? _clippedTo(ui.Rect wall, SelectionCombineMode mode);

  /// The operand as the engine reads it ([CanvasSelectionRegion.spelled]):
  /// its kind's word and what follows it into [words], its points into
  /// [points].
  void _spellInto(List<int> words, List<double> points);
}

/// The polygons ONE act drew — usually one, several under a symmetry guide
/// (see [CanvasSelectionStep] for why they are one step) — folded as their
/// union.
final class CanvasSelectionCopies extends CanvasSelectionStep {
  CanvasSelectionCopies(List<CanvasSelectionShape> shapes, super.mode)
    : shapes = List<CanvasSelectionShape>.unmodifiable(shapes),
      assert(shapes.isNotEmpty, 'a step needs at least one polygon'),
      super._();

  final List<CanvasSelectionShape> shapes;

  /// The copies of one act are a UNION, so any of them is a hit.
  @override
  bool hits(CanvasPoint point) =>
      shapes.any((shape) => shape.containsPoint(point));

  /// Copies UNION into one outline before the mode applies — one
  /// `addPolygon` per copy would even-odd them and punch a hole wherever
  /// two copies overlap.
  @override
  ui.Path _pathIn(ui.Offset Function(CanvasPoint) map) {
    var union = _polygonPath(shapes.first, map);
    for (final shape in shapes.skip(1)) {
      union = ui.Path.combine(
        ui.PathOperation.union,
        union,
        _polygonPath(shape, map),
      );
    }
    return union;
  }

  @override
  Iterable<ui.Offset> get _coverage => [
    for (final shape in shapes)
      for (final point in shape.points) ui.Offset(point.x, point.y),
  ];

  @override
  bool get _shrinksFold => mode._onlyRemoves;

  @override
  CanvasSelectionShape? get _loneShape =>
      shapes.length == 1 ? shapes.first : null;

  @override
  CanvasSelectionStep ringsThrough(
    List<CanvasPoint> Function(List<CanvasPoint> ring) map,
  ) => CanvasSelectionCopies([
    for (final shape in shapes) CanvasSelectionShape(map(shape.points)),
  ], mode);

  /// A copy with nothing inside drops out, and the rest stay one act.
  @override
  CanvasSelectionStep? _clippedTo(ui.Rect wall, SelectionCombineMode mode) {
    final kept = [for (final shape in shapes) ?shape.clippedTo(wall)];
    return kept.isEmpty ? null : CanvasSelectionCopies(kept, mode);
  }

  /// 0, the polygons' count and each one's points' count.
  @override
  void _spellInto(List<int> words, List<double> points) {
    words
      ..add(0)
      ..add(shapes.length);
    for (final shape in shapes) {
      words.add(shape.points.length);
      for (final point in shape.points) {
        points
          ..add(point.x)
          ..add(point.y);
      }
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! CanvasSelectionCopies ||
        other.mode != mode ||
        other.shapes.length != shapes.length) {
      return false;
    }
    for (var i = 0; i < shapes.length; i += 1) {
      if (other.shapes[i] != shapes[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(shapes), mode);

  @override
  String toString() =>
      '${mode.name}:'
      '${shapes.map((shape) => '${shape.points.length}pts').join('+')}';
}

/// A WHOLE selection as one operand (I-23 「선택반전」).
///
/// The inverse of a selection is 「the wall, minus that selection」, and
/// "minus a selection" can only be said as ONE step: a selection with a
/// 선택중 in it cannot be subtracted step by step, because A ∖ (B ∩ C) is not
/// A ∖ B ∖ C. So the region itself is the operand, and every reader asks it
/// exactly what that reader would ask it at the top.
final class CanvasSelectionNested extends CanvasSelectionStep {
  CanvasSelectionNested(this.region, super.mode) : super._();

  final CanvasSelectionRegion region;

  @override
  bool hits(CanvasPoint point) => region.containsPoint(point);

  @override
  ui.Path _pathIn(ui.Offset Function(CanvasPoint) map) => region.pathIn(map);

  /// Its own coverage box — a superset, which is all coverage promises.
  @override
  Iterable<ui.Offset> get _coverage {
    final box = region.coverageBounds;
    return [ui.Offset(box.left, box.top), ui.Offset(box.right, box.bottom)];
  }

  /// A nested selection that shrinks ITSELF covers less than its box, even
  /// under a mode that only adds.
  @override
  bool get _shrinksFold => mode._onlyRemoves || region._shrinks;

  /// A selection inside a step is not a polygon, even when it holds one.
  @override
  CanvasSelectionShape? get _loneShape => null;

  @override
  CanvasSelectionStep ringsThrough(
    List<CanvasPoint> Function(List<CanvasPoint> ring) map,
  ) => CanvasSelectionNested(region.ringsThrough(map), mode);

  /// Through the same door as the top: a nested selection that selects
  /// nothing once cut is as good as no operand.
  @override
  CanvasSelectionStep? _clippedTo(ui.Rect wall, SelectionCombineMode mode) {
    final kept = region.clippedTo(wall);
    return kept == null ? null : CanvasSelectionNested(kept, mode);
  }

  /// 1, and the selection spelled as the top is.
  @override
  void _spellInto(List<int> words, List<double> points) {
    words.add(1);
    region._spellInto(words, points);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanvasSelectionNested &&
          other.mode == mode &&
          other.region == region;

  @override
  int get hashCode => Object.hash(region, mode);

  @override
  String toString() => '${mode.name}:($region)';
}

/// A composite selection region: an ordered list of (operand, operation)
/// STEPS folded left to right (R26 #16). An operand is a polygon — or the
/// copies of one, or a whole selection of its own ([CanvasSelectionStep]).
///
/// The single polygon of the P9 model is the one-step case, so every old
/// behaviour survives untouched; the four modes simply append a step.
/// Membership is the fold — `add` unions, `subtract` cuts, `intersect`
/// keeps only the overlap — and every consumer (hit test, lift mask,
/// marching ants, transforms) reads the SAME fold, so what the ants draw
/// is exactly what lifts.
///
/// A fold that selects nothing does not LAND: the stage door ([clippedTo])
/// hands back null for it, the app's "no selection" state (I-23-empty-Q1,
/// answered — see [_noSelectionWhenEmpty]). ↩️This paragraph said
/// [combinedWith] returned null for one, which it never did: 삭제 of
/// everything folds to a region there, and [combine] keeps doing so for the
/// callers that are not selections.
class CanvasSelectionRegion {
  CanvasSelectionRegion(List<CanvasSelectionStep> steps)
    : steps = List<CanvasSelectionStep>.unmodifiable(steps),
      assert(steps.isNotEmpty, 'a region needs at least one step'),
      assert(
        steps.first.mode == SelectionCombineMode.replace,
        'the first step always REPLACES (nothing precedes it)',
      );

  /// The plain single-polygon region (the P9 shape model).
  factory CanvasSelectionRegion.shape(CanvasSelectionShape shape) =>
      CanvasSelectionRegion([
        CanvasSelectionStep(shape, SelectionCombineMode.replace),
      ]);

  final List<CanvasSelectionStep> steps;

  /// The one polygon when this region IS one — a single step holding a
  /// single copy — and null otherwise, a nested operand included.
  ///
  /// For a caller that built a one-polygon region and wants its polygon
  /// back: an outline taken onto a posed row, the move tool's implicit box.
  CanvasSelectionShape? get singleShape =>
      steps.length == 1 ? steps.first._loneShape : null;

  /// Folds [shape] into the region under [mode]. Null result = nothing is
  /// selected any more: a click in 갱신, or 삭제/선택중 from NOTHING (which
  /// stays nothing). A fold that 삭제/선택중 EMPTIED is still a region here —
  /// what turns it into none is the stage door ([clippedTo]).
  static CanvasSelectionRegion? combine(
    CanvasSelectionRegion? region,
    CanvasSelectionShape? shape,
    SelectionCombineMode mode,
  ) => combineCopies(
    region,
    shape == null ? const <CanvasSelectionShape>[] : [shape],
    mode,
  );

  /// [combine] for an outline a guide copied — the copies fold as ONE step.
  ///
  /// One path, not two: the plain drag is the one-copy case, so a mode can
  /// never behave differently depending on whether a guide was on.
  static CanvasSelectionRegion? combineCopies(
    CanvasSelectionRegion? region,
    List<CanvasSelectionShape> shapes,
    SelectionCombineMode mode,
  ) {
    if (shapes.isEmpty) {
      // A degenerate drag (a click): REPLACE deselects — Photoshop's
      // click-away — while the other modes leave the region alone.
      return mode == SelectionCombineMode.replace ? null : region;
    }
    switch (mode) {
      case SelectionCombineMode.replace:
        return CanvasSelectionRegion([
          CanvasSelectionStep.copies(shapes, SelectionCombineMode.replace),
        ]);
      case SelectionCombineMode.add:
        if (region == null) {
          return CanvasSelectionRegion([
            CanvasSelectionStep.copies(shapes, SelectionCombineMode.replace),
          ]);
        }
        return CanvasSelectionRegion([
          ...region.steps,
          CanvasSelectionStep.copies(shapes, SelectionCombineMode.add),
        ]);
      case SelectionCombineMode.subtract:
      case SelectionCombineMode.intersect:
        if (region == null) {
          return null;
        }
        return CanvasSelectionRegion([
          ...region.steps,
          CanvasSelectionStep.copies(shapes, mode),
        ]);
    }
  }

  CanvasSelectionRegion? combinedWith(
    CanvasSelectionShape? shape,
    SelectionCombineMode mode,
  ) => combine(this, shape, mode);

  /// [parts] together, as ONE region — what one act covers when each copy
  /// a guide made of it is a region of its own (a plain line is a union of
  /// pieces, I-69). Null when there is nothing to hold.
  ///
  /// [combineCopies] for whole regions: the copies of one act are a union,
  /// so where two copies overlap the area is covered once, not twice.
  static CanvasSelectionRegion? unionOf(List<CanvasSelectionRegion> parts) =>
      switch (parts) {
        [] => null,
        [final only] => only,
        _ => CanvasSelectionRegion([
          for (var i = 0; i < parts.length; i += 1)
            CanvasSelectionStep.region(
              parts[i],
              i == 0 ? SelectionCombineMode.replace : SelectionCombineMode.add,
            ),
        ]),
      };

  /// What of [region] lies in [wall], each taken whole — null for nothing.
  static CanvasSelectionRegion? within(
    CanvasSelectionRegion region,
    CanvasSelectionRegion wall,
  ) => _noSelectionWhenEmpty(
    CanvasSelectionRegion([
      CanvasSelectionStep.region(region, SelectionCombineMode.replace),
      CanvasSelectionStep.region(wall, SelectionCombineMode.intersect),
    ]),
  );

  /// 선택 반전 (I-23, 유저 2026-09-12: 「선택반전기능. 내용은 선택되지 않은
  /// 부분을 선택함」): what [region] does NOT select, out to [wall] — the
  /// pasteboard's edge (I-23-Q1: 「페이스트보드 벽까지」).
  ///
  /// Nothing selected ⇒ the whole wall. Otherwise the wall with [region]
  /// taken away as ONE operand ([CanvasSelectionNested]) — exact whatever
  /// the selection is made of, a 선택중 or an earlier inverse included, and
  /// made at once: nothing is rasterised or traced to build it.
  ///
  /// Through the stage door like any landing ([clippedTo]), so the inverse
  /// of everything — which selects nothing — is no selection, and two
  /// presses come back to where they began.
  static CanvasSelectionRegion? invertedWithin(
    CanvasSelectionRegion? region,
    ui.Rect wall,
  ) => CanvasSelectionRegion([
    CanvasSelectionStep(
      CanvasSelectionShape.rect(
        left: wall.left,
        top: wall.top,
        right: wall.right,
        bottom: wall.bottom,
      ),
      SelectionCombineMode.replace,
    ),
    if (region != null)
      CanvasSelectionStep.region(region, SelectionCombineMode.subtract),
  ]).clippedTo(wall);

  /// Even-odd membership through the fold.
  bool containsPoint(CanvasPoint point) {
    var inside = false;
    for (final step in steps) {
      inside = step.mode._fold(inside, step.hits(point));
    }
    return inside;
  }

  /// The bounding box of every step that can ADD coverage (replace/add) —
  /// a correct superset, since subtract and intersect only shrink.
  ///
  /// This answers "what must I COVER": a lift mask, a stroke clip and a
  /// piece rasterizer each allocate for every pixel a step could have
  /// added, so a subtraction must not shrink the box they work over (the
  /// fold then zeroes what is outside). What the user SEES asks the other
  /// question — [selectedBounds].
  ({double left, double top, double right, double bottom}) get coverageBounds =>
      _coverageBounds ??= _computeCoverageBounds();

  ({double left, double top, double right, double bottom})? _coverageBounds;

  ({double left, double top, double right, double bottom})
  _computeCoverageBounds() {
    final bounds = pointsBounds([
      for (final step in steps)
        if (!step.mode._onlyRemoves) ...step._coverage,
    ]);
    // An intersect-only tail cannot happen (the first step replaces), so
    // the walk always saw at least one operand.
    return (
      left: bounds.left,
      top: bounds.top,
      right: bounds.right,
      bottom: bounds.bottom,
    );
  }

  /// Whether any of [pixels] can be selected — false only when they lie
  /// wholly outside [coverageBounds], so what answers false may be skipped
  /// without changing one byte the mask lets through.
  ///
  /// A pixel is selected by its CENTRE ([maskFor] scans at +0.5); the
  /// half-pixel slack on every side keeps this a superset at the box's
  /// edges.
  bool mayCover(DirtyRegion pixels) {
    final box = coverageBounds;
    return pixels.rightExclusive > box.left - 0.5 &&
        pixels.left < box.right + 0.5 &&
        pixels.bottomExclusive > box.top - 0.5 &&
        pixels.top < box.bottom + 0.5;
  }

  /// The whole-pixel box a read over this region works in: [coverageBounds]
  /// widened by [pad] — the room the soft-mask post-passes write into
  /// (`SelectionMaskOptions.bboxPad`) — inside the half-open [clip]. Null
  /// when the two do not meet.
  ///
  /// ⛔ONE BOX. The cut, the move's lift and the pixel verbs each typed
  /// this arithmetic out for themselves (the cut without the pad), which is
  /// one algorithm three times; the pixel copy (I-55) would have been a
  /// fourth, the cut's with the pad added by hand.
  ///
  /// With no [clip] the box is the region's own — what a clip that knows no
  /// wall reads (`SelectionClip.outline`).
  ({int left, int top, int width, int height})? pixelBoxWithin(
    DirtyRegion? clip, {
    int pad = 0,
  }) {
    final bounds = coverageBounds;
    var left = bounds.left.floor() - pad;
    var top = bounds.top.floor() - pad;
    var rightExclusive = bounds.right.ceil() + 1 + pad;
    var bottomExclusive = bounds.bottom.ceil() + 1 + pad;
    if (clip != null) {
      left = math.max(clip.left, left);
      top = math.max(clip.top, top);
      rightExclusive = math.min(clip.rightExclusive, rightExclusive);
      bottomExclusive = math.min(clip.bottomExclusive, bottomExclusive);
    }
    if (rightExclusive <= left || bottomExclusive <= top) {
      return null;
    }
    return (
      left: left,
      top: top,
      width: rightExclusive - left,
      height: bottomExclusive - top,
    );
  }

  /// This selection as the engine reads its steps (`steps_of`,
  /// rust/src/kernels/mask/abi.rs), to make its mask there: the steps'
  /// count, then each step's fold — its mode's [Enum.index], the engine's
  /// value for it — and its operand ([CanvasSelectionStep._spellInto]);
  /// every polygon's points, x then y, in that order.
  ({Uint32List program, Float64List points}) get spelled {
    final words = <int>[];
    final points = <double>[];
    _spellInto(words, points);
    return (
      program: Uint32List.fromList(words),
      points: Float64List.fromList(points),
    );
  }

  void _spellInto(List<int> words, List<double> points) {
    words.add(steps.length);
    for (final step in steps) {
      words.add(step.mode.index);
      step._spellInto(words, points);
    }
  }

  ({double left, double top, double right, double bottom})? _selectedBounds;

  /// The tight box around what is ACTUALLY selected — the fold, with
  /// subtract and intersect applied.
  ///
  /// This answers "where IS the selection", which is the question every
  /// piece of chrome asks: the always-on transform box, the pivot it
  /// scales and rotates around, the confirm anchor. They must frame what
  /// the marching ants trace, and the ants trace [pathIn]'s fold — so the
  /// box is measured off that same path rather than off a second opinion.
  ///
  /// 유저 실기 ㉝ was exactly the two answers drifting apart: subtracting
  /// the right half shrank the ants but left the move box on the
  /// pre-subtraction rect, because chrome read the coverage superset.
  ///
  /// A fold that selects nothing has no box to draw at all, so it keeps
  /// [coverageBounds] rather than collapsing the chrome onto the origin.
  ({double left, double top, double right, double bottom}) get selectedBounds =>
      _selectedBounds ??= _computeSelectedBounds();

  ({double left, double top, double right, double bottom})
  _computeSelectedBounds() {
    final coverage = coverageBounds;
    // Nothing here ever removes coverage ⇒ the superset IS tight, and the
    // path booleans below would only spend time agreeing with it. This is
    // the overwhelming case (one replace step).
    if (!_shrinks) {
      return coverage;
    }
    final folded = _foldedPathBounds;
    if (folded.isEmpty) {
      return coverage;
    }
    return (
      left: folded.left,
      top: folded.top,
      right: folded.right,
      bottom: folded.bottom,
    );
  }

  /// Whether the fold can select less than [coverageBounds] says — some
  /// step takes coverage away, or folds in a selection that does.
  bool get _shrinks => steps.any((step) => step._shrinksFold);

  /// The box of [pathIn]'s fold, measured once: [selectedBounds] reads it,
  /// and so does the question of whether the fold selects anything at all.
  ui.Rect get _foldedPathBounds => _foldedPathBoundsCache ??= pathIn(
    (point) => ui.Offset(point.x, point.y),
  ).getBounds();

  ui.Rect? _foldedPathBoundsCache;

  CanvasSelectionRegion mapped(CanvasPoint Function(CanvasPoint) map) =>
      ringsThrough((ring) => [for (final point in ring) map(point)]);

  /// This selection with each outline of every step through [map], a ring
  /// of points at a time: a mapping that bends a straight edge lays points
  /// along it where it bends ([MeshCarry.regionThrough]), which one point
  /// at a time cannot.
  CanvasSelectionRegion ringsThrough(
    List<CanvasPoint> Function(List<CanvasPoint> ring) map,
  ) => CanvasSelectionRegion([
    for (final step in steps) step.ringsThrough(map),
  ]);

  CanvasSelectionRegion translated({required double dx, required double dy}) =>
      mapped((point) => CanvasPoint(x: point.x + dx, y: point.y + dy));

  /// 🚨THE STAGE DOOR (I-23): this selection as it may LAND — cut at
  /// [wall], the pasteboard's edge.
  ///
  /// 유저 2026-09-30: 「선택도구로 사용할수있는 모든부분까지임. 근데 지금
  /// 보니까 페이스트보드 밖도 선택가능하네? 해당부분 안으로만 가능하게
  /// 구조적으로 변경하면서 작업」. So a selection past the wall is not refused
  /// or warned about — it cannot be MADE: every door a selection lands
  /// through (a drawn outline's fold, a transform's landing, the inverse)
  /// asks this.
  ///
  /// Every operand is cut ([CanvasSelectionShape.clippedTo], a nested one
  /// through this), which is exact because cutting commutes with the fold:
  /// (A ∘ B) ∩ W is (A ∩ W) ∘ (B ∩ W) for all four modes. An operand with
  /// nothing left is the empty set, folded by the one table like any other.
  ///
  /// ⚠️This region ITSELF when its coverage already lies inside the wall —
  /// the overwhelming case costs one box test. ⛔Asked at the doors only:
  /// a selection that is merely KEPT, across a walk to a smaller cut, is
  /// not cut (「뭘 하든 안사라지도록」, F-86), and [combine] never asks it,
  /// because it also folds for a caller that is not a selection (a sheet
  /// window's ink region).
  ///
  /// Null when nothing is left — or when what is left selects nothing
  /// ([_noSelectionWhenEmpty]).
  CanvasSelectionRegion? clippedTo(ui.Rect wall) {
    final kept = _keptInside(wall);
    return kept == null ? null : _noSelectionWhenEmpty(kept);
  }

  CanvasSelectionRegion? _keptInside(ui.Rect wall) {
    final box = coverageBounds;
    if (box.left >= wall.left &&
        box.top >= wall.top &&
        box.right <= wall.right &&
        box.bottom <= wall.bottom) {
      return this;
    }
    final kept = <CanvasSelectionStep>[];
    for (final step in steps) {
      // An empty fold only grows under a mode that can add, and whatever
      // starts it again REPLACES — nothing precedes it any more.
      final foldIsEmpty = kept.isEmpty;
      if (foldIsEmpty && !step.mode._fold(false, true)) {
        continue;
      }
      final cut = step._clippedTo(
        wall,
        foldIsEmpty ? SelectionCombineMode.replace : step.mode,
      );
      if (cut != null) {
        kept.add(cut);
      } else if (!step.mode._fold(true, false)) {
        // Folding in nothing emptied it (갱신, 선택중).
        kept.clear();
      }
    }
    return kept.isEmpty ? null : CanvasSelectionRegion(kept);
  }

  /// 🚨I-23-empty-Q1: A FOLD THAT SELECTS NOTHING IS NO SELECTION.
  ///
  /// 🗣️유저 2026-10-01: 「어디서든 선택 없음으로」 (the PS/CSP rule) — so
  /// 삭제 of everything, a 선택중 that misses and the inverse of everything
  /// all land as no selection, which is also what brings two presses of the
  /// inverse back where they started. ↩️Until then such a fold stayed a live
  /// selection with no ants, and the brush's clip to it drew nothing.
  ///
  /// ⚠️ONE place on purpose: every door a selection lands through asks it
  /// here, so the rule cannot hold at one door and not at another.
  static CanvasSelectionRegion? _noSelectionWhenEmpty(
    CanvasSelectionRegion region,
  ) => region._selectsNothing ? null : region;

  /// Whether the fold selects nothing at all: its folded path is empty —
  /// or, when nothing can shrink it, its operands enclose no box.
  bool get _selectsNothing {
    if (!_shrinks) {
      final box = coverageBounds;
      return box.right <= box.left || box.bottom <= box.top;
    }
    return _foldedPathBounds.isEmpty;
  }

  /// The region as ONE path in an arbitrary (usually viewport) space, for
  /// the marching ants and for display clips. Path booleans are exact for
  /// rendering; the MODEL still folds polygons, so the ants and the lift
  /// mask never disagree about membership.
  ui.Path pathIn(ui.Offset Function(CanvasPoint) map) {
    var combined = ui.Path();
    for (final step in steps) {
      final operand = step._pathIn(map);
      combined = switch (step.mode) {
        SelectionCombineMode.replace => operand,
        SelectionCombineMode.add => ui.Path.combine(
          ui.PathOperation.union,
          combined,
          operand,
        ),
        SelectionCombineMode.subtract => ui.Path.combine(
          ui.PathOperation.difference,
          combined,
          operand,
        ),
        SelectionCombineMode.intersect => ui.Path.combine(
          ui.PathOperation.intersect,
          combined,
          operand,
        ),
      };
    }
    return combined;
  }

  /// 🚨★★★THE COMMITTED OUTLINE, ON THE PIXEL GRID (F-65), in CANVAS space:
  /// the closed contours of the selected pixels, their path laid once
  /// ([PixelContours.path]) and the ants' dashes cut along their sides
  /// (`dashedPolygons`).
  ///
  /// 유저: 「라이브로 선택중일땐 선이 픽셀에 안착안된 벡터로 보여도 상관없는데,
  /// **선택 커밋될떈 픽셀에 제대로 안착한 상태로**. 지금은 **변형되는 픽셀
  /// 범위와 개미행렬 위치가 다르다**」.
  ///
  /// ⛔[pathIn] traces the POLYGON — where the drag went. Membership is by
  /// pixel CENTRE ([maskFor] scans `y + 0.5`). The two agree about which
  /// pixels are in and disagree about where the line is, and past 1:1 that
  /// gap is the whole complaint. This walks the boundary of the pixels
  /// themselves, so the ants sit on the edges of what will actually move.
  ///
  /// ★It reads the row runs [maskFor] fills ([pixelRunsFor]) rather than
  /// re-deriving the fold: 「어느 픽셀이 들어오나」 already has an answer, and
  /// a second one written next to it would be a rule that can drift.
  /// ↩️It read [maskFor] itself — one byte per pixel of the selected box —
  /// until an inverse made that box the whole pasteboard wall (I-23); the
  /// runs are the same answer without the bytes.
  ///
  /// 🚨IN CANVAS SPACE, AND MOVED WHOLE (card
  /// pixel-ants-cost-a-frame-while-moving, 2026-11-16): a painter moves the
  /// path and the dashes to the screen through its canvas→screen matrix
  /// (`Path.transform`). ↩️The outline was laid anew in screen space at
  /// every tick through a map a point at a time (`pixelOutlineIn`) — twenty
  /// thousand points mapped and made objects a tick for a 4K lasso,
  /// standing or moving.
  ///
  /// The contours are CLOSED and walk consistently, so a dash phase runs
  /// around a whole component (and around a hole) exactly as it did around
  /// [pathIn]'s contours.
  ///
  /// ⚠️Memoised, and that is not an optimisation but the condition of
  /// calling it from a painter at all: the walk folds every row of the
  /// selected box, while the ants repaint on every animation tick. A region
  /// is immutable, so this can never go stale — the same reasoning
  /// `layerContentBoundsAt` states for its own memo, one field over.
  ///
  /// ⛔On the REGION rather than in the painter: the painter is rebuilt per
  /// tick and there is more than one of them on screen (the selection layer
  /// and the panel's idle outline), so a cache living there would either
  /// vanish every frame or be a global two painters take turns evicting.
  PixelContours get pixelContours =>
      _pixelContoursCache ??= _walkPixelContours();

  PixelContours? _pixelContoursCache;

  /// What holding THIS region costs, for the history stack's byte budget.
  ///
  /// The steps are a handful of shapes; the weight is the memo above,
  /// which a canvas-sized lasso fills with hundreds of thousands of
  /// points. An undo entry keeps its region alive, so the memo lives as
  /// long as the entry does — measured as RSS the budget could not see,
  /// because the selection command reported nothing at all.
  ///
  /// ⚠️Zero until something asks for the contours: a region nobody drew
  /// ants around holds only its steps.
  int get estimatedRetainedBytes =>
      (_pixelContoursCache?.pointCount ?? 0) * _bytesPerContourPoint +
      (_runsAhead?.words ?? 0) * Uint32List.bytesPerElement;

  /// A point's two ints as the walk keeps them, and its point and verb in
  /// the path laid from them. An estimate by construction — the budget
  /// needs the ORDER of the number, and zero was the wrong order.
  /// ↩️32 while each point was a [CanvasPoint] on the Dart heap.
  static const int _bytesPerContourPoint = 8 + 8 + 1;

  PixelContours _walkPixelContours() {
    final box = _selectedPixelBox;
    if (box == null) {
      return PixelContours.none;
    }
    final (:left, :top, :width, :height) = box;
    return pixelRunContours(
      pixelRunsFor(left: left, top: top, width: width, height: height),
      left: left,
      top: top,
      width: width,
    );
  }

  /// Every pixel whose CENTRE can be inside — [selectedBounds] out to the
  /// pixels its edges cross —, null where that is none: no pixel outside
  /// it is selected. A box smaller than that would clip the outline; a
  /// bigger one only costs rows.
  ({int left, int top, int width, int height})? get _selectedPixelBox {
    final bounds = selectedBounds;
    final left = (bounds.left - 0.5).floor();
    final top = (bounds.top - 0.5).floor();
    final width = (bounds.right + 0.5).ceil() - left;
    final height = (bounds.bottom + 0.5).ceil() - top;
    if (width <= 0 || height <= 0) {
      return null;
    }
    return (left: left, top: top, width: width, height: height);
  }

  /// The runs over [_selectedPixelBox], once told ([askRunsAhead]).
  _RunsAhead? _runsAhead;

  /// What [askRunsAhead] asked, done once it is told — or refused: it
  /// asks once.
  Future<void>? _runsAsked;

  /// Test seam: [_runsAsked].
  @visibleForTesting
  Future<void>? get debugRunsTold => _runsAsked;

  /// 🚨★ASKED AS IT STANDS, NOT WAITED FOR (card the-ui-isolate-still-waits-
  /// for-the-gpu-in-places-Q3 = A, 관제 2026-11-25: -Q1's law — what a
  /// reader will ask is told before it asks): this selection's runs over
  /// every pixel it can select ([_selectedPixelBox]), told with no wait for
  /// the GPU here (`EngineSelectionMasks.toldRuns`) and kept, so
  /// [pixelRunsFor] answers from them — the ants ([pixelContours]), a
  /// lift's mask and a clip's ([maskFor]), an area's pieces. ↩️Each of
  /// them stood on the UI's thread for the GPU, the ants in a painter.
  ///
  /// Asked by a shape as it stands on the canvas (`liveShapeOf`); what is
  /// asked before they are told is waited for, as it was — the frame the
  /// shape stood in. Where the engine refuses them, each reader is answered
  /// as it was, and refused as it was.
  ///
  /// Done once they are told — or refused —, and asked once: asked again,
  /// it answers what it asked.
  Future<void> askRunsAhead() {
    if (_runsAsked case final asked?) {
      return asked;
    }
    final box = _selectedPixelBox;
    return _runsAsked = box == null
        ? Future<void>.value()
        : Future.sync(
            () => EngineSelectionMasks.toldRuns(spelled, box: box),
          ).then(
            (rows) => _runsAhead = _RunsAhead(box, rows),
            onError: (Object _) => null,
          );
  }

  /// The hard coverage mask over the pixel box `[left, left+width) ×
  /// [top, top+height)`: 255 inside, 0 outside, by PIXEL CENTRE —
  /// [pixelRunsFor] laid as bytes, for a reader that wants a byte a pixel.
  Uint8List maskFor({
    required int left,
    required int top,
    required int width,
    required int height,
  }) {
    final mask = Uint8List(width * height);
    final rows = pixelRunsFor(
      left: left,
      top: top,
      width: width,
      height: height,
    );
    for (final (row, runs) in rows.indexed) {
      final rowOffset = row * width;
      for (var r = 0; r + 1 < runs.length; r += 2) {
        mask.fillRange(rowOffset + runs[r], rowOffset + runs[r + 1], 255);
      }
    }
    return mask;
  }

  /// For each row of the pixel box `[left, left+width) × [top,
  /// top+height)`, the `[start, end, …]` columns its selected pixels fill,
  /// counted from [left] — a pixel in when its CENTRE is, by the engine's
  /// mask of this selection (`EngineSelectionMasks.runs`): the very pixels
  /// a lift or a stroke under it takes, never a second answer beside them.
  ///
  /// The answer without a byte per pixel of the box — for a reader that
  /// wants WHERE the pixels are rather than the pixels: the outline walk
  /// ([pixelContours]), and an area laid in pieces (`buildRegionFillDabs`),
  /// which finds the tiles it reaches from these and fills only theirs.
  ///
  /// ↩️Till 2026-11-14 the CPU folded each row's crossings here in f64
  /// (`_spansOn` · `_pixelRuns`) while the engine made the mask in Q.8 —
  /// the same rule, its vertices rounded apart: the ants could stand a
  /// pixel off what a lift moved (board
  /// `a-selection-mask-is-built-on-the-cpu-at-every-move`, L2b).
  ///
  /// Read off the runs told ahead where they are ([askRunsAhead]) — none
  /// is selected outside the box they were told over —, else asked here,
  /// a wait for the GPU.
  List<List<int>> pixelRunsFor({
    required int left,
    required int top,
    required int width,
    required int height,
  }) {
    final box = (left: left, top: top, width: width, height: height);
    return _runsAhead?.within(box) ??
        EngineSelectionMasks.runs(spelled, box: box);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! CanvasSelectionRegion || other.steps.length != steps.length) {
      return false;
    }
    for (var i = 0; i < steps.length; i += 1) {
      if (other.steps[i] != steps[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(steps);

  @override
  String toString() => 'CanvasSelectionRegion(${steps.join(' → ')})';
}

/// A selection's runs told over [box], a row each — its selected pixels'
/// starts and ends in turn, columns from the box's left
/// (`EngineSelectionMasks.toldRuns`).
final class _RunsAhead {
  _RunsAhead(this.box, this.rows);

  final ({int left, int top, int width, int height}) box;
  final List<Uint32List> rows;

  /// How many words they hold.
  int get words => rows.fold(0, (sum, row) => sum + row.length);

  /// The runs over [within] — each row's runs cut at its sides, columns
  /// from its left; none on a row outside [box].
  List<List<int>> within(
    ({int left, int top, int width, int height}) within,
  ) {
    final shift = box.left - within.left;
    return [
      for (var y = within.top; y < within.top + within.height; y += 1)
        if (y < box.top || y >= box.top + box.height)
          const <int>[]
        else
          _cut(rows[y - box.top], shift: shift, width: within.width),
    ];
  }

  static List<int> _cut(
    Uint32List runs, {
    required int shift,
    required int width,
  }) {
    final cut = <int>[];
    for (var at = 0; at + 1 < runs.length; at += 2) {
      final start = math.max(runs[at] + shift, 0);
      final end = math.min(runs[at + 1] + shift, width);
      if (start < end) {
        cut
          ..add(start)
          ..add(end);
      }
    }
    return cut;
  }
}

/// [shape] as one closed even-odd path in [map]'s space.
ui.Path _polygonPath(
  CanvasSelectionShape shape,
  ui.Offset Function(CanvasPoint) map,
) => ui.Path()
  ..fillType = ui.PathFillType.evenOdd
  ..addPolygon([for (final point in shape.points) map(point)], true);
