import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/brush_stroke_blend.dart'
    show bitmapSurfaceRegionPixels;
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/straight_rgba_image.dart'
    show straightRgbaOf;
import 'package:anicel/src/services/stamp_carry.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart'
    show floatSurfaceOnceTold;
import 'package:anicel/src/ui/canvas/float_warp.dart';
import 'package:anicel/src/ui/canvas/transform_box.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/window_of_the_whole.dart';

/// Where the open box puts the float, read without a selection layer
/// around it: [FloatWarp]'s geometry, and the [FloatResamplePreview] that
/// resamples through it.
///
/// Each of these was a line nothing failed for while it lived inside the
/// layer's state — the move to a file of its own is what made them
/// reachable one at a time.
void main() {
  // A 40×20 float centred at (100, 50): its rect is (80, 40)–(120, 60).
  BrushDab float() => BrushDab(
    center: CanvasPoint(x: 100, y: 50),
    color: 0xFF000000,
    size: 1,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.square,
    pressure: 1,
    sequence: 0,
    stamp: BrushStampImage(
      id: 'float',
      width: 40,
      height: 20,
      rgba: Uint8List.fromList(List<int>.filled(40 * 20 * 4, 255)),
    ),
  );

  // The wall cuts the float's scaled rect on the LEFT only.
  final wall = DirtyRegion(
    left: 70,
    top: 0,
    rightExclusive: 1000,
    bottomExclusive: 1000,
  );

  TransformBox box({double scale = 1, double tx = 0, double ty = 0}) =>
      TransformBox(
        affine: SelectionAffine(
          pivot: CanvasPoint(x: 100, y: 50),
          sx: scale,
          sy: scale,
          tx: tx,
          ty: ty,
        ),
        baseWidth: 40,
        baseHeight: 20,
      );

  FloatWarp warp(
    TransformBox box, {
    TransformMode mode = TransformMode.normal,
  }) => FloatWarp(
    box: box,
    float: float(),
    options: TransformToolOptions(mode: mode),
    pasteboard: wall,
  );

  final zero = CanvasPoint(x: 0, y: 0);

  test('a quad corner sits where its offset moves it, on both axes', () {
    final open = box();
    open.warp.corners = [CanvasPoint(x: 5, y: -3), zero, zero, zero];

    final corner = warp(open, mode: TransformMode.perspective).placedCorners!
        .first;

    expect((corner.x, corner.y), (85.0, 37.0));
  });

  test('an affine lands the float in the affine\'s rect, not its own', () {
    final out = warp(box(scale: 2)).outputRect();

    expect(out, (left: 60, top: 30, width: 80, height: 40));
  });

  test('the mesh ring walks every edge: top, right, bottom, left', () {
    final open = box();
    open.warp.meshColumns = 2;
    open.warp.meshRows = 2;
    // Point i is at x = i, so the ring reads back as grid indices.
    final points = [
      for (var i = 0; i < 9; i += 1) CanvasPoint(x: i * 1.0, y: 0),
    ];

    final ring = warp(open, mode: TransformMode.mesh).meshBoundary(points);

    expect(
      [for (final point in ring) point.x.toInt()],
      [0, 1, 2, 5, 8, 7, 6, 3],
    );
  });

  /// `a-warp-over-a-frame-range-lands-on-one-cel` (2026-10-06): what the
  /// open box hands the cels a range confirm reaches — the mapping the
  /// float itself goes through, whichever of the three it is.
  group('what the open box does, for any stamp on the canvas', () {
    TransformBox quadBox() =>
        box()..warp.corners = [CanvasPoint(x: 5, y: -3), zero, zero, zero];
    TransformBox meshBox() => box()
      ..warp.meshColumns = 2
      ..warp.meshRows = 2
      ..warp.mesh = [
        for (var i = 0; i < 9; i += 1)
          if (i == 4) CanvasPoint(x: 3, y: 2) else zero,
      ];

    test('it is the shape the box is in', () {
      expect(warp(box(scale: 2)).carry, isA<AffineCarry>());
      expect(
        warp(quadBox(), mode: TransformMode.perspective).carry,
        isA<QuadCarry>(),
      );
      expect(warp(meshBox(), mode: TransformMode.mesh).carry, isA<MeshCarry>());
    });

    test('🚨F-570: 퍼스 and 메쉬 stand on the box 일반 draws, not on the '
        'pixels the float holds past it', () {
      // The float is 40×20 at (80, 40); the box framing the selection it
      // was lifted from is 30×10 inside it — the lift rounds out to whole
      // pixels and a grow or a feather widens it.
      TransformBox inside() => TransformBox(
        affine: SelectionAffine(pivot: CanvasPoint(x: 100, y: 50)),
        baseWidth: 30,
        baseHeight: 10,
      );
      const drawn = (left: 85.0, top: 45.0, width: 30.0, height: 10.0);
      final quad = warp(
        inside()..warp.corners = [CanvasPoint(x: 5, y: -3), zero, zero, zero],
        mode: TransformMode.perspective,
      );
      final mesh = warp(
        inside()
          ..warp.meshColumns = 2
          ..warp.meshRows = 2
          ..warp.mesh = [
            for (var i = 0; i < 9; i += 1)
              if (i == 4) CanvasPoint(x: 3, y: 2) else zero,
          ],
        mode: TransformMode.mesh,
      );

      expect(quad.baseCorners(), cornersOfStampRect(drawn));
      expect((quad.carry! as QuadCarry).base, cornersOfStampRect(drawn));
      expect(
        quad.placedCorners!.skip(1),
        cornersOfStampRect(drawn).skip(1),
        reason: 'the corners no offset moved are the box\'s own',
      );
      expect((mesh.carry! as MeshCarry).base, drawn);
    });

    test('a box that changes no pixel carries nothing', () {
      expect(warp(box()).carry, isNull);
      expect(warp(box(), mode: TransformMode.perspective).carry, isNull);
      expect(warp(box(), mode: TransformMode.mesh).carry, isNull);
    });

    test('🚨it stops at the pasteboard wall — another cel\'s picture is not '
        'resampled past it either', () {
      for (final carry in [
        warp(box(scale: 2)).carry!,
        warp(quadBox(), mode: TransformMode.perspective).carry!,
        warp(meshBox(), mode: TransformMode.mesh).carry!,
      ]) {
        expect(
          carry.within,
          (left: 70.0, top: 0.0, right: 1000.0, bottom: 1000.0),
          reason: '${carry.runtimeType}',
        );
      }
    });

    test('the float through it is what the commit lands', () {
      final open = warp(box(scale: 2));
      final preview = FloatResamplePreview(BoxResamples(_Host()), () => open);
      addTearDown(preview.discard);

      final landed = preview.warped()!;
      final carried = open.carry!.through(float());

      expect(carried.center, landed.center);
      expect(carried.stamp!.rgba, landed.stamp!.rgba);
    });
  });

  group('the preview through the warp', () {
    late _Host host;
    late FloatResamplePreview preview;

    setUp(() {
      host = _Host();
      final open = warp(box(scale: 2));
      preview = FloatResamplePreview(BoxResamples(host), () => open);
      addTearDown(preview.discard);
    });

    testWidgets('a screen window reaching past the wall is cut at the wall', (
      tester,
    ) async {
      host.visible = (left: -500, top: -500, right: 500, bottom: 500);

      preview.schedule();
      await tester.pump();

      expect(
        debugLastResampledFloat!.stamp!.width,
        140 - 70,
        reason: 'the scaled rect is 60–140; nothing is resampled left of 70',
      );
    });

    testWidgets('the commit never lands the window the preview drew', (
      tester,
    ) async {
      host.visible = (left: 100, top: -500, right: 500, bottom: 500);
      preview.schedule();
      await tester.pump();
      expect(
        debugLastResampledFloat!.stamp!.width,
        140 - 100,
        reason: 'the premise: the preview drew a window of the rect',
      );

      expect(
        preview.warped()!.stamp!.width,
        140 - 70,
        reason: 'the commit resamples the whole rect up to the wall',
      );
    });
  });

  group('🚨a move is not uploaded '
      '(a-drag-in-an-open-box-resamples-a-move)', () {
    // One float, as a session holds it through every state of its box.
    final lifted = float();
    FloatWarp over(TransformBox box) => FloatWarp(
      box: box,
      float: lifted,
      options: TransformToolOptions.defaults,
      pasteboard: wall,
    );

    testWidgets('a box that only moves the float shows no resample of its '
        'own — the float\'s pixels draw it — and lands it moved', (
      tester,
    ) async {
      final now = over(box(tx: 40, ty: 30));
      final preview = FloatResamplePreview(BoxResamples(_Host()), () => now);
      addTearDown(preview.discard);

      preview.schedule();
      await tester.pump();

      expect(preview.shown, isNull);
      final landed = preview.warped()!;
      expect(landed.center, CanvasPoint(x: 140, y: 80));
      expect(landed.stamp, same(lifted.stamp), reason: 'its own picture');
    });

    testWidgets('a resample shown for a scale is let go once the box only '
        'moves again', (tester) async {
      var now = over(box(scale: 2));
      final preview = FloatResamplePreview(BoxResamples(_Host()), () => now);
      addTearDown(preview.discard);
      preview.schedule();
      await tester.pump();
      await shownOnceTold(tester, preview);
      expect(
        preview.shown,
        isNotNull,
        reason: '⛔premise: a scale shows its resample',
      );

      now = over(box(tx: 40, ty: 30));
      preview.schedule();
      await tester.pump();

      expect(preview.shown, isNull);
    });

    testWidgets('a scale still being laid as the box only moves again is '
        'never shown', (tester) async {
      var now = over(box(scale: 2));
      final host = _Host()..lays = _HeldLayings();
      final preview = FloatResamplePreview(BoxResamples(host), () => now);
      addTearDown(preview.discard);
      preview.schedule();
      await tester.pump();
      expect(host.lays!.asked, 1, reason: '⛔premise: the scale is laid');

      now = over(box(tx: 40, ty: 30));
      preview.schedule();
      await tester.pump();
      expect(preview.caughtUp, isTrue, reason: 'a move waits for nothing');
      host.lays!.answer(0);
      await tester.pump();

      expect(preview.shown, isNull);
    });

    testWidgets('🚨the resample shown holds itself as tiles where it lands '
        '— what the engine lays (flip lane ⓐ-2)', (tester) async {
      final now = over(box(scale: 2));
      final preview = FloatResamplePreview(BoxResamples(_Host()), () => now);
      addTearDown(preview.discard);
      preview.schedule();
      await tester.pump();
      await shownOnceTold(tester, preview);

      final FloatResampleShown(:dab, :landing, :tiles) = preview.shown!;
      final stamp = dab.stamp!;
      expect(landing, stamp.landingRect(dab.center));
      expect(
        bitmapSurfaceRegionPixels(
          BitmapSurface(
            canvasSize: const CanvasSize(width: 1000, height: 1000),
            tiles: tiles,
          ),
          landing,
        ),
        stamp.rgba,
      );
    });

    testWidgets('a resample asked for as the box ends is never shown — '
        'letting go takes the ask with it', (tester) async {
      final now = over(box(scale: 2));
      final preview = FloatResamplePreview(BoxResamples(_Host()), () => now);
      addTearDown(preview.discard);
      preview.schedule();

      preview.discard();
      await tester.pump();

      expect(preview.shown, isNull);
    });

    testWidgets('a resample being laid as the box ends is never shown', (
      tester,
    ) async {
      final host = _Host()..lays = _HeldLayings();
      final preview = FloatResamplePreview(
        BoxResamples(host),
        () => over(box(scale: 2)),
      );
      addTearDown(preview.discard);
      preview.schedule();
      await tester.pump();
      expect(host.lays!.asked, 1, reason: '⛔premise: it is being laid');

      preview.discard();
      host.lays!.answer(0);
      await tester.pump();

      expect(preview.shown, isNull);
      expect(preview.caughtUp, isTrue);
    });
  });

  // 🧭관제 2026-11-11 18:47 (a-float-premultiplies-in-the-c-each-step):
  // 「플로트를 엔진에 놓아 … Flutter 표시용 디코드 자체를 없애는 쪽」 — and
  // one resample a frame, the last the hand asked for, where one upload at
  // a time had paced it — and one on its way at a time, the GPU's pace
  // (H108, 2026-11-30: `LaidWhole`).
  group('what an open box shows, a frame at a time', () {
    FloatWarp scaled(double by) => FloatWarp(
      box: box(scale: by),
      float: float(),
      options: TransformToolOptions.defaults,
      pasteboard: wall,
    );

    testWidgets('every ask before the frame ends waits for it, and the last '
        'is what runs', (tester) async {
      var now = scaled(2);
      final preview = FloatResamplePreview(BoxResamples(_Host()), () => now);
      addTearDown(preview.discard);
      debugLastResampledFloat = null;

      preview.schedule();
      now = scaled(3);
      preview.schedule();

      expect(debugLastResampledFloat, isNull, reason: 'nothing ran yet');
      expect(preview.caughtUp, isFalse);
      await tester.pump();

      expect(
        debugLastResampledFloat!.stamp!.height,
        20 * 3,
        reason: 'the box as it is when the frame ends — the wall cuts its '
            'width, not its height',
      );
      await shownOnceTold(tester, preview);
      expect(preview.shown!.dab, same(debugLastResampledFloat));
    });

    // 🗣️H84 (유저 2026-11-25 「회전하면 사각ui조차도 프레임 떨어져서 느림 …
    // 싹다통일」): the resample is laid for the screen as the float's own
    // surface is, and nothing of it comes back here.
    testWidgets('🚨a step of a scaled box reads nothing of its resample '
        'back — its tiles are laid on the engine', (tester) async {
      final preview = FloatResamplePreview(
        BoxResamples(_Host()),
        () => scaled(2),
      );
      addTearDown(preview.discard);
      final readBefore = EngineStampPictures.debugReadBack;
      preview.schedule();
      await tester.pump();
      await shownOnceTold(tester, preview);
      final shown = preview.shown!;

      expect(EngineStampPictures.debugReadBack, readBefore);
      expect(shown.tiles, isNotEmpty);
      expect(
        shown.tiles.values.every((tile) => !tile.hasItsBytesHere),
        isTrue,
        reason: 'the engine holds them',
      );
      // CONTROL: what does ask for the resample's bytes is counted.
      shown.dab.stamp!.rgba;
      expect(EngineStampPictures.debugReadBack, readBefore + 1);
    });

    // 🗣️H108 (유저 2026-11-30): 「변형중 소재 안왔을때 그냥 이동하면 하던거
    // 취소하도록? … 확실히 백그라운드에서 작동하게?」 — the one law
    // (`LaidWhole`). ↩️Each ask began a resample and its laying, and one the
    // box had moved past was let go of once told: the GPU made them all.
    testWidgets('🚨a resample asked for while one is being laid is not '
        'begun: the newest asked is, once that one is told — and the one '
        'before stays shown till then', (tester) async {
      var now = scaled(2);
      final host = _Host()..lays = _HeldLayings();
      final preview = FloatResamplePreview(BoxResamples(host), () => now);
      addTearDown(preview.discard);
      final layings = host.lays!;

      preview.schedule();
      await tester.pump();
      final first = layings.answer(0);
      await tester.pump();
      final firstShown = preview.shown!;
      expect(firstShown.tiles, same(first.tiles));

      now = scaled(3);
      preview.schedule();
      await tester.pump();
      expect(layings.asked, 2, reason: 'begun: none was on its way');
      for (final by in [4.0, 5.0]) {
        now = scaled(by);
        preview.schedule();
        await tester.pump();
      }
      expect(layings.asked, 2, reason: 'one is on its way');
      expect(preview.caughtUp, isFalse);
      expect(preview.shown, same(firstShown), reason: 'till one is told');

      final between = layings.answer(1);
      await tester.pump();
      expect(
        preview.shown!.tiles,
        same(between.tiles),
        reason: 'whole, and nearer the box than what stood',
      );
      await tester.pump();
      expect(layings.asked, 3, reason: 'the newest begun, and none between');
      expect(
        debugLastResampledFloat!.stamp!.height,
        20 * 5,
        reason: 'the box as it is now',
      );

      final newest = layings.answer(2);
      await tester.pump();
      expect(preview.shown!.tiles, same(newest.tiles));
      expect(preview.caughtUp, isTrue);
    });

    testWidgets('a laying the engine refuses leaves the one before shown, '
        'and the preview caught up', (tester) async {
      var now = scaled(2);
      final host = _Host()..lays = _HeldLayings();
      final preview = FloatResamplePreview(BoxResamples(host), () => now);
      addTearDown(preview.discard);
      final layings = host.lays!;
      preview.schedule();
      await tester.pump();
      final first = layings.answer(0);
      await tester.pump();

      now = scaled(3);
      preview.schedule();
      await tester.pump();
      layings.refuse(1);
      await tester.pump();

      expect(preview.shown!.tiles, same(first.tiles));
      expect(preview.caughtUp, isTrue, reason: 'nothing is on its way');

      preview.schedule();
      await tester.pump();
      expect(
        layings.asked,
        2,
        reason: 'not begun again till the box asks for something else',
      );
      now = scaled(4);
      preview.schedule();
      await tester.pump();
      expect(layings.asked, 3);
    });

    testWidgets('a resample whose tiles were not put after all is asked '
        'again', (tester) async {
      // One float, as a session holds it: the box's values ask for the
      // resample already made of it.
      final lifted = float();
      final host = _Host()..lays = _HeldLayings();
      final preview = FloatResamplePreview(
        BoxResamples(host),
        () => FloatWarp(
          box: box(scale: 2),
          float: lifted,
          options: TransformToolOptions.defaults,
          pasteboard: wall,
        ),
      );
      addTearDown(preview.discard);
      final layings = host.lays!;

      preview.schedule();
      await tester.pump();
      layings.answer(0);
      await tester.pump();
      expect(preview.shown, isNotNull);

      layings.unput(0);
      expect(preview.shown, isNull);
      expect(preview.caughtUp, isFalse);
      await tester.pump();
      expect(layings.asked, 2, reason: 'resampled and laid again');
    });

    testWidgets('🚨the resample shown is pictured for no one till a canvas '
        'draws it', (tester) async {
      final preview = FloatResamplePreview(
        BoxResamples(_Host()),
        () => scaled(2),
      );
      addTearDown(preview.discard);
      preview.schedule();
      await tester.pump();
      await shownOnceTold(tester, preview);
      final shown = preview.shown!;

      expect(shown.debugPictured, isFalse);
      // CONTROL: a canvas that draws pictures asks — and gets the dab's
      // pixels, where it lands: its alpha exactly, and its colour where
      // it is whole (a straight read of a premultiplied picture rounds a
      // part-clear one).
      final picture = shown.picture;
      expect(shown.debugPictured, isTrue);
      expect(
        (picture.width, picture.height),
        (shown.landing.width, shown.landing.height),
      );
      final read = (await tester.runAsync(() => straightRgbaOf(picture)))!;
      final rgba = shown.dab.stamp!.rgba;
      expect(read.length, rgba.length);
      for (var at = 0; at < rgba.length; at += 4) {
        final alpha = rgba[at + 3];
        expect(
          alpha == 255 ? read.sublist(at, at + 4) : read[at + 3],
          alpha == 255 ? rgba.sublist(at, at + 4) : alpha,
          reason: 'pixel ${at ~/ 4}',
        );
      }
    });

    testWidgets('a picture made is let go once its resample is shown no '
        'more — another taking its place, or the box ending', (tester) async {
      var now = scaled(2);
      final preview = FloatResamplePreview(BoxResamples(_Host()), () => now);
      addTearDown(preview.discard);
      Future<ui.Image> pictured() async {
        preview.schedule();
        await tester.pump();
        await shownOnceTold(tester, preview);
        return preview.shown!.picture;
      }

      Future<void> pastTheFramesThatMayDrawIt() async {
        for (var frame = 0; frame < 4; frame += 1) {
          await tester.pump();
        }
      }

      final replaced = await pictured();
      now = scaled(3);
      final ended = await pictured();
      expect(replaced.debugDisposed, isFalse, reason: '⛔CONTROL: not yet');
      await pastTheFramesThatMayDrawIt();
      expect(replaced.debugDisposed, isTrue, reason: 'another took its place');

      preview.discard();
      expect(ended.debugDisposed, isFalse, reason: '⛔CONTROL: not yet');
      await pastTheFramesThatMayDrawIt();
      expect(ended.debugDisposed, isTrue, reason: 'the box ended');
    });
  });

  // 🗣️관제 2026-11-30 (H108): 「플로트 여럿의 리샘플을 한 번에」 — the
  // screen composited once a round, not once a float.
  /// H108 (2026-12-01): a box opened on nothing selected frames every
  /// row's ink, and each row's float is that whole box — an eye resampled
  /// as a picture the size of the screen. What the ink of a float is
  /// (`_Float.ink`), the float's warp narrows its resample to.
  group('🚨a float is resampled where its ink lands', () {
    // A 200×120 picture standing at (0, -10)–(200, 110), inked in one 8×8
    // block: (10, -6)–(18, 2) on the canvas.
    final sparse = BrushDab(
      center: CanvasPoint(x: 100, y: 50),
      color: 0xFF000000,
      size: 1,
      opacity: 1,
      flow: 1,
      hardness: 1,
      tipShape: BrushTipShape.square,
      pressure: 1,
      sequence: 0,
      stamp: BrushStampImage(
        id: 'sparse',
        width: 200,
        height: 120,
        rgba: Uint8List.fromList([
          for (var y = 0; y < 120; y += 1)
            for (var x = 0; x < 200; x += 1)
              ...(x >= 10 && x < 18 && y >= 4 && y < 12
                  ? [x * 9, y * 13, 90, 255]
                  : [0, 0, 0, 0]),
        ]),
      ),
    );
    const ink = (left: 10.0, top: -6.0, width: 8.0, height: 8.0);
    final open = DirtyRegion(
      left: -500,
      top: -500,
      rightExclusive: 1000,
      bottomExclusive: 1000,
    );
    FloatWarp turned({StampRect? ink}) => FloatWarp(
      box: TransformBox(
        affine: SelectionAffine(
          pivot: CanvasPoint(x: 100, y: 50),
          sx: 1.3,
          sy: 1.3,
          rotationDegrees: 25,
        ),
        baseWidth: 200,
        baseHeight: 120,
      ),
      float: sparse,
      ink: ink,
      options: TransformToolOptions.defaults,
      pasteboard: open,
    );
    FloatResamplePreview previewOf(FloatWarp Function() warp) {
      final preview = FloatResamplePreview(BoxResamples(_Host()), warp);
      addTearDown(preview.discard);
      return preview;
    }

    test('what the commit lands is the window where the ink lands — the '
        'whole\'s bytes, and the whole holds nothing past it', () {
      final whole = previewOf(turned).warped()!;
      final narrowed = previewOf(() => turned(ink: ink)).warped()!;

      final (:within, :differing, :pastIt) = windowOfTheWhole(
        whole,
        narrowed,
      );
      expect(within, isTrue);
      expect(differing, 0);
      expect(pastIt, 0);
      expect(
        narrowed.stamp!.width * 4,
        lessThan(whole.stamp!.width),
        reason: 'an 8 px block grown by the reach, not the 200 px picture',
      );
    });

    testWidgets('the resample shown is the one the commit lands', (
      tester,
    ) async {
      final preview = previewOf(() => turned(ink: ink));
      preview.schedule();
      await tester.pump();
      await shownOnceTold(tester, preview);

      expect(preview.warped(), same(preview.shown!.dab));
    });
  });

  group('🚨the floats under one box are laid as one round', () {
    ({
      FloatResamplePreview first,
      FloatResamplePreview second,
      _HeldLayings layings,
      _Host host,
    })
    twoUnderOneBox(double Function() byFirst, [double Function()? bySecond]) {
      final host = _Host()..lays = _HeldLayings();
      final resamples = BoxResamples(host);
      FloatResamplePreview under(double Function() by) {
        final lifted = float();
        return FloatResamplePreview(
          resamples,
          () => FloatWarp(
            box: box(scale: by()),
            float: lifted,
            options: TransformToolOptions.defaults,
            pasteboard: wall,
          ),
        );
      }

      final first = under(byFirst);
      final second = under(bySecond ?? byFirst);
      addTearDown(first.discard);
      addTearDown(second.discard);
      return (first: first, second: second, layings: host.lays!, host: host);
    }

    testWidgets('both are begun in one round, and neither is shown till '
        'both are told — then both, in one ask of the screen', (tester) async {
      final (:first, :second, :layings, :host) = twoUnderOneBox(() => 2);

      first.schedule();
      second.schedule();
      await pumpTheRound(tester);
      expect(layings.asked, 2, reason: 'one resample a float');
      expect(host.aheadAsked, 1, reason: 'one selection a round');

      layings.answer(1);
      await tester.pump();
      expect(first.shown, isNull, reason: 'the round is not whole');
      expect(second.shown, isNull, reason: 'told, but not whole with it');
      expect(host.changed, 0);
      expect(first.caughtUp, isFalse);

      layings.answer(0);
      await tester.pump();
      expect(first.shown, isNotNull);
      expect(second.shown, isNotNull);
      expect(host.changed, 1, reason: 'both, at once');
      expect(first.caughtUp && second.caughtUp, isTrue);
    });

    testWidgets('a round asked for while one is on its way begins for '
        'neither float till that one is told — then the newest, for '
        'both', (tester) async {
      var by = 2.0;
      final (:first, :second, :layings, host: _) = twoUnderOneBox(() => by);
      first.schedule();
      await pumpTheRound(tester);
      expect(layings.asked, 2);

      by = 3;
      second.schedule();
      await pumpTheRound(tester);
      by = 4;
      first.schedule();
      await pumpTheRound(tester);
      expect(layings.asked, 2, reason: 'a round is on its way');

      layings
        ..answer(0)
        ..answer(1);
      await tester.pump();
      final shownFirst = first.shown!;
      await pumpTheRound(tester);
      expect(layings.asked, 4, reason: 'the newest round, and none between');
      expect(first.shown, same(shownFirst), reason: 'till that one is told');
      expect(
        debugLastResampledFloat!.stamp!.height,
        20 * 4,
        reason: 'the box as it is now',
      );
    });

    testWidgets('a float whose resample the engine refuses leaves the round '
        'before shown for both', (tester) async {
      var by = 2.0;
      final (:first, :second, :layings, host: _) = twoUnderOneBox(() => by);
      first.schedule();
      await pumpTheRound(tester);
      layings
        ..answer(0)
        ..answer(1);
      await tester.pump();
      final before = (first.shown!, second.shown!);

      by = 3;
      first.schedule();
      await pumpTheRound(tester);
      layings
        ..answer(2)
        ..refuse(3);
      await tester.pump();
      expect((first.shown, second.shown), (before.$1, before.$2));
      expect(first.caughtUp, isTrue, reason: 'nothing is on its way');
    });

    testWidgets('a float the box stops resampling while a round is on its '
        'way has the other begun again — what that round began of it is '
        'never shown', (tester) async {
      var byFirst = 2.0;
      final (:first, :second, :layings, host: _) = twoUnderOneBox(
        () => byFirst,
        () => 2,
      );
      first.schedule();
      await pumpTheRound(tester);
      expect(layings.asked, 2);

      byFirst = 1;
      first.schedule();
      await pumpTheRound(tester);
      expect(
        layings.asked,
        3,
        reason: 'the second, though nothing it asks changed',
      );

      layings
        ..answer(0)
        ..answer(1);
      await tester.pump();
      expect(second.shown, isNull, reason: 'the round let go of');
      layings.answer(2);
      await tester.pump();
      expect(second.shown, isNotNull);
      expect(first.shown, isNull, reason: 'its own pixels show it');
      expect(second.caughtUp, isTrue);
    });

    // 🗣️H108 (관제 2026-12-01 13:35, a-big-transform-freezes-and-the-canvas-
    // stops-following — 「원인은 찾는 대로 고친다」): a round's floats are a
    // walk on the UI isolate, and take the screen's turns as every such walk
    // does (`theScreensTurn`). 🔬All 56 begun in one turn stopped the UI
    // isolate 15–47 ms, 3–7 times a box turned (S5_BA cut 352, Surface).
    testWidgets('🚨its floats are begun a float a turn — the first in the '
        'frame that asks the round, the screen\'s turn between two', (
      tester,
    ) async {
      final (:first, second: _, :layings, :host) = twoUnderOneBox(() => 2);
      first.schedule();
      await tester.pump();
      expect(layings.asked, 1, reason: 'the first, in the frame that asks it');
      expect(host.aheadAsked, 1, reason: 'its selection, as it is asked');

      await tester.binding.delayed(Duration.zero);
      expect(layings.asked, 2, reason: 'the second, a turn on');
    });

    testWidgets('🚨a round is of the box it was asked of, every float in it '
        '— however the box moves while they are begun', (tester) async {
      var by = 2.0;
      final (:first, :second, :layings, host: _) = twoUnderOneBox(() => by);
      first.schedule();
      await tester.pump();
      by = 3;
      await tester.binding.delayed(Duration.zero);
      expect(layings.asked, 2, reason: '⛔premise: both begun');

      layings
        ..answer(0)
        ..answer(1);
      await tester.pump();
      expect(
        [first.shown!.dab.stamp!.height, second.shown!.dab.stamp!.height],
        [20 * 2, 20 * 2],
        reason: 'one box a round — shown at once, two would be two boxes',
      );
    });

    testWidgets('a round given up between two floats begins none past it — '
        'the newest is begun in its place', (tester) async {
      final (:first, second: _, :layings, host: _) = twoUnderOneBox(() => 2);
      first.schedule();
      await tester.pump();
      layings.unput(0);
      await tester.binding.delayed(Duration.zero);
      expect(layings.asked, 1, reason: 'none of the round given up');

      await pumpTheRound(tester);
      expect(layings.asked, 3, reason: 'the newest, both its floats');
    });

    testWidgets('a box gone between two floats leaves no turn behind, and a '
        'refusal of what its round began is no one\'s error', (tester) async {
      final (:first, second: _, :layings, host: _) = twoUnderOneBox(() => 2);
      first.schedule();
      await tester.pump();
      expect(layings.asked, 1, reason: '⛔premise: the first begun');

      first.discard();
      layings.refuse(0);
      await tester.pump();
      expect(layings.asked, 1);
      // No time let pass: a turn left behind fails the test as pending, and
      // a refusal unheard as thrown.
    });
  });
}

/// The frame a [FloatResamplePreview.schedule] waits on, and the screen's
/// turns between the floats of the round it asks for (`theScreensTurn`).
Future<void> pumpTheRound(WidgetTester tester) async {
  await tester.pump();
  await tester.binding.delayed(Duration.zero);
}

/// Lends both clocks till [preview] shows what its box asks for now: the
/// engine tells the laying on the real one.
Future<void> shownOnceTold(
  WidgetTester tester,
  FloatResamplePreview preview,
) async {
  expect(
    await settleAsync(tester, () => preview.caughtUp),
    isTrue,
    reason: 'the engine tells what it laid',
  );
}

class _Host implements FloatWarpHost {
  SelectionVisibleRect? visible;

  /// Layings the test answers itself; null: the layer's own, on the engine.
  _HeldLayings? lays;

  @override
  SelectionVisibleRect? previewVisibleRect() => visible;

  /// How many times the screen was asked to show what changed.
  int changed = 0;

  /// How many selections were asked ahead — one a round.
  int aheadAsked = 0;

  @override
  void previewChanged() => changed += 1;

  @override
  Future<BitmapSurface> laidOnceTold(
    BrushDab resampled, {
    required void Function() unput,
  }) =>
      lays?.ask(unput) ??
      floatSurfaceOnceTold(
        resampled,
        const PasteboardWall(
          CanvasSize(width: 1000, height: 1000),
          PasteboardReach.none,
        ),
        unput: unput,
      );

  @override
  SelectionAskedAhead? selectionAskedAhead() {
    aheadAsked += 1;
    return null;
  }
}

/// Layings asked of a host, answered — or said not put — when and in the
/// order the test says.
class _HeldLayings {
  final _asked = <({Completer<BitmapSurface> told, void Function() unput})>[];

  int get asked => _asked.length;

  Future<BitmapSurface> ask(void Function() unput) {
    final told = Completer<BitmapSurface>();
    _asked.add((told: told, unput: unput));
    return told.future;
  }

  /// The [at]th laying told: a surface of its own.
  BitmapSurface answer(int at) {
    final laid = BitmapSurface(
      canvasSize: const CanvasSize(width: 1000, height: 1000),
    );
    _asked[at].told.complete(laid);
    return laid;
  }

  /// The [at]th laying refused, as an engine refuses one.
  void refuse(int at) =>
      _asked[at].told.completeError(GpuRefused('refused for the test'));

  /// The [at]th laying's tiles said not put after all.
  void unput(int at) => _asked[at].unput();
}
