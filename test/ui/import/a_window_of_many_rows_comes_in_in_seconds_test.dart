import 'dart:async';
import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/label_words.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show LayerMarkChip;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// A WINDOW OF MANY ROWS COMES IN IN SECONDS (card
/// the-import-window-reads-every-name-again-for-every-row): 55 pictures of
/// mixed sizes, 37 rows, took 104 s — every row of the window, behind the
/// wait window, drawn again twice for every file read, and every name read
/// again for every cell of it.
///
/// That a name is read once is `picked_file_names_test`'s, and that a file is
/// asked once whether it fills a row's blank cels
/// `pictures_brought_later_go_in_blank_cels_test`'s.
void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('qa_many_rows'));
  tearDown(() => deleteTempQuietly(temp));

  final table = find.byType(ImportFileTable);

  /// The window on [names]' pictures, each of a size of its own — a row each —
  /// once they are read.
  Future<(EditorSessionManager, List<String>)> open(
    WidgetTester tester,
    List<String> names,
  ) async {
    final paths = (await tester.runAsync(
      () async => [
        for (final (index, name) in names.indexed)
          await writeSolidPng(temp, '$name.png', width: 8 + index),
      ],
    ))!;
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    tester.view.physicalSize = const Size(1800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: session, initialPaths: paths),
        ),
      ),
    );
    expect(
      await settleAsync(
        tester,
        () =>
            tester.widget<ImportFileTable>(table).rows.length == names.length &&
            tester
                .widget<ImportFileTable>(table)
                .rows
                .every((row) => !row.reading && row.resolution.isNotEmpty),
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: '⛔fixture: a row a picture, each read',
    );
    return (session, paths);
  }

  testWidgets('🎯the rows are drawn once for a run, however many files it '
      'reads: the wait window is the one that says how it goes', (
    tester,
  ) async {
    final (session, paths) = await open(tester, ['A1', 'A2', 'A3', 'B1', 'B2']);
    final before = session.requireActiveCut.layers.length;
    final shown = Set<ImportFileTable>.identity();
    final told = watchTheBar(
      tester,
      onShare: (_) => shown.add(tester.widget<ImportFileTable>(table)),
    );
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);

    expect(session.requireActiveCut.layers, hasLength(before + paths.length));
    expect(told.length, greaterThan(paths.length));
    expect(shown, hasLength(1));
    await tester.pumpAndSettle();
  });

  // 420 rows took 0.2 s to draw again, at every press: the columns were
  // measured three times over, and each cell of each worked out its row's
  // settings anew (card the-import-window-asks-every-row-many-times-a-redraw).
  testWidgets('a redraw works out the settings of a row out of sight once, '
      'not once a column', (tester) async {
    // No file is read: the window shows what it read every 0.2 s, and 52
    // files read a frame each redrew it thirteen times, which outran the
    // wait on a busy machine (the wide check, 2026-12-30: 5 s a redraw).
    final read = ImportDialog.readFacts;
    addTearDown(() => ImportDialog.readFacts = read);
    final widths = <String, int>{};
    ImportDialog.readFacts = (kind, path, hold) async => (
      // A size of its own, a row each.
      size: CanvasSize(
        width: widths.putIfAbsent(path, () => 8 + widths.length),
        height: 8,
      ),
      pictures: 1,
      rate: null,
    );

    Future<int> asksOver(int rows) async {
      await tester.pumpWidget(const SizedBox());
      final (_, paths) = await open(tester, [
        for (var at = 0; at < rows; at += 1)
          '${String.fromCharCode(0x41 + at % 26)}${at ~/ 26 + 1}',
      ]);
      final before = ImportDialog.debugSettingsWorkedOut;
      tester.widget<ImportFileTable>(table).onStand(paths[1]);
      await tester.pump();
      return ImportDialog.debugSettingsWorkedOut - before;
    }

    final fewer = await asksOver(40);
    expect(
      tester.widget<ImportFileTable>(table).metrics,
      isNotNull,
      reason: 'measured with the room for it, and not again',
    );
    expect(
      find.byType(LayerMarkChip),
      isNot(findsNWidgets(40)),
      reason: '⛔fixture: the rows past these are out of sight',
    );
    expect(await asksOver(52) - fewer, 12);
  });

  // 1500 pictures of one run took a redraw 20 ms every 0.2 s till the last of
  // them was read, and every one read asked all the others (card
  // a-run-being-read-asks-all-its-pictures-at-every-question).
  testWidgets('🎯a run being read is asked how far it is by one of its '
      'pictures, however many it has', (tester) async {
    final read = ImportDialog.readSize;
    addTearDown(() => ImportDialog.readSize = read);
    final held = Completer<CanvasSize?>();
    addTearDown(() => held.complete(null));

    Future<int> asksOver(int pictures) async {
      // All but the last are read.
      var lastAsked = false;
      ImportDialog.readSize = (path, hold) {
        if (!path.endsWith('A$pictures.png')) {
          return Future.value(const CanvasSize(width: 8, height: 8));
        }
        lastAsked = true;
        return held.future;
      };
      await tester.pumpWidget(const SizedBox());
      final folder = temp.createTempSync();
      final first = (await tester.runAsync(() async {
        final first = await writeSolidPng(folder, 'A1.png');
        for (var at = 2; at <= pictures; at += 1) {
          File(first).copySync('${folder.path}/A$at.png');
        }
        return first;
      }))!;
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportDialog(session: session, initialPaths: [first]),
          ),
        ),
      );
      expect(await settleAsync(tester, () => lastAsked), isTrue);
      // The redraw that shows what was read is past.
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<ImportFileTable>(table).rows.single.reading,
        isTrue,
        reason: '⛔fixture: the last of its sizes is not read',
      );
      final before = ImportDialog.debugSizesAskedFor;
      tester.element(find.byType(ImportDialog)).markNeedsBuild();
      await tester.pump();
      return ImportDialog.debugSizesAskedFor - before;
    }

    final fewer = await asksOver(4);
    expect(fewer, greaterThan(0));
    expect(await asksOver(40), fewer);
  });

  testWidgets('a name is read by the letters the work reads a correction by '
      'now, not by the ones it had as the file was listed', (tester) async {
    final (session, paths) = await open(tester, ['A1x']);
    LayerRevise? revise() => tester
        .widget<LayerMarkChip>(
          find.byWidgetPredicate(
            (widget) =>
                widget is LayerMarkChip &&
                widget.layerId == LayerId(paths.single),
          ),
        )
        .mark
        .revise;
    expect(revise(), isNull);

    session.projectSettings.setLabelWords(
      LabelWords.none.withSuffixes(LayerRevise.animationDirector, ['x']),
    );
    tester.element(find.byType(ImportDialog)).markNeedsBuild();
    await tester.pump();
    expect(revise(), LayerRevise.animationDirector);
  });
}
