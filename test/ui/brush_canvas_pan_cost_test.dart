import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/ui/widgets/superellipse_clip.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';

import '../helpers/brush_canvas_fixture.dart';
import 'brush_canvas_test_helpers.dart';
import '../helpers/number_pad_keyboard.dart';
import '../helpers/text_finders.dart';
import '../helpers/the_tree_goes_first.dart';

/// What a PAN costs the panel beyond the redraw it genuinely owes.
///
/// Panning re-records the artwork by definition — the viewport moved, so
/// `_LayerStackPainter.shouldRepaint` is right to say yes, and no boundary
/// can or should change that. Everything ELSE the drag pays for is waste,
/// and this file is where it is counted.
///
/// 유저, R4 후속: 렉이라면 무조건 고치고 싶다.
void main() {
  // What a PAN costs, whichever door it comes through: the wheel pans only
  // when it is mapped to (I-15 — the default is the held 「이동」 key), so it
  // is mapped here.
  setUp(() {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      canvasWheelClick: const CanvasPointerMapping(
        action: CanvasPointerAction.pan,
      ),
    );
  });
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  /// The panel, with both observation seams open:
  ///
  ///  * `underlayBuilds` counts the underlay's builds — at each build of
  ///    the panel, and at each move of the view, which it is drawn through
  ///    (a-view-change-rebuilds-the-whole-canvas-panel: a pan builds no
  ///    panel);
  ///  * `painters` records the `activeSurfacePainter` handed down on each of
  ///    those builds, which is what the frame's picture view compares BY
  ///    IDENTITY (`FramePictureView._sameLive`).
  Future<void> pumpPanel(
    WidgetTester tester, {
    required List<int> underlayBuilds,
    required List<BitmapSurfacePainter?> painters,
    required ActiveStrokeOverlayModel overlay,
    int paper = ProjectBackground.defaultPaperArgb,
    ValueNotifier<CanvasViewport?>? viewportController,
  }) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: BrushCanvasFixture.createCoordinator(
              frameKeys: frameKeys,
            ),
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // MERGED mode: this is the configuration in which the host owns
            // the overlay and the panel hands a surface painter down — i.e.
            // the one the drawing floor actually runs in.
            activeStrokeOverlayModel: overlay,
            paperColor: paper,
            viewportController: viewportController,
            // ⚠️NO `viewport:` PARAMETER. `build` re-applies a non-null one
            // whenever it differs from the last value the panel published,
            // so a fixture that pins it CLOBBERS the pan on every frame —
            // the viewport snaps back, the pill's token never moves, and
            // the test passes for the wrong reason. (It did, first time
            // round.) The panel owning its own viewport is what a pan looks
            // like between the host's rebuilds.
            viewportUnderlayBuilder: (context, viewport, activeSurfacePainter, _) {
              underlayBuilds[0] += 1;
              painters.add(activeSurfacePainter);
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The memoized view pill, by identity. `_ensureShellBars` hands back the
  /// SAME widget instance while its token holds, so "did panning throw the
  /// pill away" is a pointer comparison. The capsule's own hit shape is
  /// the first under its key, whatever the capsule lays between them (its
  /// still image, the live sheet over it).
  Object? pillBody(WidgetTester tester) {
    final hit = tester.widget<SuperellipseHit>(
      find
          .descendant(
            of: find.byKey(const ValueKey<String>('canvas-view-pill')),
            matching: find.byType(SuperellipseHit),
          )
          .first,
    );
    return (hit.child! as SizedBox).child;
  }

  /// A middle-button drag across the canvas, mapped to the pan above.
  Future<TestGesture> startPan(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      canvasGlobalOffset(tester, const Offset(60, 60)),
      buttons: kTertiaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    return gesture;
  }

  testWidgets('panning does not throw the view pill away', (tester) async {
    // 🐛The pill's memo token carried the WHOLE viewport, and `_setViewport`
    // runs a panel `setState` per `PointerMove` — so every frame of every
    // pan rebuilt the pill from scratch: thirteen icon buttons with their
    // tooltips, overlay portals, ink and gesture detectors.
    //
    // Nothing the pill SHOWS changes when the canvas is panned. The zoom
    // readout, Fit, 1:1, the rotate and flip pair, the three swatches — a
    // pan moves none of them. It is the same defect the token's own comment
    // already records one field over (the panel TITLE, measured at 391
    // widget rebuilds a step), and it survived because the cure was applied
    // to the field that had been caught rather than to the rule.
    final overlay = ActiveStrokeOverlayModel();
    addTearDown(overlay.dispose);
    theTreeGoesFirst(tester);
    final underlayBuilds = <int>[0];
    final painters = <BitmapSurfacePainter?>[];
    await pumpPanel(
      tester,
      underlayBuilds: underlayBuilds,
      painters: painters,
      overlay: overlay,
    );

    final before = pillBody(tester);
    expect(before, isNotNull, reason: 'the pill has a body to keep');

    final gesture = await startPan(tester);
    final buildsAtStart = underlayBuilds[0];
    for (var i = 1; i <= 8; i += 1) {
      await gesture.moveBy(const Offset(6, 4));
      await tester.pump();
    }

    // LIVENESS — a pan that never reached the panel would pass everything
    // below without proving anything.
    expect(
      underlayBuilds[0],
      greaterThan(buildsAtStart),
      reason: 'the pan must actually have moved the viewport',
    );

    expect(
      identical(pillBody(tester), before),
      isTrue,
      reason:
          'the pill is memoized on what it SHOWS, and a pan shows none '
          'of it',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('zooming reaches the readout — through its signal, the pill '
      'kept', (tester) async {
    // The other half of the contract: the pill prints the zoom, so a zoom
    // must reach it. A memo that never breaks is a stale bar.
    //
    // The zoom arrives through the READOUT now — the ± steps went with
    // 유저 확정 2026-08-13 (줌은 드래그 숫자 하나) — which makes this test say
    // what it claims: the thing being typed into is the thing that must not
    // be served stale.
    //
    // ↩️It reached it by throwing the pill away: the memo token carried the
    // zoom, and this pinned that the pill was built again. H108
    // (2026-11-30) read the zoom through the signal the turn and the flips
    // already were (`shownViewport`, the view the canvas's picture stands
    // at) — a picture catching a zoom up tells no build of the panel, and a
    // token carrying it threw the pill away on every frame of a zoom as a
    // whole viewport had on every frame of a pan.
    final overlay = ActiveStrokeOverlayModel();
    addTearDown(overlay.dispose);
    theTreeGoesFirst(tester);
    final underlayBuilds = <int>[0];
    final painters = <BitmapSurfacePainter?>[];
    await pumpPanel(
      tester,
      underlayBuilds: underlayBuilds,
      painters: painters,
      overlay: overlay,
    );

    final before = pillBody(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-label-edit')),
    );
    await tester.pumpAndSettle();
    await openThePadsKeyboard(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-label-input')),
      '250',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('250.00%'), findsOneWidget, reason: 'not served stale');
    expect(
      identical(pillBody(tester), before),
      isTrue,
      reason: 'the readout follows its signal, and the pill is kept',
    );

    // ⛔CONTROL — the probe sees a pill thrown away: what the bar captures
    // (the paper colour, F-114's lesson) builds it again.
    await pumpPanel(
      tester,
      underlayBuilds: underlayBuilds,
      painters: painters,
      overlay: overlay,
      paper: 0xFF102030,
    );
    expect(identical(pillBody(tester), before), isFalse);
  });

  testWidgets('a view handed in the place of the one the pill was built '
      'with reaches the readout', (tester) async {
    // 🐛The readout hears the notifier the view is kept in as the pill was
    // built with it, and the memo kept the pill through a host handing
    // another in its place — the main canvas takes its playback view at
    // Play. The view moved on the one handed, and the readout went on
    // saying the zoom of the one before (11-30,
    // keyboard_zoom_passes_playback_test).
    final overlay = ActiveStrokeOverlayModel();
    addTearDown(overlay.dispose);
    theTreeGoesFirst(tester);
    final underlayBuilds = <int>[0];
    final painters = <BitmapSurfacePainter?>[];
    final first = ValueNotifier<CanvasViewport?>(null);
    final second = ValueNotifier<CanvasViewport?>(null);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    Future<void> pumpWith(
      ValueNotifier<CanvasViewport?> view, {
      int paper = ProjectBackground.defaultPaperArgb,
    }) => pumpPanel(
      tester,
      underlayBuilds: underlayBuilds,
      painters: painters,
      overlay: overlay,
      paper: paper,
      viewportController: view,
    );
    String readout() => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('canvas-viewport-zoom-label'),
            ),
            matching: find.anyText(),
          ),
        )
        .data!;

    await pumpWith(first);
    await pumpWith(second);
    final before = readout();
    final now = second.value ?? CanvasViewport();
    second.value = now.copyWith(zoom: now.zoom * 2);
    await tester.pumpAndSettle();

    final said = readout();
    expect(said, isNot(before), reason: 'the zoom of the view handed');

    // ⛔CONTROL — a pill built afresh (what the bar captures, the paper)
    // says the same: the kept one is not merely other than before.
    await pumpWith(second, paper: 0xFF102030);
    expect(readout(), said);
  });

  testWidgets('a build of the underlay hands the layer stack the SAME '
      'surface painter', (tester) async {
    // 🐛`_activeSurfacePainterFor` minted a fresh `BitmapSurfacePainter` on
    // every call, and the layer stack compared that field with
    // `!identical(...)`. So the comparison could never answer false: ANY
    // rebuild of the panel — a pan frame, a tool switch, an unrelated
    // notify — re-composited the entire layer stack, paper, ghosts,
    // group-buffer `saveLayer`s and all. ↩️It was
    // `CanvasLayerStackView.shouldRepaint`; the frame's picture view asks
    // it now (`FramePictureView._sameLive`), a fresh painter the frame
    // stood again as it stands.
    //
    // ⚠️Not a pan-specific defect. The pan is one trigger; the blast radius
    // is every rebuild.
    final overlay = ActiveStrokeOverlayModel();
    addTearDown(overlay.dispose);
    theTreeGoesFirst(tester);
    final underlayBuilds = <int>[0];
    final painters = <BitmapSurfacePainter?>[];
    await pumpPanel(
      tester,
      underlayBuilds: underlayBuilds,
      painters: painters,
      overlay: overlay,
    );

    expect(
      painters.first,
      isNotNull,
      reason: 'MERGED mode must actually hand a painter down',
    );

    final gesture = await startPan(tester);
    for (var i = 1; i <= 8; i += 1) {
      await gesture.moveBy(const Offset(6, 4));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      underlayBuilds[0],
      greaterThan(1),
      reason: 'the underlay must have been built again for this to mean '
          'anything',
    );
    final distinct = <BitmapSurfacePainter>{};
    for (final painter in painters) {
      if (painter != null) {
        distinct.add(painter);
      }
    }
    expect(
      distinct.length,
      1,
      reason:
          'the artwork did not change, so the painter identity that '
          'gates the whole composite must not either',
    );
  });
}
