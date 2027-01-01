import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_commit_builder.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/sheet/sheet_stroke_across.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/selection_reads_spied.dart';
import '../../helpers/surface_rgba_in_place.dart';

/// What a stroke running on over a sheet asks of the windows it comes to
/// (F-756, `SheetStrokeAcross`): one opens when the stroke does come to it,
/// one that refuses says why once, and what lands is each one's own piece.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const size = CanvasSize(width: 400, height: 100);

  /// Boxes 100 wide in a row, each its own cel unless [cel] says one's.
  SheetInkWindow box(
    int at, {
    String? id,
    String? cel,
    String? refusal,
    double scale = 1,
  }) =>
      SheetInkWindow(
        id: id ?? 'box-$at',
        key: BrushFrameKey(
          projectId: const ProjectId('p'),
          trackId: const TrackId('t'),
          cutId: const CutId('c'),
          layerId: const LayerId('l'),
          pictureId: PictureId.first(FrameId(cel ?? 'cel-$at')),
        ),
        placement: SheetInkPlacement(
          window: Rect.fromLTWH(at * 100, 0, 100, 100),
          scale: scale,
        ),
        refusal: refusal,
      );

  final settings = BrushToolState.defaults
      .copyWith(size: 10, opacity: 1, flow: 1, hardness: 1)
      .toInputSettings();

  const pressed = (pressure: 1.0, lean: null, twist: null, speed: 0.0);

  late _Ground ground;
  late SheetStrokeAcross across;

  void on(List<SheetWindow> windows, {SheetWindow? from}) {
    ground = _Ground(windows, size);
    addTearDown(ground.letGo);
    across = SheetStrokeAcross(
      from: (from ?? windows.first).id,
      ground: ground,
    );
  }

  /// The hand down at [at], a dab under it.
  void press(CanvasPoint at) => across
    ..begins(settings, (at: at, dice: 1, length: null))
    ..presses(pressed);

  /// On along the row to each of [xs], a step of the stroke at each.
  void go(Iterable<double> xs, {double y = 50}) {
    for (final x in xs) {
      across.goesTo((position: CanvasPoint(x: x, y: y), readings: pressed));
      if (across.waits) {
        across.lays();
      }
    }
  }

  bool inkAt(SheetWindow window, int x, {int y = 50}) =>
      (surfaceRgbaInPlace(ground.celOf(window), x, y) ?? 0) != 0;

  test('🎯a box opens as the stroke comes to it, and none it never does', () {
    final windows = [box(0), box(1), box(2)];
    on(windows);
    press(CanvasPoint(x: 20, y: 50));
    // To 85 it lays the line beside the box, near enough to be walked there,
    // and touches none of it.
    go([40, 60, 85]);
    expect(across.waits, isFalse);
    expect(ground.asked, isEmpty);
    go([90, 110]);
    expect(ground.asked, ['box-1']);
    go([130]);
    expect(ground.asked, ['box-1'], reason: 'asked once a stroke');
    across.lands();
    expect(ground.landed, ['box-1']);
    expect(inkAt(windows[1], 30), isTrue);
    expect(inkAt(windows[2], 0), isFalse);
  });

  test('🎯a line shown into a box is seen there before it comes, and taken back '
      'where it goes another way', () {
    final windows = [box(0), box(1)];
    on(windows);
    bool shownAt(int x, int y) {
      final tile = ground
          .strokeOn(windows[1])
          .shownTiles[TileCoord(x: 0, y: 0)];
      return tile != null && tile.pixels[(y * tile.size + x) * 4 + 3] != 0;
    }

    // Farther from the box than the brush lays anything.
    press(CanvasPoint(x: 20, y: 50));
    across.looksAhead((position: CanvasPoint(x: 130, y: 50), readings: pressed));
    expect(across.waits, isTrue);
    across.lays();
    expect(ground.asked, ['box-1']);
    expect(shownAt(10, 50), isTrue);
    expect(across.waits, isFalse);

    across.looksAhead(null);
    expect(across.waits, isTrue, reason: 'to be taken back');
    across.lays();
    expect(shownAt(10, 50), isFalse);
    across.lands();
    expect(ground.landed, isEmpty);
  });

  test('a stroke whose tip only reaches a box\'s edge lands nothing past '
      'what the box shows', () {
    final windows = [box(0), box(1)];
    on(windows);
    press(CanvasPoint(x: 90, y: 50));
    go([98]);
    across.lands();
    expect(inkAt(windows[1], 1), isTrue);
    expect(inkAt(windows[1], -2), isFalse, reason: 'the first box\'s own');
  });

  test('a round tip that comes round a box\'s corner without touching it '
      'lands nothing there', () {
    final windows = [box(0), box(1)];
    on(windows);
    press(CanvasPoint(x: 96, y: 104));
    go([96.5], y: 104);
    expect(ground.asked, ['box-1'], reason: '⛔premise: it came that near');
    across.lands();
    expect(ground.landed, isEmpty);
  });

  // 🔬검증/맥 2027-01-02 (card F-778): asked a dab at a time, each waited for
  // the GPU, and a stroke in a conte's picture stood the app still for a
  // quarter of a second as the pen lifted.
  test('🎯what a box under the stroke\'s own keeps of it is asked once, '
      'however many its dabs, and ahead of the lift', () async {
    final under = box(0);
    final over = SheetInkWindow(
      id: 'over',
      key: box(1).key,
      placement: const SheetInkPlacement(
        window: Rect.fromLTWH(20, 20, 60, 60),
        scale: 1,
      ),
    );
    on([under, over], from: over);
    // The pen is in the over one's own pixels: 20 on, each way, on the paper.
    for (final y in [20.0, 30.0]) {
      press(CanvasPoint(x: 10, y: y));
      go([for (var x = 11.0; x <= 50; x += 1) x], y: y);
      expect(ground.regions.single.debugRunsTold, isNotNull);
      await ground.regions.single.debugRunsTold;
      across.lands();
      expect(ground.reads, hasLength(1), reason: 'asked once');
      expect(ground.landed, isEmpty, reason: 'it lay in the one over it');
      ground
        ..reads.clear()
        ..regions.clear();
    }
    // And on out of it, the one under it takes its piece.
    press(CanvasPoint(x: 10, y: 30));
    go([for (var x = 11.0; x <= 75; x += 1) x], y: 30);
    across.lands();
    expect(ground.reads, hasLength(1));
    expect(ground.landed, [under.id]);
    expect(inkAt(under, 90), isTrue);
    expect(inkAt(under, 50), isFalse);

    // Its cel has ink in that very tile now: gone over inside the one over
    // it, it is still not marked.
    ground.landed.clear();
    press(CanvasPoint(x: 10, y: 20));
    go([30, 50], y: 20);
    across.lands();
    expect(ground.landed, isEmpty);
  });

  test('🎯a box that refuses says why once, and the stroke goes on past it', () {
    final windows = [box(0), box(1, refusal: 'locked'), box(2)];
    on(windows);
    press(CanvasPoint(x: 90, y: 50));
    // From before it to past it at one go: it is crossed all the same.
    go([210, 250]);
    across.lands();
    expect(ground.said, ['locked']);
    expect(ground.landed, ['box-2']);
    // The next stroke says it again.
    press(CanvasPoint(x: 90, y: 50));
    go([120, 180, 130]);
    across.ends();
    expect(ground.said, ['locked', 'locked']);
  });

  test('a box that refuses says nothing where another lies over it', () {
    final windows = [
      box(0),
      box(1, refusal: 'locked'),
      box(1, id: 'over', cel: 'over'),
    ];
    on(windows);
    press(CanvasPoint(x: 90, y: 50));
    go([120, 180]);
    across.lands();
    expect(ground.said, isEmpty);
    expect(ground.landed, ['over']);
  });

  test('a box no edit may begin on is asked once, and takes nothing', () {
    final windows = [box(0), box(1), box(2)];
    on(windows);
    ground.shut.add('box-1');
    press(CanvasPoint(x: 90, y: 50));
    go([for (var x = 95.0; x <= 250; x += 5) x]);
    across.lands();
    expect(ground.asked, ['box-1', 'box-2']);
    expect(ground.landed, ['box-2']);
  });

  test('a stroke let go lands nowhere, and nothing shows it still', () {
    final windows = [box(0), box(1)];
    on(windows);
    press(CanvasPoint(x: 90, y: 50));
    go([120]);
    expect(ground.strokeOn(windows[1]).strokeInHand, isTrue);
    across.ends();
    expect(ground.strokeOn(windows[1]).strokeInHand, isFalse);
    across.lands();
    expect(ground.landed, isEmpty);
  });

  test('🚨two boxes that show ONE cel each lay their piece on it, the second '
      'over what the first left', () {
    final windows = [box(0), box(1, cel: 'one'), box(2, cel: 'one')];
    on(windows);
    // Along the second box high up, and on into the third lower down.
    press(CanvasPoint(x: 90, y: 20));
    go([120, 199], y: 20);
    go([201, 220], y: 80);
    across.lands();
    expect(ground.landed, ['box-1', 'box-2']);
    expect(inkAt(windows[1], 20, y: 20), isTrue);
    expect(inkAt(windows[2], 20, y: 80), isTrue);
  });

  test('🗣️each box takes the line as the brush drawn on it lays it: its size '
      'and its steps are its own cel\'s, along the one line', () {
    final windows = [box(0), box(1, scale: 2), box(2, scale: 0.5)];
    on(windows);
    across
      ..begins(
        // Stamped whole, half its size apart.
        settings.copyWith(spacing: 0.5),
        (at: CanvasPoint(x: 90, y: 50), dice: 1, length: null),
      )
      ..presses(pressed);
    go([for (var x = 95.0; x <= 290; x += 5) x]);
    for (final (at, window) in windows.indexed.skip(1)) {
      final dabs = ground.strokeOn(window).dabs;
      expect(dabs, isNotEmpty);
      expect({for (final dab in dabs) dab.size}, {10.0});
      final scale = at == 1 ? 2.0 : 0.5;
      expect(
        {for (final dab in dabs) dab.center.y},
        {50 * scale},
        reason: 'on the line, wherever the box',
      );
    }
    for (final window in windows.skip(1)) {
      final dabs = ground.strokeOn(window).dabs;
      // The last stands where the pen does, however near the one before.
      for (var at = 1; at < dabs.length - 1; at += 1) {
        expect(
          dabs[at].center.x - dabs[at - 1].center.x,
          closeTo(5, 1e-6),
          reason: 'the brush\'s spacing, in the pixels it is drawn in',
        );
      }
    }
    across.ends();
  });

  test('the line does not begin again where it comes into a box: what comes '
      'in along it is as far along there', () {
    final windows = [box(0), box(1)];
    on(windows);
    across
      ..begins(
        settings.copyWith(inAndOut: const BrushInAndOut(inLength: 40)),
        (at: CanvasPoint(x: 10, y: 50), dice: 1, length: null),
      )
      ..presses(pressed);
    go([for (var x = 20.0; x <= 180; x += 10) x]);
    expect(
      {for (final dab in ground.strokeOn(windows[1]).dabs) dab.size},
      {10.0},
      reason: '90 along it already',
    );
    across.ends();
  });

  test('a line whose length is known goes out at its end in each box, as '
      'long as it is there', () {
    final windows = [box(0), box(1, scale: 2)];
    on(windows);
    across
      ..begins(
        settings.copyWith(inAndOut: const BrushInAndOut(outLength: 40)),
        (at: CanvasPoint(x: 10, y: 50), dice: 1, length: 180),
      )
      ..presses(pressed);
    go([for (var x = 20.0; x <= 190; x += 10) x]);
    // The last 40 of its cel's pixels are the last 20 of the paper's.
    for (final dab in ground.strokeOn(windows[1]).dabs) {
      final paper = 100 + dab.center.x / 2;
      expect(dab.size, paper < 169 ? 10.0 : lessThanOrEqualTo(10.0));
      if (paper > 175) {
        expect(dab.size, lessThan(10.0), reason: 'at $paper');
      }
    }
    expect(ground.strokeOn(windows[1]).dabs.last.size, lessThan(2));
    across.ends();
  });

  test('a press turned the way the line set off is turned as the box is '
      'where the box is turned', () {
    final turned = _TurnedBox(
      id: 'turned',
      key: box(1).key,
      placement: box(1).placement,
    );
    on([box(0), turned]);
    across
      ..begins(
        settings.copyWith(rotationMode: BrushTipRotationMode.direction),
        (at: CanvasPoint(x: 98, y: 50), dice: 1, length: null),
      )
      ..presses(pressed, directionDegrees: 0)
      ..lays();
    expect(
      ground.strokeOn(turned).dabs.single.angleDegrees.abs(),
      closeTo(90, 1e-6),
    );
    across.ends();
  });

  test('the planes under a mark are every other box that keeps ink, each with '
      'the way there and back', () {
    final windows = [
      box(0),
      box(1, scale: 2),
      box(2, refusal: 'locked'),
      box(3),
    ];
    final planes = sheetPlanesUnder(
      windows,
      ground: _Ground(windows, const CanvasSize(width: 8, height: 8)),
      from: windows[3],
    );
    expect([for (final plane in planes) plane.window.id], ['box-0', 'box-1']);
    final at = planes[1].point(CanvasPoint(x: -150, y: 10));
    expect(at, CanvasPoint(x: 100, y: 20));
    expect(planes[1].way.back!.apply(at), CanvasPoint(x: -150, y: 10));
  });
}

/// The box at (100, 0) with its cel turned a quarter way round in it.
class _TurnedBox extends SheetInkWindow {
  const _TurnedBox({
    required super.id,
    required super.key,
    required super.placement,
  });

  @override
  CanvasPoint surfacePointOf(Offset paper) =>
      super.surfacePointOf(Offset(100 + paper.dy, 200 - paper.dx));
}

/// A sheet with nothing but its cels.
final class _Ground implements SheetStrokeGround {
  _Ground(this.strokeWindows, this._size);

  @override
  final List<SheetWindow> strokeWindows;

  @override
  List<SheetWindow> get fillWindows => strokeWindows;

  final CanvasSize _size;
  final Map<BrushFrameKey, BitmapSurface> _cels = {};
  final Map<String, ActiveStrokeOverlayModel> _strokes = {};

  final List<String> asked = [];
  final List<String> landed = [];
  final List<String> said = [];
  final Set<String> shut = {};

  void letGo() {
    for (final stroke in _strokes.values) {
      stroke.dispose();
    }
  }

  @override
  BitmapSurface celOf(SheetWindow window) =>
      _cels[window.key] ??= BitmapSurface(canvasSize: _size);

  @override
  SelectionClip? keepsAt(List<SheetWindow> windows, int index) =>
      switch (sheetInkRegionOf(windows, index)) {
        final region? => SelectionClip.outline(
          (regions..add(SelectionReadsSpied(region, reads))).last,
        ),
        null => null,
      };

  /// What each box asked for was found to keep, and how many pixels of it
  /// each read on the CPU asked for.
  final List<CanvasSelectionRegion> regions = [];
  final List<int> reads = [];

  @override
  ActiveStrokeOverlayModel strokeOn(SheetWindow window) =>
      _strokes[window.id] ??= ActiveStrokeOverlayModel();

  @override
  bool mayMark(SheetWindow window) {
    asked.add(window.id);
    return !shut.contains(window.id);
  }

  @override
  void refuse(String why) => said.add(why);

  @override
  void land(
    SheetWindow window,
    SelectionClip keeps,
    BrushStrokeCommitData stroke,
  ) {
    landed.add(window.id);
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
}
