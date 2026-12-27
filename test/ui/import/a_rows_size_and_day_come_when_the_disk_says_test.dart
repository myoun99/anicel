import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/services/persistence/asked_of_the_disk.dart'
    show filesWeighed;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/byte_size_label.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🔬the-import-window-asks-each-files-size-and-day-on-the-screens-thread
/// (2026-12-28): the window asked the disk how long each file was and when
/// it was written as it built its rows, and a run's row asked for every
/// picture of it — 1500 on a shared folder stood it still for a second. A
/// worker asks now, and the row says them when it has.
void main() {
  late Directory temp;
  setUpAll(loadTheAppFaces);
  setUp(() => temp = Directory.systemTemp.createTempSync('anicel-weighed'));
  tearDown(() => deleteTempQuietly(temp));

  /// A picture named [name], [longer] bytes past what one takes.
  Future<String> picture(String name, {required int longer}) async {
    final path = await writeSolidPng(temp, '$name.png');
    File(path).writeAsBytesSync(List.filled(longer, 0), mode: FileMode.append);
    return path;
  }

  Future<void> open(WidgetTester tester, List<String> paths) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    tester.view.physicalSize = const Size(1800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: session, initialPaths: paths),
        ),
      ),
    );
  }

  ImportFileRow rowOf(WidgetTester tester, String path) => tester
      .widget<ImportFileTable>(find.byType(ImportFileTable))
      .rows
      .singleWhere((row) => row.path == path);

  void onWorkers() {
    final corpus = debugWorkersRunHere;
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = corpus);
  }

  testWidgets('🚨the window stands before the disk has said a word, and each '
      'row says its file\'s size and day once it has — a file that is not '
      'there weighs nothing', (tester) async {
    onWorkers();
    final gone = '${temp.path}/gone.png';
    final there = (await tester.runAsync(
      () => picture('there', longer: 5000),
    ))!;
    File(there).setLastModifiedSync(DateTime(2026, 3, 7, 12));

    await open(tester, [there, gone]);

    for (final path in [there, gone]) {
      final row = rowOf(tester, path);
      expect((row.size, row.modified), ('', ''), reason: 'asked, not told');
    }
    expect(
      await settleAsync(tester, () => rowOf(tester, there).size.isNotEmpty),
      isTrue,
    );
    final told = rowOf(tester, there);
    expect(told.size, byteSizeLabel(File(there).lengthSync()));
    expect(told.modified, '03-07');
    expect(
      (rowOf(tester, gone).size, rowOf(tester, gone).modified),
      (byteSizeLabel(0), ''),
      reason: 'said in the same pass',
    );
    await settleLoadedPages(tester);
  });

  testWidgets('🚨each file is asked of once, however often the rows are '
      'drawn and whichever way a run spells it', (tester) async {
    final paths = (await tester.runAsync(
      () async => [
        for (final (at, name) in ['A1', 'A2', 'A3', 'B'].indexed)
          await picture(name, longer: 3000 * (at + 1)),
      ],
    ))!;
    final others = IOOverrides.current!;
    final asked = <String>[];
    addTearDown(() => IOOverrides.global = others);
    IOOverrides.global = _WeighingsHeard(others, asked.add);

    // A run's row, named by its first; and its second handed in beside it.
    await open(tester, [paths.first, paths.last]);
    expect(
      await settleAsync(tester, () => rowOf(tester, paths.first).size != ''),
      isTrue,
    );
    for (final path in [paths.last, paths.first]) {
      tester.widget<ImportFileTable>(find.byType(ImportFileTable)).onStand(path);
      await tester.pump();
    }
    await settleLoadedPages(tester);

    expect([
      for (final path in asked) path.split(RegExp(r'[/\\]')).last,
    ], unorderedEquals(['A1.png', 'A2.png', 'A3.png', 'B.png']));
    expect(
      rowOf(tester, paths.first).size,
      byteSizeLabel([
        for (final path in paths.take(3)) File(path).lengthSync(),
      ].reduce((sum, bytes) => sum + bytes)),
      reason: 'the run\'s pictures, together',
    );
  });

  testWidgets('a window closed before the disk answers hears nothing of it', (
    tester,
  ) async {
    onWorkers();
    final path = (await tester.runAsync(() => picture('A', longer: 10)))!;
    await open(tester, [path]);
    expect(rowOf(tester, path).size, '', reason: '⛔전제: not answered yet');

    await tester.pumpWidget(const SizedBox());
    // Asked after the window's, twice over: its answer is in by then.
    await tester.runAsync(() async {
      await filesWeighed([path]);
      await filesWeighed([path]);
    });
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  for (final language in AppLanguage.values) {
    testWidgets('${language.name}: the size and the day keep their room from '
        'the start — one said moves no column', (tester) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (at) {
              context = at;
              return const SizedBox();
            },
          ),
        ),
      );
      (double, double) roomFor({String size = '', String modified = ''}) {
        final metrics = ImportTableMetrics.of(
          context,
          rows: [
            ImportFileRow(
              path: 'a.png',
              name: 'a',
              extension: 'png',
              modified: modified,
              size: size,
              resolution: '',
            ),
          ],
          columns: const [],
        );
        return (metrics.modifiedWidth, metrics.sizeWidth);
      }

      final before = roomFor();
      const megabyte = 1024 * 1024;
      for (final bytes in [
        0,
        888 * 1024,
        megabyte - 1,
        888 * megabyte,
        1023 * megabyte,
        888.8 * 1024 * megabyte ~/ 1,
      ]) {
        final size = byteSizeLabel(bytes);
        expect(roomFor(size: size), before, reason: size);
      }
      for (var day = DateTime(2028); day.year == 2028;) {
        final said =
            '${'${day.month}'.padLeft(2, '0')}-${'${day.day}'.padLeft(2, '0')}';
        expect(roomFor(modified: said), before, reason: said);
        day = DateTime(day.year, day.month, day.day + 1);
      }
    });
  }
}

/// The run's own temp ([_others]), and each file weighed told to [heard].
final class _WeighingsHeard extends IOOverrides {
  _WeighingsHeard(this._others, this.heard);

  final IOOverrides _others;
  final void Function(String path) heard;

  @override
  Directory getSystemTempDirectory() => _others.getSystemTempDirectory();

  @override
  FileStat statSync(String path) {
    heard(path);
    return super.statSync(path);
  }
}
