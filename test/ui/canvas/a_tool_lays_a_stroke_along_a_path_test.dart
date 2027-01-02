import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show gpuTileSide;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/shape_show.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/stroke_in_flight.dart';
import 'package:anicel/src/ui/canvas/view_hand.dart';

import '../../helpers/fill_pieces.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/surface_rgba_in_place.dart';
import '../brush_canvas_test_helpers.dart';
import '../../helpers/the_tree_goes_first.dart';

/// I-69 (유저 2026-10-04): 「브러시 상태를 그대로 사용해서 도형그림. 샤프
/// 브러시 그대로 사각형 그린다던가 … 그냥 진짜 브러시랑 똑같이
/// 래스터라이즈되있는 도형」.
///
/// 🚨★★★A SHAPE IS THE STROKE, NOT A STROKE LIKE IT. The drawing view lays
/// a path handed to it through the stroke's own arming, advance and landing
/// (`_BrushEditPathStroke`), so the one thing worth pinning is that it is
/// the same stroke a hand would draw through the same points — and the few
/// things a tool does not bring that a hand does.
void main() {
  setUp(CanvasTouchContacts.reset);
  tearDown(CanvasTouchContacts.reset);

  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);
  final corner = [p(10, 10), p(100, 10), p(100, 50)];

  testWidgets('a path is laid as the stroke a hand would draw through the '
      'same points with nothing to read from a pen', (tester) async {
    final host = _Host();
    await _pump(tester, host, _brush());

    expect(host.show!.landStroke(corner), isTrue);
    await tester.pump();
    await _byMouse(tester, const [
      Offset(10, 10),
      Offset(100, 10),
      Offset(100, 50),
    ]);

    expect(host.committed, hasLength(2), reason: 'one stroke each');
    final laid = host.committed.first;
    expect(laid.length, greaterThan(20), reason: 'a line of dabs, not a dot');
    expect(laid.first.center, p(10, 10), reason: 'it begins under its start');
    expect(_look(laid), _look(host.committed.last));
  });

  testWidgets('a brush with a second tip lays its second stroke along the '
      'path, a hand\'s and a tool\'s alike', (tester) async {
    final grain = BrushTipMask(
      id: 'path-second-tip',
      size: 8,
      alpha: Uint8List.fromList([for (var i = 0; i < 64; i += 1) i * 4]),
    );
    final host = _Host();
    await _pump(
      tester,
      host,
      BrushToolState.defaults
          .copyWith(
            size: 6,
            dualMaskScale: 0.5,
            dualDensity: 0.8,
            // Nothing steadies or smooths the hand, so it lays the path
            // the tool lays.
            correction: const BrushCorrection(
              steadies: false,
              postBySpeed: false,
            ),
          )
          .withMask(BrushMaskSlot.dual, grain)
          .toInputSettings(),
    );

    host.show!.landStroke(corner);
    await tester.pump();
    await _byMouse(tester, const [
      Offset(10, 10),
      Offset(100, 10),
      Offset(100, 50),
    ]);

    expect(host.committed, hasLength(2));
    final laid = host.committed.first;
    final second = [for (final dab in laid) if (dab.second) dab];
    expect(second.length, greaterThan(20), reason: 'a stroke, not a dot');
    expect(second.first.center, p(10, 10), reason: 'it follows the pen');
    expect({for (final dab in second) dab.size}, {3});
    expect({for (final dab in second) dab.tipMask}, {grain});
    expect(
      {for (final dab in laid) dab.dual},
      {const BrushDualView(density: 0.8)},
      reason: 'every dab of the stroke shows through the one view',
    );
    expect(
      _placed([for (final dab in host.committed.last) if (dab.second) dab]),
      _placed(second),
      reason: "the hand's second stroke is the tool's, numbered as it came",
    );
  });

  testWidgets('the host hears the stroke begin and end, inside the call', (
    tester,
  ) async {
    final host = _Host();
    await _pump(tester, host, _brush());

    host.show!.landStroke(corner);

    expect(host.active, [StrokeInFlight.paints, StrokeInFlight.none]);
    expect(host.committed, hasLength(1), reason: 'landed before it answers');
  });

  testWidgets('an erasing tool\'s stroke is heard as one that erases — what '
      'leaves an empty block empty (F-482)', (tester) async {
    final host = _Host();
    await _pump(tester, host, _brush().copyWith(erase: true));

    host.show!.landStroke(corner);

    expect(host.active, [StrokeInFlight.erases, StrokeInFlight.none]);
  });

  testWidgets('⛔nothing steadies it: a stabilised brush lays the path where '
      'it was told, to its very end', (tester) async {
    final plain = _Host();
    await _pump(tester, plain, _brush());
    plain.show!.landStroke(corner);

    final steadied = _Host();
    await _pump(tester, steadied, _brush(stabilizer: 40));
    steadied.show!.landStroke(corner);

    expect(_look(steadied.committed.single), _look(plain.committed.single));
  });

  testWidgets('⛔nothing smooths it: a brush with 後補正 lays the path where '
      'it was told, corner and all (F-418)', (tester) async {
    final plain = _Host();
    await _pump(tester, plain, _brush());
    plain.show!.landStroke(corner);

    final smoothing = _Host();
    await _pump(tester, smoothing, _brush(postStrength: 100));
    smoothing.show!.landStroke(corner);
    // Fixture: a hand's stroke through the same points is smoothed.
    await _byMouse(tester, const [
      Offset(10, 10),
      Offset(100, 10),
      Offset(100, 50),
    ]);

    expect(smoothing.committed, hasLength(2));
    expect(_look(smoothing.committed.first), _look(plain.committed.single));
    expect(
      _look(smoothing.committed.last),
      isNot(_look(plain.committed.single)),
      reason: "fixture: the hand's stroke was smoothed",
    );
  });

  testWidgets('it comes in and goes out as the hand\'s stroke through the '
      'same points does once the pen lifts — its end known before it is '
      'laid (入り抜き)', (tester) async {
    final host = _Host();
    await _pump(
      tester,
      host,
      _brush(inAndOut: const BrushInAndOut(inLength: 30, outLength: 30)),
    );

    expect(host.show!.landStroke(corner), isTrue);
    await tester.pump();
    await _byMouse(tester, const [
      Offset(10, 10),
      Offset(100, 10),
      Offset(100, 50),
    ]);

    expect(host.committed, hasLength(2));
    final laid = host.committed.first;
    expect(_look(laid), _look(host.committed.last));
    final along = laid[laid.length ~/ 2].size;
    expect(laid.first.size, lessThan(along), reason: 'it came in');
    expect(laid.last.size, lessThan(along), reason: 'it went out');
  });

  testWidgets('⛔a cancelled stroke leaves no line behind to smooth: it lands '
      'where it got, and the path laid after it lands where it was told '
      '(F-418)', (tester) async {
    final plain = _Host();
    await _pump(tester, plain, _brush());
    plain.show!.landStroke(corner);

    final smoothing = _Host();
    await _pump(tester, smoothing, _brush(postStrength: 100));
    final hand = await tester.startGesture(
      canvasGlobalOffset(tester, const Offset(20, 40)),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    await hand.moveTo(canvasGlobalOffset(tester, const Offset(60, 30)));
    await tester.pump();
    await hand.cancel();
    await tester.pump();
    smoothing.show!.landStroke(corner);

    expect(smoothing.committed, hasLength(2), reason: 'the cancel landed');
    expect(_look(smoothing.committed.last), _look(plain.committed.single));
  });

  testWidgets('⛔nothing snaps it: under a perspective guide that bends a '
      'hand\'s stroke onto its rays, a path is laid where it was told', (
    tester,
  ) async {
    final guides = CutGuides(
      guides: [
        DrawingGuide(
          id: const GuideId('p1'),
          name: 'p1',
          shape: PerspectiveShape(
            vanishingPoints: [VanishingPointAt(p(150, 60))],
            eyeLevel: GuideAxis(origin: p(80, 60), angleDegrees: 0),
            snapEnabled: true,
          ),
        ),
      ],
    );
    final plain = _Host();
    await _pump(tester, plain, _brush());
    plain.show!.landStroke(corner);

    final guided = _Host();
    await _pump(tester, guided, _brush(), guides: guides);
    guided.show!.landStroke(corner);
    // Fixture: the guide does bend a hand's stroke through the same points.
    await _byMouse(tester, const [
      Offset(10, 10),
      Offset(100, 10),
      Offset(100, 50),
    ]);

    expect(guided.committed, hasLength(2));
    expect(_look(guided.committed.first), _look(plain.committed.single));
    expect(
      _look(guided.committed.last),
      isNot(_look(plain.committed.single)),
      reason: 'fixture: the hand\'s stroke was snapped',
    );
  });

  testWidgets('symmetry copies it as it copies a stroke: every dab, the '
      'first included', (tester) async {
    final plain = _Host();
    await _pump(tester, plain, _brush());
    plain.show!.landStroke([p(10, 10), p(60, 10), p(60, 50)]);

    final mirrored = _Host();
    await _pump(
      tester,
      mirrored,
      _brush(),
      guides: CutGuides(
        guides: [
          DrawingGuide(
            id: const GuideId('s1'),
            name: 's1',
            shape: SymmetryShape(
              axis: GuideAxis(origin: p(80, 32), angleDegrees: 90),
            ),
          ),
        ],
        activeSymmetryId: const GuideId('s1'),
      ),
    );
    mirrored.show!.landStroke([p(10, 10), p(60, 10), p(60, 50)]);

    final dabs = mirrored.committed.single;
    expect(dabs.length, plain.committed.single.length * 2);
    expect(
      dabs.where((dab) => dab.center.x > 80).length,
      plain.committed.single.length,
      reason: 'one copy across the axis for each dab on this side',
    );
    expect(
      dabs.any(
        (dab) =>
            (dab.center.x - 150).abs() < 1e-6 &&
            (dab.center.y - 10).abs() < 1e-6,
      ),
      isTrue,
      reason: 'the first dab\'s copy: (10,10) across x = 80',
    );
  });

  testWidgets('one path, one roll of the dice: a shape drawn again scatters '
      'the same way, and another shape rolls numbers of its own', (
    tester,
  ) async {
    final host = _Host();
    await _pump(
      tester,
      host,
      BrushToolState.defaults
          .copyWith(size: 6, scatterRadiusRatio: 1.0, scatterCount: 1)
          .toInputSettings(),
    );
    final high = [p(10, 20), p(140, 20)];
    // The same line, 24 lower.
    final low = [p(10, 44), p(140, 44)];

    host.show!.landStroke(high);
    host.show!.landStroke(high);
    host.show!.landStroke(low);

    // How far each dab was thrown off its line, to a millionth of a pixel.
    List<int> thrown(List<BrushDab> dabs, double line) => [
      for (final dab in dabs) ((dab.center.y - line) * 1e6).round(),
    ];
    final first = thrown(host.committed[0], 20);
    expect(first.any((off) => off != 0), isTrue, reason: 'fixture: it scatters');
    expect(thrown(host.committed[1], 20), first, reason: 'the same shape');
    expect(
      thrown(host.committed[2], 44),
      isNot(first),
      reason: 'another shape, another roll — not one pattern on every line',
    );
  });

  testWidgets('its first dab is turned the way the stroke sets off — it is '
      'laid by the first advance, which knows the way', (tester) async {
    final host = _Host();
    await _pump(
      tester,
      host,
      _brush(rotation: BrushTipRotationMode.direction),
    );

    // Straight down.
    host.show!.landStroke([p(40, 8), p(40, 56)]);

    final down = host.committed.single;
    expect(down.length, greaterThan(4));
    // ↩️It compared the tip stamps a dab landed with, its tip already
    // turned — a round tip has none since it is read off its radial
    // profile (fbe3767c2), and the two nulls compared alike.
    expect(
      down.first.angleDegrees,
      down.last.angleDegrees,
      reason: 'one straight line, one direction from its first dab on',
    );

    // Fixture: the direction is what turns it.
    host.show!.landStroke([p(8, 30), p(150, 30)]);
    final across = host.committed.last;
    expect(across.first.angleDegrees, across.last.angleDegrees);
    expect(down.first.angleDegrees, isNot(across.first.angleDegrees));
  });

  group('where there is nothing to draw on', () {
    testWidgets('it asks for the cel as a press does, and draws once the cel '
        'is there', (tester) async {
      final host = _Host();
      await _pump(tester, host, _brush(), editable: false, celAnswer: true);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'fixture');

      expect(
        host.show!.landStroke(corner, pressure: 0.3),
        isTrue,
        reason: 'it will be drawn',
      );
      expect(host.askedForACel, 1);
      expect(host.committed, isEmpty, reason: 'not before the cel');
      expect(
        tester.binding.hasScheduledFrame,
        isTrue,
        reason: 'the frame that brings the cel is asked for, not waited on — '
            'a path left for whichever frame comes next could land on '
            'another cel',
      );

      // The frame that brings the cel.
      await _pump(tester, host, _brush(), editable: true, celAnswer: true);
      await tester.pump();

      expect(host.committed, hasLength(1));
      expect(host.committed.single.first.center, p(10, 10));
      expect(
        {for (final dab in host.committed.single) dab.pressure},
        {0.3},
        reason: 'at the pressure it was handed',
      );
      expect(host.askedForACel, 1, reason: 'asked once');
    });

    testWidgets('🗣️I-113: on a held cel that gives way it asks for a cel of '
        'its own, and draws once that is there — never on the held one', (
      tester,
    ) async {
      final host = _Host();
      // It gives way until the stroke has made its own cel: that one stands
      // on its block's head, where a mark goes on the cel.
      bool givesWay() => host.askedForACel == 0;
      await _pump(
        tester,
        host,
        _brush(),
        celAnswer: true,
        markMakesItsOwnCel: givesWay,
      );

      expect(host.show!.landStroke(corner), isTrue, reason: 'it will be drawn');
      expect(host.askedForACel, 1);
      expect(host.committed, isEmpty, reason: 'not on the held cel');

      // The frame that brings the cel it made.
      await _pump(
        tester,
        host,
        _brush(),
        celAnswer: true,
        markMakesItsOwnCel: givesWay,
        frame: 'frame-b',
      );
      await tester.pump();

      expect(host.committed, hasLength(1));
      expect(host.askedForACel, 1, reason: 'asked once');
    });

    testWidgets('⛔refused a cel, it draws nothing — then or later', (
      tester,
    ) async {
      final host = _Host();
      await _pump(tester, host, _brush(), editable: false, celAnswer: false);

      expect(host.show!.landStroke(corner), isFalse);
      expect(host.askedForACel, 1);

      await _pump(tester, host, _brush(), editable: true, celAnswer: false);
      await tester.pump();
      expect(host.committed, isEmpty);
      expect(host.active, isEmpty, reason: 'no stroke ever began');
    });

    testWidgets('⛔a cel that never came is not drawn on when another does '
        'frames later', (tester) async {
      final host = _Host();
      await _pump(tester, host, _brush(), editable: false, celAnswer: true);
      expect(host.show!.landStroke(corner), isTrue);

      // The next frame, and still nothing to draw on.
      await tester.pump();
      await tester.pump();
      await _pump(tester, host, _brush(), editable: true, celAnswer: true);
      await tester.pump();

      expect(host.committed, isEmpty);
    });
  });

  testWidgets('⛔a row that takes no strokes shows no line', (tester) async {
    final host = _Host();
    await _pump(tester, host, _brush(), rowAcceptsStrokes: false);

    expect(host.show!.landStroke(corner), isFalse);
    expect(host.committed, isEmpty);
    expect(host.active, isEmpty);
  });

  testWidgets('a path of one point is no stroke', (tester) async {
    final host = _Host();
    await _pump(tester, host, _brush());

    expect(host.show!.landStroke([p(10, 10)]), isFalse);
    expect(host.committed, isEmpty);
  });

  testWidgets('the show goes when the view does', (tester) async {
    final host = _Host();
    await _pump(tester, host, _brush());
    expect(host.show, isNotNull);

    await tester.pumpWidget(const SizedBox());

    expect(host.show, isNull);
  });

  /// 🗣️I-69-Q4ⓒ (유저 2026-10-08): 「윤곽선은 손을 따라오고, 실제 결과는 따라
  /// 그린다」 — while the shape is dragged its stroke is laid off screen a
  /// step at a time, shown when it is whole, and landed as it was shown.
  group('while it is dragged', () {
    tearDown(() {
      shapeShowFrameShare = const Duration(microseconds: 4000);
      debugStrokeDabsLaid = null;
    });

    // A path into the cel's second tile, where a short one keeps to its
    // first: which of the two is up is told by the tiles shown. ↩️`corner`
    // told it till 2026-11-14, past the first three tiles of a 16px grid
    // (board `the-off-engine-cpu-commit-lives-only-for-tests`).
    final across = [p(10, 10), p(150, 10), p(150, 50)];

    Future<ActiveStrokeOverlayModel> pumpShown(
      WidgetTester tester,
      _Host host,
    ) async {
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      theTreeGoesFirst(tester);
      await _pump(tester, host, _brush(), overlay: overlay);
      return overlay;
    }

    Future<int> untilShown(
      WidgetTester tester,
      ActiveStrokeOverlayModel overlay,
    ) async {
      var frames = 0;
      while (!overlay.hasStrokeContent) {
        await tester.pump();
        frames += 1;
        expect(frames, lessThan(400), reason: 'it comes up');
      }
      return frames;
    }

    /// An area comes up as the engine tells its pieces laid — no frame
    /// waits for the GPU (🗣️the-stamp-cursor-rebuilds-on-every-hover-move
    /// -Q1 = a) —, so it is waited for on both clocks.
    Future<void> untilAreaShown(
      WidgetTester tester,
      ActiveStrokeOverlayModel overlay,
    ) async {
      expect(
        await settleAsync(tester, () => overlay.hasStrokeContent),
        isTrue,
        reason: 'it comes up',
      );
    }

    Future<_Host> laidInOneGo(
      WidgetTester tester,
      List<CanvasPoint> path,
    ) async {
      final host = _Host();
      await _pump(tester, host, _brush());
      host.show!.landStroke(path);
      return host;
    }

    testWidgets('it lands as the stroke laid in one go — the same dabs, the '
        'same tiles — and nothing of it is laid twice', (tester) async {
      final once = await laidInOneGo(tester, corner);
      final host = _Host();
      final overlay = await pumpShown(tester, host);
      final laid = debugStrokeDabsLaid = <BrushDab>[];

      host.show!.showStroke(corner);
      await untilShown(tester, overlay);
      expect(host.committed, isEmpty, reason: 'nothing lands while dragged');
      expect(host.show!.landStroke(corner), isTrue);

      expect(_look(host.committed.single), _look(once.committed.single));
      expect(_tiles(host.data.single), _tiles(once.data.single));
      expect(
        laid,
        hasLength(host.committed.single.length),
        reason: 'what was shown landed: the landing laid nothing again',
      );
      expect(overlay.hasStrokeContent, isFalse, reason: 'it has landed');
    });

    // A dab piled twice shows only where a dab lays a share of its colour:
    // laid a frame a step, the stroke piles each dab once (`_pile`, F-642).
    testWidgets('laid a frame a step, every dab is piled once — a thin '
        'flow\'s stroke lands as the one laid in one go', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final thin = _brush(flow: 0.2);
      final once = _Host();
      await _pump(tester, once, thin);
      once.show!.landStroke(corner);
      final host = _Host();
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      theTreeGoesFirst(tester);
      await _pump(tester, host, thin, overlay: overlay);

      host.show!.showStroke(corner);
      final frames = await untilShown(tester, overlay);
      expect(frames, greaterThan(2), reason: '⛔premise: piled over frames');
      expect(host.show!.landStroke(corner), isTrue);
      expect(_tiles(host.data.single), _tiles(once.data.single));
    });

    // 🚨What a frame costs the engine is its piles, not its dabs (F-642): a
    // frame's dabs go as ONE pile — a hand's step's —, none held back for a
    // later frame, and the tiles they touched are pictured in one call.
    testWidgets('a frame of it is ONE pile on the engine, whatever it made — '
        'none held back — and its tiles are pictured in one call', (
      tester,
    ) async {
      shapeShowFrameShare = Duration.zero;
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(across);
      final piles = <int>[];
      while (!overlay.hasStrokeContent) {
        final before = BrushLiveStrokeRasterizer.debugPiles;
        await tester.pump();
        piles.add(BrushLiveStrokeRasterizer.debugPiles - before);
        expect(piles, hasLength(lessThan(400)), reason: 'it comes up');
      }

      expect(
        piles,
        [0, 1, 1, 1, 0],
        reason:
            'started (nothing made), taken to each of its three waypoints — '
            'its 140px side in two, an advance spans 128px at most — a pile '
            'a frame, then pictured with nothing left to pile',
      );
      expect(
        overlay.tileImages.keys.toSet(),
        hasLength(greaterThan(1)),
        reason: '⛔premise: tiles to picture apart',
      );
      expect(overlay.debugStagings, 1, reason: 'pictured in one call');
      host.show!.landStroke(across);
    });

    // 🗣️F-483: the line from the last stroke goes through these two doors
    // at that stroke's pressure.
    testWidgets('every dab reads the pressure the stroke is handed — and the '
        'same path at another pressure is another stroke', (tester) async {
      final once = _Host();
      await _pump(tester, once, _brush());
      once.show!.landStroke(corner, pressure: 0.3);
      expect({for (final dab in once.committed.single) dab.pressure}, {0.3});

      final host = _Host();
      final overlay = await pumpShown(tester, host);
      host.show!.showStroke(corner, pressure: 0.3);
      await untilShown(tester, overlay);
      expect(host.show!.landStroke(corner), isTrue);
      expect(
        {for (final dab in host.committed.single) dab.pressure},
        {1.0},
        reason: 'shown light, landed at full: laid again at full',
      );
    });

    testWidgets('until it lands it is no stroke: the host hears nothing, and '
        'a save lands nothing of it', (tester) async {
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(corner);
      await untilShown(tester, overlay);
      expect(host.active, isEmpty, reason: 'the host heard nothing');
      expect(
        host.lander!(),
        (landed: false, coming: null),
        reason: 'a save lands nothing of it',
      );
      expect(host.committed, isEmpty);
      expect(overlay.hasStrokeContent, isTrue, reason: 'and it still shows');

      host.show!.landStroke(corner);
      expect(
        host.active,
        [StrokeInFlight.paints, StrokeInFlight.none],
        reason: 'heard as it lands',
      );
      expect(host.committed, hasLength(1));
    });

    testWidgets('it is shown WHOLE or not at all: a step a frame, and the '
        'overlay holds nothing until the last', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(corner);
      final frames = await untilShown(tester, overlay);

      // Started, taken to each of its two corners — each frame's dabs
      // piled — and its tiles pictured with the last: never all in one
      // frame when a frame takes one step. ↩️More than four till
      // 2026-12-03 (F-642), its dabs blended eight a step and its tiles one.
      expect(frames, greaterThan(2), reason: 'it took a frame a step');
      final shown = Map.of(overlay.tileImages);
      await tester.pump();
      expect(
        overlay.tileImages,
        shown,
        reason: 'nothing more comes: it came up whole',
      );
      host.show!.landStroke(corner);
    });

    testWidgets('the hand moved on: the stroke on screen stays until the '
        'newest is whole, and the newest takes its place', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final short = [p(10, 10), p(30, 10)];
      final once = await laidInOneGo(tester, short);
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(across);
      await untilShown(tester, overlay);
      final first = Map.of(overlay.tileImages);
      expect(first.keys.any((tile) => tile.x > 0), isTrue, reason: 'fixture');

      host.show!.showStroke(short);
      await tester.pump();
      expect(overlay.tileImages, first, reason: 'the last whole one stays');
      for (var frame = 0; frame < 400; frame += 1) {
        await tester.pump();
        if (!mapEquals(overlay.tileImages, first)) {
          break;
        }
      }
      expect(
        overlay.tileImages.keys.every((tile) => tile.x == 0),
        isTrue,
        reason: 'then the newest alone, 10..30 in the first tile',
      );

      host.show!.landStroke(short);
      expect(_look(host.committed.single), _look(once.committed.single));
      expect(_tiles(host.data.single), _tiles(once.data.single));
    });

    testWidgets('let go before it is whole, it is finished on the spot and '
        'lands whole', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final once = await laidInOneGo(tester, corner);
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(corner);
      await tester.pump();
      await tester.pump();
      expect(overlay.hasStrokeContent, isFalse, reason: '⛔premise');
      expect(host.show!.landStroke(corner), isTrue);

      expect(_look(host.committed.single), _look(once.committed.single));
      expect(_tiles(host.data.single), _tiles(once.data.single));
      expect(overlay.hasStrokeContent, isFalse);
    });

    testWidgets('let go on a path the hand reached after the one on screen: '
        'that path lands', (tester) async {
      final short = [p(10, 10), p(30, 10)];
      final once = await laidInOneGo(tester, short);
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(corner);
      await untilShown(tester, overlay);
      host.show!.showStroke(short);
      host.show!.landStroke(short);

      expect(_look(host.committed.single), _look(once.committed.single));
      expect(_tiles(host.data.single), _tiles(once.data.single));
    });

    testWidgets('dropped, it leaves nothing — and the pen draws as ever '
        'after', (tester) async {
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(corner);
      await untilShown(tester, overlay);
      host.show!.drop();
      expect(overlay.hasStrokeContent, isFalse);
      await tester.pump();
      expect(overlay.hasStrokeContent, isFalse, reason: 'and stays gone');
      expect(host.committed, isEmpty);
      expect(host.active, isEmpty);

      await _byMouse(tester, const [
        Offset(10, 10),
        Offset(100, 10),
        Offset(100, 50),
      ]);
      expect(host.committed, hasLength(1));
      expect(host.active, [StrokeInFlight.paints, StrokeInFlight.none]);
    });

    testWidgets('a long stretch is laid a share at a time — no frame lays a '
        'tenth of it — and lands as the stroke laid in one go', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final wide = BitmapSurface(
        canvasSize: const CanvasSize(width: 2048, height: 64),
        tileSize: 128,
      );
      final long = [p(10, 32), p(2030, 32)];
      final once = _Host();
      await _pump(tester, once, _brush(), cel: wide);
      once.show!.landStroke(long);

      final host = _Host();
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      theTreeGoesFirst(tester);
      await _pump(tester, host, _brush(), overlay: overlay, cel: wide);
      final laid = debugStrokeDabsLaid = <BrushDab>[];
      host.show!.showStroke(long);
      var most = 0;
      for (var frame = 0; frame < 4000 && !overlay.hasStrokeContent; frame++) {
        final before = laid.length;
        await tester.pump();
        most = math.max(most, laid.length - before);
      }
      expect(overlay.hasStrokeContent, isTrue, reason: 'it comes up');
      expect(most, lessThan(laid.length ~/ 10), reason: 'a share a frame');

      host.show!.landStroke(long);
      expect(_look(host.committed.single), _look(once.committed.single));
      expect(_tiles(host.data.single), _tiles(once.data.single));
    });

    // ↩️Till 2026-12-03 (F-642) a stroke was pictured a tile a step, and
    // this was the path given up halfway through its pictures. They are
    // made in one call now, and put up in the same step — but a stroke laid
    // whole once the hand went back to the one on screen is pictured and
    // never put up (`LaidWhole.laid`), and its pictures wait the same way.
    testWidgets('pictured and let go of unseen, none of its pictures come up '
        'with the next path', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final short = [p(10, 10), p(30, 10)];
      final other = [p(10, 20), p(30, 20)];
      final host = _Host();
      final overlay = await pumpShown(tester, host);
      host.show!.showStroke(short);
      await untilShown(tester, overlay);

      host.show!.showStroke(across);
      await tester.pump();
      host.show!.showStroke(short);
      for (var frame = 0; frame < 400 && overlay.stagedCount == 0; frame++) {
        await tester.pump();
      }
      bool strayUp() => overlay.tileImages.keys.any((tile) => tile.x > 0);
      expect(overlay.stagedCount, isNonZero, reason: '⛔premise: pictured');
      expect(strayUp(), isFalse, reason: '⛔premise: unshown');
      var strayShown = false;
      void watch() => strayShown |= strayUp();
      overlay.addListener(watch);
      addTearDown(() => overlay.removeListener(watch));
      host.show!.showStroke(other);
      host.show!.landStroke(other);

      expect(strayShown, isFalse, reason: 'what was let go of stays down');
      expect(host.committed, hasLength(1));
    });

    // 🚨ONE STEP A FRAME SHOWN, a hand stroke's law
    // (`_heldForTheFramesDrawn`, F-642): while a frame of the canvas's
    // pictures is being drawn, a dragged shape puts nothing more on the
    // engine, and once it is up the shape goes on.
    testWidgets('🚨while a frame of the canvas is being drawn, a dragged '
        'stroke lays nothing, and goes on once it is up', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final host = _Host();
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      theTreeGoesFirst(tester);
      await _pump(
        tester,
        host,
        _brush(),
        overlay: overlay,
        together: together,
      );
      final drawn = Completer<void>();
      unawaited(together.joined(drawn.future));

      host.show!.showStroke(across);
      for (var frame = 0; frame < 50; frame++) {
        await tester.pump();
      }
      expect(overlay.stagedCount, 0, reason: 'nothing pictured');
      expect(overlay.hasStrokeContent, isFalse, reason: 'nothing up');

      drawn.complete();
      await untilShown(tester, overlay);
    });

    // `LaidWhole.laid`: a piece whose want went back to what is up is not
    // put up — up, it would show for a frame before the screen went back.
    // 🚨검증/서피스 2027-01-02: a line dragged without a rest stood as the
    // point it was first laid as, till the hand stopped. Each move of the
    // hand draws the line it holds into the canvas's picture.
    testWidgets('🚨a frame of the canvas being drawn whenever it asks, a '
        'dragged shape comes up all the same', (tester) async {
      final host = _Host();
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      theTreeGoesFirst(tester);
      await _pump(
        tester,
        host,
        _brush(),
        overlay: overlay,
        together: together,
      );

      host.show!.showStroke(across);
      var drawn = Completer<void>();
      unawaited(together.joined(drawn.future));
      for (var frame = 0; frame < 40 && !overlay.hasStrokeContent; frame++) {
        await tester.pump();
        final next = Completer<void>();
        drawn.complete();
        await tester.idle();
        unawaited(together.joined(next.future));
        drawn = next;
        expect(together.aStepWaitsFor, isNotNull, reason: '⛔premise');
      }
      expect(overlay.hasStrokeContent, isTrue);
      drawn.complete();
      await tester.idle();
    });

    testWidgets('🚨the hand went back to the path on screen while another was '
        'being laid: that one never comes up, and the path on screen lands '
        'as the stroke laid in one go', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final short = [p(10, 10), p(30, 10)];
      final once = await laidInOneGo(tester, corner);
      final host = _Host();
      final overlay = await pumpShown(tester, host);
      host.show!.showStroke(corner);
      await untilShown(tester, overlay);
      final up = Map.of(overlay.tileImages);

      host.show!.showStroke(short);
      await tester.pump();
      host.show!.showStroke(corner);
      var cameUp = false;
      void watch() => cameUp |= !mapEquals(overlay.tileImages, up);
      overlay.addListener(watch);
      addTearDown(() => overlay.removeListener(watch));
      for (var frame = 0; frame < 400; frame++) {
        await tester.pump();
      }

      expect(cameUp, isFalse, reason: 'the short path came up');
      expect(host.show!.landStroke(corner), isTrue);
      expect(_look(host.committed.single), _look(once.committed.single));
      expect(_tiles(host.data.single), _tiles(once.data.single));
    });

    testWidgets('🚨an area went back to the one on screen while another was '
        'being laid: that one never comes up, and the one on screen lands', (
      tester,
    ) async {
      final big = BitmapSurface(
        canvasSize: const CanvasSize(width: 256, height: 256),
        tileSize: gpuTileSide,
      );
      final host = _Host();
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      theTreeGoesFirst(tester);
      await _pump(tester, host, _brush(), overlay: overlay, cel: big);
      ShapeArea areaOf(CanvasSelectionShape shape) {
        final region = CanvasSelectionRegion.shape(shape);
        return (
          shape: region,
          pieces: () => regionFillPieces(
            region: region,
            color: 0xFFFF0000,
            antiAlias: false,
          ),
          blend: BrushBlendMode.color,
          selection: () => null,
          ready: () => true,
        );
      }

      final small = areaOf(
        CanvasSelectionShape.rect(left: 10, top: 10, right: 40, bottom: 40),
      );
      final tall = areaOf(
        CanvasSelectionShape.rect(left: 100, top: 10, right: 200, bottom: 240),
      );
      expect(tall.pieces().length, greaterThan(1), reason: 'fixture: frames');
      host.show!.show(small);
      await untilAreaShown(tester, overlay);
      final up = Map.of(overlay.tileImages);

      host.show!.show(tall);
      await tester.pump();
      host.show!.show(small);
      var cameUp = false;
      void watch() => cameUp |= !mapEquals(overlay.tileImages, up);
      overlay.addListener(watch);
      addTearDown(() => overlay.removeListener(watch));
      // Both clocks: the tall one's pieces told laid would come up here.
      await lendBothClocks(tester, rounds: 20);

      expect(cameUp, isFalse, reason: 'the tall area came up');
      expect(host.show!.land(small), isTrue);
      final landed = host.data.single.promotedTiles!.single;
      expect(landed.coord, TileCoord(x: 0, y: 0));
      int alphaAt(int x, int y) =>
          landed.tile.pixels[(y * gpuTileSide + x) * 4 + 3];
      expect(alphaAt(20, 20), 255, reason: 'the small area landed');
      expect(alphaAt(110, 100), 0, reason: 'and nothing of the tall one');
    });

    // 🚨card the-ui-isolate-still-waits-for-the-gpu-in-places-Q4 = A: an
    // area whose pieces read what is not told yet lays none of them — the
    // frame waits for no GPU —, and comes up once it is; let go before, it
    // is laid then, on the spot.
    testWidgets('🚨an area not ready lays nothing till it is, then comes up; '
        'let go before, it lands all the same', (tester) async {
      final big = BitmapSurface(
        canvasSize: const CanvasSize(width: 256, height: 256),
        tileSize: gpuTileSide,
      );
      final host = _Host();
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      theTreeGoesFirst(tester);
      await _pump(tester, host, _brush(), overlay: overlay, cel: big);
      var ready = false;
      var asked = 0;
      ShapeArea areaOf(double right) {
        final region = CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 10, top: 10, right: right, bottom: 40),
        );
        return (
          shape: region,
          pieces: () => regionFillPieces(
            region: region,
            color: 0xFFFF0000,
            antiAlias: false,
          ),
          blend: BrushBlendMode.color,
          selection: () => null,
          ready: () {
            asked += 1;
            return ready;
          },
        );
      }

      host.show!.show(areaOf(40));
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump();
      }
      expect(asked, greaterThan(1), reason: '⛔premise: asked each frame');
      expect(overlay.hasStrokeContent, isFalse, reason: 'laid before ready');

      ready = true;
      await untilAreaShown(tester, overlay);
      expect(overlay.hasStrokeContent, isTrue, reason: 'up once ready');

      ready = false;
      final late = areaOf(60);
      host.show!.show(late);
      await tester.pump();
      expect(host.show!.land(late), isTrue, reason: 'landed on the spot');
      final landed = host.data.single.promotedTiles!.single;
      expect(
        landed.tile.pixels[(20 * gpuTileSide + 55) * 4 + 3],
        255,
        reason: 'the one let go of, whole',
      );
    });

    // An AREA is shown the same way (the shape tool's 「일반」 line and its
    // fill — their pins drive the panel, `a_dragged_shape_shows_what_it_will
    // _lay_test`). ↩️Till 2026-11-14 a case held an area whose pieces share
    // a tile of the cel — pieces are cut on the cel's own grid
    // (canvas_flood_fill.dart `_pieceSize`), so it took a cel on a 256px
    // grid, one the app never draws on (board
    // `the-off-engine-cpu-commit-lives-only-for-tests`).

    // Card F-783 (2027-01-02): an area's pieces went to the GPU one at a
    // time, each once the one before it was told.
    for (final (said, sharing, together) in [
      ('a row of tiles each: all of them go to the GPU in one frame', false, 3),
      ('in one tile: the second waits for the first, and both are there', true,
          1),
    ]) {
      testWidgets('🚨an area of pieces $said', (tester) async {
        shapeShowFrameShare = const Duration(minutes: 1);
        final tall = BitmapSurface(
          canvasSize: CanvasSize(width: 200, height: 3 * gpuTileSide),
          tileSize: gpuTileSide,
        );
        final host = _Host();
        final overlay = ActiveStrokeOverlayModel();
        addTearDown(overlay.dispose);
        theTreeGoesFirst(tester);
        await _pump(tester, host, _brush(), overlay: overlay, cel: tall);
        CanvasSelectionRegion band(double left, double bottom) =>
            CanvasSelectionRegion.shape(
              CanvasSelectionShape.rect(
                left: left,
                top: 10,
                right: left + 20,
                bottom: bottom,
              ),
            );
        final regions = sharing
            ? [band(10, 40), band(50, 40)]
            : [band(10, 3 * gpuTileSide - 10)];
        var taken = 0;
        final area = (
          shape: said,
          pieces: () sync* {
            for (final region in regions) {
              for (final piece in regionFillPieces(
                region: region,
                color: 0xFFFF0000,
                antiAlias: false,
              )) {
                yield piece;
                // Passed: the piece was asked, and the next is looked at.
                taken += 1;
              }
            }
          },
          blend: BrushBlendMode.color,
          selection: () => null,
          ready: () => true,
        );

        host.show!.show(area);
        await tester.pump();
        expect(taken, together, reason: 'asked before any is told');
        await untilAreaShown(tester, overlay);

        expect(host.show!.land(area), isTrue);
        final landed = {
          for (final tile in host.data.single.promotedTiles!)
            tile.coord: tile.tile,
        };
        expect(landed, hasLength(sharing ? 1 : 3));
        int alphaAt(int x, int y) => landed[TileCoord(
          x: x ~/ gpuTileSide,
          y: y ~/ gpuTileSide,
        )]!.readPixels(
          (_, pixels) => pixels[
              ((y % gpuTileSide) * gpuTileSide + x % gpuTileSide) * 4 + 3],
        );
        for (final x in sharing ? [20, 60] : [20]) {
          for (final y in sharing ? [20] : [20, 2 * gpuTileSide + 20]) {
            expect(alphaAt(x, y), 255, reason: '($x, $y)');
          }
        }
      });
    }

    // brush-fidelity-Q11: the dabs a shape lands with are what the commit
    // re-derives it from, and what 확정 lays again. Cut already, the
    // selection's ramp would be taken twice. On the engine's grid, where a
    // selection cuts (`drawnByTheEngineAlone`).
    testWidgets('an area is cut through its selection once: the tiles are '
        'cut, the dabs it lands with stay whole', (tester) async {
      final big = BitmapSurface(
        canvasSize: const CanvasSize(width: 256, height: 256),
        tileSize: gpuTileSide,
      );
      final host = _Host();
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      theTreeGoesFirst(tester);
      await _pump(tester, host, _brush(), overlay: overlay, cel: big);
      final region = CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 10, top: 40, right: 60, bottom: 90),
      );
      final selection = SelectionClip.of(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 0, top: 50, right: 256, bottom: 80),
        ),
        wall: big.pasteboard,
        options: const SelectionMaskOptions(featherPx: 4),
      );
      final area = (
        shape: region,
        pieces: () => regionFillPieces(
          region: region,
          color: 0xFFFF0000,
          antiAlias: false,
        ),
        blend: BrushBlendMode.color,
        selection: () => selection,
        ready: () => true,
      );

      host.show!.show(area);
      await untilAreaShown(tester, overlay);
      expect(host.show!.land(area), isTrue);

      final data = host.data.single;
      final landed = data.promotedTiles!.single.tile;
      int alphaAt(int x, int y) => landed.readPixels(
        (_, pixels) => pixels[(y * gpuTileSide + x) * 4 + 3],
      );
      expect(alphaAt(30, 45), 0, reason: 'above the selection');
      expect(alphaAt(30, 50), greaterThan(0));
      expect(alphaAt(30, 50), lessThan(255), reason: 'the selection\'s ramp');
      expect(alphaAt(30, 65), 255, reason: 'deep inside it');

      final dab = data.sourceDabs.single;
      final alone = [dab];
      final piece = dab.stamp!.landingRect(dab.center);
      expect(
        [
          for (var y = piece.top; y < piece.bottomExclusive; y += 1)
            for (var x = piece.left; x < piece.rightExclusive; x += 1)
              piecesAlphaAt(alone, x, y),
        ],
        everyElement(255),
        reason: 'the dab the commit would cut again is the whole piece',
      );
    });

    testWidgets('a cel that changes under it takes what showed with it, and '
        'the release lays the path on the cel there is', (tester) async {
      final host = _Host();
      final overlay = await pumpShown(tester, host);

      host.show!.showStroke(corner);
      await untilShown(tester, overlay);
      await _pump(tester, host, _brush(), overlay: overlay, frame: 'frame-b');
      expect(overlay.hasStrokeContent, isFalse);
      expect(host.active, isEmpty, reason: 'no stroke was in flight');

      expect(host.show!.landStroke(corner), isTrue);
      expect(host.committed, hasLength(1));
    });
  });

  // 🗣️I-190-Q4 (유저 답 2026-12-04): 「선 + 채움 — 선은 주색, 채움은
  // 보조색」 — the inside first, the line over it, one undo.
  group('over an area', () {
    const behind = 0xFF00FF00;

    // Two tiles across, the area over both and the stroke in the first:
    // the second shows the area alone.
    Future<(_Host, ActiveStrokeOverlayModel)> pumpOverAnArea(
      WidgetTester tester,
    ) async {
      final host = _Host()
        ..cel = BitmapSurface(
          canvasSize: CanvasSize(width: gpuTileSide * 2, height: gpuTileSide),
          tileSize: gpuTileSide,
        );
      final overlay = ActiveStrokeOverlayModel();
      addTearDown(overlay.dispose);
      theTreeGoesFirst(tester);
      await _pump(tester, host, _brush(), overlay: overlay);
      return (host, overlay);
    }

    final region = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(
        left: 20,
        top: 20,
        right: gpuTileSide * 2 - 20.0,
        bottom: gpuTileSide - 20.0,
      ),
    );
    final ShapeArea area = (
      shape: region,
      pieces: () => regionFillPieces(
        region: region,
        color: behind,
        antiAlias: false,
      ),
      blend: BrushBlendMode.color,
      selection: () => null,
      ready: () => true,
    );
    final line = [p(30, 40), p(100, 40)];

    String what(Object heard) => switch (heard) {
      BrushStrokeCommitData() => 'lands',
      StrokeInFlight.none => 'is over',
      _ => 'flies',
    };

    int rgbAt(BitmapSurface cel, int x, int y) =>
        (surfaceRgbaInPlace(cel, x, y) ?? 0) >> 8;

    testWidgets('it comes up over the area, which shows where the stroke '
        'does not reach — and lands the area, then the stroke on the cel '
        'the area made, in flight across both, nothing laid twice', (
      tester,
    ) async {
      final (host, overlay) = await pumpOverAnArea(tester);
      final laid = debugStrokeDabsLaid = <BrushDab>[];
      addTearDown(() => debugStrokeDabsLaid = null);

      host.show!.showStroke(line, under: area);
      expect(
        await settleAsync(tester, () => overlay.dabs.isNotEmpty),
        isTrue,
        reason: 'it comes up',
      );
      expect(host.data, isEmpty, reason: 'nothing lands while dragged');
      expect(
        overlay.tileImages.keys,
        containsAll([TileCoord(x: 0, y: 0), TileCoord(x: 1, y: 0)]),
        reason: 'the area shows where the stroke does not reach',
      );

      expect(host.show!.landStroke(line, under: area), isTrue);
      expect(host.heard.map(what), ['flies', 'lands', 'lands', 'is over']);
      expect(
        host.data.first.sourceDabs,
        hasLength(area.pieces().length),
        reason: 'the area first',
      );
      expect(
        identical(host.data.last.promotedBase, host.cels.first),
        isTrue,
        reason: 'the stroke on the cel the area made',
      );
      expect(
        laid,
        hasLength(host.data.last.sourceDabs.length),
        reason: 'what was shown landed: the landing laid nothing again',
      );
      final cel = host.cel!;
      expect(rgbAt(cel, gpuTileSide + 40, 60), behind & 0xFFFFFF);
      expect(
        rgbAt(cel, 60, 100),
        behind & 0xFFFFFF,
        reason: 'the area under the stroke\'s own tiles too',
      );
      expect(
        (rgbAt(cel, 60, 40) >> 8) & 0xFF,
        lessThan(0x80),
        reason: 'the line over the area, not under it',
      );
      expect(overlay.hasStrokeContent, isFalse, reason: 'it has landed');
    });

    testWidgets('let go before any of it is laid, it is laid whole then — '
        'and lands as the one shown lands', (tester) async {
      final (shown, overlay) = await pumpOverAnArea(tester);
      shown.show!.showStroke(line, under: area);
      await settleAsync(tester, () => overlay.dabs.isNotEmpty);
      shown.show!.landStroke(line, under: area);

      final (atOnce, _) = await pumpOverAnArea(tester);
      expect(atOnce.show!.landStroke(line, under: area), isTrue);

      expect(atOnce.heard.map(what), ['flies', 'lands', 'lands', 'is over']);
      expect(
        [for (final landed in atOnce.data) _tiles(landed)],
        [for (final landed in shown.data) _tiles(landed)],
      );
    });

    testWidgets('the same path over an area is another stroke: shown bare, '
        'then over the area, it comes up again over it', (tester) async {
      final (host, overlay) = await pumpOverAnArea(tester);
      host.show!.showStroke(line);
      await settleAsync(tester, () => overlay.dabs.isNotEmpty);
      final areaAlone = TileCoord(x: 1, y: 0);
      expect(overlay.tileImages, isNot(contains(areaAlone)), reason: 'bare');

      host.show!.showStroke(line, under: area);
      expect(
        await settleAsync(
          tester,
          () => overlay.tileImages.containsKey(areaAlone),
        ),
        isTrue,
        reason: 'over the area',
      );
      expect(host.show!.landStroke(line, under: area), isTrue);
      expect(host.heard.map(what), ['flies', 'lands', 'lands', 'is over']);
    });

    testWidgets('⛔with nothing to draw on nothing of it lands, and no cel '
        'is asked for: the shape tool\'s press asked for one', (tester) async {
      final host = _Host();
      await _pump(tester, host, _brush(), editable: false, celAnswer: true);

      expect(host.show!.landStroke(line, under: area), isFalse);
      expect(host.heard, isEmpty);
      expect(host.askedForACel, 0);
    });
  });
}

class _Host {
  final shapeShow = ViewHand<ShapeShow>();
  final strokeLander = ViewHand<StrokeLander>();
  ShapeShow? get show => shapeShow.now;
  StrokeLander? get lander => strokeLander.now;
  final data = <BrushStrokeCommitData>[];
  List<List<BrushDab>> get committed => [
    for (final landed in data) landed.sourceDabs,
  ];
  final active = <StrokeInFlight>[];
  int askedForACel = 0;

  /// Everything heard, in order: a stroke in flight or over, and what
  /// landed.
  final heard = <Object>[];

  /// The cel, laid with what lands on it — where the host keeps one; the
  /// view's own fixed cel where null.
  BitmapSurface? cel;

  /// [cel] as each landing left it.
  final cels = <BitmapSurface>[];

  void flies(StrokeInFlight stroke) {
    active.add(stroke);
    heard.add(stroke);
  }

  void lands(BrushStrokeCommitData landed) {
    data.add(landed);
    heard.add(landed);
    final (cel, tiles) = (this.cel, landed.promotedTiles);
    if (cel != null && tiles != null) {
      cels.add(this.cel = cel.putMaterializedTiles(tiles));
    }
  }
}

/// The tiles a stroke landed, byte for byte.
Map<TileCoord, List<int>> _tiles(BrushStrokeCommitData data) => {
  for (final placed in data.promotedTiles!) placed.coord: placed.tile.pixels,
};

final _cel = BitmapSurface(
  canvasSize: const CanvasSize(width: 160, height: 64),
  tileSize: 128,
);

/// [stabilizer] null: switched off.
BrushEditCanvasInputSettings _brush({
  double? stabilizer,
  double postStrength = 0,
  BrushTipRotationMode rotation = BrushTipRotationMode.fixed,
  BrushInAndOut inAndOut = BrushInAndOut.none,
  double? flow,
}) => BrushToolState.defaults
    .copyWith(
      size: 6,
      flow: flow,
      roundness: 0.5,
      correction: BrushCorrection(
        steadies: stabilizer != null,
        stabilization: stabilizer ?? 0,
        postStrength: postStrength,
        postBySpeed: false,
      ),
      rotationMode: rotation,
      inAndOut: inAndOut,
    )
    .toInputSettings();

Future<void> _pump(
  WidgetTester tester,
  _Host host,
  BrushEditCanvasInputSettings settings, {
  bool editable = true,
  bool rowAcceptsStrokes = true,
  bool? celAnswer,
  bool Function()? markMakesItsOwnCel,
  CutGuides? guides,
  ActiveStrokeOverlayModel? overlay,
  String frame = 'frame-a',
  BitmapSurface? cel,
  PicturesUpTogether? together,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: _onACanvas(
          together,
          InteractiveBrushEditCanvasView(
            // A view of its own for each host: the show is handed over
            // when the view is made.
            key: ObjectKey(host),
            celNow: () => host.cel ?? cel ?? _cel,
            layerId: const LayerId('layer-a'),
            pictureId: PictureId.first(FrameId(frame)),
            inputSettings: () => settings,
            editable: editable,
            rowAcceptsStrokes: rowAcceptsStrokes,
            guides: guides,
            onPressNeedsCel: celAnswer == null
                ? null
                : () {
                    host.askedForACel += 1;
                    return celAnswer;
                  },
            markMakesItsOwnCel: markMakesItsOwnCel,
            onActiveStrokeChanged: host.flies,
            shapeShow: host.shapeShow,
            strokeLander: host.strokeLander,
            onSourceStrokeCommitted: host.lands,
            overlayModel: overlay,
          ),
        ),
      ),
    ),
  ),
);

/// [view] under a canvas whose pictures go up [together] — alone where
/// null.
Widget _onACanvas(PicturesUpTogether? together, Widget view) {
  if (together == null) {
    return view;
  }
  final pictures = PictureUpView();
  addTearDown(pictures.dispose);
  return PictureUpViewScope(view: pictures, together: together, child: view);
}

/// The same points by a hand that reads nothing from a pen: a mouse, whose
/// pressure is full the whole way.
Future<void> _byMouse(WidgetTester tester, List<Offset> through) async {
  final gesture = await tester.startGesture(
    canvasGlobalOffset(tester, through.first),
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryButton,
  );
  await tester.pump();
  for (final at in through.skip(1)) {
    await gesture.moveTo(canvasGlobalOffset(tester, at));
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
}

/// What a dab looks like on the cel — where, how big, how strong, and
/// which way it is turned. ⚠️Not its speed or its lean: those are a pen's
/// readings, and a tool has none.
List<Object?> _look(List<BrushDab> dabs) => [
  for (final dab in dabs)
    (
      dab.center.x,
      dab.center.y,
      dab.size,
      dab.opacity,
      dab.flow,
      dab.pressure,
      dab.sequence,
    ),
];

/// Where dabs fall and how big — [_look] without the numbering, which a
/// hand's advances interleave with the first tip's.
List<Object?> _placed(List<BrushDab> dabs) => [
  for (final dab in dabs) (dab.center.x, dab.center.y, dab.size),
];
