@Tags(['benchmark'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/home_page_probes.dart';
import '../../helpers/semantics_as_the_app_runs.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/wait_window.dart';
import '../storyboard_cut_block_probe.dart';

/// What turning to the conte view costs, at growing cut counts —
/// turning-to-the-conte-view-keeps-changing-for-twenty-seconds-at-1500-cuts
/// (F-534, Surface 2026-11-30: the screen went on changing 19.7 s after the
/// dock's conte button, at 1,500 cuts — in a run whose debug window never
/// rested, so the number is not trusted).
///
/// Each file under `PROJECTS` (comma-separated, made by
/// `tool/cut_clone_project.dart`) is opened in the app and the conte view
/// turned to three times, back to the timeline between: the turn on the
/// pumped clock, the cuts it draws, and then a window on both clocks — the
/// panel pictures are laid by the real engine — watching when each picture
/// lands, as the Surface's run watched the screen for its last change. Read
/// the ratios, not the absolutes: a debug build on a shared machine.
///
/// 🔬What it found (2026-11-30; 20 · 100 · 300 cuts): nothing grows with
/// the cut count. The turn 0.9–1.8 s; the first picture 4.3–5.8 s after the
/// first turn and 0.25–0.48 s after the second, then one every 0.4–0.6 s
/// (pictures are laid one at a time, `StoryboardCutThumbnailStore`). A test
/// lays them on the CPU and reads every screen back as a picture, so the
/// lengths say nothing of a device's — the Surface's profile build turned
/// in 1.8 s with a 1.05 s still gap (F-534, 11-30 17:48). The second turn
/// lays new pictures because it stands on other cuts: the first shows the
/// conte where the file left it (F-267 — these copies keep no conte scroll,
/// so its start), a panel brought forward again shows its playhead
/// (panels-are-built-only-while-open-Q1 = c; at 300 cuts, cuts 224..229).
/// The third stands where the second did and lays none — 30 · 29 · 0, as
/// the Surface's turns were long, long, short (11-30 19:24).
///
/// ⚠️Under a test a picture waits for no quiet: the warmer's quiet window
/// is zero there (`PlaybackRig`'s `idleDelay`). On a device every panel
/// picture waits 1.2 s from the last hand (F-533, F-620-Q7) — the Surface's
/// 1.1 s still gap; the test's windows show none of it.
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

  String ms(Duration elapsed) =>
      (elapsed.inMicroseconds / 1000).toStringAsFixed(1);

  /// Both clocks lent for [rounds] — a window ([lendBothClocks]) — and when
  /// each picture landed on the way.
  Future<List<Duration>> landingsOver(
    WidgetTester tester, {
    required int rounds,
  }) async {
    final thumbnails = tester
        .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
        .thumbnails!;
    final clock = Stopwatch()..start();
    final landings = <Duration>[];
    void heard() => landings.add(clock.elapsed);
    thumbnails.landed.addListener(heard);
    await lendBothClocks(tester, rounds: rounds);
    thumbnails.landed.removeListener(heard);
    return landings;
  }

  testWidgets('turning to the conte view vs the cut count', (tester) async {
    if (paths().isEmpty) {
      markTestSkipped('PROJECTS names no file');
      return;
    }
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final path in paths()) {
      final open = Stopwatch()..start();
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
      open.stop();
      final cuts = projects.active.repository
          .requireProject()
          .tracks
          .fold<int>(0, (sum, track) => sum + track.cuts.length);
      // ignore: avoid_print
      print('cuts=$cuts: open ${ms(open.elapsed)} ms');
      for (final turn in [1, 2, 3]) {
        final turning = Stopwatch()..start();
        await showStoryboardPanel(tester);
        turning.stop();
        final layout = storyboardActiveTrackLayout(projects.active);
        final drawn = [
          for (final block in cutBlocks(tester))
            layout.indexWhere((entry) => entry.cutId == block.cutId),
        ]..sort();
        final landed = await landingsOver(tester, rounds: 1500);
        final gaps = [
          for (var i = 1; i < landed.length; i += 1) landed[i] - landed[i - 1],
        ]..sort();
        // ignore: avoid_print
        print(
          'cuts=$cuts turn#$turn: the turn ${ms(turning.elapsed)} ms, '
          'drawing the cuts at '
          '${drawn.isEmpty ? 'none' : '${drawn.first}..${drawn.last}'} · '
          'over 1500 rounds after it ${landed.length} pictures landed'
          '${landed.isEmpty ? '' : ', the first at ${ms(landed.first)} ms, '
                    'the last at ${ms(landed.last)} ms'}'
          '${gaps.isEmpty ? '' : ', between them ${ms(gaps.first)} · '
                    '${ms(gaps[gaps.length ~/ 2])} · ${ms(gaps.last)} ms '
                    '(least · middle · most)'}',
        );
        await showTimelinePanel(tester);
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  }, semanticsEnabled: semanticsAsTheAppRuns);
}
