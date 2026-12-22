import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/export/received_tdts.dart';
import 'package:anicel/src/services/export/tdts_builder.dart'
    show tdtsFileIdentifier;
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/export_format_pick.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️I-231-Q1 (유저 2026-12-20) 「받은 TDTS 에 새 탭으로 더하기」, 「탭이름은
/// 고른라벨. LO연출 이런식으로 문제없음」: the file is picked at each export,
/// the tab goes on the sheet of its cut, the file handed over is never
/// written over, and a tab of the name there already is asked about.
void main() {
  const loDirection = LayerMark(
    process: LayerProcess.layout,
    revise: LayerRevise.direction,
  );

  late Directory temp;
  late Directory out;
  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('anicel-tdts-tab');
    out = Directory('${temp.path}/out')..createSync();
  });
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    FolderPicker.debugFilePicker = null;
    ProviderDocuments.debugReset();
    deleteTempQuietly(temp);
  });

  /// [cuts] by name: a KEY row A of two cels each.
  EditorSessionManager film({List<String> cuts = const ['301']}) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: const CanvasSize(width: 32, height: 18),
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              for (final cut in cuts)
                Cut(
                  id: CutId(cut),
                  name: cut,
                  duration: 4,
                  canvasSize: const CanvasSize(width: 8, height: 8),
                  layers: [
                    Layer(
                      id: LayerId('$cut-a'),
                      name: 'A',
                      frames: [
                        for (final name in ['1', '2'])
                          Frame(
                            id: FrameId('$cut-a$name'),
                            duration: 1,
                            name: name,
                          ),
                      ],
                      mark: const LayerMark(process: LayerProcess.key),
                    ),
                    createCameraLayer(cutId: CutId(cut)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// A file handed over at [path] under [temp], its sheets as `cut: tabs`.
  File handed(String path, Map<String, List<String>> sheets) =>
      File('${temp.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '$tdtsFileIdentifier\n${const JsonEncoder.withIndent('  ').convert({
            'timeSheets': [
              for (final MapEntry(key: cut, value: tabs) in sheets.entries)
                {
                  'header': {'cut': cut},
                  'timeTables': [
                    for (final tab in tabs) {'name': tab, 'theirs': true},
                  ],
                },
            ],
            'version': 11,
          })}\n',
        );

  /// What the pick answers, and how often it was asked.
  var asked = 0;
  void picks(List<File>? files) {
    asked = 0;
    FolderPicker.debugFilePicker =
        ({required acceptedTypeGroups, required allowMultiple}) async {
          asked += 1;
          return files == null
              ? const [FolderGrant.cancelled()]
              : [
                  for (final file in files)
                    FolderGrant.granted(path: file.path, kind: GrantKind.file),
                ];
        };
  }

  Future<ExportDialogState> pumpCels(
    WidgetTester tester,
    EditorSessionManager session, {
    LayerMark label = loDirection,
    ExportScopeKind scope = ExportScopeKind.cut,
    Directory? into,
    bool asTab = true,
  }) async {
    AppExport.settings.value = AppExportSettings(
      lastSpecs: ExportTabSpecs(
        cels: CelsExportSpec(
          scope: scope,
          kinds: const {ExportCelKind.timesheet},
          label: label,
          sheetFormat: ExportTimesheetFormat.tdts,
          tdtsAsTab: asTab,
        ),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1880, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            formatAvailability: ExportFormatAvailability.permissive(),
            exportDirectoryPicker: () async => (into ?? out).path,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-cels')));
    await tester.pump();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  Finder keyed(String value) => find.byKey(ValueKey<String>(value));

  /// Runs [act], pressing [answer] in the window it opens, if any.
  Future<void> run(
    WidgetTester tester,
    Future<void> Function() act, {
    String? answer,
  }) async {
    await tester.runAsync(() async {
      var over = false;
      final acting = act().whenComplete(() => over = true);
      var answered = answer == null;
      for (var turn = 0; !over && turn < 400; turn += 1) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        await tester.pump();
        if (!answered && keyed(answer!).evaluate().isNotEmpty) {
          answered = true;
          await tester.tap(keyed(answer));
        }
      }
      expect(over, isTrue, reason: 'it ended');
      expect(answered, isTrue, reason: 'the window $answer stood in opened');
      await acting;
    });
    await tester.pump();
  }

  /// The files under [folder], by their names.
  List<String> filesIn(Directory folder) => [
    for (final file in folder.listSync().whereType<File>())
      file.uri.pathSegments.last,
  ]..sort();

  /// The sheets of the file [name] in [folder] as `cut: its tabs`.
  List<String> tabsOf(String name, {Directory? folder}) => [
    for (final (:cut, :tabs) in ReceivedTdts.read(
      File('${(folder ?? out).path}/$name').readAsStringSync(),
    )!.sheets)
      '$cut: ${tabs.join(' · ')}',
  ];

  String wordsOf(EditorSessionManager session, LayerMark label) =>
      label.abbreviationFor(session.languageSettings.value.notationLanguage);

  testWidgets('🎯the cut\'s timesheet goes into the file picked as one more '
      'tab, called by the label picked — and the file handed over stays as '
      'it was', (tester) async {
    final session = film();
    final theirs = handed('12.tdts', {
      '300': ['LO'],
      '301': ['LO'],
    });
    final before = theirs.readAsStringSync();
    picks([theirs]);
    final state = await pumpCels(tester, session);
    await run(tester, state.export);

    expect(asked, 1);
    expect(filesIn(out), ['_TS301.tdts']);
    final words = wordsOf(session, loDirection);
    expect(words, isNotEmpty);
    expect(tabsOf('_TS301.tdts'), ['300: LO', '301: LO · $words']);
    expect(theirs.readAsStringSync(), before);

    // Picked anew at each export.
    await run(tester, state.export);
    expect(asked, 2);
  });

  testWidgets('the tab is called as the label stands on its button, in the '
      'language the sheet is written in', (tester) async {
    final session = film();
    session.setLanguageSettings(
      session.languageSettings.value.copyWith(
        programLanguage: AppLanguage.ko,
        notationLanguage: AppLanguage.ja,
      ),
    );
    picks([
      handed('12.tdts', {
        '301': ['LO'],
      }),
    ]);
    final state = await pumpCels(tester, session);
    await run(tester, state.export);
    expect(tabsOf('_TS301.tdts'), ['301: LO · LO 演出']);
  });

  testWidgets('a file of a Drive with no path is read off a copy, which goes '
      '— and one that does not come is said', (tester) async {
    final theirs = handed('drive/doc-1', {
      '301': ['LO'],
    });
    final copies = <String>[];
    var comes = true;
    ProviderDocuments.debugChannel = (method, arguments) async {
      if (method != 'copyDocument') {
        return null;
      }
      final copy = arguments['destinationPath']! as String;
      copies.add(copy);
      if (!comes) {
        return {'status': 'refused'};
      }
      theirs.copySync(copy);
      return {'status': 'granted'};
    };
    FolderPicker.debugFilePicker =
        ({required acceptedTypeGroups, required allowMultiple}) async => const [
          FolderGrant.providerDocument(
            ProviderDocument(uri: 'content://drive/doc/1', name: '12.tdts'),
          ),
        ];
    final session = film();
    final state = await pumpCels(tester, session);
    await run(tester, state.export);
    expect(
      tabsOf('_TS301.tdts'),
      ['301: LO · ${wordsOf(session, loDirection)}'],
    );
    expect(copies, hasLength(1));
    expect(File(copies.single).existsSync(), isFalse);

    File('${out.path}/_TS301.tdts').deleteSync();
    comes = false;
    await run(tester, state.export, answer: 'app-notice-close');
    expect(filesIn(out), isEmpty);
  });

  testWidgets('a label of no stage leaves the tab its cut\'s name', (
    tester,
  ) async {
    picks([
      handed('12.tdts', {
        '301': ['LO'],
      }),
    ]);
    final state = await pumpCels(tester, film(), label: LayerMark.none);
    await run(tester, state.export);
    expect(tabsOf('_TS301.tdts'), ['301: LO · 301']);
  });

  for (final (answer, left) in [
    ('confirm', (String tab) => ['301: $tab · LO · ${tab}_2']),
    ('cancel', (String tab) => ['301: $tab · LO']),
  ]) {
    testWidgets('🎯a tab of the name there already is asked about: $answer', (
      tester,
    ) async {
      final session = film();
      final tab = wordsOf(session, loDirection);
      picks([
        handed('12.tdts', {
          '301': [tab, 'LO'],
        }),
      ]);
      final state = await pumpCels(tester, session);
      await run(
        tester,
        state.export,
        answer: 'tdts-tab-taken-$answer-button',
      );
      expect(tabsOf('_TS301.tdts'), left(tab));
      expect(
        File('${out.path}/_TS301.tdts').readAsStringSync().contains(
          '"theirs": true',
        ),
        isTrue,
        reason: 'the other tab is theirs still',
      );
    });
  }

  testWidgets('⛔backing out of the pick, or picking what is no TDTS, '
      'exports nothing — the second said', (tester) async {
    final state = await pumpCels(tester, film());
    picks(null);
    await run(tester, state.export);
    expect(asked, 1);
    expect(filesIn(out), isEmpty);

    picks([File('${temp.path}/other.tdts')..writeAsStringSync('no sheet')]);
    final exporting = run(tester, state.export, answer: 'app-notice-close');
    await exporting;
    expect(filesIn(out), isEmpty);
  });

  for (final (label, named) in [(loDirection, true), (LayerMark.none, false)]) {
    testWidgets('🎯a file of its own calls its tab by the label picked too, '
        'and by its cut where that names none: ${named ? 'LO 연출' : 'none'}', (
      tester,
    ) async {
      // 판단 = 관제 2026-12-20: 「새 파일의 탭 이름: 고른 라벨로 … 라벨
      // 없음이면 지금처럼 컷 이름」.
      picks(null);
      final session = film();
      final state = await pumpCels(
        tester,
        session,
        label: label,
        asTab: false,
      );
      await run(tester, state.export);
      expect(asked, 0, reason: 'a new file asks for none');
      expect(
        tabsOf('_TS301.tdts'),
        ['301: ${named ? wordsOf(session, label) : '301'}'],
      );
    });
  }

  testWidgets('where no file picked has the cut it is a file of its own, '
      'and that is said', (tester) async {
    final session = film();
    picks([
      handed('12.tdts', {
        '12': ['LO'],
      }),
    ]);
    final state = await pumpCels(tester, session);
    await run(tester, state.export);
    expect(tabsOf('_TS301.tdts'), ['301: ${wordsOf(session, loDirection)}']);
    await tester.pump();
    expect(keyed('export-left-out-notice'), findsOneWidget);
  });

  // A project's timesheets go out in a folder a cut.
  for (final (asked, scope, cuts, under) in [
    ('a lone file\'s place', ExportScopeKind.cut, const ['301'], 'in'),
    (
      'a folder for several',
      ExportScopeKind.project,
      const ['301', '302'],
      'in/301',
    ),
  ]) {
    testWidgets('🚨the file handed over is never written over: asked $asked, '
        'ours takes a name beside it', (tester) async {
      final theirs = handed('$under/_TS301.tdts', {
        '301': ['LO'],
      });
      final before = theirs.readAsStringSync();
      picks([theirs]);
      final session = film(cuts: cuts);
      final state = await pumpCels(
        tester,
        session,
        scope: scope,
        into: Directory('${temp.path}/in'),
      );
      await run(tester, state.export);
      expect(theirs.readAsStringSync(), before);
      expect(filesIn(theirs.parent), ['_TS301.tdts', '_TS301_2.tdts']);
      expect(
        tabsOf('_TS301_2.tdts', folder: theirs.parent),
        ['301: LO · ${wordsOf(session, loDirection)}'],
      );
    });
  }

  testWidgets('a job of the queue keeps the file picked as it was queued, '
      'and the tab it was asked about', (tester) async {
    final session = film();
    picks([
      handed('12.tdts', {
        '301': ['LO'],
      }),
    ]);
    final state = await pumpCels(tester, session);
    await run(tester, state.addToQueue);
    expect(asked, 1);
    final tab = wordsOf(session, loDirection);
    session.setLanguageSettings(
      session.languageSettings.value.copyWith(
        notationLanguage: AppLanguage.fr,
      ),
    );
    expect(wordsOf(session, loDirection), isNot(tab), reason: 'the fixture');
    // Another is picked for an export of its own in between.
    picks([
      handed('13.tdts', {
        '302': ['LO'],
      }),
    ]);
    await run(tester, state.export);
    expect(tabsOf('_TS301.tdts'), ['301: ${wordsOf(session, loDirection)}']);
    await run(tester, state.runQueue);
    expect(asked, 1, reason: 'the job was asked as it was queued');
    expect(tabsOf('_TS301.tdts'), ['301: LO · $tab']);
  });

  testWidgets('새 파일 · 기존 파일에 탭으로 stand under every format, live '
      'under the TDTS alone', (tester) async {
    final session = film();
    final state = await pumpCels(tester, session);
    picks([
      handed('12.tdts', {
        '301': ['LO'],
      }),
    ]);
    await run(tester, state.export);
    expect(tabsOf('_TS301.tdts').single, startsWith('301: LO · '));
    final fold = find.text(AppText.strings.exTimesheetFormat);
    if (keyed('export-tsformat-tdts-new').evaluate().isEmpty) {
      await tester.ensureVisible(fold);
      await tester.tap(fold);
      await tester.pumpAndSettle();
    }
    Future<void> press(String key) async {
      await tester.ensureVisible(keyed(key));
      await tester.pump();
      await tester.tap(keyed(key), warnIfMissed: false);
      await tester.pump();
    }

    expect(state.debugSpecs.cels.tdtsAsTab, isTrue);
    await press('export-tsformat-tdts-new');
    expect(state.debugSpecs.cels.tdtsAsTab, isFalse);
    picks(null);
    await run(tester, state.export);
    expect(asked, 0, reason: 'a new file asks for none');
    expect(tabsOf('_TS301.tdts'), ['301: ${wordsOf(session, loDirection)}']);

    await pickPaperFormat(tester, 'export-tsformat', 'xdts');
    expect(keyed('export-tsformat-tdts-tab'), findsOneWidget);
    await press('export-tsformat-tdts-tab');
    expect(state.debugSpecs.cels.tdtsAsTab, isFalse, reason: 'dead there');
  });
}
