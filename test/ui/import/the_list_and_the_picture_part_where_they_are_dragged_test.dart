import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/import/import_preview.dart';
import 'package:anicel/src/ui/widgets/dock_edge_splitter.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// THE IMPORT WINDOW'S LIST AND PICTURE PART WHERE THEY ARE DRAGGED.
///
/// 🐛From the day it was made (2026-08-14) the grip between them lay along
/// the wrong axis: it was 0 wide, so it could be neither seen nor held, and no
/// test asked. Found 2026-12-24, by a phone's list no drag made wider
/// (검증/메인PC on I-233).
void main() {
  late Directory temp;
  setUpAll(loadTheAppFaces);
  setUp(() => temp = Directory.systemTemp.createTempSync('anicel-part'));
  tearDown(() => deleteTempQuietly(temp));

  final list = find.byType(ImportFileTable);
  final picture = find.byType(ImportPreview);
  final grip = find.descendant(
    of: find.byType(ImportDialog),
    matching: find.byType(DockEdgeSplitter),
  );

  /// The window [wide] across — as wide as leaves the edge room to go either
  /// way.
  Future<void> open(WidgetTester tester, {double wide = 3200}) async {
    final path = (await tester.runAsync(() => writeSolidPng(temp, 'A.png')))!;
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    tester.view.physicalSize = Size(wide, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: session, initialPaths: [path]),
        ),
      ),
    );
    await settleLoadedPages(tester);
  }

  testWidgets('the grip is between them, as wide as every one, and the edge '
      'goes with the hand', (tester) async {
    await open(tester);
    expect(tester.getSize(grip).width, DockEdgeSplitter.thickness);
    expect(tester.getRect(grip).left, tester.getRect(list).right);
    expect(tester.getRect(grip).right, tester.getRect(picture).left);

    final edge = tester.getRect(list).right;
    final mouse = await tester.startGesture(
      tester.getCenter(grip),
      kind: PointerDeviceKind.mouse,
    );
    // Two moves with no frame between them: neither is lost.
    await mouse.moveBy(const Offset(20, 0));
    await mouse.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(tester.getRect(list).right, edge + 40);
    await mouse.moveBy(const Offset(-70, 0));
    await tester.pump();
    expect(tester.getRect(list).right, edge - 30);
    expect(tester.getRect(picture).left, tester.getRect(grip).right);
    await mouse.up();
    await tester.pump();
    expect(tester.getRect(list).right, edge - 30, reason: 'it stays there');
  });

  for (final wide in [1024.0, 1280.0]) {
    testWidgets('🎯$wide wide, with no room past the list\'s columns: the '
        'picture takes theirs, and the names stay', (tester) async {
      await open(tester, wide: wide);
      final edge = tester.getRect(list).right;
      final mouse = await tester.startGesture(
        tester.getCenter(grip),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(10, 0));
      await tester.pump();
      expect(tester.getRect(list).right, edge, reason: 'the picture has least');
      await mouse.moveBy(const Offset(-20, 0));
      await tester.pump();
      expect(tester.getRect(list).right, edge - 10);
      await mouse.moveBy(Offset(-wide, 0));
      await tester.pump();
      await mouse.up();
      await tester.pump();
      final name = tester.getRect(
        find.descendant(of: list, matching: find.text('A')),
      );
      // The room is stated here, not read back from the table.
      expect(
        tester.getRect(list).right - name.left,
        moreOrLessEquals(120 + 18, epsilon: 0.5),
        reason: 'a name\'s least, as far in as a bundle\'s row stands',
      );
    });
  }

  testWidgets('pushed past its end, it comes back when the hand is on it '
      'again', (tester) async {
    await open(tester);
    final mouse = await tester.startGesture(
      tester.getCenter(grip),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(2000, 0));
    await tester.pump();
    final end = tester.getRect(list).right;
    expect(tester.getRect(picture).width, greaterThan(0));

    final hand = tester.getCenter(grip).dx;
    await mouse.moveTo(Offset(hand + 60, tester.getCenter(grip).dy));
    await tester.pump();
    expect(tester.getRect(list).right, end, reason: 'the hand is past it yet');
    await mouse.moveTo(Offset(hand - 60, tester.getCenter(grip).dy));
    await tester.pump();
    expect(tester.getRect(list).right, moreOrLessEquals(end - 60, epsilon: 1));
    await mouse.up();
    await tester.pump();
  });
}
