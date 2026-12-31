import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_flow_by_spacing.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_paper_levels.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_tip_falloff.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_dab_share.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';

import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';

import '../../helpers/a_swatch_baked.dart';

/// 유저 2026-10-31, board imported-water-blend-lays-almost-nothing Q3
/// 「파일 값을 따른다」: a brush that came in storing
/// `BrushAdjustFlowByInterval` 0 lays each stamp whole however close they
/// lie. These hold it where the pen and the swatch lay dabs — the model
/// carrying the value is `brush_settings_test`'s and the file's is
/// `sut_decoder_test`'s. And so for a brush that keeps its darkest dab
/// (`BrushBlendPatternByDarken`), whose stroke is as high as one of them.
void main() {
  const canvasSize = CanvasSize(width: 256, height: 128);
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('layer'),
    pictureId: PictureId.first(FrameId('frame')),
  );

  /// Closer than a stamp per tenth of its size at every step, so a share
  /// is there to lay.
  BrushSettings brush({
    BrushFlowBySpacing flowBy = BrushFlowBySpacing.evened,
    bool keepsDarkest = false,
  }) => BrushSettings(
    size: 40,
    spacing: 0.02,
    flow: 0.5,
    flowBySpacing: flowBy,
    keepsDarkestDab: keepsDarkest,
  );

  setUp(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });
  tearDown(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  /// One pen line through the real canvas.
  Future<List<BrushDab>> dabsOf(
    WidgetTester tester,
    BrushSettings settings,
  ) async {
    final state = BrushToolState.fromBrushSettings(settings);
    final commits = <BrushStrokeCommitData>[];
    final store = BrushFrameEditSessionStore(canvasSize: canvasSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 256,
              height: 128,
              child: InteractiveBrushEditCanvasView(
                key: const ValueKey<String>('ink'),
                celNow: () =>
                    store.getOrCreate(key).canvasState.currentSurface,
                layerId: const LayerId('layer'),
                pictureId: const PictureId.first(FrameId('frame')),
                inputSettings: state.toInputSettings,
                onSourceStrokeCommitted: commits.add,
              ),
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byKey(const ValueKey<String>('ink')));
    Offset at(double t) => origin + Offset(24 + 208 * t, 64);
    const steps = 24;
    for (var i = 0; i <= steps; i += 1) {
      final position = at(i / steps);
      tester.binding.handlePointerEvent(
        i == 0
            ? PointerDownEvent(
                pointer: 1,
                kind: PointerDeviceKind.stylus,
                position: position,
                pressure: 1,
                pressureMin: 0,
                pressureMax: 1,
              )
            : PointerMoveEvent(
                pointer: 1,
                kind: PointerDeviceKind.stylus,
                position: position,
                pressure: 1,
                pressureMin: 0,
                pressureMax: 1,
              ),
      );
      await tester.pump();
    }
    tester.binding.handlePointerEvent(
      PointerUpEvent(
        pointer: 1,
        kind: PointerDeviceKind.stylus,
        position: at(1),
        pressure: 0,
        pressureMin: 0,
        pressureMax: 1,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(commits, hasLength(1));
    return commits.single.sourceDabs;
  }

  testWidgets('every dab a pen lays with such a brush lays whole', (
    tester,
  ) async {
    final dabs = await dabsOf(
      tester,
      brush(flowBy: BrushFlowBySpacing.whole),
    );

    expect(dabs.length, greaterThan(20));
    expect(dabs.map(stampShareOf), everyElement(1.0));
    expect(dabs.map((dab) => dab.flow), everyElement(0.5));
  });

  // Card an-imported-brushs-stamp-share-is-not-clip-studios.
  testWidgets('every dab a pen lays with one whose flow its spacing scales '
      'lays so much of it, the first too', (tester) async {
    final dabs = await dabsOf(
      tester,
      brush(flowBy: BrushFlowBySpacing.scaled),
    );

    expect(dabs.length, greaterThan(20));
    expect(dabs.map(stampShareOf), everyElement(1.0));
    // Three times 2% of a half.
    expect(dabs.map((dab) => dab.flow), everyElement(closeTo(0.03, 1e-9)));

    // And for the gap they are held to at its size: 2 px of its 40.
    final held = await dabsOf(
      tester,
      brush(flowBy: BrushFlowBySpacing.scaled).copyWith(leastGap: 2),
    );
    expect(held.map((dab) => dab.flow), everyElement(closeTo(0.075, 1e-9)));
  });

  testWidgets('every other brush goes on laying its share', (tester) async {
    final dabs = await dabsOf(tester, brush());

    expect(
      dabs.skip(1).map(stampShareOf),
      everyElement(lessThan(1.0)),
      reason: 'the first dab opens the stroke and lays whole',
    );
  });

  testWidgets('a pen\'s dabs of a brush that keeps its darkest say so, and '
      'lay no share', (tester) async {
    final dabs = await dabsOf(tester, brush(keepsDarkest: true));

    expect(dabs.map((dab) => dab.keepsDarkest), everyElement(isTrue));
    expect(dabs.map(stampShareOf), everyElement(1.0));
  });

  testWidgets('a pen\'s dabs take all of a paper its brush spread by its '
      'density, and so does its swatch', (tester) async {
    BrushSettings papered(BrushPaperLevels levels) => brush().copyWith(
      textureMaskSource: BrushTipMask(
        id: 'paper',
        size: 2,
        alpha: Uint8List.fromList(const [120, 136, 136, 120]),
      ),
      textureDensity: 0.2,
      textureLevels: levels,
    );
    for (final (levels, taken) in [
      (BrushPaperLevels.shifted, 0.2),
      (BrushPaperLevels.stressed, 1.0),
    ]) {
      final dabs = await dabsOf(tester, papered(levels));
      expect(dabs.map((dab) => dab.textureDensity), everyElement(taken));
    }
    await tester.runAsync(() async {
      // Half of what the brush lays is the paper's, where all of it is taken.
      double ink(List<double> swatch) =>
          swatch.fold(0, (sum, value) => sum + value);
      Future<double> of(BrushPaperLevels levels) async => ink([
        for (final value in await swatchAlpha(papered(levels), 96, 32))
          value.toDouble(),
      ]);
      expect(
        await of(BrushPaperLevels.stressed),
        lessThan(await of(BrushPaperLevels.shifted) * 0.95),
      );
    });
  });

  testWidgets('a pen\'s dabs say that their stroke takes its paper once, and '
      'so do its swatch\'s', (tester) async {
    BrushSettings papered({required bool once}) => brush().copyWith(
      textureMaskSource: BrushTipMask(
        id: 'paper',
        size: 2,
        alpha: Uint8List.fromList(const [255, 128, 128, 0]),
      ),
      textureOnStroke: once,
    );
    for (final once in [true, false]) {
      final dabs = await dabsOf(tester, papered(once: once));
      expect(dabs.map((dab) => dab.textureOnStroke), everyElement(once));
    }
    await tester.runAsync(() async {
      final once = await swatchAlpha(papered(once: true), 96, 32);
      expect(once, isNot(await swatchAlpha(papered(once: false), 96, 32)));
    });
  });

  testWidgets('a pen\'s dabs soften as their brush says, and so does its '
      'swatch', (tester) async {
    BrushSettings softly(BrushTipFalloff falloff) =>
        brush().copyWith(hardness: 0, falloff: falloff);
    for (final falloff in BrushTipFalloff.values) {
      final dabs = await dabsOf(tester, softly(falloff));
      expect(dabs.map((dab) => dab.falloff), everyElement(falloff));
    }
    await tester.runAsync(() async {
      final swatches = [
        for (final falloff in BrushTipFalloff.values)
          await swatchAlpha(softly(falloff), 96, 32),
      ];
      expect(swatches.first, isNot(swatches.last));
    });
  });

  test('its swatch stands as high as one dab, and no higher', () async {
    Future<int> highest(BrushSettings settings) async =>
        (await swatchAlpha(settings, 96, 32)).reduce(math.max);

    // A flow of a half, a level of rounding either way.
    expect(await highest(brush(keepsDarkest: true)), inInclusiveRange(126, 129));
    expect(await highest(brush()), greaterThan(160), reason: 'it piles');
  });

  test('its swatch lays what the canvas lays', () async {
    Future<double> ink(BrushSettings settings) async => (await swatchAlpha(
      settings,
      96,
      32,
    )).fold<double>(0, (sum, value) => sum + value);

    // The least flow a swatch shows is the brush's, thinned as its flow is:
    // three hundredths a stamp here, not the five of a hundred of a whole.
    final thinnest = brush(flowBy: BrushFlowBySpacing.whole).shape;
    expect(
      await ink(brush(flowBy: BrushFlowBySpacing.scaled)),
      lessThan(
        await ink(
              BrushSettings.fromShape(thinnest.copyWith(flow: 0.05)),
            ) *
            0.8,
      ),
    );

    final evened = await ink(brush());
    expect(
      await ink(brush(flowBy: BrushFlowBySpacing.whole)),
      greaterThan(evened * 1.02),
    );
    // Stamps of 0.03 each where a whole tenth of the size lays 0.5.
    expect(
      await ink(brush(flowBy: BrushFlowBySpacing.scaled)),
      lessThan(evened * 0.98),
    );
  });
}
