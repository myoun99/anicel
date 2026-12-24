import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';

import '../../helpers/text_finders.dart';

/// the-zoom-number-stays-behind-when-the-import-preview-is-dragged
/// (2026-12-24): a view nobody has framed is fitted where it is read, and
/// nothing is written as the room it is fitted in changes. The pill heard
/// only what was written, so the picture grew and the number stayed.
void main() {
  const canvas = CanvasSize(width: 1000, height: 500);
  const whole = Rect.fromLTWH(0, 0, 1000, 500);

  /// What the panel is laid in: its room, what covers the floor under it
  /// (null = docked), and the rect it fits.
  final room = ValueNotifier<Size>(const Size(600, 500));
  final cover = ValueNotifier<double?>(null);
  final fit = ValueNotifier<Rect>(whole);

  setUp(() {
    room.value = const Size(600, 500);
    cover.value = null;
    fit.value = whole;
  });

  /// Pumps the panel and answers what its view is kept in — null in it =
  /// nobody has framed it.
  Future<ValueNotifier<CanvasViewport?>> pumpPanel(
    WidgetTester tester, {
    CanvasViewport? stored,
  }) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final view = ValueNotifier<CanvasViewport?>(stored);
    addTearDown(view.dispose);
    Widget panel(Rect fit) => BrushCanvasPanel(
      coordinator: null,
      availableFrameKeys: const [],
      cacheInvalidationSink: BrushEditCacheInvalidationSink(),
      canvasSize: canvas,
      viewportController: view,
      unframedFit: fit,
      contentOverride: (context, viewport) => const SizedBox.expand(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            // The panel's widget is made again for its fit alone: a room or
            // a cover that changes hands the same one back.
            child: ValueListenableBuilder<Rect>(
              valueListenable: fit,
              builder: (context, fit, _) => ListenableBuilder(
                listenable: Listenable.merge([room, cover]),
                builder: (context, panel) => SizedBox.fromSize(
                  size: room.value,
                  child: switch (cover.value) {
                    final left? => CanvasFloorInsets(
                      insets: EdgeInsets.only(left: left),
                      child: panel!,
                    ),
                    null => panel,
                  },
                ),
                child: panel(fit),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return view;
  }

  /// The zoom the picture is drawn at, in percent.
  double drawn(WidgetTester tester) =>
      tester
          .widget<CanvasViewportGestureLayer>(
            find.byType(CanvasViewportGestureLayer),
          )
          .viewport
          .zoom *
      100;

  /// The zoom the pill says.
  double said(WidgetTester tester) => double.parse(
    tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('canvas-viewport-zoom-label')),
            matching: find.anyText(),
          ),
        )
        .data!
        .replaceAll('%', ''),
  );

  Future<void> expectNumberFollows<T>(
    WidgetTester tester,
    ValueNotifier<T> what,
    List<T> values,
  ) async {
    expect(said(tester), closeTo(drawn(tester), 0.01), reason: 'premise');
    for (final value in values) {
      final before = drawn(tester);
      what.value = value;
      await tester.pumpAndSettle();
      expect(
        drawn(tester),
        isNot(closeTo(before, 1)),
        reason: 'premise: the picture is fitted anew at $value',
      );
      expect(said(tester), closeTo(drawn(tester), 0.01), reason: '$value');
    }
  }

  testWidgets('the room of a docked panel changes', (tester) async {
    await pumpPanel(tester);
    await expectNumberFollows(tester, room, const [
      Size(600, 200),
      Size(600, 500),
      Size(300, 500),
    ]);
  });

  testWidgets('a panel opens over the floor and folds', (tester) async {
    cover.value = 0;
    await pumpPanel(tester);
    await expectNumberFollows(tester, cover, const <double>[250, 100, 0]);
  });

  testWidgets('another part of the same canvas is fitted', (tester) async {
    await pumpPanel(tester);
    await expectNumberFollows(tester, fit, const [
      Rect.fromLTWH(0, 0, 500, 250),
      Rect.fromLTWH(0, 0, 250, 125),
    ]);
  });

  testWidgets('a view that is stored tells its zoom itself: the pill is not '
      'built again for it', (tester) async {
    final view = await pumpPanel(tester, stored: CanvasViewport(zoom: 0.5));
    Widget pill() => tester.widget(
      find.byWidgetPredicate(
        (widget) => '${widget.runtimeType}' == '_CanvasViewportBottomBar',
      ),
    );
    final before = pill();

    view.value = CanvasViewport(zoom: 0.25);
    room.value = const Size(600, 300);
    await tester.pumpAndSettle();

    expect(said(tester), 25);
    expect(pill(), same(before));
  });
}
