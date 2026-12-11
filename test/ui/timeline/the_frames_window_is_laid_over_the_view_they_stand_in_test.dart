import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show TimelineGridSheet;
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart'
    show TimelineFrameGeometryHandle;
import 'package:anicel/src/ui/timeline/timeline_grid_sheet.dart';

import '../../helpers/conte_track_fixture.dart';

/// 🚨THE FRAMES' WINDOW IS LAID OVER THE VIEW THEY STAND IN (F-658 stage 2,
/// 12-10) — on the timeline and the conte alike: what a panel lays its
/// frames' window over, before any of them is laid out, is the width its
/// body row leaves the frames — the rail's window and the gap on the device
/// grid ([timelineGridFrameViewIn]).
///
/// 🧪Off the grid it was not: at 1.25 the timeline laid its window over
/// 937.4 while the frames stood in 937.6 — the splitter's and the bar's
/// widths added where the row lays the gap's own, snapped number — and a
/// picture cut for the window would end short of the view's edge. The
/// rows used to measure the view themselves, as they were laid out, so a
/// zoom step had to build them (F-658 ③).
void main() {
  for (final ratio in const [1.25, 1.5, 1.75]) {
    group('at $ratio', () {
      setUp(() {
        final view = TestWidgetsFlutterBinding.instance.platformDispatcher
            .implicitView!;
        view.devicePixelRatio = ratio;
        addTearDown(view.resetDevicePixelRatio);
      });

      testWidgets('the timeline lays its frames\' window over the view its '
          'frames stand in', (tester) async {
        await tester.binding.setSurfaceSize(const Size(1600, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: HomePage(initialProject: createDefaultProject()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          laidOver<TimelineRowsGridSheet>(tester, (sheet) => sheet.geometry),
          standingIn(tester, 'timeline-frame-scroll-viewport'),
        );
      });

      testWidgets('and so does the conte', (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StoryboardPanel(
                project: conteTrackProject(),
                stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
                rulerView: FrameRulerView.frames,
                pixelsPerFrame: 12,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          laidOver<TimelineGridSheet>(tester, (sheet) => sheet.geometry),
          standingIn(tester, 'storyboard-timeline-horizontal-viewport'),
        );
      });
    });
  }
}

/// The view the grid sheet's frames — the rows' window, the one handle —
/// are laid over.
double laidOver<T extends Widget>(
  WidgetTester tester,
  TimelineFrameGeometryHandle? Function(T sheet) geometryOf,
) {
  final geometry = geometryOf(tester.widget<T>(find.byType(T).first));
  expect(geometry, isNotNull, reason: '⛔전제: the sheet follows the frames');
  return geometry!.value.viewExtentPx;
}

/// How wide the frames' scrollable under [key] stands.
double standingIn(WidgetTester tester, String key) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position
    .viewportDimension;
