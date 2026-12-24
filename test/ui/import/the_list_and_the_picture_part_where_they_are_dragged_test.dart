import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/import/import_preview.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';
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
  Future<void> open(
    WidgetTester tester, {
    double wide = 3200,
    double tall = 1400,
  }) async {
    final path = (await tester.runAsync(() => writeSolidPng(temp, 'A.png')))!;
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    tester.view.physicalSize = Size(wide, tall);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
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
      await open(tester, wide: wide, tall: 700);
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

  for (final (phone, keyboard) in const [
    (Size(412, 915), 0.0),
    (Size(360, 640), 0.0),
    (Size(360, 640), 270.0),
  ]) {
    testWidgets('🎯upright, $phone under a keyboard of $keyboard: the picture '
        'is above and the list under it, each the window\'s whole width, and '
        'nothing is cut in English', (tester) async {
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await open(tester, wide: phone.width, tall: phone.height);
      expect(
        tester.getRect(picture).bottom,
        keyboard == 0
            ? tester.getRect(grip).top
            : greaterThan(tester.getRect(grip).top),
      );
      expect(tester.getRect(grip).bottom, tester.getRect(list).top);
      expect(tester.getSize(grip).height, DockEdgeSplitter.thickness);
      expect(tester.getSize(list).width, tester.getSize(picture).width);
      expect(tester.getSize(list).width, greaterThan(phone.width * 0.7));
      expect(tester.takeException(), isNull);
    });
  }

  // 🐛An upright phone cut the last of them off at the window's edge.
  for (final language in AppLanguage.values) {
    testWidgets('${language.name}: the source line has its two pills beside '
        'it on a wide window, and under it, whole, on an upright phone', (
      tester,
    ) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      Rect keyed(String key) =>
          tester.getRect(find.byKey(ValueKey<String>(key)));

      await open(tester, wide: 1024, tall: 700);
      final line = keyed('import-source-line');
      expect(line.right, lessThan(keyed('import-empty-bundle').left));
      expect(line.center.dy, keyed('import-only-picked').center.dy);

      await tester.pumpWidget(const SizedBox());
      await open(tester, wide: 300, tall: 640);
      for (final pill in ['import-empty-bundle', 'import-only-picked']) {
        expect(
          keyed(pill).top,
          greaterThanOrEqualTo(keyed('import-source-line').bottom),
        );
        expect(
          keyed(pill).right,
          lessThanOrEqualTo(tester.getRect(find.byType(AppWindow)).right),
        );
      }
      expect(tester.takeException(), isNull);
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
