import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/media_asset.dart' show mediaFileNameParts;
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/session/row_span_selection.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart' show SummonedTooltip;

import '../../helpers/text_finders.dart';

/// A LOCKED cell of the import window says why to a hand that cannot hover:
/// held, a finger or a pen is told (🗣️a-media-file-picked-from-the-android-
/// downloads-tab-cannot-be-linked-Q1, 유저 2026-12-13: 「흐린 リンク 에 대면
/// 이유 한 줄」).
///
/// 🚨Measured on a Galaxy Tab (2026-12-15): a Drive file's ファイル cell,
/// held four to five seconds, said nothing — the cell's claim took the
/// arena on the hand's first tremble, and the tooltip's long press with it.
/// Every hold here trembles, as a hand on glass does.
void main() {
  const files = ['a.png', 'b.png', 'c.png', 'd.png'];
  String pathOf(String file) => '/in/$file';
  const why = 'No folder path — it comes in carried';
  const bakeSays = 'What baking does';
  final locked = pathOf('a.png');

  ImportFileRow row(String file) {
    final parts = mediaFileNameParts(pathOf(file));
    return ImportFileRow(
      path: pathOf(file),
      name: parts.name,
      extension: parts.extension,
      modified: '12-15',
      size: '1 MB',
      resolution: '1920×1080',
    );
  }

  /// The table over [files]: a choice ('file') that [locked]'s row is left
  /// one answer of, saying why, and an on/off question ('bake') whose every
  /// cell says something — so a sweep crosses cells that wear a tooltip.
  Future<({Map<String, bool> bake, List<String> picks})> pumpTable(
    WidgetTester tester,
  ) async {
    final picked = RowSpanSelection<String>(ValueNotifier(const []));
    addTearDown(picked.rows.dispose);
    final bake = {for (final file in files) pathOf(file): false};
    final picks = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 720,
              height: 300,
              child: StatefulBuilder(
                builder: (context, setState) => ImportFileTable(
                  rows: [for (final file in files) row(file)],
                  picked: picked,
                  standing: null,
                  onStand: (_) {},
                  switchOf: (_) => (on: true, locked: false),
                  onSwitched: (_, _) {},
                  columns: [
                    ImportColumn<Object?>(
                      id: 'file',
                      label: 'File',
                      values: const ['keep', 'link'],
                      labelOf: (value) => value! as String,
                      valueOf: (_) => 'keep',
                      appliesTo: (_) => true,
                      enabledFor: (path, value) =>
                          path != locked || value == 'keep',
                      whyLocked: (path) => path == locked ? why : null,
                      onPick: (paths, value) => picks.add('$value'),
                    ),
                    ImportColumn<Object?>(
                      id: 'bake',
                      label: 'Bake',
                      style: ImportColumnStyle.toggle,
                      values: const [false, true],
                      labelOf: (value) => value == true ? 'on' : 'off',
                      valueOf: (path) => bake[path]!,
                      appliesTo: (_) => true,
                      enabledFor: (_, _) => true,
                      whyLocked: (_) => bakeSays,
                      onPick: (paths, value) => setState(() {
                        for (final path in paths) {
                          bake[path] = value == true;
                        }
                      }),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (bake: bake, picks: picks);
  }

  Finder fileCell(String path) =>
      find.byKey(ValueKey<String>('import-cell-file-$path'));
  Finder bakeCell(String file) =>
      find.byKey(ValueKey<String>('import-cell-bake-${pathOf(file)}'));
  Finder anOption() => find.byWidgetPredicate(
    (widget) =>
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith(
          'import-option-file-',
        ),
  );

  /// Whether [words] are said on screen.
  bool says(WidgetTester tester, String words) => tester
      .widgetList<Text>(find.anyText())
      .any((text) => (text.data ?? text.textSpan?.toPlainText()) == words);

  /// Presses [at] with [kind] and holds it past the long-press time,
  /// trembling inside the long press's slop, as a hand on glass does.
  Future<TestGesture> holdTrembling(
    WidgetTester tester,
    Offset at,
    PointerDeviceKind kind,
  ) async {
    final hand = await tester.startGesture(at, kind: kind);
    for (var i = 0; i < 8; i += 1) {
      await hand.moveBy(Offset(i.isEven ? 0.5 : -0.5, 0.25));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 200));
    return hand;
  }

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
    testWidgets('🎯a ${kind.name} held on the LOCKED cell is told why, and '
        'no menu opens', (tester) async {
      await pumpTable(tester);

      final hand = await holdTrembling(
        tester,
        tester.getCenter(fileCell(locked)),
        kind,
      );
      expect(SummonedTooltip.debugShownMessage, why);
      expect(says(tester, why), isTrue);
      await hand.up();
      await tester.pumpAndSettle();
      expect(anOption(), findsNothing, reason: '⛔CONTROL: still locked');
    });
  }

  testWidgets('⛔a press on an UNLOCKED cell still opens its menu, and says '
      'no why', (tester) async {
    final table = await pumpTable(tester);

    await tester.tap(fileCell(pathOf('b.png')));
    await tester.pumpAndSettle();
    expect(anOption(), findsWidgets);
    expect(says(tester, why), isFalse);

    await tester.tap(
      find.byKey(const ValueKey<String>('import-option-file-link')),
    );
    await tester.pumpAndSettle();
    expect(table.picks, ['link']);
  });

  testWidgets('⛔an on/off cell that says something is still swept: held '
      'until it says, then drawn down, it paints the rows it crosses', (
    tester,
  ) async {
    final table = await pumpTable(tester);
    final start = tester.getCenter(bakeCell('a.png'));
    final end = Offset(start.dx, tester.getCenter(bakeCell('c.png')).dy);

    final hand = await holdTrembling(tester, start, PointerDeviceKind.touch);
    expect(SummonedTooltip.debugShownMessage, bakeSays);
    expect(
      table.bake[pathOf('a.png')],
      isTrue,
      reason: 'on the press (「레이어 쪽 버튼은 탭다운」)',
    );
    for (var step = 1; step <= 6; step += 1) {
      await hand.moveTo(Offset.lerp(start, end, step / 6)!);
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();

    expect(
      [for (final file in files) table.bake[pathOf(file)]],
      [true, true, true, false],
    );
  });

  // 🚨Card a-control-that-takes-the-drag-cancels-its-tooltips-hold
  // (2026-12-15): a drag drawn slowly, inside the long press's slop for
  // longer than its time, opened the tooltip under the hand moving it.
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
    testWidgets('⛔a ${kind.name} drawn SLOWLY from an on/off cell into the '
        'next, inside the long press\'s slop past its time, paints it and '
        'summons nothing — the sweep took the press', (tester) async {
      final table = await pumpTable(tester);
      final a = tester.getRect(bakeCell('a.png'));
      final b = tester.getRect(bakeCell('b.png'));
      // The line between the two rows. The hand stops short of b's own
      // cell, so this asks of the long press alone. ↩️It had to: a held pen
      // hovered what it was drawn over, and b's tooltip answered that —
      // until a held pen hovered nothing (card a-held-pen-sweeping-over-
      // cells-raises-their-hover-tooltips, below).
      final line = (a.center.dy + b.center.dy) / 2;
      final rest = Offset(a.center.dx, line + 2);
      expect(rest.dy, lessThan(b.top));

      // Pressed on a's cell just above that line, drawn over it a pixel at a
      // time, and held there past the long-press time — never past the slop.
      var at = Offset(a.center.dx, a.bottom - 1);
      final hand = await tester.startGesture(at, kind: kind);
      await tester.pump();
      while (at.dy < rest.dy) {
        at += const Offset(0, 1);
        await hand.moveTo(at);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        table.bake[pathOf('b.png')],
        isTrue,
        reason: 'swept before the long-press time',
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(SummonedTooltip.debugTarget, isNull);
      expect(says(tester, bakeSays), isFalse);
      await hand.up();
      await tester.pumpAndSettle();

      expect(
        [for (final file in files) table.bake[pathOf(file)]],
        [true, true, false, false],
      );
    });
  }

  // 🚨Card a-held-pen-sweeping-over-cells-raises-their-hover-tooltips
  // (2026-12-15): a PEN drawn down the column raised every crossed cell's
  // hover tooltip — the mouse tracker tells a cell a held pen is drawn onto
  // that it entered — so the pen is drawn here too, and asked at each step.
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
    testWidgets('⛔a ${kind.name} drawn straight down an on/off column '
        'sweeps it as before, and summons nothing on the way', (tester) async {
      final table = await pumpTable(tester);
      final start = tester.getCenter(bakeCell('b.png'));
      final end = Offset(start.dx, tester.getCenter(bakeCell('d.png')).dy);

      final hand = await tester.startGesture(start, kind: kind);
      await tester.pump();
      for (var step = 1; step <= 6; step += 1) {
        await hand.moveTo(Offset.lerp(start, end, step / 6)!);
        await tester.pump(const Duration(milliseconds: 16));
        expect(SummonedTooltip.debugTarget, isNull, reason: 'step $step');
      }
      await tester.pump(const Duration(seconds: 1));
      expect(SummonedTooltip.debugTarget, isNull);
      expect(says(tester, bakeSays), isFalse);
      await hand.up();
      await tester.pumpAndSettle();

      expect(
        [for (final file in files) table.bake[pathOf(file)]],
        [false, true, true, true],
      );
    });
  }
}
