@Tags(['benchmark'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/home_page_probes.dart';
import '../../helpers/semantics_as_the_app_runs.dart';
import '../../helpers/wait_window.dart';

/// What duplicating three cuts of the conte's cut row costs, at growing
/// cut counts — duplicating-three-cuts-takes-three-seconds-at-1500-cuts
/// (F-534, Surface 2026-11-30 17:48: three cuts picked, the command bar's
/// ⊕ — the cut row changed from +12 ms to +3,270 ms, still for 2,352 ms
/// of it; the delete after it 0.4 s, each undo 0.3 s).
///
/// Each file under `PROJECTS` (comma-separated, made by
/// `tool/cut_clone_project.dart`) is opened in the app, the conte view
/// turned to, the first three cuts picked as a band, and the panel's
/// duplicate pressed as its button presses it — then the delete, and two
/// undos. Read the ratios, not the absolutes: a debug build on a shared
/// machine.
///
/// 🔬What it found (2026-11-30; 20 · 100 · 300 cuts): the duplicate grew
/// with the cut count — 1.37 · 2.06 · 3.70 s — four fifths of it in the
/// search for each copied row's free `layer-N`, which started at 1 for
/// every row, reading all the project's rows each time. Searched on from
/// where it stopped: 0.91 · 0.79 · 0.68 s (the first file carries the
/// warm-up). The delete and each undo stay 0.3–0.6 s at every count. The
/// band is left on the originals and the cut stood on is the last copy, so
/// a delete next takes the originals, and leaves their frames empty (⑱).
///
/// Run it alone, on files made for it:
///   `flutter test --run-skipped --tags benchmark` this file
///   `--dart-define=PROJECTS=E:/a-20cuts.anicel,E:/a-100cuts.anicel`
const String _projects = String.fromEnvironment('PROJECTS');

void main() {
  opensTheEnginesScreens();

  List<String> paths() => [
    for (final path in _projects.split(','))
      if (path.trim().isNotEmpty) path.trim(),
  ];

  String ms(Stopwatch watch) =>
      (watch.elapsedMicroseconds / 1000).toStringAsFixed(1);

  int cutsOf(EditorSessionManager session) =>
      session.activeTrack.cuts.length;

  /// Where the cuts picked stand in the track now.
  List<int> picked(EditorSessionManager session) {
    final layout = storyboardActiveTrackLayout(session);
    return [
      for (final cut in session.storyboardRows.storyboardSelectedCutIds)
        layout.indexWhere((entry) => entry.cutId == cut),
    ];
  }

  /// [press] done, the pumped clock and the real one lent till [done],
  /// then settled: how long till done, and the settle after.
  Future<String> timed(
    WidgetTester tester,
    void Function() press,
    bool Function() done,
  ) async {
    final watch = Stopwatch()..start();
    press();
    await tester.pump();
    final first = ms(watch);
    await settleBehindTheWaitWindow(tester, done);
    final came = ms(watch);
    await tester.pumpAndSettle();
    watch.stop();
    return 'first pump $first ms · done $came ms · settled ${ms(watch)} ms';
  }

  testWidgets('duplicating three cuts vs the cut count', (tester) async {
    if (paths().isEmpty) {
      markTestSkipped('PROJECTS names no file');
      return;
    }
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final path in paths()) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey<String>(path),
          home: HomePage(
            initialProject: createDefaultProject(),
            handedAtLaunch: [path],
          ),
        ),
      );
      await tester.pump();
      final projects = tester
          .widget<EditorTopStrip>(find.byType(EditorTopStrip))
          .projects;
      await settleBehindTheWaitWindow(
        tester,
        () => projects.sessions.length == 2,
      );
      await tester.pumpAndSettle();
      await showStoryboardPanel(tester);
      final session = projects.active;
      final layout = storyboardActiveTrackLayout(session);
      session.updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: layout[0].startFrame + 1,
        headGlobalFrame: layout[2].startFrame + 1,
      );
      await tester.pumpAndSettle();
      final before = cutsOf(session);
      final panel = StoryboardToolbarPanelContext(session);
      final duplicate = await timed(
        tester,
        panel.duplicatePress!,
        () => cutsOf(session) == before + 3,
      );
      // ignore: avoid_print
      print(
        'cuts=$before duplicate three: $duplicate · picked after it '
        '${picked(session)} · standing on cut '
        '${storyboardActiveTrackLayout(session).indexWhere(
          (entry) => entry.cutId == session.activeCutId,
        )}',
      );
      final delete = await timed(
        tester,
        panel.deletePress()!,
        () => cutsOf(session) == before,
      );
      // ignore: avoid_print
      print(
        'cuts=$before delete: $delete · the first cut now '
        '${storyboardActiveTrackLayout(session).first.cut.name} at frame '
        '${storyboardActiveTrackLayout(session).first.startFrame}',
      );
      for (final (index, cuts) in [before + 3, before].indexed) {
        final undo = await timed(
          tester,
          session.undo,
          () => cutsOf(session) == cuts,
        );
        // ignore: avoid_print
        print('cuts=$before undo#${index + 1}: $undo');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  }, semanticsEnabled: semanticsAsTheAppRuns);
}
