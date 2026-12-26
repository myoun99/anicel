import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_canvas_scrollbar_settings.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar_lane.dart';

import '../../helpers/dart_sources.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️the-canvas-scrollbars-can-be-hidden (유저 2026-12-24): a switch lays the
/// canvas's scroll bars or not.
///
/// 🗣️F-754 (유저 2026-12-26): 「캔버스 스크롤바 off는 캔버스만 스크롤바
/// 없애야하는데 서브뷰어같은 다른패널도 사라짐. 캔버스 패널만 사라지도록.
/// 바닥에 깔린 뷰어같은 다른패널은 존재」 — the drawing canvas's alone.
void main() {
  tearDown(
    () => AppCanvasScrollbarSettings.settings.value =
        const AppCanvasScrollbarSettings(),
  );

  void switched(bool shown) => AppCanvasScrollbarSettings.settings.value =
      AppCanvasScrollbarSettings(shown: shown);

  const keys = [
    'canvas-panbar-vertical',
    'canvas-panbar-horizontal',
    'canvas-panbar-corner',
  ];

  /// Every bar that stands — the drawing canvas's or the other panels' — by
  /// its key and where it is.
  List<(String, Rect)> bars(WidgetTester tester, {required bool ofTheCanvas}) {
    final canvas = find.byType(MainCanvasBrushHost);
    return [
      for (final key in keys)
        for (final bar in find.byKey(ValueKey<String>(key)).evaluate())
          if (find
                  .ancestor(of: find.byWidget(bar.widget), matching: canvas)
                  .evaluate()
                  .isNotEmpty ==
              ofTheCanvas)
            (key, tester.getRect(find.byWidget(bar.widget))),
    ];
  }

  group('the drawing canvas', () {
    Future<void> mount(
      WidgetTester tester, {
      required bool onFloor,
      ValueChanged<CanvasViewport>? onViewportChanged,
      VoidCallback? onPress,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final canvas = MainCanvasBrushHost(
        canvasSize: const CanvasSize(width: 300, height: 300),
        onViewportChanged: onViewportChanged,
        contentOverride: (context, viewport) => Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => onPress?.call(),
          child: const SizedBox.expand(),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 900,
                height: 420,
                child: onFloor
                    ? CanvasFloorInsets(
                        insets: EdgeInsets.zero,
                        child: canvas,
                      )
                    : canvas,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final onFloor in [false, true]) {
      testWidgets('${onFloor ? 'on the floor' : 'docked'}: switched off no '
          'bar stands, and a press where one was is the canvas\'s; switched '
          'on again they stand where they stood', (tester) async {
        var presses = 0;
        await mount(tester, onFloor: onFloor, onPress: () => presses += 1);
        final stood = bars(tester, ofTheCanvas: true);
        expect(
          {for (final (bar, _) in stood) bar},
          containsAll(keys.take(2)),
          reason: '⛔premise: one down the side and one across',
        );
        for (final (bar, at) in stood) {
          await tester.tapAt(at.center);
          expect(presses, 0, reason: '⛔premise: the press is $bar\'s');
        }

        switched(false);
        await tester.pumpAndSettle();
        expect(bars(tester, ofTheCanvas: true), isEmpty);
        for (final (_, at) in stood) {
          await tester.tapAt(at.center);
        }
        expect(presses, stood.length);

        switched(true);
        await tester.pumpAndSettle();
        expect(bars(tester, ofTheCanvas: true), stood);
      });
    }

    testWidgets('docked, the room of the bars is the picture\'s: it is '
        'framed in all of it', (tester) async {
      CanvasViewport? view;
      await mount(
        tester,
        onFloor: false,
        onViewportChanged: (next) => view = next,
      );
      Future<Offset> framed() async {
        await tester.tap(
          find.byKey(const ValueKey<String>('canvas-viewport-fit')),
        );
        await tester.pumpAndSettle();
        final at = renderOf(
          tester,
          view!,
        ).canvasToViewport(CanvasPoint(x: 150, y: 150));
        return Offset(at.x, at.y);
      }

      final beside = await framed();
      switched(false);
      await tester.pumpAndSettle();
      final whole = await framed();
      final half =
          const Offset(AppScrollbarLane.thin, AppScrollbarLane.thin) / 2;
      expect((whole - beside - half).distance, lessThan(0.51));
    });
  });

  testWidgets('switched off, the canvas alone loses its bars: every other '
      'panel keeps its own where it stood, on the floor and docked', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final menu = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .panelsMenu!;
    for (final tab in [
      EditorWorkspace.canvasTabId,
      EditorWorkspace.timesheetTabId,
      EditorWorkspace.conteTabId,
      EditorWorkspace.envelopeTabId,
      EditorWorkspace.mediaViewerTabId,
      EditorWorkspace.mediaViewerSubTabId,
    ]) {
      // The top strip's floor switch presses exactly this.
      menu.selectFloorTab(tab);
      await tester.pumpAndSettle();
      expect(menu.floorTabId, tab, reason: '⛔premise: it lies on the floor');
      final onTheCanvas = bars(tester, ofTheCanvas: true);
      final elsewhere = bars(tester, ofTheCanvas: false);
      if (tab == EditorWorkspace.canvasTabId) {
        expect(onTheCanvas, isNotEmpty, reason: '⛔premise');
        expect(
          elsewhere,
          isNotEmpty,
          reason: '⛔premise: the timesheet wears its own, docked beside it',
        );
      } else {
        expect(
          find.descendant(
            of: find.byType(CanvasFloorInsets),
            matching: find.byKey(ValueKey<String>(keys.first)),
          ),
          findsOneWidget,
          reason: '⛔premise: $tab wears its own on the floor',
        );
      }

      switched(false);
      await tester.pumpAndSettle();
      expect(bars(tester, ofTheCanvas: true), isEmpty, reason: tab);
      expect(bars(tester, ofTheCanvas: false), elsewhere, reason: tab);

      switched(true);
      await tester.pumpAndSettle();
      expect(bars(tester, ofTheCanvas: true), onTheCanvas, reason: tab);
    }

    // The sheets asked for their pictures: they land before the test ends.
    menu.selectFloorTab(EditorWorkspace.conteTabId);
    await tester.pumpAndSettle();
    await untilThePanelPicturesLand(
      tester,
      tester.widget<ConteTabHost>(find.byType(ConteTabHost)).thumbnails!,
    );
  });

  // The lock on zooming in is said the same way (I-27-Q1): the panel is
  // every view's, so WHO tells it is the whole of the switch's reach.
  test('⛔ONE place tells a view of the switch: the drawing canvas\'s host', () {
    final readers = [
      for (final file in dartFilesUnder('lib/src/ui'))
        if (file.readAsStringSync().contains(
              'AppCanvasScrollbarSettings.settings',
            ) &&
            !libPath(file).startsWith('lib/src/ui/dialogs/') &&
            !libPath(file).startsWith('lib/src/ui/session/'))
          libPath(file),
    ];
    expect(readers, ['lib/src/ui/brush/main_canvas_brush_host.dart']);
  });
}
