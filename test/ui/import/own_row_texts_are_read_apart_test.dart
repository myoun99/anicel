import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/persistence/app_accent_settings_store.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/import/own_row_texts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';

/// 🚨WHAT THE IMPORT WINDOW'S ROWS OF THEIR OWN HOLD IS READ BY A WORKER
/// (card sound-export-trim-and-sheets-use-the-disk-on-the-screens-thread): a
/// settings file's text and a digital timesheet's — by the door before it
/// opens the window, or, one the window was not told of, by the window once
/// it stands. ↩️The window read them as it listed them, and one a cloud
/// drive had yet to bring down stood the app still.
void main() {
  late Directory temp;

  /// Every file this isolate waited for the disk to open or to read.
  late List<String> waits;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('anicel-own-row-texts');
    waits = [];
    debugWorkersRunHere = false;
    AppFile.debugWaitsHere = waits.add;
  });
  tearDown(() {
    debugWorkersRunHere = true;
    AppFile.debugWaitsHere = null;
    deleteTempQuietly(temp);
  });

  String file(String name, String holding) =>
      (File('${temp.path}/$name')..writeAsStringSync(holding)).path;

  test('of all that is handed in, those that are rows of their own — and an '
      'empty text for one that does not read', () async {
    final sheet = file('c012.tdts', 'a sheet');
    final settings = file('Mine.anisettings', 'settings');
    final gone = '${temp.path}/gone.xdts';

    final texts = await ownRowTextsOf([
      file('A1.png', 'a picture'),
      sheet,
      settings,
      gone,
    ]);

    expect(texts, {sheet: 'a sheet', settings: 'settings', gone: ''});
    expect(waits, isEmpty);
  });

  /// The window on the settings file at [path], told of it [texts].
  Future<void> open(WidgetTester tester, String path, OwnRowTexts texts) async {
    tester.view.physicalSize = const Size(1800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(
            session: session,
            initialPaths: [path],
            ownRowTexts: texts,
            putSettingsInPlace: (_, _) async {},
          ),
        ),
      ),
    );
  }

  int rows(WidgetTester tester) =>
      tester.widget<ImportFileTable>(find.byType(ImportFileTable)).rows.length;

  String aSettingsFile() => file(
    'Mine.anisettings',
    encodeSettingsFile({
      'accent_settings.json': {
        'version': AppAccentSettingsStore.version,
        'hue': 1,
      },
    }),
  );

  testWidgets('its rows stand in the window\'s first frame', (tester) async {
    final path = aSettingsFile();
    final texts = {path: File(path).readAsStringSync()};

    await open(tester, path, texts);

    expect(rows(tester), 1);
    expect(waits, isEmpty);
  });

  testWidgets('one the window was not told of stands once it is read', (
    tester,
  ) async {
    await open(tester, aSettingsFile(), const {});
    expect(rows(tester), 0, reason: '⛔premise: it is not read here');

    expect(await settleAsync(tester, () => rows(tester) == 1), isTrue);
    expect(waits, isEmpty);
  });
}
