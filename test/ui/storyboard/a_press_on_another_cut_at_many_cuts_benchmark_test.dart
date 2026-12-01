@Tags(['benchmark'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/conte_group.dart' show conteHeadFamilyAt;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/home_page_probes.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/semantics_as_the_app_runs.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/wait_window.dart';
import '../storyboard_cut_block_probe.dart';

/// What a press on ANOTHER cut in the conte's cut row costs, at growing cut
/// counts — a-shift-click-over-cuts-hangs-the-app-at-1500-cuts (F-534,
/// Surface 2026-11-30: a Shift+click on the third cut of 1,500 held the app
/// 27 s and more). The cut row reads no Shift, so that click is this press.
///
/// The question is the shape: flat, linear or worse in the cut count. Each
/// file under `PROJECTS` (comma-separated, made by
/// `tool/cut_clone_project.dart`) is opened, the tab mounted, the first cut
/// stood on, then the third pressed as the tab presses it
/// (`StoryboardTabHost._pressRowFrameHere`). Read the ratios, not the
/// absolutes: a debug build on a shared machine.
///
/// 🔬 What it found (2026-11-30; 20 · 100 · 300 cuts): with the lanes shut
/// the press stays flat (0.5–0.7 s). With the conte row's lanes turned down
/// it grew as the square of the cuts (0.25 · 1.2 · 8.8 s), and the twirl
/// itself (0.97 · 2.6 · 18.1 s) — the head's mirror walk asking each family
/// member's place anew, and each member written by a project rebuild of its
/// own. After both were fixed: 0.1–0.3 s at every count, the twirl
/// 0.96 · 0.36 · 0.75 s (the first file carries the warm-up). The drag over
/// three cuts with the lanes shut is flat too: down 0.25–0.36 s (the stand
/// on the cut pressed), each move 0.15 s at most, let go 12 ms at most.
///
/// Run it alone, on files made for it:
///   `flutter test` this file
///   `--dart-define=PROJECTS=E:/a-20cuts.anicel,E:/a-100cuts.anicel`
const String _projects = String.fromEnvironment('PROJECTS');

void main() {
  opensTheEnginesScreens();

  List<String> paths() => [
    for (final path in _projects.split(','))
      if (path.trim().isNotEmpty) path.trim(),
  ];

  void press(EditorSessionManager session, int globalFrame) =>
      session.standing.standInStoryboard(() {
        session.selectTrackRow(session.selectedTrackId);
        seekStoryboardGlobalFrame(session, globalFrame);
      });

  String ms(Stopwatch watch) =>
      (watch.elapsedMicroseconds / 1000).toStringAsFixed(1);

  Future<void> pressInTurn(
    WidgetTester tester,
    EditorSessionManager session,
    String where,
  ) async {
    final layout = storyboardActiveTrackLayout(session);
    for (final (index, cut) in [(0, 0), (1, 2), (2, 1), (3, 3)]) {
      final frame = layout[cut].startFrame + 1;
      final call = Stopwatch()..start();
      press(session, frame);
      call.stop();
      final pump = Stopwatch()..start();
      await tester.pump();
      pump.stop();
      final settle = Stopwatch()..start();
      final frames = await tester.pumpAndSettle();
      settle.stop();
      // ignore: avoid_print
      print(
        '$where cuts=${layout.length} press#$index→cut $cut '
        '(${session.activeCutOrNull?.name}): call ${ms(call)} ms · '
        'first pump ${ms(pump)} ms · settle ${ms(settle)} ms '
        '($frames frames)',
      );
    }
  }

  /// The cut row's own hand for several cuts — it reads no Shift: pressed
  /// on the first cut's band, dragged to the third's in eight moves, let
  /// go. F-534's third Surface run (11-30 17:48, the lanes folded): the cut
  /// row changed once, 1.27 s after the hand let go.
  Future<void> dragOverThree(
    WidgetTester tester,
    EditorSessionManager session,
    String where,
  ) async {
    final layout = storyboardActiveTrackLayout(session);
    final from = cutBlockBandCenter(tester, layout[0].cutId.value);
    // Just inside the third cut, not at its middle: a middle near the
    // view's end stands in its edge band, and the strip pans under the hand
    // (`edgeAutoPanDelta`) — the drag then reaches a fourth cut.
    final to = Offset(
      cutBlockScreenRect(tester, layout[2].cutId.value).left + 8,
      from.dy,
    );
    final down = Stopwatch()..start();
    final gesture = await tester.startGesture(from);
    await tester.pump();
    down.stop();
    final moves = <String>[];
    for (var step = 1; step <= 8; step += 1) {
      final move = Stopwatch()..start();
      await gesture.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump();
      move.stop();
      moves.add(ms(move));
    }
    final up = Stopwatch()..start();
    await gesture.up();
    await tester.pump();
    up.stop();
    final settle = Stopwatch()..start();
    final frames = await tester.pumpAndSettle();
    settle.stop();
    final picked = [
      for (final cut in session.storyboardRows.storyboardSelectedCutIds)
        layout.indexWhere((entry) => entry.cutId == cut),
    ];
    // ignore: avoid_print
    print(
      '$where cuts=${layout.length} drag over three cuts: down ${ms(down)} '
      'ms · moves ${moves.join(' · ')} ms · let go ${ms(up)} ms · settle '
      '${ms(settle)} ms ($frames frames) · picked the cuts at $picked '
      'of the track (-1: another track)',
    );
    session.clearStoryboardCutSelection();
    await tester.pumpAndSettle();
  }

  testWidgets('a press on another cut in the app vs the cut count', (
    tester,
  ) async {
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
      final turn = Stopwatch()..start();
      await showStoryboardPanel(tester);
      turn.stop();
      // ignore: avoid_print
      print(
        'app: open ${ms(open)} ms · turn to the storyboard ${ms(turn)} ms',
      );
      final session = projects.active;
      await pressInTurn(tester, session, 'app');
      await dragOverThree(tester, session, 'app');
      // F-534's Surface run pressed the conte row's レーンを展開 before the
      // Shift+click, and the app stopped answering there too.
      final conte = conteHeadFamilyAt(
        session.repository.requireProject().tracks.first.cuts,
        0,
      ).first;
      final twirl = Stopwatch()..start();
      TabRailWiring.of(session).toggleLayerLanes(conte);
      await tester.pump();
      twirl.stop();
      final twirlSettle = Stopwatch()..start();
      await tester.pumpAndSettle();
      twirlSettle.stop();
      // ignore: avoid_print
      print(
        'app: the conte row\'s lanes turned down ${ms(twirl)} ms · '
        'settle ${ms(twirlSettle)} ms',
      );
      await pressInTurn(tester, session, 'app+lanes');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  }, semanticsEnabled: semanticsAsTheAppRuns);

  testWidgets('a press on another cut vs the cut count', (tester) async {
    if (paths().isEmpty) {
      markTestSkipped('PROJECTS names no file');
      return;
    }
    for (final path in paths()) {
      final open = Stopwatch()..start();
      final session = (await tester.runAsync(() => openedSession(path)))!;
      open.stop();
      final mount = Stopwatch()..start();
      await pumpStoryboardHostOn(tester, session);
      mount.stop();
      // ignore: avoid_print
      print('tab: open ${ms(open)} ms · mount ${ms(mount)} ms');
      await pressInTurn(tester, session, 'tab');
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
      await tester.pumpAndSettle();
    }
  }, semanticsEnabled: semanticsAsTheAppRuns);
}
