import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

/// 🔬Card a-playhead-move-lets-the-timesheets-dock-image-go (11-21): with
/// the timesheet open beside the timeline, every frame picked on the ruler
/// drew the sheet's dock live, and every rest took its image again — 14
/// picks, 14 images, none drawn twice (test VM, the engine open); the real
/// app the same (검증 11-21 21:26, 再描画を表示).
///
/// A dock region is drawn from one image while it stays the same
/// ([StillRaster]). The playhead's row was painted alone, on a boundary of
/// its own — and to a still region a boundary painted again is the region
/// changed. The row is a tick: drawn live between what the region holds,
/// as the tool cursors over the same sheet are (F-428,
/// `a_moving_tool_cursor_keeps_its_regions_image_test.dart`).
///
/// 🚨AND ALWAYS LIVE (a-row-pick-breaks-the-timeline-dock-image, 12-18):
/// a tick that stood still was taken back into the region's image, so the
/// first pick after a rest was a change of the region's again — the
/// timeline's and the conte's cursor ticks the same way. No pick is now,
/// the first included, on the timesheet and the conte book alike (the
/// sheets' one playhead layer, `SheetPlayheadPainter`).
///
/// One painter draws the row for every way the playhead moves — a frame
/// picked, a seek committed, a gap parked on, a frame played — so the
/// frame picked here stands for the four.
void main() {
  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    // Where the still images run, the bakes paint through (Impeller).
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  /// Each sheet: its host on the session, and the key of its playhead's
  /// layer.
  final sheets = <String, (Widget Function(EditorSessionManager), String)>{
    'timesheet': (
      (session) => TimesheetTabHost(
        session: session,
        viewport: CanvasViewport(),
        onViewportChanged: (_) {},
      ),
      'timesheet-playhead-overlay',
    ),
    'conte book': (
      (session) => ConteTabHost(session: session, thumbnails: null),
      'conte-playhead-overlay',
    ),
  };

  for (final MapEntry(key: sheet, value: (host, overlay)) in sheets.entries) {
    testWidgets('🎯the playhead moving down the $sheet keeps the region '
        'drawn from its image, and takes no image again', (tester) async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StillRaster(debugLabel: 'test', child: host(session)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 12; i += 1) {
        tester.binding.scheduleFrame();
        await tester.pump();
      }
      // The sheet's own capsules are regions too: this is the one around
      // it.
      final region = tester
          .renderObjectList<RenderStillRaster>(find.byType(StillRaster))
          .first;
      expect(region.debugDrawnFromImage, isTrue, reason: 'still, first');
      expect(
        find.byKey(ValueKey<String>(overlay)),
        findsWidgets,
        reason: 'premise: the playhead has its layer',
      );

      // Frames and then a gap with none — as long as a tick that moved
      // stays live, and the gap that would take it back ([StillRaster]).
      Future<void> rest() async {
        for (var frame = 0; frame < 120; frame += 1) {
          tester.binding.scheduleFrame();
          await tester.pump(const Duration(milliseconds: 7));
        }
        await tester.pump(const Duration(seconds: 1));
        tester.binding.scheduleFrame();
        await tester.pump();
      }

      final taken = region.debugCaptureCount;
      for (var frame = 1; frame <= 12; frame += 1) {
        session.selectFrameIndex(frame);
        await tester.pump();
        expect(session.currentFrameIndex, frame, reason: 'premise');
        expect(region.debugDrawnFromImage, isTrue, reason: 'frame $frame');
        if (frame % 4 == 0) {
          await rest();
        }
      }
      expect(region.debugCaptureCount, taken);
    });
  }
}
