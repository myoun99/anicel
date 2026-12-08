import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/canvas/stage_planes_painter.dart';
import 'package:anicel/src/ui/canvas/text/cel_text_tool_layer.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/canvas_pill.dart';
import '../../helpers/number_pad_keyboard.dart';

/// A picture that stands at [at] — where it is named — whatever the view;
/// asked last with the view [asked].
final class _APicture implements StandingPicture {
  CanvasViewport? at;
  CanvasViewport? asked;

  @override
  CanvasViewport standingFor(CanvasViewport now) => at ?? (asked = now);
}

/// 🚨★★★WHAT THE PANEL LAYS OVER ITS CANVAS IS LAID THROUGH THE VIEW ITS
/// PICTURE STANDS AT, and again as it stands at another ([PictureUpView]).
///
/// 🗣️a-pan-moves-the-overlays-before-the-canvas-Q1 (유저 2026-11-15): 「(다)
/// 오버레이를 그림에 맞춰 늦춘다」 — every one of the family that stands on
/// the canvas's coordinates (관제 11-16): the stage's planes under it, the
/// host's overlay and controls over it, the selection's layer and its ants,
/// the text's.
void main() {
  final drawnFor = CanvasViewport(zoom: 1, panX: 4, panY: 2);
  final zoomed = CanvasViewport(zoom: 3, panX: 40, panY: 20);

  /// The panel standing [tool] over [picture], standing at [drawnFor], the
  /// view [zoomed] — what its overlay and controls are handed is in [laid].
  Future<({Map<String, CanvasViewport> laid, PictureUpView clock})> standOn(
    WidgetTester tester,
    _APicture picture, {
    CanvasTool tool = CanvasTool.brush,
    CanvasSelectionCommands? selection,
    ValueNotifier<CanvasViewport?>? keptIn,
    CanvasViewport? standsAt,
  }) async {
    final laid = <String, CanvasViewport>{};
    final view = keptIn ?? ValueNotifier<CanvasViewport?>(zoomed);
    if (keptIn == null) {
      addTearDown(view.dispose);
    }
    final brush = ValueNotifier(BrushToolState.defaults.copyWith(tool: tool));
    addTearDown(brush.dispose);
    PictureUpView? clock;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: null,
            availableFrameKeys: const [],
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            canvasSize: const CanvasSize(width: 300, height: 300),
            viewportController: view,
            brushToolState: brush,
            selectionCommands: selection,
            contentOverride: (context, viewport) => Builder(
              builder: (context) {
                clock = PictureUpViewScope.maybeOf(context);
                return const SizedBox.expand();
              },
            ),
            viewportOverlayBuilder: (context, viewport) {
              laid['overlay'] = viewport;
              return const SizedBox.expand();
            },
            viewportControlsBuilder: (context, viewport) {
              laid['controls'] = viewport;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    expect(clock, isNotNull, reason: '⛔premise: the canvas finds its clock');
    clock!.carriedBy(picture);
    picture.at = standsAt ?? drawnFor;
    clock!.moved();
    await tester.pump();
    return (laid: laid, clock: clock!);
  }

  /// [picture] stands at the view as it is: a frame of it up.
  void stand(_APicture picture, PictureUpView clock) {
    picture.at = null;
    clock.moved();
    expect(
      clock.standing(zoomed),
      isNot(drawnFor),
      reason: '⛔premise: it stands elsewhere',
    );
  }

  T paintedBy<T extends CustomPainter>(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<T>()
      .single;

  testWidgets("🚨the host's overlay and controls and the stage's planes are "
      'laid through the view the picture stands at — and again, with no '
      'move of the view, once it stands at another', (tester) async {
    final picture = _APicture();
    final (:laid, :clock) = await standOn(tester, picture);

    expect(laid['overlay'], drawnFor);
    expect(laid['controls'], drawnFor);
    expect(paintedBy<StagePlanesPainter>(tester).viewport, drawnFor);

    stand(picture, clock);
    await tester.pump();

    expect(laid['overlay'], picture.asked, reason: 'laid again');
    expect(laid['controls'], picture.asked);
    expect(paintedBy<StagePlanesPainter>(tester).viewport, picture.asked);
  });

  testWidgets("the selection's layer is laid through the view the picture "
      'stands at', (tester) async {
    final picture = _APicture();
    final selection = CanvasSelectionCommands();
    addTearDown(selection.dispose);
    final (laid: _, :clock) = await standOn(
      tester,
      picture,
      tool: CanvasTool.select,
      selection: selection,
    );

    CanvasViewport layer() => tester
        .widget<CanvasSelectionLayer>(find.byType(CanvasSelectionLayer))
        .viewport;
    expect(layer(), drawnFor);

    stand(picture, clock);
    await tester.pump();
    expect(layer(), picture.asked, reason: 'laid again');
  });

  testWidgets('so are the ants of a selection standing under a painting '
      'tool', (tester) async {
    final picture = _APicture();
    final selection = CanvasSelectionCommands();
    addTearDown(selection.dispose);
    selection.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 10, top: 10, right: 50, bottom: 50),
      ),
    );
    final (laid: _, :clock) = await standOn(
      tester,
      picture,
      selection: selection,
    );

    // Beside the line from the last stroke's ants, there drawing nothing.
    CanvasViewport ants() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<SelectionAntsPainter>()
        .where((ants) => ants.committedRegion != null)
        .single
        .viewport;
    expect(ants(), drawnFor);

    stand(picture, clock);
    await tester.pump();
    expect(ants(), picture.asked, reason: 'laid again');
  });

  testWidgets("and the text's layer", (tester) async {
    final picture = _APicture();
    final (laid: _, :clock) = await standOn(
      tester,
      picture,
      tool: CanvasTool.text,
    );

    CanvasViewport layer() => tester
        .widget<CelTextToolLayer>(find.byType(CelTextToolLayer))
        .stage
        .viewport;
    expect(layer(), drawnFor);

    stand(picture, clock);
    await tester.pump();
    expect(layer(), picture.asked, reason: 'laid again');
  });

  group('🚨the bars round the canvas show the view its picture stands at, '
      'and their hand moves the view as it is (H108)', () {
    // 🗣️유저 2026-11-30: 「캔버스 확대축소해도 캔버스 안바뀌는데 캔버스 스크롤
    // 알약만 움직엿다던가 하는 통일안된점 … 통일하는건 기본」.
    String zoomReadout(WidgetTester tester) => tester
        .widget<DragValueLabel>(
          find.ancestor(
            of: find.byKey(
              const ValueKey<String>('canvas-viewport-zoom-label'),
            ),
            matching: find.byType(DragValueLabel),
          ),
        )
        .text;
    Finder panbar(String axis) =>
        find.byKey(ValueKey<String>('canvas-viewport-$axis-scrollbar'));

    // A frame drawn at another zoom than the view's: [zoomed] is kept in
    // device pixels, and the test's three of them to a pixel make it the
    // zoom [drawnFor] is drawn at in the panel's units.
    final drawnZoomedIn = drawnFor.copyWith(zoom: 2);

    testWidgets('the panbars and the zoom readout, and again once it stands '
        'at another', (tester) async {
      final picture = _APicture();
      final (laid: _, :clock) = await standOn(
        tester,
        picture,
        standsAt: drawnZoomedIn,
      );
      CanvasViewport across() => tester
          .widget<CanvasViewportHorizontalScrollbar>(
            find.byType(CanvasViewportHorizontalScrollbar),
          )
          .viewport;
      CanvasViewport along() => tester
          .widget<CanvasViewportVerticalScrollbar>(
            find.byType(CanvasViewportVerticalScrollbar),
          )
          .viewport;

      expect(across(), drawnZoomedIn);
      expect(along(), drawnZoomedIn);
      final trailing = zoomReadout(tester);

      stand(picture, clock);
      await tester.pump();
      expect(across(), picture.asked, reason: 'shown again');
      expect(along(), picture.asked);
      expect(zoomReadout(tester), isNot(trailing));
    });

    /// A drag of the horizontal panbar from its middle, in [steps] —
    /// what the view kept in [view] is after it.
    Future<CanvasViewport> dragAcross(
      WidgetTester tester,
      List<double> steps,
    ) async {
      final view = ValueNotifier<CanvasViewport?>(zoomed);
      addTearDown(view.dispose);
      await standOn(
        tester,
        _APicture(),
        keptIn: view,
        standsAt: drawnZoomedIn,
      );
      final hand = await tester.startGesture(
        tester.getCenter(panbar('horizontal')),
      );
      for (final step in steps) {
        await hand.moveBy(Offset(step, 0));
        await tester.pump();
      }
      await hand.up();
      await tester.pump();
      return view.value!;
    }

    testWidgets('a drag of a panbar while the picture trails a zoom keeps '
        'the zoom, and pans by the drag', (tester) async {
      final dragged = await dragAcross(tester, const [10, 10, 10]);
      expect(
        dragged.zoom,
        zoomed.zoom,
        reason: 'built from the view shown, it put the zoom back',
      );
      expect(dragged.panY, zoomed.panY, reason: 'across the bar, no move');

      // Each step by how far it moved: the bar shown says the same offsets
      // through the whole drag, and taken from them again and again the
      // drag ran ahead of the hand.
      final inTwo = await dragAcross(tester, const [10, 20]);
      expect(inTwo, dragged);
      // ⚠️Measured from a drag, not from [zoomed]: a view the bar's span
      // does not hold is put back in it at the first step, as it always
      // was.
      final further = await dragAcross(tester, const [10, 10, 10, 10]);
      expect(further.panX, lessThan(dragged.panX), reason: 'panned');
    });

    testWidgets("a scrub of the zoom readout steps from the view's zoom as it "
        'is', (tester) async {
      final view = ValueNotifier<CanvasViewport?>(zoomed);
      addTearDown(view.dispose);
      await standOn(
        tester,
        _APicture(),
        keptIn: view,
        standsAt: drawnZoomedIn,
      );

      await tester.drag(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-label')),
        const Offset(12, 0),
      );
      await tester.pump();
      expect(
        view.value!.zoom,
        allOf(greaterThan(zoomed.zoom), lessThan(zoomed.zoom + 1)),
        reason: 'from the zoom shown it went back to it, and on from there',
      );
    });

    testWidgets("an angle typed is the view's as it is", (tester) async {
      final view = ValueNotifier<CanvasViewport?>(zoomed);
      addTearDown(view.dispose);
      await standOn(
        tester,
        _APicture(),
        keptIn: view,
        standsAt: drawnFor.copyWith(rotationDegrees: 10),
      );
      if (!tester.any(
        find.byKey(const ValueKey<String>('canvas-viewport-rotation-label')),
      )) {
        await openViewSettings(tester);
      }
      expect(
        find.text('10.00°'),
        findsOneWidget,
        reason: '⛔premise: the angle shown is the picture\'s',
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('canvas-viewport-rotation-label-edit'),
        ),
      );
      await tester.pumpAndSettle();
      await openThePadsKeyboard(tester);
      await tester.enterText(
        find.byKey(
          const ValueKey<String>('canvas-viewport-rotation-label-input'),
        ),
        '30',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        view.value!.rotationDegrees,
        closeTo(30, 1e-9),
        reason: 'from the angle shown it turned by 20',
      );
    });
  });

  testWidgets("on the editing canvas the frame's picture carries them", (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<FramePictureView>(theFramesPicture()).carriesTheOverlays,
      isTrue,
    );
  });

  testWidgets('with no picture carrying them, the view as it is', (
    tester,
  ) async {
    final clock = PictureUpView();
    addTearDown(clock.dispose);
    final picture = _APicture()..at = drawnFor;

    expect(clock.standing(zoomed), zoomed);
    clock.carriedBy(picture);
    expect(clock.standing(zoomed), drawnFor);
    clock.letGoOf(_APicture());
    expect(clock.standing(zoomed), drawnFor, reason: 'another let go of it');
    clock.letGoOf(picture);
    expect(clock.standing(zoomed), zoomed);
  });

  testWidgets('a carrier gone once the overlays have gone tells no one', (
    tester,
  ) async {
    final clock = PictureUpView();
    final picture = _APicture()..at = drawnFor;
    clock.carriedBy(picture);

    // Let go of as a box is, in a frame being built — and the overlays gone
    // in it too.
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          clock
            ..letGoOf(picture)
            ..dispose();
          return const SizedBox();
        },
      ),
    );
  });

  group('a picture stands', () {
    // A picture of the canvas, landed as the canvas lands.
    (double, double)? fittedPanSince(
      CanvasViewport drawn,
      CanvasViewport now,
      double ratio,
    ) => panSince(drawn, now, ratio, landing: PictureLanding.fitted);

    test('a pan away, by the whole device pixels nearest', () {
      final drawn = CanvasViewport();
      final now = CanvasViewport(panX: 10.4, panY: -6.6);
      expect(
        viewMovedBy(drawn, fittedPanSince(drawn, now, 1)!, 1),
        CanvasViewport(panX: 10, panY: -7),
      );
      expect(fittedPanSince(drawn, now, 2), (21.0, -13.0));
    });

    test('a turned view panned away, by the whole device pixels nearest: '
        'a turned view is snapped by none', () {
      final drawn = CanvasViewport(rotationDegrees: 30);
      final now = CanvasViewport(rotationDegrees: 30, panX: 10.4, panY: -6.6);
      expect(
        viewMovedBy(drawn, fittedPanSince(drawn, now, 1)!, 1),
        CanvasViewport(rotationDegrees: 30, panX: 10, panY: -7),
      );
    });

    // Where it stands then is its screen's: where it stood last (F-601).
    test('no pan since, through a zoom, a turn or a flip', () {
      final drawn = CanvasViewport(panX: 3, panY: 5);
      for (final now in [
        CanvasViewport(zoom: 2, panX: 30, panY: 5),
        CanvasViewport(rotationDegrees: 15, panX: 3, panY: 5),
        drawn.copyWith(flipHorizontal: true),
      ]) {
        expect(fittedPanSince(drawn, now, 1), isNull, reason: '$now');
      }
    });
  });

  // 🗣️F-673 (유저 2026-12-09): on a panel's paper every window carries the
  // clock, and they go up together ([PaperWithItsPictures]).
  testWidgets('🚨a clock several pictures carry stands where one of them '
      'stands — one that shows no frame yet, a window just come on the '
      'paper, stands at the view as it is', (tester) async {
    final clock = PictureUpView();
    addTearDown(clock.dispose);
    final standing = _APicture()..at = drawnFor;
    final come = _APicture();

    clock
      ..carriedBy(standing)
      ..carriedBy(come);

    expect(clock.standing(zoomed), drawnFor);
    expect(come.asked, zoomed, reason: '⛔premise: asked first, the last come');

    clock.letGoOf(standing);
    expect(clock.standing(zoomed), zoomed, reason: 'it alone carries it now');
  });
}
