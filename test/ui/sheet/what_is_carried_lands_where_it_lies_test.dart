import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_commit_builder.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/selection_lift.dart';
import 'package:anicel/src/ui/canvas/text/cel_text_tool.dart' show CelTextCel;
import 'package:anicel/src/ui/sheet/sheet_marks_seat.dart';
import 'package:anicel/src/ui/sheet/sheet_reads.dart';
import 'package:anicel/src/ui/sheet/sheet_stage.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';

import '../../helpers/surface_rgba_in_place.dart';

/// What was lifted off a sheet's paper comes down on the boxes it lies over,
/// on screen or not, and leaves the ones it was lifted off — all of it or
/// none (상담 2027-01-01, card sheets-ink-takes-the-canvas-tools).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Boxes 100 wide in a row, each its own cel — box [at] standing [off] its
  /// place, as one on screen stands on the device's pixels.
  SheetInkWindow box(int at, {String? refusal, double off = 0}) =>
      SheetInkWindow(
        id: 'box-$at',
        key: BrushFrameKey(
          projectId: const ProjectId('p'),
          trackId: const TrackId('t'),
          cutId: const CutId('c'),
          layerId: const LayerId('l'),
          pictureId: PictureId.first(FrameId('cel-$at')),
        ),
        placement: SheetInkPlacement(
          window: Rect.fromLTWH(at * 100 + off, 0, 100, 100),
          scale: 1,
        ),
        refusal: refusal,
      );

  late _Seat seat;
  late SelectionLiftDabs lifted;

  /// The sheet of [whole], [up] of it on screen, ink at (20, 40)–(40, 60) of
  /// box 0 in the hand.
  void lift(List<SheetWindow> whole, {required List<SheetWindow> up}) {
    seat = _Seat(whole, up);
    final region = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 20, top: 40, right: 40, bottom: 60),
    );
    seat.lay(whole.first, [
      BrushDab(
        center: CanvasPoint(x: 30, y: 50),
        color: 0xFFFF0000,
        size: 20,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.square,
        pressure: 1,
        sequence: 0,
      ),
    ]);
    lifted = buildSelectionLiftDabs(
      region: region,
      surface: seat.celOf(whole.first),
      liftId: 'one',
    )!;
  }

  /// Lands it carried right by [dx] — with [between] once it is off the
  /// paper.
  void carried(double dx, {VoidCallback? between}) {
    final stage = sheetStageOn(seat, null, paperScale: 1)!;
    between?.call();
    final stamp = lifted.stampDab;
    stage.land!((
      holes: {seat.whole.first.key: lifted.eraseDab},
      stamps: [
        stamp.copyWith(
          center: CanvasPoint(x: stamp.center.x + dx, y: stamp.center.y),
        ),
      ],
      beside: () => seat.beside += 1,
    ));
  }

  bool inkAt(int at, int x) =>
      (surfaceRgbaInPlace(seat.celOf(box(at)), x, 50) ?? 0) != 0;

  test('🚨on a box that is not on screen, and off one that is no more — as '
      'one step, with what is written beside', () {
    lift([box(0), box(1), box(2)], up: [box(0), box(1)]);
    carried(200, between: () => seat.strokeWindows = [box(1)]);
    expect((inkAt(0, 30), inkAt(1, 30), inkAt(2, 30)), (false, false, true));
    expect((seat.steps, seat.beside), (1, 1));
  });

  test('across the edge of two boxes, its share in each', () {
    lift([box(0), box(1)], up: [box(0), box(1)]);
    carried(70);
    expect((inkAt(0, 30), inkAt(0, 95), inkAt(1, 5)), (false, true, true));
    expect(inkAt(1, 15), isFalse, reason: 'it is 20 wide');
    expect(seat.steps, 1);
  });

  test('🚨all of it or none: a box among them that may not be marked keeps '
      'the rest where it was', () {
    for (final shut in const ['box-0', 'box-1', 'box-2']) {
      lift([box(0), box(1), box(2)], up: [box(0)]);
      seat.shut.add(shut);
      carried(160);
      expect(seat.asked, contains(shut), reason: '⛔premise: it comes to $shut');
      expect(
        (inkAt(0, 30), inkAt(1, 95), inkAt(2, 5)),
        (true, false, false),
        reason: shut,
      );
      expect((seat.steps, seat.beside), (0, 0), reason: shut);
    }
  });

  test('a box that takes no ink says why, and what comes to no box is '
      'gone', () {
    lift([box(0), box(1, refusal: 'no block')], up: [box(0)]);
    carried(100);
    expect((inkAt(0, 30), inkAt(1, 30)), (false, false));
    expect(seat.said, ['no block']);
    expect(seat.steps, 1);
  });

  test('a box on screen is marked as it stands there', () {
    final up = box(1, off: 3);
    lift([box(0), box(1)], up: [box(0), up]);
    carried(100);
    expect(seat.landed, contains(same(up)));
    // Three pixels off its place, the ink is three the other way in it.
    expect((inkAt(1, 18), inkAt(1, 38)), (true, false));
  });
}

/// A sheet with nothing but its cels.
final class _Seat implements SheetMarksSeat {
  _Seat(this.whole, this.strokeWindows);

  final List<SheetWindow> whole;

  @override
  List<SheetWindow> strokeWindows;

  final Map<BrushFrameKey, BitmapSurface> _cels = {};
  final Set<String> shut = {};
  final List<String> asked = [];
  final List<String> said = [];
  final List<SheetWindow> landed = [];
  int steps = 0;
  int beside = 0;

  @override
  SheetReads get reads => (
    windows: () => strokeWindows,
    windowsMeeting: (paper) => [
      for (final window in whole)
        if (window.documentRect.overlaps(paper)) window,
    ],
    papers: () => const [],
    fillOnPicture: (_, _, _) async => null,
    colourOnPicture: (_, _, _) => null,
    cutOnPicture: (_, _, {required takeWhatItCuts}) => null,
  );

  @override
  CelTextCel? textCelOf(SheetWindow window) => null;

  @override
  BitmapSurface celOf(SheetWindow window) => _cels[window.key] ??=
      BitmapSurface(canvasSize: const CanvasSize(width: 100, height: 100));

  @override
  bool mayMark(SheetWindow window) {
    asked.add(window.id);
    return !shut.contains(window.id);
  }

  @override
  void refuse(String why) => said.add(why);

  @override
  void asOneStep(VoidCallback landings) {
    steps += 1;
    landings();
  }

  void lay(SheetWindow window, List<BrushDab> dabs) =>
      _cels[window.key] = brushCommitResultForBrushDabSequenceOnBitmapSurface(
        surface: celOf(window),
        sequence: BrushDabSequence(dabs),
        layerId: window.key.layerId,
        pictureId: window.key.pictureId,
      ).afterSurface;

  @override
  void put(
    SheetWindow window,
    SelectionClip keeps,
    BrushStrokeCommitData stroke,
  ) {
    landed.add(window);
    _cels[window.key] = brushCommitResultForBrushDabSequenceOnBitmapSurface(
      surface: celOf(window),
      sequence: BrushDabSequence(stroke.sourceDabs),
      layerId: window.key.layerId,
      pictureId: window.key.pictureId,
      blendMode: stroke.blendMode,
      promotedBase: stroke.promotedBase,
      promotedTiles: stroke.promotedTiles,
      selection: keeps,
    ).afterSurface;
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
