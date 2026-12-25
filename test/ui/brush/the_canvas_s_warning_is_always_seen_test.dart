import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';


/// What the canvas warns of ([BrushCanvasPanel.warning]) stands in what is
/// seen of it, over the bars across its bottom, whatever covers the canvas
/// and wherever the view is — a warning not seen is none (검증/메인PC
/// 2026-12-22: under the paper it lay behind the bar and the timeline once
/// the canvas was fitted).
void main() {
  const probe = ValueKey<String>('probe-warning');
  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey<String>(key)));

  Future<void> mount(
    WidgetTester tester, {
    required bool onFloor,
    bool transport = false,
    EdgeInsets cover = EdgeInsets.zero,
    double bottomOverlay = 0,
    double? warningWidth = 120,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final panel = BrushCanvasPanel(
      coordinator: null,
      availableFrameKeys: const [],
      cacheInvalidationSink: BrushEditCacheInvalidationSink(),
      canvasSize: const CanvasSize(width: 300, height: 300),
      transport: transport
          ? const CanvasTransportBand(height: 53, child: SizedBox.expand())
          : null,
      warning: warningWidth == null
          ? null
          : SizedBox(key: probe, width: warningWidth, height: 28),
      contentOverride: (context, viewport) => const SizedBox.expand(),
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
                      insets: cover,
                      overlay: EdgeInsets.only(bottom: bottomOverlay),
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

  /// What the shell keeps a floating control in from an edge, read off the
  /// view pill.
  double margin(WidgetTester tester, {double coverTop = 0}) =>
      rectOf(tester, 'canvas-view-pill').top -
      rectOf(tester, 'canvas-editor-panel-shell').top -
      coverTop;

  for (final transport in const [false, true]) {
    final on = transport ? ', on its transport' : '';
    testWidgets('on the floor it stands a gap over the bar, in the middle of '
        'the window$on', (tester) async {
      await mount(
        tester,
        onFloor: true,
        transport: transport,
        cover: const EdgeInsets.fromLTRB(200, 30, 0, 90),
        bottomOverlay: 20,
      );
      final bar = rectOf(tester, 'canvas-panbar-horizontal');
      final warning = tester.getRect(find.byKey(probe));
      expect(warning.bottom, bar.top - margin(tester, coverTop: 30));
      expect(warning.center.dx, bar.center.dx);
    });

    testWidgets('docked it stands a gap over the lane, in the middle of what '
        'the lanes leave$on', (tester) async {
      await mount(tester, onFloor: false, transport: transport);
      final across = rectOf(tester, 'canvas-panbar-horizontal');
      final warning = tester.getRect(find.byKey(probe));
      expect(warning.bottom, across.top - margin(tester));
      expect(warning.center.dx, across.center.dx);
    });
  }

  testWidgets('it is the one the host says now — another, and none', (
    tester,
  ) async {
    await mount(tester, onFloor: true);
    await mount(tester, onFloor: true, warningWidth: 80);
    expect(tester.getSize(find.byKey(probe)).width, 80);
    await mount(tester, onFloor: true, warningWidth: null);
    expect(find.byKey(probe), findsNothing);
  });

  testWidgets('it is never wider than the panel', (tester) async {
    await mount(tester, onFloor: false, warningWidth: 2000);
    final across = rectOf(tester, 'canvas-panbar-horizontal');
    final warning = tester.getRect(find.byKey(probe));
    expect(warning.left, across.left + margin(tester));
    expect(warning.right, across.right - margin(tester));
  });
}
