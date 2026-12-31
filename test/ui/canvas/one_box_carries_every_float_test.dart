import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/stamp_carry.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart';
import 'package:anicel/src/ui/canvas/float_warp.dart'
    show debugLastResampledFloat;
import 'package:anicel/src/ui/canvas/selection_float_overlay.dart';

import '../../helpers/ants_march_here.dart';
import '../../helpers/ants_told_here.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/wait_window.dart' show windowBehind;
import '../../helpers/window_of_the_whole.dart';

/// I-37 — ONE BOX CARRIES EVERY FLOAT.
///
/// 유저 2026-10-02: 「폴더 전체를 하나로 들도록」. A folder's lift floats one
/// picture per row it holds, and the box over them is ONE box: its pivot is
/// the middle of all of them, every float goes through the same mapping of
/// the canvas, each shows in its own row's slot, and the confirm hands every
/// one of them back. A cel's lift is the same code with one float — the
/// rest of the selection suite is that case.
void main() {
  const canvasSize = CanvasSize(width: 400, height: 300);

  /// A [width]×[height] opaque picture standing at [center].
  BrushDab stampAt(CanvasPoint center, int width, int height, String id) =>
      BrushDab(
        center: center,
        color: 0xFF000000,
        size: 1,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.square,
        pressure: 1,
        sequence: 0,
        stamp: BrushStampImage(
          id: id,
          width: width,
          height: height,
          rgba: Uint8List.fromList([
            for (var i = 0; i < width * height; i += 1) ...[40, 90, 200, 255],
          ]),
        ),
      );

  // Two rows' pictures: A over (40..80, 40..60), B over (200..240,
  // 100..140). What they hold together is (40..240, 40..140), whose middle
  // is (140, 90) — the one box's pivot.
  final a = stampAt(CanvasPoint(x: 60, y: 50), 40, 20, 'a');
  final b = stampAt(CanvasPoint(x: 220, y: 120), 40, 40, 'b');

  Future<
    ({
      CanvasSelectionCommands commands,
      SelectionFloatOverlay slotA,
      SelectionFloatOverlay slotB,
      List<List<BrushDab>> confirmed,
      List<StampCarry?> carries,
      List<int> reverted,
      List<CanvasSelectionRegion> antsAsked,
      Future<void> Function() walkOntoAnEmptyCel,
    })
  >
  pumpLayer(
    WidgetTester tester, {
    TransformMode mode = TransformMode.normal,
    BrushDab? first,
    BitmapSurface Function(BrushDab dab)? laidOf,
  }) async {
    final firstDab = first ?? a;
    final commands = CanvasSelectionCommands();
    // ⚠️Disposed only after the layer is gone: an unmount lands what floats
    // and takes back what it showed, into these.
    final slotA = SelectionFloatOverlay(null);
    final slotB = SelectionFloatOverlay(null);
    addTearDown(() {
      slotA.dispose();
      slotB.dispose();
    });
    final confirmed = <List<BrushDab>>[];
    final carries = <StampCarry?>[];
    final reverted = <int>[];
    final antsAsked = <CanvasSelectionRegion>[];
    final antsTold = antsToldHere(asked: antsAsked.add);
    // The cel the layer stands on: one whose rows hold A and B, then — once
    // walked — one with nothing under the outline.
    var frame = 'frame';
    Widget layer() {
      return MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: CanvasSelectionLayer(
                tool: CanvasSelectionTool.move,
                viewport: CanvasViewport(),
                pasteboard: canvasSize.pasteboardAt(PasteboardReach.whole),
                frameToken: frame,
                selectionCommands: commands,
                transformOptions: TransformToolOptions(mode: mode),
                contentBoundsProvider: () => (
                  left: 40,
                  top: 40,
                  rightExclusive: 240,
                  bottomExclusive: 140,
                ),
                onLiftRequested: (region) => frame != 'frame'
                    ? null
                    : (
                        liftToken: 7,
                        floats: [
                          (
                            stampDab: firstDab,
                            showsOn: slotA,
                            landsOn: null,
                            surface: laidOf?.call(firstDab),
                          ),
                          (
                            stampDab: b,
                            showsOn: slotB,
                            landsOn: null,
                            surface: laidOf?.call(b),
                          ),
                        ],
                      ),
                onLiftConfirmed: (token, stamps, carry) {
                  confirmed.add(stamps);
                  carries.add(carry);
                },
                onLiftReverted: reverted.add,
                antsTold: antsTold,
                march: antsMarchHere(),
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(layer());
    await tester.pump();
    return (
      commands: commands,
      slotA: slotA,
      slotB: slotB,
      confirmed: confirmed,
      carries: carries,
      reverted: reverted,
      antsAsked: antsAsked,
      walkOntoAnEmptyCel: () async {
        frame = 'empty';
        await tester.pumpWidget(layer());
        await tester.pump();
        await tester.pump();
      },
    );
  }

  testWidgets('every float shows in its OWN slot, moved by the one box', (
    tester,
  ) async {
    final env = await pumpLayer(tester);
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(tx: 10, ty: 5));
    await tester.pump();

    ({int left, int top, int right, int bottom})? shown(
      SelectionFloatOverlay slot,
    ) {
      final float = slot.value;
      final ink = float?.surface == null
          ? null
          : bitmapSurfaceContentBounds(float!.surface!.surface);
      if (ink == null) {
        return null;
      }
      final dx = float!.surfaceOffset.x.round();
      final dy = float.surfaceOffset.y.round();
      return (
        left: ink.left + dx,
        top: ink.top + dy,
        right: ink.rightExclusive + dx,
        bottom: ink.bottomExclusive + dy,
      );
    }

    expect(
      shown(env.slotA),
      (left: 50, top: 45, right: 90, bottom: 65),
      reason: 'A is A\'s picture, carried by the box — not a merge of both',
    );
    expect(
      shown(env.slotB),
      (left: 210, top: 105, right: 250, bottom: 145),
    );
    expect(
      find.byKey(const ValueKey<String>('transform-resample-preview')),
      findsNothing,
      reason: 'a float with a slot is drawn there, not over every row here',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scale resamples EVERY float for the screen — each slot shows '
      'its own picture through the box, where it will land', (tester) async {
    final env = await pumpLayer(tester);
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(sx: 2, sy: 2));
    await tester.pump();
    // The resamples run once the frame has ended: let them land.
    await settleAsync(
      tester,
      () =>
          env.slotA.value?.resampled != null &&
          env.slotB.value?.resampled != null,
      beat: const Duration(milliseconds: 10),
    );

    final shownA = env.slotA.value;
    final shownB = env.slotB.value;
    expect(shownA?.resampled, isNotNull, reason: 'A shows its resample');
    expect(
      shownB?.resampled,
      isNotNull,
      reason: 'B shows its resample — not its untransformed self under a '
          'scaled box',
    );
    // ×2 about (140, 90): A lands over (-60..20, -10..30), B over
    // (260..340, 110..190) — what the confirm writes (the pin below).
    expect(
      (shownA!.resampled!.landing.left, shownA.resampled!.landing.top),
      (-60, -10),
    );
    expect(
      (shownB!.resampled!.landing.left, shownB.resampled!.landing.top),
      (260, 110),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scale lays EVERY float in ONE round — the box\'s shape '
      'asked of the ants once for all of them', (tester) async {
    final env = await pumpLayer(tester);
    // A selection over both — the box's shape is what the ants go round.
    env.commands.applyRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 40, top: 40, right: 240, bottom: 140),
      ),
    );
    await tester.pump();
    env.commands.beginTransform();
    await tester.pump();
    final before = env.antsAsked.length;
    env.commands.editTransformValues((now) => now.copyWith(sx: 2, sy: 2));
    await tester.pump();
    await settleAsync(
      tester,
      () =>
          env.slotA.value?.resampled != null &&
          env.slotB.value?.resampled != null,
      beat: const Duration(milliseconds: 10),
    );

    // 🗣️관제 2026-11-30 (H108): 「플로트 여럿의 리샘플을 한 번에」. A round a
    // float asked it once each, and put the screen together once each.
    expect(
      env.antsAsked.length - before,
      1,
      reason: 'one round for the box, not one a float',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scale goes about the middle of ALL of them, and the confirm '
      'hands every float back', (tester) async {
    final env = await pumpLayer(tester);
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(sx: 2, sy: 2));
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(env.confirmed, hasLength(1), reason: 'one confirm');
    final [landedA, landedB] = env.confirmed.single;
    // About (140, 90): A's middle (60, 50) goes to (-20, 10), B's (220,
    // 120) to (300, 150). Each about its own middle would not move them.
    expect(
      (landedA.center.x, landedA.center.y),
      (-20.0, 10.0),
      reason: 'A scaled about the one box\'s pivot',
    );
    expect((landedB.center.x, landedB.center.y), (300.0, 150.0));
    expect(
      (landedA.stamp!.width, landedA.stamp!.height),
      (80, 40),
      reason: 'A took the scale',
    );
    expect((landedB.stamp!.width, landedB.stamp!.height), (80, 80));
    expect(
      env.carries.single,
      isA<AffineCarry>(),
      reason: 'the range\'s other cels are carried the same way',
    );
    expect(
      (env.slotA.value, env.slotB.value),
      (null, null),
      reason: 'a landed session\'s floats leave their slots',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('🚨each float is resampled where ITS ink lands, and the '
      'confirm lands that — the ink read off the surface it was laid on '
      '(H108, 2026-12-01)', (tester) async {
    // A 120×80 picture over (40..160, 40..120), inked in one 8×8 block at
    // (50..58, 46..54): an eye in a float the size of the box.
    final eye = BrushDab(
      center: CanvasPoint(x: 100, y: 80),
      color: 0xFF000000,
      size: 1,
      opacity: 1,
      flow: 1,
      hardness: 1,
      tipShape: BrushTipShape.square,
      pressure: 1,
      sequence: 0,
      stamp: BrushStampImage(
        id: 'eye',
        width: 120,
        height: 80,
        rgba: Uint8List.fromList([
          for (var y = 0; y < 80; y += 1)
            for (var x = 0; x < 120; x += 1)
              ...(x >= 10 && x < 18 && y >= 6 && y < 14
                  ? [x * 9, y * 13, 90, 255]
                  : [0, 0, 0, 0]),
        ]),
      ),
    );
    final pasteboard = canvasSize.pasteboardAt(PasteboardReach.whole);
    final env = await pumpLayer(
      tester,
      first: eye,
      laidOf: (dab) {
        final laid = floatSurfaceOf(dab, pasteboard);
        rememberInkOf([laid]);
        return laid;
      },
    );
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(sx: 1.5, sy: 1.5));
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    final [landedEye, landedB] = env.confirmed.single;
    // The whole of it through the same scale about the box's middle.
    final whole = AffineCarry(
      SelectionAffine(pivot: CanvasPoint(x: 140, y: 90), sx: 1.5, sy: 1.5),
      mode: TransformToolOptions.defaults.resampleMode,
    ).through(eye);
    final (:within, :differing, :pastIt) = windowOfTheWhole(whole, landedEye);
    expect(within, isTrue);
    expect(differing, 0, reason: 'the whole\'s own bytes');
    expect(pastIt, 0, reason: 'nothing of it is left behind');
    expect(
      landedEye.stamp!.width * 2,
      lessThan(whole.stamp!.width),
      reason: 'the eye grown by the reach, not the 120 px picture',
    );
    expect(
      (landedB.stamp!.width, landedB.stamp!.height),
      (60, 60),
      reason: 'a float inked to its edges is resampled whole',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a corner pulled in 퍼스 bends every float through the ONE quad '
      '— the corner of all of them, and each lands as that quad carries it', (
    tester,
  ) async {
    final env = await pumpLayer(tester, mode: TransformMode.perspective);
    env.commands.beginTransform();
    await tester.pump();
    // The bottom-right corner of what A and B hold together — B's own
    // corner too, and nowhere near A's.
    final gesture = await tester.startGesture(
      const Offset(240, 140),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    await gesture.moveTo(const Offset(255, 160));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    final carry = env.carries.single;
    expect(carry, isA<QuadCarry>(), reason: '⛔premise: the corner made a quad');
    expect(
      (carry! as QuadCarry).base,
      cornersOfStampRect((left: 40, top: 40, width: 200, height: 100)),
      reason: 'the quad stands on the one box, framing what the floats hold',
    );
    final [landedA, landedB] = env.confirmed.single;
    for (final (landed, lifted) in [(landedA, a), (landedB, b)]) {
      final carried = carry.through(lifted);
      expect(
        (landed.center.x, landed.center.y),
        (carried.center.x, carried.center.y),
        reason: '${lifted.stamp!.id} lands where the one quad carries it',
      );
      expect(landed.stamp!.rgba, carried.stamp!.rgba);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a walk onto a cel with nothing to lift lets go of every float '
      '— its slot, and its resample with it', (tester) async {
    final env = await pumpLayer(tester);
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(sx: 2, sy: 2));
    await tester.pump();
    expect(
      debugLastResampledFloat,
      isNotNull,
      reason: '⛔premise: the scale resampled the floats',
    );

    await env.walkOntoAnEmptyCel();

    expect(
      env.commands.transformActive,
      isTrue,
      reason: 'the box walks with its numbers (유저 확정 2026-09-17)',
    );
    expect(env.reverted, [7], reason: 'the host hears the session go');
    expect((env.slotA.value, env.slotB.value), (null, null));
    expect(
      debugLastResampledFloat,
      isNull,
      reason: 'the resample went with its session — a GPU image the size '
          'of the selection, kept for nothing',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancelling the box that lifted them puts back all of them, '
      'and tells the host once', (tester) async {
    final env = await pumpLayer(tester);
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(tx: 30));
    await tester.pump();
    expect(env.slotA.value, isNotNull, reason: 'premise: A floats');

    env.commands.cancelTransform();
    await tester.pump();

    expect(env.reverted, [7]);
    expect(env.confirmed, isEmpty);
    expect((env.slotA.value, env.slotB.value), (null, null));
    await tester.pumpWidget(const SizedBox());
  });
}
