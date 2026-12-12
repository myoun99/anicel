import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/media/media_pool_picks.dart';

import '../../helpers/rail_group_button.dart';

/// 🗣️F-702 ⑤ (유저 2026-12-12): 「자동정렬은 원하니까 문턱의 설정버튼에
/// 자동정렬」 — and -Q1: 「이름순 · 안 골랐으면 폴더 안까지 전부 · 골랐으면
/// 고른 것만 · 선택은 남김」.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  const deep = MediaFolderId('deep');
  const zeta = MediaFolderId('zeta');
  const alpha = MediaFolderId('alpha');

  MediaAsset file(String name, {MediaFolderId? folderId}) => MediaAsset(
    path: 'C:/art/$name.png',
    name: name,
    kind: MediaAssetKind.image,
    folderId: folderId,
  );

  Future<EditorSessionManager> pumpApp(WidgetTester tester) async {
    // The pool's share of the rail grows with the window: tall enough here
    // for every line it draws.
    await tester.binding.setSurfaceSize(const Size(1280, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: createDefaultProject().copyWith(
            mediaAssets: [
              file('shot10'),
              file('k10', folderId: zeta),
              file('shot2'),
              file('k9', folderId: zeta),
              file('Bg'),
              file('m3', folderId: deep),
              file('art'),
              file('m1', folderId: deep),
            ],
            mediaFolders: const [
              // Shut, so every line stands on the screen.
              MediaFolder(id: zeta, name: 'zeta', collapsed: true),
              // Its name stands before the top's: a sort of one level would
              // put it first.
              MediaFolder(id: deep, name: 'abyss', folderId: zeta),
              MediaFolder(id: alpha, name: 'Alpha'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The pool ships closed, one rail button away.
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  Future<void> click(WidgetTester tester, Finder at) async {
    await tester.tapAt(tester.getCenter(at), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  Future<void> sortByName(WidgetTester tester) async {
    await click(tester, key('media-settings'));
    await click(tester, key('media-sort-by-name'));
  }

  List<String> names(EditorSessionManager session) => [
    for (final asset in session.mediaPool.mediaAssets) asset.name,
  ];

  List<String> folders(EditorSessionManager session) => [
    for (final folder in session.mediaPool.mediaFolders) folder.name,
  ];

  testWidgets('with nothing picked, every level stands in the order of its '
      'names, as one step back', (tester) async {
    final session = await pumpApp(tester);
    final (namesBefore, foldersBefore) = (names(session), folders(session));

    await sortByName(tester);
    expect(names(session), [
      'art',
      'k9',
      'Bg',
      'k10',
      'shot2',
      'm1',
      'shot10',
      'm3',
    ], reason: 'each level in the places it took');
    expect(folders(session), ['Alpha', 'abyss', 'zeta']);
    expect(session.mediaPoolPicks.items.value, isEmpty);

    await sortByName(tester);
    session.historyManager.undo();
    await tester.pumpAndSettle();
    const oneStep = 'one step, and a sort that moves nothing is none';
    expect(names(session), namesBefore, reason: oneStep);
    expect(folders(session), foldersBefore, reason: oneStep);
  });

  testWidgets('with files picked, those alone stand in the order of their '
      'names, in the places they took; the picks stay', (tester) async {
    final session = await pumpApp(tester);
    await click(tester, key('media-asset-row-C:/art/shot10.png'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await click(tester, key('media-asset-row-C:/art/Bg.png'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final picked = [
      for (final name in ['shot10', 'shot2', 'Bg'])
        MediaPoolFileItem('C:/art/$name.png'),
    ];
    expect(session.mediaPoolPicks.items.value, picked, reason: 'premise');

    await sortByName(tester);
    expect(names(session), [
      'Bg',
      'k10',
      'shot2',
      'k9',
      'shot10',
      'm3',
      'art',
      'm1',
    ]);
    expect(folders(session), ['zeta', 'abyss', 'Alpha']);
    expect(session.mediaPoolPicks.items.value, unorderedEquals(picked));
  });

  testWidgets('a picked folder stands among the folders picked with it',
      (tester) async {
    final session = await pumpApp(tester);
    await click(tester, key('media-folder-row-zeta'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await click(tester, key('media-folder-row-alpha'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(
      session.mediaPoolPicks.items.value,
      containsAll(const [MediaPoolFolderItem(zeta), MediaPoolFolderItem(alpha)]),
      reason: 'premise',
    );

    await sortByName(tester);
    expect(folders(session), ['Alpha', 'abyss', 'zeta']);
  });
}
