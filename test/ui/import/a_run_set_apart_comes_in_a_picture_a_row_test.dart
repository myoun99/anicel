import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerKindDisplayName;
import 'package:anicel/src/ui/widgets/boolean_dot.dart';

import '../../helpers/an_import_window.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️I-216 (유저 2026-12-10): 「묶음된 항목에서 묶음말고 단일파일만
/// 임포트하고싶을때가있음」 — -Q1 = 3 · -Q2 = 1: the import table's 「묶음」
/// column. A numbered run's row, set apart, stands as a row each of its
/// pictures — each switched off or on alone — and any of them set together
/// again stands as the run's row.
void main() {
  late Directory tempDir;
  late Map<String, String> at;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-run-apart');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  Future<void> writeFolder(WidgetTester tester) async {
    at = (await tester.runAsync(() async {
      return {
        for (final (name, rgba) in [
          ('A1', 0x112233FF),
          ('A2', 0x445566FF),
          ('A3', 0x778899FF),
        ])
          name: await writeSolidPng(tempDir, '$name.png', rgba: rgba),
      };
    }))!;
  }

  /// Where the window lists [name], a picture of A1's run it was not
  /// handed: at the path its folder's names put it.
  String beside(String name) => '${File(at['A1']!).parent.path}/$name.png';

  Finder cell(String column, String path) =>
      find.byKey(ValueKey<String>('import-cell-$column-$path'));

  Finder named(String path) =>
      find.byKey(ValueKey<String>('import-name-$path'));

  final whole = AppText.strings.imRunSpan('A1', 'A3', 3);

  /// A window wide enough that the table's last columns stand in it.
  const wide = Size(2200, 1600);

  testWidgets('a run set apart stands as a row each of its pictures, each '
      'asked its kind — and together again as its one row', (tester) async {
    await writeFolder(tester);
    await openImportWindow(tester, [at['A1']!], size: wide);
    await importRowStandsAs(tester, at['A1']!, whole);
    expect(find.byKey(const ValueKey<String>('import-column-bundle')),
        findsOneWidget);
    expect(cell('option', at['A1']!), findsOneWidget);

    await tester.tap(cell('bundle', at['A1']!));
    await importRowStandsAs(tester, at['A1']!, 'A1');
    await importRowStandsAs(tester, beside('A2'), 'A2');
    await importRowStandsAs(tester, beside('A3'), 'A3');
    for (final path in [at['A1']!, beside('A2'), beside('A3')]) {
      expect(cell('bundle', path), findsOneWidget, reason: path);
      expect(
        find.descendant(
          of: cell('option', path),
          matching: find.text(layerKindDisplayName(LayerKind.image)),
        ),
        findsOneWidget,
        reason: '$path is a picture of its own',
      );
    }

    await tester.tap(cell('bundle', beside('A3')));
    await importRowStandsAs(tester, at['A1']!, whole);
    await tester.pump();
    expect(named(beside('A2')), findsNothing);
    expect(named(beside('A3')), findsNothing);
  });

  testWidgets('set apart, a picture switched off is not brought in — the '
      'others come in a layer each', (tester) async {
    await writeFolder(tester);
    final session = await openImportWindow(
      tester,
      [at['A1']!],
      size: wide,
    );
    await importRowStandsAs(tester, at['A1']!, whole);
    await tester.tap(cell('bundle', at['A1']!));
    await importRowStandsAs(tester, beside('A2'), 'A2');
    await tester.tap(
      find.byKey(ValueKey<String>('import-switch-${beside('A2')}')),
    );
    await tester.pump();

    final added = await pressImport(tester, session);
    expect([for (final layer in added) layer.name], ['A1', 'A3']);
    expect([for (final layer in added) layer.frames.length], [1, 1]);
  });

  testWidgets('set together again, the run row answers as it did before it '
      'was set apart', (tester) async {
    await writeFolder(tester);
    await openImportWindow(tester, [at['A1']!], size: wide);
    await importRowStandsAs(tester, at['A1']!, whole);
    bool baked() => tester
        .widget<BooleanDot>(
          find.descendant(
            of: cell('bake', at['A1']!),
            matching: find.byType(BooleanDot),
          ),
        )
        .value;
    await tester.tap(cell('bake', at['A1']!));
    await tester.pump();
    expect(baked(), isTrue);

    await tester.tap(cell('bundle', at['A1']!));
    await importRowStandsAs(tester, at['A1']!, 'A1');
    expect(baked(), isFalse, reason: 'a picture of its own starts afresh');
    await tester.tap(cell('bundle', at['A1']!));
    await importRowStandsAs(tester, at['A1']!, whole);
    expect(baked(), isTrue);
  });

  testWidgets('a window with no run asks nothing of one', (tester) async {
    final lone = (await tester.runAsync(
      () => writeSolidPng(tempDir, 'lone.png', rgba: 0x223344FF),
    ))!;
    await openImportWindow(tester, [lone], size: wide);
    await importRowStandsAs(tester, lone, 'lone');
    expect(find.byKey(const ValueKey<String>('import-column-bundle')),
        findsNothing);
  });
}
