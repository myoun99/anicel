import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/rail_group_button.dart';

/// 🗣️I-221 (유저 2026-12-12): 「문턱의 임포트버튼 오른쪽에 폴더아이콘 버튼
/// 둬서 누르면 폴더생김」.
void main() {
  testWidgets('the pool\'s sill wears a folder button right of its import, '
      'and a press on it makes a folder', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();

    final import = find.byKey(const ValueKey<String>('media-import-button'));
    final folder = find.byKey(
      const ValueKey<String>('media-new-folder-button'),
    );
    expect(tester.getCenter(folder).dy, tester.getCenter(import).dy);
    expect(
      tester.getTopLeft(folder).dx,
      greaterThanOrEqualTo(tester.getTopRight(import).dx),
    );

    await tester.tap(folder);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('media-folder-name-media-folder-1')),
      findsOneWidget,
    );
  });

  testWidgets('in the big pictures, the sill\'s folder is born in the folder '
      'they stand in (I-221-Q1)', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();
    Finder key(String value) => find.byKey(ValueKey<String>(value));
    final folderButton = key('media-new-folder-button');
    await tester.tap(folderButton);
    await tester.pumpAndSettle();

    await tester.tap(key('media-settings'));
    await tester.pumpAndSettle();
    await tester.tap(key('media-view'));
    await tester.pumpAndSettle();
    // A switch row keeps its menu up.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // Near the box's top: the dock is short here, and the box's middle
    // stands under its edge.
    final box = tester.getTopLeft(key('media-pool-folder-box-media-folder-1'));
    await tester.tapAt(box + const Offset(12, 12));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(box + const Offset(12, 12));
    await tester.pumpAndSettle();
    expect(key('media-place-media-folder-1'), findsOneWidget);

    await tester.tap(folderButton);
    await tester.pumpAndSettle();
    expect(
      key('media-pool-folder-box-media-folder-2'),
      findsOneWidget,
      reason: 'born where the pictures stand, so it shows among them',
    );
  });
}
