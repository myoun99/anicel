import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/dialogs/rename_cut_dialog.dart';
import 'package:anicel/src/ui/dialogs/rename_frame_dialog.dart';
import 'package:anicel/src/ui/dialogs/instruction_event_dialog.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_command_actions.dart'
    show createActiveInstance;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';

import '../../helpers/app_shortcuts.dart';
import '../../helpers/home_page_probes.dart';

/// 🗣️F-261 (유저 2026-10-02): 「자주쓰는 버튼 그냥 직관적이지 않더라도
/// 왼쪽으로 몰아넣을까 … 재생/정지버튼은 S로두고 처음으로버튼 A, 그리고
/// 편집버튼은 D로두자」 — and 「콘티패널에 포커스있으면 플립이 콘티패널기준
/// 작동 … 그거랑 동일하게 법 통일해서 재생」. ↩️Same day, once WASD walked
/// the sheet: 「올가미를 z, 편집을 x, 처음으로를 쉬프트z, 재생을 쉬프트x」.
/// ↩️I-63 (유저 2026-10-03): 「지금 편집버튼 x인데 쉬프트+f로」.
///
/// Each key is a BUTTON on the panel being worked in, so each test presses
/// that panel's button first and asks the key to do the same — on both
/// panels, because the two buttons do different things.
Cut _cut(String id) => Cut(
  id: CutId(id),
  name: id,
  duration: 8,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: const [],
);

/// Two cuts, so 「처음으로」 can tell the cut's start from the track's.
Project _twoCuts() => Project(
  id: const ProjectId('left-hand-keys'),
  name: 'LeftHandKeys',
  createdAt: DateTime.utc(2026, 10, 2),
  tracks: [
    Track(
      id: const TrackId('track'),
      name: 'Video',
      cuts: [_cut('cut-1'), _cut('cut-2')],
    ),
  ],
);

Future<EditorSessionManager> _pump(WidgetTester tester, Project project) async {
  await tester.binding.setSurfaceSize(const Size(1500, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(home: HomePage(initialProject: project)),
  );
  await tester.pumpAndSettle();
  // The keys these tests press are anicel's: an install's Clip Studio
  // layout has none for play or Edit (F-417-Q1 · Q2).
  await useAnicelKeys(tester);
  return tester
      .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
      .session;
}

Future<void> _workIn(WidgetTester tester, WorkingPanel panel) async {
  await tester.tap(
    find.byKey(
      ValueKey<String>(switch (panel) {
        WorkingPanel.timeline => 'timeline-mode-timeline-button',
        WorkingPanel.storyboard => 'timeline-mode-storyboard-button',
      }),
    ),
  );
  await tester.pumpAndSettle();
}

/// Cut 2, three frames in — away from both starts.
Future<void> _standInCutTwo(
  WidgetTester tester,
  EditorSessionManager session,
) async {
  session.selectCut(const CutId('cut-2'));
  session.selectFrameIndex(3);
  await tester.pumpAndSettle();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  }
  await tester.sendKeyEvent(key);
  if (shift) {
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }
  await tester.pump();
}

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  testWidgets('Shift+X plays what the play button of the panel being worked '
      'in plays — the timeline its cut, the storyboard the track', (
    tester,
  ) async {
    final session = await _pump(tester, _twoCuts());
    final playback = session.playbackRig.playback;
    for (final (panel, scope) in const [
      (WorkingPanel.timeline, PlaybackScope.activeCut),
      (WorkingPanel.storyboard, PlaybackScope.allCuts),
    ]) {
      await _workIn(tester, panel);
      expect(session.workingPanel, panel, reason: '⛔전제');

      await tester.tap(
        find.byKey(const ValueKey<String>('playback-play-button')),
      );
      await tester.pump();
      expect(playback.isPlaying, isTrue, reason: 'LIVENESS: $panel button');
      expect(playback.scope, scope, reason: 'the $panel button\'s playlist');
      session.playbackRig.transports.stopAll();
      await tester.pumpAndSettle();

      await _press(tester, LogicalKeyboardKey.keyX, shift: true);
      expect(playback.isPlaying, isTrue, reason: 'S on the $panel');
      expect(playback.scope, scope, reason: 'S plays what its button plays');
      session.playbackRig.transports.stopAll();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the key of 「처음으로」 goes where the button of the panel being '
      'worked in goes — the timeline to its cut\'s frame 0, the storyboard '
      'to the track\'s first frame', (tester) async {
    final session = await _pump(tester, _twoCuts());
    // The key the preset in use ships it with: under Clip Studio, TVPaint's
    // Shift+Home since F-417 (↩️anicel's Shift+Z before).
    final toStart = EditorShortcutScope.peek(
      tester.element(find.byType(EditorCanvasArea)),
    )!.primaryActivatorFor(EditorActionIds.playbackToStart)!;
    expect(
      [toStart.control, toStart.alt, toStart.meta],
      [false, false, false],
      reason: '⛔전제: a key _press can make',
    );
    for (final (panel, cut) in const [
      (WorkingPanel.timeline, CutId('cut-2')),
      (WorkingPanel.storyboard, CutId('cut-1')),
    ]) {
      await _workIn(tester, panel);

      await _standInCutTwo(tester, session);
      await tester.tap(
        find.byKey(const ValueKey<String>('playback-skip-to-start-button')),
      );
      await tester.pumpAndSettle();
      expect(session.activeCutOrNull?.id, cut, reason: 'the $panel button');
      expect(session.currentFrameIndex, 0);

      await _standInCutTwo(tester, session);
      await _press(tester, toStart.trigger, shift: toStart.shift);
      await tester.pumpAndSettle();
      expect(session.activeCutOrNull?.id, cut, reason: 'its key on the $panel');
      expect(session.currentFrameIndex, 0);
    }
  });

  testWidgets('Shift+F opens the storyboard\'s Edit there — the cut\'s rename '
      '— and not on the timeline, whose Edit never reaches for cuts (R5q1)', (
    tester,
  ) async {
    await _pump(tester, _twoCuts());
    await _workIn(tester, WorkingPanel.storyboard);

    await tapToolbarButton(
      tester,
      const ValueKey<String>('shared-edit-button'),
    );
    expect(find.byType(RenameCutDialog), findsOneWidget, reason: 'LIVENESS');
    await _press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(RenameCutDialog), findsNothing, reason: '⛔전제');

    await _press(tester, LogicalKeyboardKey.keyF, shift: true);
    await tester.pumpAndSettle();
    expect(find.byType(RenameCutDialog), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await _workIn(tester, WorkingPanel.timeline);
    await _press(tester, LogicalKeyboardKey.keyF, shift: true);
    await tester.pumpAndSettle();
    expect(find.byType(RenameCutDialog), findsNothing);
  });

  // R5q1 (유저 2026-08-25): 「타임라인에서는 타임라인의 것을」 — asked of the
  // DOOR, not only of the gate: with a cut range standing, the timeline's
  // Edit renames the drawing under its playhead, never the cut.
  testWidgets('Shift+F on the timeline with a cut range standing edits the '
      'timeline\'s own cel — never the cut (R5q1)', (tester) async {
    final session = await _pump(tester, createDefaultProject());
    await tapToolbarButton(
      tester,
      const ValueKey<String>('new-frame-button'),
    );
    session.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 0,
      headGlobalFrame: 1,
    );
    await tester.pumpAndSettle();
    expect(session.workingPanel, WorkingPanel.timeline, reason: '⛔전제');

    await _press(tester, LogicalKeyboardKey.keyF, shift: true);
    await tester.pumpAndSettle();
    expect(find.byType(RenameCutDialog), findsNothing);
    expect(find.byType(RenameFrameDialog), findsOneWidget, reason: 'LIVENESS');
  });

  // ↩️It asked an SE block's window, until that window's preview left it
  // (F-704, 유저 2026-12-13) — the instruction window still previews.
  testWidgets('Shift+F on an X-sheet\'s instruction block opens the dialog '
      'its button opens, previewing down the page as the sheet runs', (
    tester,
  ) async {
    final session = await _pump(tester, createDefaultProject());
    session.layerStack.addLayerOfKind(LayerKind.instruction);
    createActiveInstance(session);
    await tester.pumpAndSettle();

    final window = find.byType(InstructionEventDialog);
    Axis previewAxis() {
      expect(window, findsOneWidget);
      return tester.widget<InstructionEventDialog>(window).previewAxis;
    }

    await _press(tester, LogicalKeyboardKey.keyF, shift: true);
    await tester.pumpAndSettle();
    expect(previewAxis(), Axis.horizontal, reason: 'the timeline runs across');
    await _press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tapToolbarButton(
      tester,
      const ValueKey<String>('timeline-orientation-toggle-button'),
    );
    await tapToolbarButton(
      tester,
      const ValueKey<String>('shared-edit-button'),
    );
    expect(previewAxis(), Axis.vertical, reason: 'the button\'s, on a sheet');
    await _press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(window, findsNothing, reason: '⛔전제');

    await _press(tester, LogicalKeyboardKey.keyF, shift: true);
    await tester.pumpAndSettle();
    expect(previewAxis(), Axis.vertical);
  });

  // 🗣️I-63 ③ (유저 2026-10-03): 「프레임 추가랑 레이어 추가버튼도 단축키
  // 기본값 등록하고싶음」 — Add Layer is an action. This records a key on it
  // the way the settings window does.
  testWidgets('a key recorded on Add Layer adds what the row wearing it in '
      'the layer pill\'s ＋ of the panel being worked in adds — the timeline '
      'an animation layer, the storyboard an S row', (tester) async {
    final session = await _pump(tester, createDefaultProject());
    EditorShortcutScope.peek(
      tester.element(find.byType(EditorCanvasArea)),
    )!.setActivators(EditorActionIds.layerAdd, const [
      SingleActivator(LogicalKeyboardKey.keyN, shift: true),
    ]);
    await tester.pump();
    (int, int) rows() => (
      session.layers
          .where((layer) => layer.kind == LayerKind.animation)
          .length,
      session.activeTrack.seLayers.length,
    );
    (int, int) grown((int, int) from, (int, int) to) =>
        (to.$1 - from.$1, to.$2 - from.$2);

    for (final (panel, kind, adds) in const [
      (WorkingPanel.timeline, 'animation', (1, 0)),
      (WorkingPanel.storyboard, 'se', (0, 1)),
    ]) {
      await _workIn(tester, panel);
      final before = rows();
      await tapToolbarButton(
        tester,
        const ValueKey<String>('timeline-toolbar-add-layer-button'),
      );
      final row = find.byKey(ValueKey<String>('add-layer-kind-$kind'));
      expect(
        find.descendant(of: row, matching: find.text('Shift+N')),
        findsOneWidget,
        reason: 'its key, on the row it presses',
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      final byButton = rows();
      expect(grown(before, byButton), adds, reason: 'the $panel button');

      await _press(tester, LogicalKeyboardKey.keyN, shift: true);
      await tester.pumpAndSettle();
      expect(grown(byButton, rows()), adds, reason: 'its key on the $panel');
    }
  });
}
