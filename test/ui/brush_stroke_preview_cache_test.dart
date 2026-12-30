import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_order.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/brush_stroke_landing.dart';
import 'package:anicel/src/ui/brush/brush_stroke_preview.dart';
import 'package:anicel/src/ui/brush/brush_stroke_preview_cache.dart';

import '../helpers/a_swatch_baked.dart';
import '../helpers/census_where_textures_are_ram.dart';
import '../helpers/poll_until.dart';

/// UI-R18 R18-B: the stroke-preview raster moved into an app-wide LRU
/// image cache, baked on the engine — a preset bakes ONCE per
/// (settings, size), and rows draw the cached image thereafter.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the sample bake is deterministic and non-empty', () async {
    final settings = BrushSettings(
      sizePressureCurve: BrushPressureCurve.identity(),
      opacityPressureCurve: BrushPressureCurve.identity(),
    );
    final first = await swatchAlpha(settings, 96, 24);
    final second = await swatchAlpha(settings, 96, 24);
    expect(first, equals(second));
    expect(first.any((value) => value > 0), isTrue);
  });

  test('a swatch shows a second tip through the view, as the canvas does',
      () async {
    // A sparse grain at density 1 cuts the line where its second stroke
    // never piled; at density 0 the view is the first stroke, untouched.
    final sparse = Uint8List(64);
    for (var i = 0; i < sparse.length; i += 9) {
      sparse[i] = 255;
    }
    final grain = BrushTipMask(id: 'swatch-second-tip', size: 8, alpha: sparse);
    BrushSettings brush({BrushTipMask? dual, double density = 1}) =>
        BrushSettings(
          size: 12,
          dualMask: dual,
          dualMaskScale: 0.6,
          dualDensity: density,
        );
    int ink(Uint8List bytes) => bytes.fold(0, (sum, value) => sum + value);

    final plain = await swatchAlpha(brush(), 96, 24);
    final cut = await swatchAlpha(brush(dual: grain), 96, 24);
    final idle = await swatchAlpha(brush(dual: grain, density: 0), 96, 24);
    expect(idle, plain);
    expect(ink(cut), lessThan(ink(plain) * 0.9));
    expect(ink(cut), greaterThan(0), reason: 'the grain lets some through');
  });

  test('a swatch\'s second tip that follows the stroke turns with the curve, '
      'as the canvas\'s does', () async {
    BrushSettings brush(BrushTipRotationMode rotation) => BrushSettings(
      size: 12,
      dualMask: BrushTipMask(
        id: 'swatch-second-follows',
        size: 2,
        alpha: Uint8List.fromList(const [255, 255, 255, 255]),
      ),
      dualMaskScale: 0.8,
      dualRoundness: 0.2,
      dualRotationMode: rotation,
    );

    expect(
      await swatchAlpha(brush(BrushTipRotationMode.direction), 96, 24),
      isNot(await swatchAlpha(brush(BrushTipRotationMode.fixed), 96, 24)),
    );
  });

  test('ensure() rasterizes once per key and later lookups hit the SAME '
      'image', () async {
    final cache = BrushStrokePreviewCache.instance;
    final settings = BrushSettings();

    final sample = await cache.ensure(settings, 96, 24);
    expect(sample.image.width, 96);
    expect(sample.image.height, 24);

    final again = await cache.ensure(settings, 96, 24);
    expect(identical(again, sample), isTrue, reason: 'cache hit, no raster');
    expect(identical(cache.sampleFor(settings, 96, 24), sample), isTrue);

    // A different size is its OWN entry.
    final other = await cache.ensure(settings, 48, 24);
    expect(identical(other, sample), isFalse);
    expect(other.image.width, 48);
  });

  test('🧮what the cached samples weigh is what the memory census reads — '
      '4 bytes a pixel, and nothing once they are let go (card '
      'census-misses-bake-once-images)', () async {
    final cache = BrushStrokePreviewCache.instance;
    expect(cache.sampleBytes, 0);

    await cache.ensure(BrushSettings(), 96, 24);
    await cache.ensure(BrushSettings(), 48, 24);
    expect(cache.sampleBytes, (96 + 48) * 24 * 4);
    expect(
      collectMemoryCensusWhereTexturesAreRam(
        const [],
      ).items.singleWhere((item) => item.id == 'strokePreviews').bytes,
      cache.sampleBytes,
    );

    cache.forgetEveryBake();
    expect(cache.sampleBytes, 0);
  });

  test('concurrent requests for one key share one raster', () async {
    final cache = BrushStrokePreviewCache.instance;
    final settings = BrushSettings(hardness: 0.4);

    final results = await Future.wait([
      cache.ensure(settings, 64, 16),
      cache.ensure(settings, 64, 16),
      cache.ensure(settings, 64, 16),
    ]);
    expect(identical(results[0], results[1]), isTrue);
    expect(identical(results[1], results[2]), isTrue);
  });

  testWidgets('a row with a warm cache paints the image on its FIRST '
      'build — no synchronous raster in the scroll path', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = BrushSettings();

    // Pre-warm exactly the raster the 120x24 row resolves at DPR 1 — the
    // width comes off the LADDER, not off the row.
    final rasterWidth = brushStrokePreviewRasterWidth(120, 1);
    await tester.runAsync(
      () => BrushStrokePreviewCache.instance.ensure(settings, rasterWidth, 24),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 120,
            height: 24,
            child: BrushStrokePreview(settings: settings),
          ),
        ),
      ),
    );

    expect(find.byType(RawImage), findsOneWidget);
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(raw.image?.width, rasterWidth);
    expect(raw.image?.height, 24);
  });

  testWidgets('🚨the screen standing again in a context made anew lets go '
      'of every sample, and a row takes its own again', (tester) async {
    addTearDown(LostScreen.debugForget);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    final cache = BrushStrokePreviewCache.instance;
    final settings = BrushSettings();
    final rasterWidth = brushStrokePreviewRasterWidth(120, 1);
    final before = (await tester.runAsync(
      () => cache.ensure(settings, rasterWidth, 24),
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 120,
            height: 24,
            child: BrushStrokePreview(settings: settings),
          ),
        ),
      ),
    );
    bool shows(BrushStrokeSample sample) =>
        find.byType(RawImage).evaluate().isNotEmpty &&
        tester
            .widget<RawImage>(find.byType(RawImage))
            .image!
            .isCloneOf(sample.image);
    expect(shows(before), isTrue);

    LostScreen.debugStandAgain((
      reason: 0x300E,
      seenAt: DateTime(2026, 11, 26, 9, 15),
      by: ScreenGoneBy.engine,
    ));

    expect(
      cache.sampleBytes,
      0,
      reason: 'every sample was uploaded in the context that went',
    );
    final cameAgain = await tester.runAsync(
      () => pollUntil(() async {
        await tester.pump();
        final now = cache.sampleFor(settings, rasterWidth, 24);
        return now != null && shows(now);
      }),
    );
    expect(cameAgain, isTrue, reason: 'the row asked, and shows the new one');

    await tester.pumpWidget(const SizedBox());
    LostScreen.debugStandAgain((
      reason: 0x300E,
      seenAt: DateTime(2026, 11, 26, 9, 16),
      by: ScreenGoneBy.engine,
    ));
    expect(
      tester.takeException(),
      isNull,
      reason: 'a row gone hears nothing more — heard, it would set a state '
          'that is disposed',
    );
  });

  testWidgets('🚨a bake left in flight is forgotten with every other bake, '
      'its queue too — as each test ends, the cache being one per process '
      '— and a swatch asked after it is not held behind it', (tester) async {
    final cache = BrushStrokePreviewCache.instance;
    final settings = BrushSettings(hardness: 0.41);
    // Asked in this test's fake clock: the engine tells the bake its GPU
    // is done in the real one, and what follows waits for the fake clock
    // to run it — as a bake a widget test left in flight waits for ever.
    unawaited(cache.ensure(settings, 48, 12));
    for (var step = 0; step < 4; step += 1) {
      await tester.pump();
    }
    final waits = await tester.runAsync(
      () => pollUntil(() => tester.binding.microtaskCount > 0),
    );
    expect(waits, isTrue, reason: '⛔premise: the bake waits for the fake '
        'clock');
    expect(
      cache.sampleFor(settings, 48, 12),
      isNull,
      reason: '⛔premise: it is in flight',
    );

    cache.forgetEveryBake();

    final landed = await tester.runAsync(() async {
      var done = false;
      unawaited(cache.ensure(settings, 48, 12).then((_) => done = true));
      return pollUntil(() => done);
    });
    expect(landed, isTrue, reason: 'asked again, it was baked anew and landed');
  });

  testWidgets('a COLD row mounts blank (layout held) and pops the image '
      'in when the async raster lands', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = BrushSettings(opacity: 0.7);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 120,
              height: 24,
              child: BrushStrokePreview(settings: settings),
            ),
          ),
        ),
      );
      expect(find.byType(RawImage), findsNothing);

      // Let the isolate raster + upload land, then rebuild.
      await pollUntil(() async {
        await tester.pump();
        return find.byType(RawImage).evaluate().isNotEmpty;
      });
    });
    expect(find.byType(RawImage), findsOneWidget);
  });

  group('🚨the bakes go one at a time, and one that fails stops none', () {
    test('a roster asked for at once lays one swatch on the engine, and the '
        'next waits for it', () async {
      // A list asks for every row it builds in one frame. Each bake builds
      // its dabs and piles them on this isolate, so the rest wait for the
      // engine to finish one before the next is laid.
      final cache = BrushStrokePreviewCache.instance;
      final first = BrushLiveStrokeRasterizer.debugPiles;
      final asked = [
        for (var index = 0; index < 4; index += 1)
          cache.ensure(BrushSettings(hardness: 0.12 + index * 0.2), 48, 16),
      ];
      // Every turn this isolate can take with no word from the engine.
      for (var index = 0; index < 32; index += 1) {
        await Future<void>.value();
      }
      expect(BrushLiveStrokeRasterizer.debugPiles - first, 1);

      final samples = await Future.wait(asked);
      expect(samples.map((sample) => sample.image.width), everyElement(48));
      expect(BrushLiveStrokeRasterizer.debugPiles - first, 4);
    });

    test('⛔a bake that throws leaves the queue to the ones behind it',
        () async {
      // The hazard a queue has and a pool of workers did not: a link that
      // failed, kept as the one to wait for, would fail every bake after it
      // for the life of the app.
      final cache = BrushStrokePreviewCache.instance;
      await expectLater(
        cache.rasterizeUncached(BrushSettings(), 0, 16),
        throwsArgumentError,
      );
      final after = await cache.ensure(BrushSettings(hardness: 0.32), 32, 12);
      expect(after.image.width, 32);
    });
  });

  group('🚨the swatch is what the canvas lands of its dabs', () {
    test('premultiplied WHITE: each pixel\'s four bytes are its alpha',
        () async {
      final baked = await bakeBrushStrokeSample(
        BrushSettings(hardness: 0.8, flow: 0.9),
        64,
        20,
      );
      expect(baked, hasLength(64 * 20 * 4));
      expect(baked.any((value) => value > 0), isTrue, reason: 'it lays ink');
      for (var index = 0; index < baked.length; index += 4) {
        expect(
          baked.sublist(index + 1, index + 4),
          everyElement(baked[index]),
          reason: 'pixel ${index ~/ 4}',
        );
      }
    });

    // Card a-stamps-gap-follows-the-pens-pace: the canvas measures the step
    // along the way the pen went, and so does the swatch along its curve.
    test('a wide brush\'s stamps stand a whole step apart along the curve', () {
      const height = 34;
      const spacing = 2.0;
      List<CanvasPoint> laid(double spacing) => [
        for (final dab in brushStrokeSampleDabs(
          BrushSettings(size: 20, spacing: spacing),
          320,
          height,
        ).dabs)
          dab.center,
      ];
      final curve = laid(0.01);
      final stamps = laid(spacing);
      expect(stamps.length, greaterThan(5), reason: '⛔premise');
      var gone = 0.0;
      var at = 1;
      for (var i = 1; i < stamps.length; i += 1) {
        // Along the finest line as far as this stamp lies.
        var along = 0.0;
        while (at < curve.length && curve[at].x <= stamps[i].x) {
          along += curve[at - 1].distanceTo(curve[at]);
          at += 1;
        }
        gone += along;
        expect(
          gone,
          closeTo(i * height * 0.62 * spacing, 1),
          reason: 'stamp $i',
        );
        final (before, after) = (curve[at - 1], curve[at]);
        final on = (stamps[i].x - before.x) / (after.x - before.x);
        expect(
          stamps[i].y,
          closeTo(before.y + (after.y - before.y) * on, 0.05),
          reason: 'stamp $i, on the curve',
        );
      }
    });

    test('🚨its dabs are resolved as the pen\'s are — each size on the '
        'pen\'s 16th of a pixel, each hardness on its 128th', () {
      // R20-B: what the list shows is the quantized reality. A pressure
      // arc reaches every size between nothing and the nib; the pen lays
      // them on its steps (`BrushTipStampCache.resolveDab`), and so does
      // the swatch.
      final dabs = brushStrokeSampleDabs(
        BrushSettings(size: 20, hardness: 0.613),
        160,
        34,
      ).dabs;
      expect(dabs.length, greaterThan(20), reason: '⛔premise: a stroke');
      for (final dab in dabs) {
        expect(dab.size * 16, (dab.size * 16).roundToDouble(), reason: '$dab');
        expect(
          dab.hardness * 128,
          (dab.hardness * 128).roundToDouble(),
          reason: '$dab',
        );
      }
    });

    test('🚨its tiles come here told, and no read waits for the GPU',
        () async {
      // A read of a tile the engine alone holds waits for the GPU on this
      // isolate (`EngineTileLedger.readInto`); the bake asks for the
      // copies as a rest does, and reads what came.
      final ledger = EngineTileLedger.instance;
      final before = ledger.debugTileReads;
      final baked = await bakeBrushStrokeSample(
        BrushSettings(hardness: 0.55),
        300,
        40,
      );
      expect(baked.any((value) => value > 0), isTrue, reason: 'it lays ink');
      expect(ledger.debugTileReads, before);
    });

    // Q4 (board a-one-pixel-dab-drops-out-by-where-it-lies, 2026-10-25),
    // F-205 and every law of a dab's: the swatch lays its dabs by the
    // canvas's own landing. ↩️Laid by a copy of those laws on the CPU
    // (`layPreviewDab`) till 2026-12-17.
    test('pixel for pixel, where the tiles it landed lie', () async {
      // Wider and taller than a tile, so the swatch spans four.
      const width = 200;
      const height = 200;
      final settings = BrushSettings(hardness: 0.6, flow: 0.7);
      final swatch = await swatchAlpha(settings, width, height);
      final landed = strokeLandedOn(
        BitmapSurface(
          canvasSize: const CanvasSize(width: width, height: height),
          pasteboardReach: PasteboardReach.none,
        ),
        brushStrokeSampleDabs(settings, width, height),
      );
      expect(landed, hasLength(4), reason: '⛔premise: four tiles');
      var inked = 0;
      for (final (:coord, :tile) in landed) {
        final pixels = tile.pixels;
        for (var row = 0; row < tile.size; row += 1) {
          for (var column = 0; column < tile.size; column += 1) {
            final x = coord.x * tile.size + column;
            final y = coord.y * tile.size + row;
            if (x >= width || y >= height) {
              continue;
            }
            final alpha = pixels[(row * tile.size + column) * 4 + 3];
            expect(swatch[y * width + x], alpha, reason: '($x, $y)');
            inked += alpha;
          }
        }
      }
      expect(inked, greaterThan(0), reason: '⛔premise: it lays ink');
    });
  });

  group('🚨the raster width is a LADDER, not the row width', () {
    test('a splitter drag across a whole panel asks for a handful of '
        'rasters, not one per pixel', () {
      // 유저 2026-09-10: 「패널 스플리터로 조절할때마다 재로드인가
      // 재계산되던데」. The cache is keyed by (settings, width, height), so a
      // continuous width is a fresh key — and a fresh isolate raster — every
      // frame of the drag, for every visible row.
      final widths = <int>{
        for (var logical = 120; logical <= 420; logical += 1)
          brushStrokePreviewRasterWidth(logical.toDouble(), 1),
      };

      expect(
        widths.length,
        lessThan(12),
        reason: '301 row widths must collapse onto a few rungs',
      );
      expect(widths.length, greaterThan(1), reason: 'and not onto ONE rung');
    });

    test('every rung is at or above the row, so the draw only ever scales '
        'DOWN', () {
      for (var logical = 1; logical <= 400; logical += 7) {
        for (final dpr in [1.0, 1.5, 2.0]) {
          final raster = brushStrokePreviewRasterWidth(logical.toDouble(), dpr);
          expect(
            raster,
            greaterThanOrEqualTo((logical * dpr).floor()),
            reason: 'a rung below $logical @$dpr would upscale and blur',
          );
          expect(raster, greaterThan(0));
        }
      }
    });

    testWidgets('⛔a row that RESIZES never goes blank — the picture it has '
        'stays up while the next rung bakes', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetDevicePixelRatio);
      final settings = BrushSettings();

      Widget rowOf(double width) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            height: 24,
            child: BrushStrokePreview(settings: settings),
          ),
        ),
      );

      await tester.runAsync(
        () => BrushStrokePreviewCache.instance.ensure(
          settings,
          brushStrokePreviewRasterWidth(120, 1),
          24,
        ),
      );
      await tester.pumpWidget(rowOf(120));
      expect(find.byType(RawImage), findsOneWidget);

      // Two rungs wider: nothing is cached at that size yet.
      await tester.pumpWidget(rowOf(200));
      expect(
        find.byType(RawImage),
        findsOneWidget,
        reason: 'the drag must not flash an empty row',
      );
    });

    test('the device pixel ratio scales the rung, it does not create new '
        'ones', () {
      expect(
        brushStrokePreviewRasterWidth(120, 2),
        brushStrokePreviewRasterWidth(120, 1) * 2,
      );
    });
  });

  // F-205 (유저 2026-09-28): 「필압 약하게하면 해당 선들 겹쳐도 필압에맞춰서
  // 10%만큼만 진해진다」 — the canvas has settled a dab at its opacity since;
  // the swatch multiplied it in until 2026-10-01.
  test('🚨a swatch\'s dabs settle at their opacity, as the canvas\'s do',
      () async {
    // Every pressure reads as 30% opacity, and a hard full-flow nib crosses
    // itself a pixel apart all along the curve.
    final settings = BrushSettings(
      hardness: 1,
      flow: 1,
      opacityPressureCurve: BrushPressureCurve(const [
        BrushCurvePoint(0, 0.3),
        BrushCurvePoint(1, 0.3),
      ]),
    );
    final alpha = await swatchAlpha(settings, 96, 32);
    expect(
      alpha.reduce((a, b) => a > b ? a : b),
      (0.3 * 255).round(),
      reason: 'piled to its opacity and no further',
    );
  });

  group('F-176-Q3: a swatch takes a brush\'s tips in turn, as its strokes '
      'do', () {
    bool atTheMiddle(int x, int y) => x >= 3 && x <= 4 && y >= 3 && y <= 4;
    BrushTipMask tip(String id, {required bool whole}) => BrushTipMask(
      id: id,
      size: 8,
      alpha: Uint8List.fromList([
        for (var y = 0; y < 8; y += 1)
          for (var x = 0; x < 8; x += 1)
            if (whole || atTheMiddle(x, y)) 255 else 0,
      ]),
    );
    final block = tip('block', whole: true);
    final dot = tip('dot', whole: false);

    // A whole tip apart, so each dab's shape is its own on the swatch.
    Future<Uint8List> swatchOf(
      List<BrushTipMask> tips,
      BrushTipOrder order,
    ) => swatchAlpha(
      BrushSettings(spacing: 1, tips: tips, tipOrder: order),
      96,
      32,
    );

    test('each dab draws the tip its turn gives it', () async {
      final turns = await swatchOf([block, dot], BrushTipOrder.repeat);
      expect(turns, isNot(await swatchOf([block], BrushTipOrder.repeat)));
      expect(turns, isNot(await swatchOf([dot, block], BrushTipOrder.repeat)));
    });

    test('a lap that ran out leaves the rest of the swatch bare', () async {
      bool inkedPast(Uint8List alpha, int column) => [
        for (var y = 0; y < 32; y += 1)
          for (var x = column; x < 96; x += 1) alpha[y * 96 + x],
      ].any((value) => value > 0);

      expect(
        inkedPast(await swatchOf([block, block], BrushTipOrder.repeat), 64),
        isTrue,
        reason: 'fixture premise: the stroke reaches that far',
      );
      expect(
        inkedPast(await swatchOf([block, block], BrushTipOrder.oneLap), 64),
        isFalse,
      );
    });

    test('a random order throws the same at every bake', () async {
      expect(
        await swatchOf([block, dot], BrushTipOrder.random),
        await swatchOf([block, dot], BrushTipOrder.random),
      );
    });
  });

  // 유저 2026-10-21 (F-434): 「브러시 도구설정의 프리뷰가 브러시 끝 모양을
  // 안따라감? 즉 실제 브러시랑 다른모양?」 — the swatch skipped the stroke's
  // placement: a tip that follows the stroke never turned on it.
  group('F-434: a swatch places its dabs as its strokes do', () {
    // A hard, flat nib, one pixel apart, on a row tall enough to see it lie.
    Future<Uint8List> swatchOf({
      BrushTipRotationMode rotation = BrushTipRotationMode.fixed,
      double angle = 0,
      double jitter = 0,
      int scatter = 1,
    }) => swatchAlpha(
      BrushSettings(
        spacing: 0.02,
        roundness: 0.2,
        angleDegrees: angle,
        rotationMode: rotation,
        angleJitter: jitter,
        scatterRadiusRatio: scatter > 1 ? 1 : 0,
        scatterCount: scatter,
      ),
      192,
      64,
    );
    int inkOf(Uint8List alpha) => alpha.fold(0, (sum, value) => sum + value);

    test('a tip that follows the stroke turns with the curve', () async {
      // Which of the two square angles lays the nib along the row: the one
      // whose fixed line is the thinner — whatever way an angle runs.
      final along =
          inkOf(await swatchOf(angle: 0)) < inkOf(await swatchOf(angle: 90))
          ? 0.0
          : 90.0;
      final across = 90 - along;
      expect(
        inkOf(
          await swatchOf(
            rotation: BrushTipRotationMode.direction,
            angle: along,
          ),
        ),
        lessThan(inkOf(await swatchOf(angle: along))),
        reason: 'turned along the bends too, its line is thinner still',
      );
      expect(
        inkOf(
          await swatchOf(
            rotation: BrushTipRotationMode.direction,
            angle: across,
          ),
        ),
        greaterThan(inkOf(await swatchOf(angle: across))),
        reason: 'and turned across them, broader',
      );
    });

    test('a turn thrown at random and a spray are thrown, the same at every '
        'bake', () async {
      final plain = await swatchOf();
      expect(await swatchOf(jitter: 1), isNot(plain));
      expect(await swatchOf(jitter: 1), await swatchOf(jitter: 1));
      expect(await swatchOf(scatter: 3), isNot(plain));
      expect(await swatchOf(scatter: 3), await swatchOf(scatter: 3));
    });
  });
}
