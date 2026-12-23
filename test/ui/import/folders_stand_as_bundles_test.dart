import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/audio/conform_pcm_codec.dart'
    show encodeConform;
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/import/import_bundles.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/services/persistence/app_accent_settings_store.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/menu/opened_files_door.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/answered_drag_chip.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/import_rows.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// FOLDERS STAND AS BUNDLES IN THE IMPORT WINDOW.
///
/// 🗣️I-233 (유저 2026-12-21): 「컷이라는 항목이 폴더처럼 존재해서 거기다
/// 드래그해서 항목을 넣을수있게 … 폴더 타입이 폴더면 현재 컷에 그 폴더를
/// 만드는식이고, 타입이 컷이면 그거대로 새 컷을 만드는듯한? … 폴더열기는
/// 폴더 하나를 폴더타입 컷으로서 만들어서 들이도록」 — -Q1 「목록 안에
/// 폴더처럼」 · -Q2 「있으면 그 컷에, 없으면 새 컷」.
void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('anicel-bundles'));
  tearDown(() => deleteTempQuietly(temp));

  final strings = AppText.strings;

  /// A cel row called [name] with the drawings [numbers], six frames each.
  Layer row(String name, List<String> numbers) => Layer(
    id: LayerId('row-$name'),
    name: name,
    mark: const LayerMark(process: LayerProcess.key),
    frames: [
      for (final number in numbers)
        Frame(id: FrameId('$name-$number'), duration: 1, name: number),
    ],
    timeline: {
      for (final (index, number) in numbers.indexed)
        index * 6: TimelineExposure.drawing(
          FrameId('$name-$number'),
          length: 6,
        ),
    },
  );

  Cut cut(String name, [List<Layer> rows = const [], String? id]) => Cut(
    id: CutId('cut-${id ?? name}'),
    name: name,
    duration: 24,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: rows,
  );

  /// A folder of the disk called [name], with [pictures] right inside it and
  /// a timesheet of each of [sheets], all in one file.
  Future<String> folder(
    WidgetTester tester,
    String name,
    List<String> pictures, {
    List<Cut> sheets = const [],
  }) async {
    final at = Directory('${temp.path}/$name')..createSync(recursive: true);
    await tester.runAsync(() async {
      for (final (index, picture) in pictures.indexed) {
        await writeSolidPng(
          at,
          '$picture.png',
          rgba: (0x10 + index) << 24 | 0x2233FF,
        );
      }
    });
    if (sheets.isNotEmpty) {
      File('${at.path}/$name.tdts').writeAsStringSync(
        tdtsFileContent([
          for (final of in sheets)
            tdtsTimeSheet(
              cut: of,
              cutLabel: of.name,
              unnamedMark: InbetweenMark.two,
              instructionDefById: CameraInstructionSet.standard.defById,
            ),
        ]),
      );
    }
    return at.path;
  }

  /// The window on what the one door makes of [handed], over a project of
  /// [cuts], the first open.
  Future<({EditorSessionManager session, OpenProjects projects})> open(
    WidgetTester tester,
    List<String> handed, {
    required List<Cut> cuts,
    bool poolOnly = false,
    ImportLayerSpot? spot,
    ImportWindowInbox? inbox,
    void Function(EditorSessionManager session)? before,
  }) async {
    final sorted = await sortOpened([for (final at in handed) handedPath(at)]);
    final projects = OpenProjects(
      first: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [Track(id: const TrackId('t'), name: 'T', cuts: cuts)],
      ),
      openSession: (project) => EditorSessionManager(
        initialProject: project,
        audioConformStore: soundConformStore(),
      ),
      letGo: (session) => session.dispose(),
    );
    addTearDown(projects.dispose);
    before?.call(projects.active);
    tester.view.physicalSize = const Size(2700, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ImportDialog(
                  session: projects.active,
                  picked: intoTheImportWindow(sorted),
                  folders: foldersIntoTheImportWindow(sorted),
                  poolOnly: poolOnly,
                  spot: spot,
                  inbox: inbox,
                  putSettingsInPlace: (_, _) async {},
                  projects: projects,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return (session: projects.active, projects: projects);
  }

  ImportFileTable table(WidgetTester tester) =>
      tester.widget<ImportFileTable>(find.byType(ImportFileTable));

  /// The list as it reads: a bundle's line by its kind, what it is called,
  /// how many it has and where they go, and a row by its name and its place,
  /// set in under its bundle.
  List<String> lines(WidgetTester tester) {
    final shown = table(tester);
    final kind = shown.bundles?.kind;
    final into = shown.columns.singleWhere((column) => column.id == 'into');
    return [
      for (final row in shown.rows)
        if (row.bundle case final line?)
          '${kind!.cellWordOf(row.path)} ${line.name}'
              '${line.note.isEmpty ? '' : ' ‹${line.note}›'}'
              ' ${line.count} → ${line.into}'
        else
          '${row.inBundle == null ? '' : '  '}${row.name}${row.extension}'
              ' → ${into.cellWordOf(row.path)}',
    ];
  }

  String run(String first, String last, int count) =>
      '${strings.imRunSpan(first, last, count)}.png';

  /// The key of the bundle that is the [index]th of the list, and of the row
  /// called [name] in it.
  String bundleKey(WidgetTester tester, int index) => [
    for (final row in table(tester).rows)
      if (row.bundle != null) row.path,
  ][index];
  String rowKey(WidgetTester tester, String name, {String? under}) =>
      table(tester).rows
          .singleWhere(
            (row) =>
                row.name == name && (under == null || row.inBundle == under),
          )
          .path;

  /// The key of the first row in [bundle].
  String rowKeyIn(WidgetTester tester, String bundle) =>
      table(tester).rows.firstWhere((row) => row.inBundle == bundle).path;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> press(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await settle(tester);
  }

  Future<void> turnInto(
    WidgetTester tester,
    String bundle,
    ImportBundleKind kind,
  ) async {
    await press(tester, 'import-cell-bundle-kind-$bundle');
    await press(tester, 'import-option-bundle-kind-${kind.name}');
  }

  Future<void> import(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ImportDialog), findsNothing, reason: 'it is all in');
  }

  /// What [session]'s project holds, a line a cut: its rows of drawings from
  /// the top, each with its drawings by name — a dash for one of none — a
  /// folder's in brackets.
  List<String> made(EditorSessionManager session) {
    String rows(Cut cut, LayerId? folder) => [
      for (final row in cut.layers.reversed)
        if (row.folderId == folder)
          if (row.kind == LayerKind.folder)
            '${row.name}[${rows(cut, row.id)}]'
          else if (row.kind.holdsDrawings)
            '${row.name}'
                '(${[for (final cel in row.frames) cel.name ?? '-'].join(' ')})',
    ].join(' ');
    return [
      for (final cut
          in session.repository.requireProject().tracks.expand(
            (track) => track.cuts,
          ))
        '${cut.name}: ${rows(cut, null)}',
    ];
  }

  /// A mouse pressed on [from] and let go on [to].
  Future<TestGesture> dragOnto(
    WidgetTester tester,
    Finder from,
    Offset to, {
    bool letGo = true,
  }) async {
    final start = tester.getCenter(from);
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 4; step += 1) {
      await mouse.moveTo(Offset.lerp(start, to, step / 4)!);
      await tester.pump();
    }
    if (letGo) {
      await mouse.up();
      await settle(tester);
    }
    return mouse;
  }

  Finder nameOf(String key) => find.byKey(ValueKey<String>('import-name-$key'));

  testWidgets('🎯two folders opened together stand as a bundle each, of the '
      'cut its name says — one there is, one there is not — and what is in '
      'each comes into its own, in one undo step', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'c014', ['A1', 'A2', 'BG']),
        await folder(tester, '016_gen', ['A1', 'A2', 'A3']),
      ],
      cuts: [
        cut('1'),
        cut('16', [
          row('X', ['1']),
        ]),
      ],
    )).session;

    expect(lines(tester), [
      '${strings.tlCut} 14 ‹c014› ${strings.imBundleRows(2)}'
          ' → ${strings.imIntoNewCutOf('14')}',
      '  ${run('A1', 'A2', 2)} → ${strings.imIntoNewLayer}',
      '  BG.png → ${strings.imIntoNewLayer}',
      '${strings.tlCut} 16 ‹016_gen› ${strings.imBundleRows(1)}'
          ' → ${strings.imIntoThatCut('16')}',
      '  ${run('A1', 'A3', 3)} → ${strings.imIntoNewLayer}',
    ]);

    await import(tester);
    expect(made(session), [
      '1: ',
      '14: BG(-) A(1 2)',
      '16: A(1 2 3) X(1)',
    ]);
    session.historyManager.undo();
    expect(made(session), ['1: ', '16: X(1)']);
  });

  testWidgets('two folders of one cut that is not there come into the one '
      'made for the first', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(tester, '003_gen', ['A1', 'A2']),
        await folder(tester, '3_ref', ['B1']),
      ],
      cuts: [cut('1')],
    )).session;
    await import(tester);
    expect(made(session), ['1: ', '3: B(1) A(1 2)']);
  });

  testWidgets('pictures in a bundle fill the blank cels of ITS cut, not of '
      'the one open', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'c007', ['A1', 'A2']),
      ],
      cuts: [
        cut('1', [
          row('A', ['1', '2']),
        ]),
        cut('7', [
          row('A', ['1', '2', '3']).copyWith(id: const LayerId('of-7')),
        ]),
      ],
      before: (session) {
        final open = session.requireActiveCut;
        standUpTheCanvasOn(
          session,
          session.brushFrameKeyForCut(
            open,
            open.layers.single.id,
            open.layers.single.frames.first.id,
          ),
        );
      },
    )).session;
    expect(lines(tester).last, endsWith(strings.imIntoBlankCelsOf('A')));
    await import(tester);
    expect(made(session), ['1: A(1 2)', '7: A(1 2 3)']);
    bool drawnOn(int at) {
      final its = session.repository.requireProject().tracks.single.cuts[at];
      final rowA = its.layers.single;
      return rowA.frames.take(2).every(
        (cel) => session.layerStack.celHoldsAPicture(its, rowA.id, cel.id),
      );
    }

    expect([drawnOn(0), drawnOn(1)], [false, true]);
  });

  testWidgets('a sound in a bundle lies under the bundle\'s cut, made first '
      'where nothing else in it makes one', (tester) async {
    final sound = encodeConform(
      samples: Float32List(480),
      channels: 1,
      sampleRate: 48000,
    );
    final folders = [
      // Listed first, the sound: the pictures make the cut all the same.
      await folder(tester, 'c030', ['B1', 'B2', 'B3']),
      await folder(tester, 'c031', const []),
      await folder(tester, 'c032', ['B1', 'B2', 'B3']),
    ];
    for (final at in folders.take(2)) {
      File('$at/A.wav').writeAsBytesSync(sound);
    }
    final session = (await open(tester, folders, cuts: [cut('1')])).session;
    await import(tester);
    expect(made(session), ['1: ', '30: B(1 2 3)', '31: ', '32: B(1 2 3)']);
    // The first is longer than its cut: the next goes to the row under it.
    final starts = [
      for (final row in session.activeTrack.seLayers)
        for (final MapEntry(key: at, value: block) in row.timeline.entries)
          if (!block.ghost) at,
    ];
    final [_, both, alone, silent] = session.activeTrack.cuts;
    expect(starts, [
      for (final cut in [both, alone])
        session.trackFrameAxis().entryFor(cut.id)!.startFrame,
    ]);
    expect(alone.duration, isNot(silent.duration), reason: '⛔premise');
    expect(both.duration, silent.duration, reason: 'as long as its pictures');
  });

  testWidgets('a run moves with every picture handed in of it — and a '
      'setting\'s row goes in no bundle', (tester) async {
    final loose = await folder(tester, 'loose', ['A1', 'A2', 'A3']);
    final settings = File('${temp.path}/Mine.anisettings')
      ..writeAsStringSync(
        encodeSettingsFile({
          'accent_settings.json': {
            'version': AppAccentSettingsStore.version,
            'hue': 1,
          },
        }),
      );
    final session = (await open(
      tester,
      [for (final at in ['A1', 'A2', 'A3']) '$loose/$at.png', settings.path],
      cuts: [cut('1')],
    )).session;
    await press(tester, 'import-empty-bundle');
    final bundle = bundleKey(tester, 0);
    final verbs = table(tester).bundles!;
    final [row, setting] = [
      for (final row in table(tester).rows)
        if (row.bundle == null) row.path,
    ];
    expect(setting, contains('Mine.anisettings#'), reason: '⛔premise');
    expect(verbs.takes([setting], bundle), isFalse);
    expect(verbs.takes([row, setting], bundle), isTrue);
    verbs.onMoved([row, setting], bundle);
    await settle(tester);
    expect(
      [for (final row in table(tester).rows) (row.path, row.inBundle)],
      [(setting, null), (bundle, null), (row, bundle)],
    );
    await press(tester, 'import-switch-$setting');
    await import(tester);
    expect(made(session), ['1: ', '2: A(1 2 3)'], reason: 'the next name');
  });

  testWidgets('a folder whose name says no number makes a cut of its name — '
      'and opened again, goes there', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(tester, '참고', ['A1']),
        await folder(tester, 'LO', ['B1'], sheets: [cut('')]),
      ],
      cuts: [
        cut('1'),
        cut('참고', [
          row('X', ['1']),
        ]),
      ],
    )).session;
    expect(
      [
        for (final row in table(tester).rows)
          if (row.bundle case final line?) (line.name, line.note, line.into),
      ],
      [
        ('', '참고', strings.imIntoThatCut('참고')),
        ('', 'LO', strings.imIntoNewCutOf('LO')),
      ],
    );
    await import(tester);
    expect(made(session), ['1: ', 'LO: B(1)', '참고: A(1) X(1)']);
  });

  for (final (stoodIn, place, after) in const [
    ('1', 1, ['1: ', '3: A(1)', '3: ']),
    ('again', 2, ['1: ', '3: ', '3: A(1)']),
  ]) {
    testWidgets('of two cuts called the same, its line says which one it goes '
        'in — the open one, or the first: stood in $stoodIn', (tester) async {
      final session = (await open(
        tester,
        [
          await folder(tester, 'c003', ['A1']),
        ],
        cuts: [cut('1'), cut('3'), cut('3', const [], 'again')],
        before: (session) => session.selectCut(CutId('cut-$stoodIn')),
      )).session;
      final line = table(tester).rows.first.bundle!;
      expect(line.into, strings.imIntoOneOfThoseCuts('3', place, 2));
      await import(tester);
      expect(made(session), after);
    });
  }

  testWidgets('and says no more than its name where the two are told apart by '
      'that', (tester) async {
    await open(
      tester,
      [
        await folder(tester, 'c003', ['A1']),
      ],
      cuts: [cut('1'), cut('3'), cut('003')],
    );
    expect(table(tester).rows.first.bundle!.into, strings.imIntoThatCut('3'));
  });

  testWidgets('a run of one picture handed in, set apart in a bundle, has the '
      'others there as well', (tester) async {
    final loose = await folder(tester, 'loose', ['A1', 'A2', 'A3']);
    await open(tester, ['$loose/A2.png'], cuts: [cut('1')]);
    await press(tester, 'import-empty-bundle');
    final bundle = bundleKey(tester, 0);
    final a = table(tester).rows.first.path;
    table(tester).bundles!.onMoved([a], bundle);
    await settle(tester);
    table(tester).columns
        .singleWhere((column) => column.id == importBundleColumnId)
        .onPick([a], false);
    await settle(tester);
    expect(
      [
        for (final row in table(tester).rows)
          if (row.bundle == null) (row.name, row.inBundle),
      ],
      [('A1', bundle), ('A2', bundle), ('A3', bundle)],
    );
  });

  testWidgets('one picture of a run is dragged out by itself once the run is '
      'set apart — and together again, it is back with the rest', (
    tester,
  ) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'c003', ['A1', 'A2', 'A3']),
        await folder(tester, 'c004', ['B1']),
      ],
      cuts: [cut('1')],
    )).session;
    final [three, four] = [bundleKey(tester, 0), bundleKey(tester, 1)];
    List<(String, String?)> rows() => [
      for (final row in table(tester).rows)
        if (row.bundle == null) (row.name, row.inBundle),
    ];
    void runs(String key, bool together) => table(tester).columns
        .singleWhere((column) => column.id == importBundleColumnId)
        .onPick([key], together);

    runs(rowKeyIn(tester, three), false);
    await settle(tester);
    expect(rows(), [('A1', three), ('A2', three), ('A3', three), ('B1', four)]);

    table(tester).bundles!.onMoved([rowKey(tester, 'A2')], four);
    await settle(tester);
    expect(
      rows(),
      unorderedEquals([
        ('A1', three),
        ('A3', three),
        ('A2', four),
        ('B1', four),
      ]),
    );
    runs(rowKey(tester, 'A2'), true);
    await settle(tester);
    expect(rows(), [(strings.imRunSpan('A1', 'A3', 3), three), ('B1', four)]);

    runs(rowKeyIn(tester, three), false);
    await settle(tester);
    table(tester).bundles!.onMoved([rowKey(tester, 'A2')], four);
    await settle(tester);
    await import(tester);
    expect(made(session), ['1: ', '3: A(3) A(1)', '4: B(1) A(2)']);
  });

  testWidgets('a folder\'s name longer than its room is cut off short of the '
      'count beside it', (tester) async {
    await open(
      tester,
      [
        await folder(tester, '아주아주긴이름의폴더라서칸을다채우고도남는다', ['A1']),
      ],
      cuts: [cut('1')],
    );
    final key = bundleKey(tester, 0);
    Rect of(String part) =>
        tester.getRect(find.byKey(ValueKey<String>('import-bundle-$part-$key')));
    expect(of('into').left - of('count').right, greaterThanOrEqualTo(6));
  });

  testWidgets('a pool that has a folder of the bundle\'s name takes its files '
      'there', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'ref', ['A1']),
      ],
      cuts: [cut('2')],
      poolOnly: true,
      before: (session) => session.mediaPool.renameMediaFolder(
        session.mediaPool.addMediaFolder(),
        'ref',
      ),
    )).session;
    await import(tester);
    final pool = session.mediaPool;
    expect(pool.mediaFolders, hasLength(1));
    expect(pool.mediaAssets.single.folderId, pool.mediaFolders.single.id);
  });

  testWidgets('the line of a bundle just made is in sight, past a list '
      'longer than the window', (tester) async {
    final loose = await folder(tester, 'loose', [
      for (var i = 0; i < 60; i += 1)
        'x${String.fromCharCode(97 + i ~/ 26)}${String.fromCharCode(97 + i % 26)}',
    ]);
    await open(
      tester,
      [
        for (final each in Directory(loose).listSync())
          each.path.replaceAll(r'\', '/'),
      ],
      cuts: [cut('1')],
    );
    expect(table(tester).rows, hasLength(60));
    await press(tester, 'import-empty-bundle');
    expect(
      find.byKey(
        ValueKey<String>('import-bundle-count-${bundleKey(tester, 0)}'),
      ).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('a number typed for a bundle is its cut\'s, whatever its sheet '
      'writes', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(
          tester,
          'c021',
          ['A1', 'A2'],
          sheets: [
            cut('21', [
              row('A', ['1', '2']),
            ]),
          ],
        ),
      ],
      cuts: [cut('2')],
    )).session;
    final bundle = bundleKey(tester, 0);
    await press(tester, 'import-bundle-name-$bundle');
    await tester.enterText(
      find.byKey(const ValueKey<String>('import-bundle-name-text-field')),
      '30',
    );
    await press(tester, 'import-bundle-name-ok-button');
    expect(lines(tester), [
      '${strings.tlCut} 30 ‹c021› ${strings.imBundleRows(2)}'
          ' → ${strings.imIntoNewCutOf('30')}',
      '  ${run('A1', 'A2', 2)} → ${strings.imIntoNewLayer}',
      '  c021.tdts → ${strings.panelTimesheet}',
    ]);
    await import(tester);
    expect(made(session), ['2: ', '30: A(1 2)']);
  });

  testWidgets('🎯a new layer in no bundle goes in the cut stood in, whatever '
      'cut a row before it made', (tester) async {
    // 🗣️유저 2026-12-21: 「컷3의 BG를 새 컷으로 하고, 이후 항목을 새
    // 레이어로 하면 이후 항목은 컷2에 들어가고 컷3엔 BG만 생기는게 동작의
    // 일관성임」.
    final at = await folder(tester, 'loose', ['BG', 'effect']);
    final session = (await open(
      tester,
      ['$at/BG.png', '$at/effect.png'],
      cuts: [cut('2')],
    )).session;
    final bg = rowKey(tester, 'BG');
    await press(tester, 'import-cell-into-$bg');
    await press(
      tester,
      'import-option-into-${ImportDestination.newCut.name}',
    );
    expect(lines(tester), [
      'BG.png → ${strings.imIntoNewCut}',
      'effect.png → ${strings.imIntoNewLayer}',
    ]);

    await import(tester);
    expect(made(session), ['2: effect(-)', 'BG: BG(-)']);
  });

  testWidgets('a bundle turned into a folder is one in the cut stood in, its '
      'rows inside', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'ref', ['A1', 'B1']),
      ],
      cuts: [
        cut('2', [
          row('X', ['1']),
        ]),
      ],
    )).session;
    await turnInto(tester, bundleKey(tester, 0), ImportBundleKind.folder);
    expect(
      lines(tester).first,
      '${strings.tlKindFolder} ref ${strings.imBundleRows(2)}'
      ' → ${strings.imIntoCutsFolder('ref')}',
    );

    await import(tester);
    expect(made(session), ['2: ref[B(1) A(1)] X(1)']);
  });

  testWidgets('one turned into media registers its files in a folder of the '
      'pool, and places nothing', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'ref', ['A1', 'A2'], sheets: [cut('9')]),
      ],
      cuts: [cut('2')],
    )).session;
    final bundle = bundleKey(tester, 0);
    await turnInto(tester, bundle, ImportBundleKind.media);
    expect(lines(tester), [
      '${strings.panelMedia} ref ${strings.imBundleRows(3)}'
          ' → ${strings.imIntoMediaFolder('ref')}',
      '  A1.png → ${strings.panelMedia}',
      '  A2.png → ${strings.panelMedia}',
      '  ref.tdts → ${strings.imExcluded}',
    ]);
    final sheet = rowKey(tester, 'ref');
    expect(table(tester).switchOf!(sheet), (on: false, locked: true));

    await import(tester);
    expect(made(session), ['2: ']);
    final pool = session.mediaPool;
    expect(
      [
        for (final asset in pool.mediaAssets)
          (asset.name, pool.mediaFolders.byId(asset.folderId)?.name),
      ],
      [('A1', 'ref'), ('A2', 'ref')],
    );
  });

  testWidgets('what a bundle says for its rows is not theirs: one answered in '
      'it goes, let out, where it went before', (tester) async {
    await open(
      tester,
      [
        await folder(tester, 'ref', ['A1']),
      ],
      cuts: [cut('2')],
    );
    final bundle = bundleKey(tester, 0);
    await turnInto(tester, bundle, ImportBundleKind.media);
    final a = rowKey(tester, 'A1');
    ImportColumn<Object?> column(String id) =>
        table(tester).columns.singleWhere((column) => column.id == id);
    final file = column('file');
    final other = file.values.firstWhere((value) => value != file.valueOf(a));
    file.onPick([a], other);
    await settle(tester);
    expect(column('file').valueOf(a), other, reason: '⛔premise');

    await press(tester, 'import-bundle-let-out-$bundle');
    expect(lines(tester), ['A1.png → ${strings.imIntoNewLayer}']);
  });

  testWidgets('one turned into a new project is one project of one cut, the '
      'sheet\'s with everything on it', (tester) async {
    final opened = await open(
      tester,
      [
        await folder(
          tester,
          'c021',
          ['A1', 'A2', 'B1'],
          sheets: [
            cut('21', [
              row('A', ['1', '2']),
              row('B', ['1']),
            ]),
          ],
        ),
      ],
      cuts: [cut('2')],
    );
    await turnInto(tester, bundleKey(tester, 0), ImportBundleKind.newProject);

    await import(tester);
    expect(made(opened.session), ['2: ']);
    expect(opened.projects.sessions, hasLength(2));
    expect(made(opened.projects.sessions.last), ['21: B(1) A(1 2)']);
  });

  testWidgets('the sheets of a file of several cuts are its bundle\'s, and '
      '겸용 of it', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(
          tester,
          'c007_009',
          ['A1', 'A2'],
          sheets: [
            cut('7', [
              row('A', ['1', '2']),
            ]),
            cut('9', [
              row('A', ['2']),
            ]),
          ],
        ),
      ],
      cuts: [cut('2')],
    )).session;
    expect(lines(tester), [
      '${strings.tlCut} 7 ‹c007_009› ${strings.imBundleRows(3)}'
          ' → ${strings.imIntoNewCutOf('7')}',
      '  ${run('A1', 'A2', 2)} → ${strings.imIntoNewLayer}',
      '  c007_009 · 7.tdts → ${strings.panelTimesheet}',
      '  c007_009 · 9.tdts → ${strings.imOntoLinkedTo('7')}',
    ]);

    await import(tester);
    expect(made(session), ['2: ', '7: A(1 2)', '9: A(1 2)']);
  });

  testWidgets('🎯rows picked are dragged into a bundle, and out of it — one '
      'that is not sweeps', (tester) async {
    final loose = await folder(tester, 'loose', ['A1', 'color']);
    await open(
      tester,
      [
        '$loose/A1.png',
        '$loose/color.png',
        await folder(tester, 'c014', ['B1']),
      ],
      cuts: [cut('1')],
    );
    final bundle = bundleKey(tester, 0);
    final a = rowKey(tester, 'A1');
    final color = rowKey(tester, 'color');
    Offset middleOf(String key) => tester.getCenter(
      find.byKey(ValueKey<String>('import-bundle-count-$key')),
    );

    // From a row that is not picked: a sweep, and nothing moves.
    await dragOnto(tester, nameOf(a), tester.getCenter(nameOf(color)));
    expect(table(tester).picked.rows.value, [a, color]);
    expect(lines(tester).first, startsWith('A1.png'));

    final held = await dragOnto(
      tester,
      nameOf(a),
      middleOf(bundle),
      letGo: false,
    );
    expect(
      find.byKey(ValueKey<String>('import-bundle-over-$bundle')),
      findsOneWidget,
      reason: 'the line it would land in is edged',
    );
    expect(find.byKey(const ValueKey<String>('drag-chip-1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drag-chip-ban')), findsNothing);
    await held.up();
    await settle(tester);
    expect(lines(tester), [
      '${strings.tlCut} 14 ‹c014› ${strings.imBundleRows(3)}'
          ' → ${strings.imIntoNewCutOf('14')}',
      '  A1.png → ${strings.imIntoNewLayer}',
      '  color.png → ${strings.imIntoNewLayer}',
      '  B1.png → ${strings.imIntoNewLayer}',
    ]);

    // Let go where they stand, they stay — the chip says so before.
    final still = await dragOnto(
      tester,
      nameOf(a),
      middleOf(bundle),
      letGo: false,
    );
    expect(find.byKey(const ValueKey<String>('drag-chip-ban')), findsOneWidget);
    // Under every row, they are out of any.
    await still.moveTo(middleOf(bundle) + const Offset(0, 300));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('drag-chip-ban')), findsNothing);
    await still.up();
    await settle(tester);
    expect(lines(tester), [
      'A1.png → ${strings.imIntoNewLayer}',
      'color.png → ${strings.imIntoNewLayer}',
      '${strings.tlCut} 14 ‹c014› ${strings.imBundleRows(1)}'
          ' → ${strings.imIntoNewCutOf('14')}',
      '  B1.png → ${strings.imIntoNewLayer}',
    ]);

    // Let go on a row of a bundle, they are in the bundle.
    await dragOnto(
      tester,
      nameOf(a),
      tester.getCenter(nameOf(rowKey(tester, 'B1'))),
    );
    expect(
      [for (final row in table(tester).rows) row.inBundle],
      [null, bundle, bundle, bundle],
    );
  });

  testWidgets('a size of a run moved into another bundle is a row of its own '
      'there: the rest of the run is another cut\'s', (tester) async {
    final timed = [
      row('A', ['1', '2', '3']),
    ];
    final mixed = await folder(tester, 'c001', [], sheets: [cut('1', timed)]);
    await tester.runAsync(() async {
      for (final (name, width) in [('A1', 8), ('A2', 16), ('A3', 8)]) {
        await writeSolidPng(Directory(mixed), '$name.png', width: width);
      }
    });
    await open(
      tester,
      [
        mixed,
        await folder(tester, 'c002', ['B1'], sheets: [cut('2', timed)]),
      ],
      cuts: [cut('1'), cut('2')],
    );
    expect(
      await settleAsync(
        tester,
        () => table(tester).rows.length == 8,
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: '⛔premise, a row a size: ${lines(tester)}',
    );
    String placeOf(String name) =>
        lines(tester).singleWhere((line) => line.contains('$name.png'));
    final cels = strings.imIntoBlankCelsOf('A');
    expect(placeOf('A2'), endsWith(cels));

    final second = rowKey(tester, 'A2');
    table(tester).bundles!.onMoved([second], bundleKey(tester, 1));
    await settle(tester);
    expect(
      table(tester).rows.singleWhere((row) => row.path == second).inBundle,
      bundleKey(tester, 1),
    );
    expect(placeOf('A2'), endsWith(strings.imIntoNewLayer));
    expect(placeOf('A3'), endsWith(cels));
  });

  testWidgets('a switch of a picked row paints, and lifts no row', (
    tester,
  ) async {
    final at = await folder(tester, 'c014', ['A1', 'B1', 'C1']);
    await open(tester, [at], cuts: [cut('1')]);
    final a = rowKey(tester, 'A1');
    final c = rowKey(tester, 'C1');
    await sweepImportRows(tester, from: a, to: c);
    expect(table(tester).picked.rows.value, hasLength(3), reason: '⛔premise');

    final from = find.byKey(ValueKey<String>('import-cell-bake-$a'));
    final to = find.byKey(ValueKey<String>('import-cell-bake-$c'));
    final chips = find.byWidgetPredicate((widget) => widget is AnsweredDragChip);
    final held = await dragOnto(
      tester,
      from,
      tester.getCenter(to),
      letGo: false,
    );
    expect(chips, findsNothing);
    await held.up();
    await settle(tester);
    final bake = table(tester).columns.singleWhere((each) => each.id == 'bake');
    expect([bake.valueOf(a), bake.valueOf(c)], [false, false]);

    // Along the row, off the switch: still the switch's.
    final along = await dragOnto(
      tester,
      from,
      tester.getCenter(nameOf(a)),
      letGo: false,
    );
    expect(chips, findsNothing);
    await along.up();
    await settle(tester);
    // The same from the name lifts them.
    final lifted = await dragOnto(
      tester,
      nameOf(a),
      tester.getCenter(nameOf(c)),
      letGo: false,
    );
    expect(chips, findsOneWidget, reason: 'CONTROL');
    await lifted.up();
    await settle(tester);
  });

  testWidgets('an empty bundle is made at the end, given a number, and takes '
      'what is dragged into it', (tester) async {
    final loose = await folder(tester, 'loose', ['A1', 'B1']);
    final session = (await open(
      tester,
      ['$loose/A1.png', '$loose/B1.png'],
      cuts: [cut('1')],
    )).session;
    await press(tester, 'import-empty-bundle');
    final bundle = bundleKey(tester, 0);
    expect(
      lines(tester).last,
      '${strings.tlCut}  ${strings.imBundleRows(0)} → ${strings.imIntoNewCut}',
    );
    expect(table(tester).standing, bundle);

    await press(tester, 'import-bundle-name-$bundle');
    await tester.enterText(
      find.byKey(const ValueKey<String>('import-bundle-name-text-field')),
      ' 31 ',
    );
    await press(tester, 'import-bundle-name-ok-button');
    final b = rowKey(tester, 'B1');
    table(tester).picked.rows.value = [b];
    await tester.pump();
    await dragOnto(
      tester,
      nameOf(b),
      tester.getCenter(
        find.byKey(ValueKey<String>('import-bundle-count-$bundle')),
      ),
    );
    expect(lines(tester), [
      'A1.png → ${strings.imIntoNewLayer}',
      '${strings.tlCut} 31 ${strings.imBundleRows(1)}'
          ' → ${strings.imIntoNewCutOf('31')}',
      '  B1.png → ${strings.imIntoNewLayer}',
    ]);

    await import(tester);
    expect(made(session), ['1: A(1)', '31: B(1)']);
  });

  testWidgets('a bundle is folded, switched off, and let out by its line', (
    tester,
  ) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'c014', ['A1', 'B1']),
        await folder(tester, 'c016', ['C1']),
      ],
      cuts: [cut('1')],
    )).session;
    final first = bundleKey(tester, 0);
    final second = bundleKey(tester, 1);

    await press(tester, 'import-switch-${rowKey(tester, 'A1')}');
    expect(
      table(tester).switchOf!(first),
      (on: true, locked: false),
      reason: 'B1 comes in still',
    );

    await tester.tap(
      find.byKey(ValueKey<String>('import-bundle-twirl-$first')),
    );
    await settle(tester);
    expect(lines(tester), hasLength(3), reason: 'its two rows out of sight');

    await press(tester, 'import-switch-$first');
    expect(table(tester).switchOf!(first), (on: false, locked: false));

    await press(tester, 'import-bundle-let-out-$second');
    expect(lines(tester).first, 'C1.png → ${strings.imIntoNewLayer}');
    expect(lines(tester), hasLength(2));

    await import(tester);
    expect(made(session), ['1: C(1)'], reason: 'the folded one was off');
  });

  testWidgets('a window that only registers has the pool\'s bundles alone', (
    tester,
  ) async {
    final session = (await open(
      tester,
      [
        await folder(tester, 'c014', ['A1']),
      ],
      cuts: [cut('1')],
      poolOnly: true,
    )).session;
    final kind = table(tester).bundles!.kind;
    expect(kind.lockedFor(bundleKey(tester, 0)), isTrue);
    expect(kind.valueOf(bundleKey(tester, 0)), ImportBundleKind.media);

    await import(tester);
    expect(session.mediaPool.mediaFolders.single.name, 'c014');
  });

  testWidgets('a folder opened into the window that stands is a bundle more — '
      'and opened again, nothing', (tester) async {
    final first = await folder(tester, 'c014', ['A1', 'A2']);
    final second = await folder(tester, 'c015', ['A1', 'A2']);
    final inbox = ImportWindowInbox();
    await open(tester, [first], cuts: [cut('1')], inbox: inbox);
    expect(lines(tester), hasLength(2));
    for (final at in [second, first]) {
      final sorted = await sortOpened([handedPath(at)]);
      final taken = inbox.takeIn(
        intoTheImportWindow(sorted),
        foldersIntoTheImportWindow(sorted),
      );
      expect(taken, isNotNull);
      await settle(tester);
      expect(
        [
          for (final row in table(tester).rows)
            if (row.bundle case final line?) (line.name, line.count),
        ],
        [('14', strings.imBundleRows(1)), ('15', strings.imBundleRows(1))],
      );
    }
  });
}
