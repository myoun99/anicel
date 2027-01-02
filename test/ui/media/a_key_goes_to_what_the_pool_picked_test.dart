import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/editor_command_actions.dart'
    show createActiveInstance;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/media/media_pool_keys.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_shortcuts.dart';
import '../../helpers/home_page_probes.dart';
import '../../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../../helpers/rail_group_button.dart';
import '../../helpers/until_the_panel_pictures_land.dart';
import '../timeline/timeline_cell_probe.dart' show timelineCellCenter;

/// A key that acts on what is selected acts on what the POOL picked while it
/// is the pool that picked something (관제 2027-01-01, of 🗣️F-574 「이런 로직은
/// 모두 복수선택이면 복수선택에 적용이 기본임」).
///
/// ↩️Every such key spoke to the timeline or the storyboard, whichever was
/// touched last: with files picked in the pool, Delete took the block under
/// the playhead out of the timeline.
void main() {
  const files = ['C:/art/one.png', 'C:/art/two.png', 'C:/art/three.png'];

  Future<EditorSessionManager> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: createDefaultProject().copyWith(
            mediaAssets: [
              for (final path in files)
                MediaAsset(
                  path: path,
                  name: path.split('/').last,
                  kind: MediaAssetKind.image,
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await useAnicelKeys(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    // The pool ships closed, one rail button away.
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();
    createActiveInstance(session);
    await tester.pumpAndSettle();
    return session;
  }

  Future<void> pick(WidgetTester tester, String path) async {
    await tester.tapAt(
      tester.getCenter(find.byKey(ValueKey<String>('media-asset-row-$path'))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  Future<void> pickTwo(WidgetTester tester) async {
    await pick(tester, files[0]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await pick(tester, files[1]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }

  int blocksOf(EditorSessionManager session) =>
      session.activeLayer!.timeline.length;
  List<String> poolOf(EditorSessionManager session) => [
    for (final asset in session.mediaPool.mediaAssets) asset.path,
  ];

  testWidgets('🚨Delete with files picked takes the files, every one, in one '
      'step — and no block of the timeline', (tester) async {
    final session = await pumpApp(tester);
    final blocks = blocksOf(session);
    expect(blocks, greaterThan(0), reason: '⛔premise: a block to lose');
    await pickTwo(tester);
    expect(session.mediaPoolPicks.items.value, hasLength(2));

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();

    expect(blocksOf(session), blocks, reason: 'the timeline is as it was');
    expect(poolOf(session), [files[2]]);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(
      blocksOf(session),
      blocks,
      reason: 'the second press takes nothing either',
    );

    session.historyManager.undo();
    await tester.pumpAndSettle();
    expect(poolOf(session), files, reason: 'one step brings both back');
  });

  testWidgets('the other keys that act on what is selected leave the '
      'timeline alone while the pool has its picks', (tester) async {
    final session = await pumpApp(tester);
    await pick(tester, files[0]);
    final before = session.repository.requireProject();

    for (final key in [
      LogicalKeyboardKey.keyX,
      LogicalKeyboardKey.keyC,
      LogicalKeyboardKey.keyD,
    ]) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }
    expect(session.repository.requireProject(), same(before));
  });

  /// The keys pressed where the pool has let go: none takes a file.
  Future<void> keysLeaveTheFiles(
    WidgetTester tester,
    EditorSessionManager session,
    String where, {
    required bool blockStoodOn,
  }) async {
    expect(session.mediaPoolPicks.items.value, isEmpty, reason: where);
    final history = session.historyManager;
    for (final (key, name, ctrl) in const [
      (LogicalKeyboardKey.delete, 'Delete', false),
      (LogicalKeyboardKey.keyX, 'Ctrl+X', true),
      (LogicalKeyboardKey.keyC, 'Ctrl+C', true),
      (LogicalKeyboardKey.keyV, 'Ctrl+V', true),
    ]) {
      final steps = history.undoCount;
      final blocks = blocksOf(session);
      if (ctrl) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(key);
      if (ctrl) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.pumpAndSettle();
      // A question the panel asks — a cut's delete — is put down unanswered.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(poolOf(session), files, reason: '$where, $name');
      if (blockStoodOn && name != 'Ctrl+C' && name != 'Ctrl+V') {
        expect(blocksOf(session), blocks - 1, reason: '$where, $name');
      }
      while (history.undoCount > steps) {
        history.undo();
      }
      await tester.pumpAndSettle();
    }
  }

  testWidgets('🚨a file picked, then another place touched: the keys are '
      'that place\'s, and take no file', (tester) async {
    final session = await pumpApp(tester);
    final row = session.activeLayerId!.value;
    Future<void> mouse(Offset at) async {
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    Future<void> drag(Offset from, Offset by, PointerDeviceKind kind) async {
      final hand = await tester.startGesture(from, kind: kind);
      await tester.pump();
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(by / 4);
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();
    }

    final places = <(String, bool, Future<void> Function())>[
      ('a cell stood on', true, () => mouse(timelineCellCenter(tester, row, 0))),
      (
        'a range of cells',
        true,
        () => drag(
          timelineCellCenter(tester, row, 0),
          timelineCellCenter(tester, row, 2) -
              timelineCellCenter(tester, row, 0),
          PointerDeviceKind.mouse,
        ),
      ),
      (
        'a stroke on the canvas',
        true,
        () => drag(
          visibleCanvasPoint(tester),
          const Offset(48, 24),
          PointerDeviceKind.stylus,
        ),
      ),
      (
        'a row of the rail',
        false,
        () => mouse(tester.getCenter(timelineLayerRows().first)),
      ),
      ('the storyboard', false, () => showStoryboardPanel(tester)),
    ];
    for (final (where, blockStoodOn, touch) in places) {
      await pick(tester, files[0]);
      expect(session.mediaPoolPicks.holdsKeys, isTrue, reason: where);
      await touch();
      await keysLeaveTheFiles(
        tester,
        session,
        where,
        blockStoodOn: blockStoodOn,
      );
    }
    await untilThePanelPicturesLand(
      tester,
      tester.widget<StoryboardPanel>(find.byType(StoryboardPanel)).thumbnails!,
    );
  });

  testWidgets('🚨a file picked, then a key that moves on the sheet or '
      'writes it: the keys are the sheet\'s, and take no file', (
    tester,
  ) async {
    final session = await pumpApp(tester);
    Future<void> step(LogicalKeyboardKey arrow) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(arrow);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    await pick(tester, files[0]);
    final frame = session.currentFrameIndex;
    await step(LogicalKeyboardKey.arrowRight);
    expect(session.currentFrameIndex, isNot(frame), reason: '⛔premise');
    await keysLeaveTheFiles(tester, session, 'a step', blockStoodOn: false);

    await pick(tester, files[0]);
    await step(LogicalKeyboardKey.arrowLeft);
    await keysLeaveTheFiles(tester, session, 'a step back', blockStoodOn: true);

    await pick(tester, files[0]);
    final project = session.repository.requireProject();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pumpAndSettle();
    expect(
      session.repository.requireProject(),
      isNot(same(project)),
      reason: '⛔premise: three commas',
    );
    await keysLeaveTheFiles(tester, session, 'a comma', blockStoodOn: true);
  });

  testWidgets('an undo is no touch: a delete of files taken back by its key '
      'leaves the keys the pool\'s', (tester) async {
    final session = await pumpApp(tester);
    final blocks = blocksOf(session);
    await pick(tester, files[0]);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(poolOf(session), files);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(poolOf(session), files.sublist(1));
    expect(blocksOf(session), blocks);
  });

  testWidgets('a pool off the screen has no keys, whatever it picked', (
    tester,
  ) async {
    final session = await pumpApp(tester);
    final blocks = blocksOf(session);
    await pick(tester, files[0]);
    // Put away by no press: a press would have let go of the picks.
    session.mediaPoolPicks.leave(tester.state(find.byType(MediaPoolKeySeat)));
    expect(session.mediaPoolPicks.items.value, isNotEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(poolOf(session), files);
    expect(blocksOf(session), blocks - 1);
  });
}
