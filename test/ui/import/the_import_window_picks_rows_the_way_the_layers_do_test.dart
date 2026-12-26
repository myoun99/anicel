import 'package:flutter/gestures.dart' show PointerDeviceKind, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/media_asset.dart' show mediaFileNameParts;
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/session/row_span_selection.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';

import '../../helpers/import_rows.dart';

/// 🗣️H91 (유저 2026-11-26): 「임포트 창 — 모두 선택 · 고른 줄들의 넣을 곳 ·
/// 래스터라이즈를 한 번에 · 불리언 칸은 레이어 비지블처럼 끌어서 일괄로 ·
/// 고르기는 레이어 패널의 선택 로직을 그대로(선 줄 하나만 미리보기)」.
///
/// Every press here is a real pointer on the table, as the window's own
/// rows take it: the rail's widgets do the picking, so a test that called
/// the selection's verbs would pass a table that never wore them.
void main() {
  const files = ['a.png', 'b.png', 'c.png', 'd.png'];
  String pathOf(String file) => '/in/$file';

  ImportFileRow row(String file) {
    final parts = mediaFileNameParts(pathOf(file));
    return ImportFileRow(
      path: pathOf(file),
      name: parts.name,
      extension: parts.extension,
      modified: '11-26',
      size: '1 MB',
      resolution: '1920×1080',
    );
  }

  /// The table over [files] with an on/off question ('bake') and a choice
  /// ('mode'), each answer kept per row, and every row's switch.
  Future<
    ({
      RowSpanSelection<String> picked,
      List<String> stood,
      Map<String, bool> bake,
      Map<String, bool> on,
      List<List<String>> modePicks,
    })
  >
  pumpTable(
    WidgetTester tester, {
    List<String> selected = const [],
    List<String> files = files,
  }) async {
    final picked = RowSpanSelection<String>(ValueNotifier(selected));
    addTearDown(picked.rows.dispose);
    final stood = <String>[];
    final bake = {for (final file in files) pathOf(file): false};
    final on = {for (final file in files) pathOf(file): true};
    final modePicks = <List<String>>[];
    String? standing;
    await tester.pumpWidget(
      MaterialApp(
        // The app's own: a mouse's drag scrolls a list there.
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 720,
              height: 300,
              child: StatefulBuilder(
                builder: (context, setState) => ValueListenableBuilder(
                  valueListenable: picked.rows,
                  builder: (context, _, _) => ImportFileTable(
                    rows: [for (final file in files) row(file)],
                    picked: picked,
                    standing: standing,
                    onStand: (path) => setState(() {
                      stood.add(path);
                      standing = path;
                    }),
                    switchOf: (path) => (on: on[path]!, locked: false),
                    onSwitched: (paths, value) => setState(() {
                      for (final path in paths) {
                        on[path] = value;
                      }
                    }),
                    columns: [
                      ImportColumn<Object?>(
                        id: 'bake',
                        label: 'Bake',
                        style: ImportColumnStyle.toggle,
                        values: const [false, true],
                        labelOf: (value) => value == true ? 'on' : 'off',
                        valueOf: (path) => bake[path]!,
                        appliesTo: (_) => true,
                        enabledFor: (_, _) => true,
                        onPick: (paths, value) => setState(() {
                          for (final path in paths) {
                            bake[path] = value == true;
                          }
                        }),
                      ),
                      ImportColumn<Object?>(
                        id: 'mode',
                        label: 'Mode',
                        values: const ['carry', 'reference'],
                        labelOf: (value) => value! as String,
                        valueOf: (_) => 'carry',
                        appliesTo: (_) => true,
                        enabledFor: (_, _) => true,
                        onPick: (paths, value) => modePicks.add(paths.toList()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      picked: picked,
      stood: stood,
      bake: bake,
      on: on,
      modePicks: modePicks,
    );
  }

  Finder nameOf(String file) =>
      find.byKey(ValueKey<String>('import-name-${pathOf(file)}'));
  Finder bakeOf(String file) =>
      find.byKey(ValueKey<String>('import-cell-bake-${pathOf(file)}'));
  Finder switchOf(String file) =>
      find.byKey(ValueKey<String>('import-switch-${pathOf(file)}'));

  /// A mouse pressed on [from] — [off] its middle — and dragged to [to], in
  /// steps.
  Future<void> drag(
    WidgetTester tester,
    Finder from,
    Finder to, {
    Offset off = Offset.zero,
  }) async {
    final start = tester.getCenter(from) + off;
    final end = Offset(start.dx, tester.getCenter(to).dy);
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await mouse.moveTo(Offset.lerp(start, end, step / 6)!);
      await tester.pump();
    }
    await mouse.up();
    await tester.pump();
  }

  testWidgets('a drag from a row\'s name SELECTS the rows it sweeps — the '
      'layer rail\'s select drag', (tester) async {
    final table = await pumpTable(tester);

    await sweepImportRows(tester, from: pathOf('a.png'), to: pathOf('c.png'));

    expect(table.picked.rows.value, [
      pathOf('a.png'),
      pathOf('b.png'),
      pathOf('c.png'),
    ]);
  });

  testWidgets('a press STANDS on its row — the one the preview shows — and '
      'a press let go outside the selection lets the selection go', (
    tester,
  ) async {
    final table = await pumpTable(tester);
    await sweepImportRows(tester, from: pathOf('a.png'), to: pathOf('b.png'));
    expect(table.picked.rows.value, hasLength(2), reason: '⛔premise');

    await tester.tap(nameOf('d.png'));
    await tester.pump();

    expect(table.stood.last, pathOf('d.png'));
    expect(table.picked.rows.value, isEmpty);
  });

  // 🗣️I-182 (유저 2026-11-30): 「쉬프트 누른채로 대상 … 선택하면 현재랑
  // 대상이랑 범위선택」 — the window's rows as the rail's.
  testWidgets('a Shift press selects from the row the window stands on to '
      'the row pressed, and stands where it stood', (tester) async {
    final table = await pumpTable(tester);
    await tester.tap(nameOf('b.png'));
    await tester.pump();
    expect(table.stood.last, pathOf('b.png'), reason: '⛔premise');
    final stands = table.stood.length;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(nameOf('d.png'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    expect(table.picked.rows.value, [
      pathOf('b.png'),
      pathOf('c.png'),
      pathOf('d.png'),
    ]);
    expect(table.stood, hasLength(stands), reason: 'it stands nowhere');
  });

  testWidgets('🚨a cell pressed INSIDE the selection answers for every '
      'selected row, and one pressed outside it for its own row alone', (
    tester,
  ) async {
    final table = await pumpTable(tester);
    await sweepImportRows(tester, from: pathOf('a.png'), to: pathOf('b.png'));

    final mouse = await tester.startGesture(
      tester.getCenter(bakeOf('a.png')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await mouse.up();
    await tester.pump();

    expect(table.bake[pathOf('a.png')], isTrue);
    expect(table.bake[pathOf('b.png')], isTrue);
    expect(table.bake[pathOf('c.png')], isFalse);
    expect(
      table.picked.rows.value,
      hasLength(2),
      reason: 'a control\'s press is the control\'s — the row\'s let-go does '
          'not empty the selection under it',
    );

    final lone = await tester.startGesture(
      tester.getCenter(bakeOf('d.png')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await lone.up();
    await tester.pump();

    expect(table.bake[pathOf('d.png')], isTrue);
    expect(table.bake[pathOf('c.png')], isFalse);
  });

  testWidgets('🚨an on/off cell acts on the PRESS and a drag from it paints '
      'the rows it crosses — the eye column\'s swipe', (tester) async {
    final table = await pumpTable(tester);

    final mouse = await tester.startGesture(
      tester.getCenter(bakeOf('a.png')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(
      table.bake[pathOf('a.png')],
      isTrue,
      reason: 'on the press (「레이어 쪽 버튼은 탭다운」)',
    );
    final start = tester.getCenter(bakeOf('a.png'));
    final end = Offset(start.dx, tester.getCenter(bakeOf('c.png')).dy);
    for (var step = 1; step <= 6; step += 1) {
      await mouse.moveTo(Offset.lerp(start, end, step / 6)!);
      await tester.pump();
    }
    await mouse.up();
    await tester.pump();

    expect(
      [for (final file in files) table.bake[pathOf(file)]],
      [true, true, true, false],
    );
    expect(
      table.picked.rows.value,
      isEmpty,
      reason: 'a drag from a control selects nothing',
    );
  });

  // Its cells meet as a rail's eyes do: from the middle of one, and from a
  // corner of its cell, off the circle it shows
  // ([AppIconButtonMetrics.isACell]).
  for (final corner in [false, true]) {
    testWidgets('the row\'s switch is swept the same way, from '
        '${corner ? 'a corner of its cell' : 'its middle'}', (tester) async {
      final table = await pumpTable(tester);
      final cell = tester.getSize(switchOf('b.png'));

      await drag(
        tester,
        switchOf('b.png'),
        switchOf('d.png'),
        off: corner
            ? const Offset(1, 1) - cell.center(Offset.zero)
            : Offset.zero,
      );

      expect(
        [for (final file in files) table.on[pathOf(file)]],
        [true, false, false, false],
      );
    });
  }

  for (final (what, cellOf) in [
    ('switches', switchOf),
    ('on/off cells', bakeOf),
  ]) {
    testWidgets('🚨two rows\' $what meet: there is no place between them '
        'that is the row\'s', (tester) async {
      final table = await pumpTable(tester);
      final boxes = [for (final file in files) tester.getRect(cellOf(file))];
      for (final (i, box) in boxes.indexed.skip(1)) {
        expect(box.top, boxes[i - 1].bottom, reason: files[i]);
      }

      await drag(
        tester,
        cellOf('b.png'),
        cellOf('d.png'),
        off: Offset(0, 0.5 - boxes[1].height / 2),
      );
      expect(
        table.picked.rows.value,
        isEmpty,
        reason: 'swept from the edge of one, no row is picked',
      );
    });
  }

  // 🚨F-475 (유저 2026-10-26): 「버튼에서 시작한 조작은 스크롤을
  // 발동시키지않음」 — of a list longer than its window, and a hand so quick
  // that its first step is a row and more: past every device's slop.
  for (final kind in const [
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.touch,
  ]) {
    for (final cell in const ['switch', 'on/off cell']) {
      testWidgets('🚨a quick ${kind.name} from a row\'s $cell sweeps a list '
          'that scrolls, and scrolls nothing', (tester) async {
        final many = [for (var i = 10; i < 40; i += 1) 'f$i.png'];
        final table = await pumpTable(tester, files: many);
        final list = tester
            .widget<ListView>(find.bySubtype<ListView>())
            .controller!;
        expect(
          list.position.maxScrollExtent,
          greaterThan(0),
          reason: '⛔premise: the list scrolls',
        );
        final (at, turned) = switch (cell) {
          'switch' => (switchOf, (String file) => !table.on[pathOf(file)]!),
          _ => (bakeOf, (String file) => table.bake[pathOf(file)]!),
        };

        final from = tester.getCenter(at('f15.png'));
        final step = (tester.getCenter(at('f11.png')) - from) / 2;
        expect(step.distance, greaterThan(kTouchSlop), reason: '⛔premise');
        final hand = await tester.startGesture(from, kind: kind);
        await tester.pump();
        for (var i = 0; i < 2; i += 1) {
          await hand.moveBy(step);
          await tester.pump();
        }
        expect(list.offset, 0);
        await hand.up();
        await tester.pumpAndSettle();

        expect(list.offset, 0, reason: 'nor flung as it lifts');
        expect(
          [for (final file in many) if (turned(file)) file],
          ['f11.png', 'f12.png', 'f13.png', 'f14.png', 'f15.png'],
        );
      });
    }
  }

  testWidgets('⛔a drag from a CHOICE cell neither selects nor sweeps — it '
      'is the control\'s', (tester) async {
    final table = await pumpTable(tester);

    await drag(
      tester,
      find.byKey(ValueKey<String>('import-cell-mode-${pathOf('a.png')}')),
      find.byKey(ValueKey<String>('import-cell-mode-${pathOf('c.png')}')),
    );

    expect(table.picked.rows.value, isEmpty);
    expect(
      [for (final file in files) table.bake[pathOf(file)]],
      everyElement(isFalse),
    );
  });

  testWidgets('🚨the room around a choice cell\'s button is the ROW\'s — a '
      'drag from it sweeps rows, as a rail row is grabbed anywhere but a '
      'button (H1)', (tester) async {
    final table = await pumpTable(tester);
    Offset besideTheChip(String file) {
      final chip = tester.getRect(
        find.byKey(ValueKey<String>('import-cell-mode-${pathOf(file)}')),
      );
      return Offset(chip.left - 2, chip.center.dy);
    }

    final start = besideTheChip('a.png');
    final end = besideTheChip('c.png');
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await mouse.moveTo(Offset.lerp(start, end, step / 6)!);
      await tester.pump();
    }
    await mouse.up();
    await tester.pump();

    expect(table.picked.rows.value, [
      pathOf('a.png'),
      pathOf('b.png'),
      pathOf('c.png'),
    ]);
  });

  testWidgets('🚨a selected row that has left the list is no row a press '
      'acts on — what disappears never keeps the selection', (tester) async {
    final table = await pumpTable(
      tester,
      selected: [pathOf('a.png'), pathOf('gone.png'), pathOf('b.png')],
    );

    final mouse = await tester.startGesture(
      tester.getCenter(bakeOf('a.png')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await mouse.up();
    await tester.pump();

    expect(table.bake[pathOf('a.png')], isTrue);
    expect(table.bake[pathOf('b.png')], isTrue);
    expect(table.bake.containsKey(pathOf('gone.png')), isFalse);
  });

  testWidgets('「모두 선택」 selects every row', (tester) async {
    final table = await pumpTable(tester);

    await tester.tap(find.byKey(const ValueKey<String>('import-select-all')));
    await tester.pump();

    expect(table.picked.rows.value, [for (final file in files) pathOf(file)]);
  });
}
