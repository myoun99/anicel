// the-import-window-footer-overflows-on-a-phone-Q1 (유저 2026-12-03):
// 「두 줄로 쌓기」 — 「행/열 느낌 유지하면서 줄 쌓도록.」 A window's footer
// with a left end ([AppWindow.leadingActions]) keeps one row where it fits,
// and where it does not, its two ends take two rows of the same columns
// (-Q2, 유저 2026-12-04: 「파일추가랑 취소랑 세로로 정렬된느낌」).
import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<List<String>> pumpWindow(
    WidgetTester tester, {
    required double screenWidth,
    List<String> left = const ['Files', 'Folder'],
    List<String> right = const ['Cancel', 'Import'],
    Widget? between,
    double betweenLeast = 0,
    double? width,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(screenWidth, 900);
    addTearDown(tester.view.reset);
    final pressed = <String>[];
    AppWindowAction action(String label) => AppWindowAction(
      label: label,
      actionKey: ValueKey<String>(label),
      onPressed: () => pressed.add(label),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppWindow(
            title: 'Window under test',
            width: width,
            body: const SizedBox(height: 100),
            leadingActions: [for (final label in left) action(label)],
            footerBetween: between,
            footerBetweenLeast: betweenLeast,
            actions: [for (final label in right) action(label)],
          ),
        ),
      ),
    );
    await tester.pump();
    return pressed;
  }

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey<String>(key)));

  testWidgets('where the ends fit, they stand on one row at their own '
      'widths, the left end at the left and the right end at the right', (
    tester,
  ) async {
    await pumpWindow(
      tester,
      screenWidth: 1600,
      between: const SizedBox(key: ValueKey<String>('between'), height: 4),
    );
    final [files, folder, between, cancel, import] = [
      for (final key in ['Files', 'Folder', 'between', 'Cancel', 'Import'])
        rectOf(tester, key),
    ];
    expect(
      {files.center.dy, folder.center.dy, cancel.center.dy, import.center.dy},
      hasLength(1),
    );
    expect(folder.left - files.right, 8);
    expect(between.left - folder.right, 8);
    expect(cancel.left - between.right, 8);
    expect(import.left - cancel.right, 8);
    expect(files.width, lessThan(folder.width), reason: 'its own width');
    expect(tester.takeException(), isNull);
  });

  testWidgets('where they do not, the left end takes the top row and the '
      'right end the bottom one, in the same columns', (tester) async {
    final pressed = await pumpWindow(tester, screenWidth: 420);
    final [files, folder, cancel, import] = [
      for (final key in ['Files', 'Folder', 'Cancel', 'Import'])
        rectOf(tester, key),
    ];
    expect(files.top, folder.top);
    expect(cancel.top, import.top);
    expect(cancel.top - files.bottom, 8);
    expect((files.left, files.right), (cancel.left, cancel.right));
    expect((folder.left, folder.right), (import.left, import.right));
    expect(folder.left - files.right, 8);
    final window = tester.getRect(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first,
    );
    expect(
      window.bottom - import.bottom,
      10,
      reason: 'the footer holds both rows, its padding under the bottom one',
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey<String>('Import')));
    await tester.pump();
    expect(pressed, ['Import']);
  });

  testWidgets('a window handed a width still widens to hold its ends on one '
      'row where the screen has room — asking nothing of what lies between', (
    tester,
  ) async {
    await pumpWindow(
      tester,
      screenWidth: 1600,
      width: 200,
      between: LayoutBuilder(
        builder: (context, room) =>
            const SizedBox(key: ValueKey<String>('between'), height: 4),
      ),
    );
    expect(tester.takeException(), isNull);
    final [files, folder, cancel, import] = [
      for (final key in ['Files', 'Folder', 'Cancel', 'Import'])
        rectOf(tester, key),
    ];
    expect(
      {files.center.dy, folder.center.dy, cancel.center.dy, import.center.dy},
      hasLength(1),
    );
    expect(rectOf(tester, 'between').width, 0, reason: 'no wider than one row');
    expect(
      cancel.left - folder.right,
      16,
      reason: 'wide enough for every gap — the ends one apart on each side',
    );
  });

  testWidgets('the cells no button takes are what lies between — beside '
      'the left end when the right end is the longer', (tester) async {
    await pumpWindow(
      tester,
      screenWidth: 420,
      left: const ['Enqueue'],
      right: const ['Close', 'Export'],
      between: const SizedBox(key: ValueKey<String>('between'), height: 4),
    );
    final [enqueue, between, close, export] = [
      for (final key in ['Enqueue', 'between', 'Close', 'Export'])
        rectOf(tester, key),
    ];
    expect(enqueue.center.dy, between.center.dy);
    expect(close.top, greaterThan(enqueue.bottom));
    expect((enqueue.left, enqueue.right), (close.left, close.right));
    expect((between.left, between.right), (export.left, export.right));
    expect(tester.takeException(), isNull);
  });

  // The export window's on an upright phone (공통 2026-12-24).
  for (final (right, rowsOfTheEnds) in [
    (const ['Export'], 1),
    (const ['Close', 'Export'], 2),
  ]) {
    testWidgets('🚨left less than its least by ends on $rowsOfTheEnds rows, '
        'what lies between stands above them, as tall as they', (
      tester,
    ) async {
      Future<List<Rect>> pumped(double height) async {
        await pumpWindow(
          tester,
          screenWidth: 420,
          left: const ['Enqueue'],
          right: right,
          between: SizedBox(
            key: const ValueKey<String>('between'),
            height: height,
          ),
          betweenLeast: 240,
        );
        return [
          for (final key in ['between', 'Enqueue', ...right])
            rectOf(tester, key),
        ];
      }

      final [between, enqueue, ...ends] = await pumped(4);
      expect((between.left, between.right), (enqueue.left, ends.last.right));
      expect(between.width, greaterThan(240));
      expect(enqueue.top - between.center.dy, 8 + enqueue.height / 2);
      expect(ends.last.top - enqueue.top, switch (rowsOfTheEnds) {
        1 => 0,
        _ => enqueue.height + 8,
      });

      expect(
        (await pumped(24)).skip(1),
        [enqueue, ...ends],
        reason: 'it says more, and no button moves',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('— before the right end when the left end is the longer', (
    tester,
  ) async {
    await pumpWindow(
      tester,
      screenWidth: 420,
      left: const ['Files', 'Folder'],
      right: const ['Import!'],
      between: const SizedBox(key: ValueKey<String>('between'), height: 4),
    );
    final [files, folder, between, import] = [
      for (final key in ['Files', 'Folder', 'between', 'Import!'])
        rectOf(tester, key),
    ];
    expect(between.center.dy, import.center.dy);
    expect(import.top, greaterThan(files.bottom));
    expect((between.left, between.right), (files.left, files.right));
    expect((import.left, import.right), (folder.left, folder.right));
    expect(tester.takeException(), isNull);
  });
}
