import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_canvas_scrollbar_settings.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar_lane.dart';

import '../../helpers/dart_sources.dart';
import '../../helpers/device_viewport.dart';

/// 🗣️the-canvas-scrollbars-can-be-hidden (유저 2026-12-24): a switch lays the
/// canvas's scroll bars or not, and every panel that is a view of its kind
/// answers by the same code — docked and on the floor, the canvas's pair and
/// the papers' one.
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

  /// The bars that stand, by their keys.
  Map<String, Rect> bars(WidgetTester tester) => {
    for (final key in keys)
      if (find.byKey(ValueKey<String>(key)).evaluate().isNotEmpty)
        key: tester.getRect(find.byKey(ValueKey<String>(key))),
  };

  Future<void> mount(
    WidgetTester tester, {
    required bool onFloor,
    required CanvasPanbars panbars,
    ValueChanged<CanvasViewport>? onViewportChanged,
    VoidCallback? onPress,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final panel = BrushCanvasPanel(
      coordinator: null,
      availableFrameKeys: const [],
      cacheInvalidationSink: BrushEditCacheInvalidationSink(),
      canvasSize: const CanvasSize(width: 300, height: 300),
      panbars: panbars,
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
                      bottomOverlaySpan: 0,
                      child: panel,
                    )
                  : panel,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final onFloor in [false, true]) {
    final place = onFloor ? 'on the floor' : 'docked';
    for (final panbars in [CanvasPanbars.both, CanvasPanbars.tall]) {
      testWidgets('$place, $panbars: switched off no bar stands, and a press '
          'where one was is the canvas\'s; switched on again they stand '
          'where they stood', (tester) async {
        var presses = 0;
        await mount(
          tester,
          onFloor: onFloor,
          panbars: panbars,
          onPress: () => presses += 1,
        );
        final stood = bars(tester);
        expect(stood, isNotEmpty, reason: '⛔premise');
        for (final MapEntry(key: bar, value: at) in stood.entries) {
          await tester.tapAt(at.center);
          expect(presses, 0, reason: '⛔premise: the press is $bar\'s');
        }

        switched(false);
        await tester.pumpAndSettle();
        expect(bars(tester), isEmpty);
        for (final at in stood.values) {
          await tester.tapAt(at.center);
        }
        expect(presses, stood.length);

        switched(true);
        await tester.pumpAndSettle();
        expect(bars(tester), stood);
      });
    }
  }

  testWidgets('docked, the room of the bars is the picture\'s: it is framed '
      'in all of it', (tester) async {
    CanvasViewport? view;
    await mount(
      tester,
      onFloor: false,
      panbars: CanvasPanbars.both,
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
    final half = const Offset(AppScrollbarLane.thin, AppScrollbarLane.thin) / 2;
    expect((whole - beside - half).distance, lessThan(0.51));
  });

  // The viewer, the timesheet, the conte's paper and the cut envelope are
  // all this panel, so the switch is asked in one place of it.
  test('the bars a panel is told to wear are read once, beside the switch', () {
    final reads = [
      for (final file in dartFilesUnder('lib/src/ui/brush'))
        for (final line in file.readAsLinesSync())
          if (line.contains('widget.panbars')) line.trim(),
    ];
    expect(reads, ['? widget.panbars']);
  });
}
