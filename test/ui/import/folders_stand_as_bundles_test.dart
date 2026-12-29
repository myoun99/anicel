import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/app_language.dart';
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
import 'package:anicel/src/models/media_asset.dart' show MediaFitMode;
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart' show mediaFileNameParts;
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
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
import 'package:anicel/src/services/media/media_facts.dart';
import 'package:anicel/src/services/persistence/app_accent_settings_store.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/ui/dialogs/canvas_size_dialog.dart'
    show SizeWindow;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart' show MovieParts;
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/import/own_row_texts.dart';
import 'package:anicel/src/ui/menu/opened_files_door.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/answered_drag_chip.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/ellipsis_text.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/import_rows.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/staged_carry.dart' show carryIn;
import '../../helpers/stand_in_movie.dart';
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

  /// A folder of the disk called [name], with [pictures] right inside it —
  /// each of its [sizes], or 8 across — and a timesheet of each of [sheets],
  /// all in one file.
  Future<String> folder(
    WidgetTester tester,
    String name,
    List<String> pictures, {
    List<Cut> sheets = const [],
    Map<String, CanvasSize> sizes = const {},
  }) async {
    final at = Directory('${temp.path}/$name')..createSync(recursive: true);
    await tester.runAsync(() async {
      for (final (index, picture) in pictures.indexed) {
        await writeSolidPng(
          at,
          '$picture.png',
          width: sizes[picture]?.width ?? 8,
          height: sizes[picture]?.height ?? 8,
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
    final sorted = await sortOpened(await handedPaths(handed));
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
    final ownRowTexts = await ownRowTextsOf([
      for (final grant in intoTheImportWindow(sorted)) ?grant.path,
    ]);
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
                  ownRowTexts: ownRowTexts,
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

  /// Import pressed and waited out — [allIn], with nothing it has to say.
  Future<void> import(WidgetTester tester, {bool allIn = true}) async {
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byType(ImportDialog),
      allIn ? findsNothing : findsOneWidget,
      reason: allIn ? 'it is all in' : 'it says what is on no frame',
    );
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
            PictureId.first(open.layers.single.frames.first.id),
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

  testWidgets('a sound in a new project\'s bundle is that project\'s own, '
      'as the pictures it came with are — the carry this pool has of it stays '
      'as it was', (tester) async {
    final at = await folder(tester, 'c012', ['A1']);
    final sound = normalizedMediaPath('$at/A.wav');
    File(sound).writeAsBytesSync(
      encodeConform(
        samples: Float32List(480),
        channels: 1,
        sampleRate: 48000,
      ),
    );
    final opened = await open(tester, [at], cuts: [cut('1')]);
    final here = opened.session;
    await tester.runAsync(
      () => here.mediaPool.importMediaFiles([sound], copyIntoProject: true),
    );
    final mine = carryIn(here, sound);
    expect(mine, isNotNull, reason: '⛔premise');

    await turnInto(tester, bundleKey(tester, 0), ImportBundleKind.newProject);
    await import(tester);

    final there = opened.projects.sessions.last;
    expect(there, isNot(same(here)));
    expect(
      there.repository.requireProject().mediaAssetByPath(sound),
      isNotNull,
    );
    expect(carryIn(here, sound), mine, reason: 'not taken anew here');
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

  group('the cut a bundle makes is the size of its cels', () {
    const wide = CanvasSize(width: 40, height: 10);
    const cel = CanvasSize(width: 20, height: 10);
    const other = CanvasSize(width: 24, height: 12);
    final a = row('A', ['1', '2']);
    final b = row('B', ['1', '2']);

    /// Each cut [session]'s project holds, by its name: its size and how long.
    Map<String, (CanvasSize, int)> cutsOf(EditorSessionManager session) => {
      for (final cut
          in session.repository.requireProject().tracks.expand(
            (track) => track.cuts,
          ))
        cut.name: (cut.canvasSize, cut.duration),
    };

    /// Where each bundle's line says it goes, its pictures measured.
    Future<List<String>> said(WidgetTester tester) async {
      await settleAsync(
        tester,
        // A sheet has none to wait for.
        () => table(tester).rows.every(
          (row) =>
              !const {'.png', '.mov'}.contains(row.extension) ||
              row.resolution.isNotEmpty,
        ),
        step: const Duration(milliseconds: 200),
      );
      return [
        for (final row in table(tester).rows)
          if (row.bundle case final line?) line.into,
      ];
    }

    for (final (what, sheets, sized, size, long, allIn) in [
      ('no sheet: the run\'s, not the background\'s before it', <Cut>[],
          {'_BG': wide, 'A1': cel, 'A2': cel, 'B1': other}, cel, null, true),
      ('a sheet: the same, and the sheet\'s length', [cut('12', [a, b])],
          {'_BG': wide, 'A1': cel, 'A2': cel}, cel, 24, true),
      ('a sheet that calls the second run alone: that one\'s',
          [cut('12', [b])],
          {'A1': cel, 'A2': cel, 'B1': other, 'B2': other}, other, 24, false),
      ('a numbered picture alone, no run beside it: its own', <Cut>[],
          {'_BG': wide, 'A1': cel}, cel, null, true),
      ('no numbered picture: the first picture\'s', <Cut>[],
          {'BG': wide, 'memo': cel}, wide, null, true),
      ('nor any with a sheet: the first picture\'s all the same',
          [cut('12', [a])], {'BG': wide}, wide, 24, true),
    ]) {
      testWidgets('🎯$what', (tester) async {
        final session = (await open(
          tester,
          [
            await folder(
              tester,
              'c012',
              [...sized.keys],
              sizes: sized,
              sheets: sheets,
            ),
          ],
          cuts: [cut('1')],
        )).session;
        expect(await said(tester), [
          '${strings.imIntoNewCutOf('12')} · ${size.width}×${size.height}',
        ]);

        await import(tester, allIn: allIn);
        expect(cutsOf(session)['12']?.$1, size);
        if (long != null) {
          expect(cutsOf(session)['12']?.$2, long);
        }
        expect(cutsOf(session)['1'], (const CanvasSize(width: 8, height: 8), 24));
      });
    }

    testWidgets('🎯its size alone is theirs: the row that makes it says how '
        'long it is, and the rows stand in their order', (tester) async {
      Future<EditorSessionManager> of(CanvasSize background) async {
        final session = (await open(
          tester,
          [
            await folder(
              tester,
              'c012',
              ['_BG', 'A1', 'A2', 'A3'],
              sizes: {'_BG': background},
            ),
          ],
          cuts: [cut('1')],
        )).session;
        await import(tester);
        return session;
      }

      final wider = await of(wide);
      final (size, long) = cutsOf(wider)['12']!;
      expect(size, const CanvasSize(width: 8, height: 8));
      expect(long, wider.repository.requireProject().fps, reason: 'a still\'s');
      expect(made(wider), ['1: ', '12: A(1 2 3) _BG(-)']);
    });

    testWidgets('🎯a background wider than the cut stands 1:1 about its middle, '
        'as in a cut that was there', (tester) async {
      final session = (await open(
        tester,
        [
          await folder(
            tester,
            'c012',
            ['_BG', 'A1', 'A2'],
            sizes: {'_BG': wide, 'A1': cel, 'A2': cel},
          ),
        ],
        cuts: [cut('1')],
      )).session;
      await import(tester);
      final made = session.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .singleWhere((cut) => cut.name == '12');
      final row = made.layers.singleWhere((row) => row.name == '_BG');
      final picture = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        session.brushFrameKeyForCut(
          made,
          row.id,
          PictureId.first(row.frames.single.id),
        ),
      )!;
      expect(picture.canvasSize, cel);
      final tiles = picture.tiles.keys;
      expect(tiles.map((at) => at.x).toSet(), {-1, 0}, reason: 'past the left');
    });

    testWidgets('a new project\'s bundle makes its cut so too', (tester) async {
      final opened = await open(
        tester,
        [
          await folder(
            tester,
            'c012',
            ['_BG', 'A1', 'A2'],
            sizes: {'_BG': wide, 'A1': cel, 'A2': cel},
          ),
        ],
        cuts: [cut('1')],
      );
      await turnInto(tester, bundleKey(tester, 0), ImportBundleKind.newProject);
      await import(tester);
      expect(cutsOf(opened.projects.sessions.last).values.single.$1, cel);
    });

    // 🗣️F-429-Q6 (유저 2026-10-22): 「컷 이름 옆에 캔버스 크기도 둠 … 첫 스캔
    // 크기로 캔버스 크기 적어두지만 사용자가 변경가능」.
    Future<void> sizedAs(WidgetTester tester, CanvasSize size) async {
      for (final (side, number) in [
        ('width', size.width),
        ('height', size.height),
      ]) {
        await tester.enterText(
          find.byKey(ValueKey<String>('import-bundle-size-$side-field')),
          '$number',
        );
      }
      await tester.pump();
      await press(tester, 'import-bundle-size-apply');
    }

    for (final kind in [ImportBundleKind.cut, ImportBundleKind.newProject]) {
      testWidgets('🗣️the size on the line of a bundle that makes a cut — '
          '${kind.name} — is pressed to give it another, and the cut is of '
          'that', (tester) async {
        final opened = await open(
          tester,
          [
            await folder(
              tester,
              'c012',
              ['A1', 'A2'],
              sizes: {'A1': cel, 'A2': cel},
              sheets: [cut('12', [a])],
            ),
          ],
          cuts: [cut('1')],
        );
        final bundle = bundleKey(tester, 0);
        await turnInto(tester, bundle, kind);
        final into = kind == ImportBundleKind.cut
            ? strings.imIntoNewCutOf('12')
            : strings.imIntoNewProject;
        expect(await said(tester), ['$into · ${cel.width}×${cel.height}']);

        await press(tester, 'import-bundle-size-$bundle');
        expect(
          tester.widget<SizeWindow>(find.byType(SizeWindow)).initialSize,
          cel,
          reason: 'opened on what stands there',
        );
        await sizedAs(tester, other);
        expect(find.byType(SizeWindow), findsNothing);
        // Its pictures are fitted to it as a row says, in either.
        final run = rowKeyIn(tester, bundle);
        final fit = table(tester).columns.singleWhere(
          (column) => column.id == 'fit',
        );
        expect(fit.valueOf(run), MediaFitMode.none, reason: '⛔premise');
        fit.onPick([run], MediaFitMode.stretch);
        await settle(tester);
        expect(fit.valueOf(run), MediaFitMode.stretch);
        expect(fit.enabledFor(run, MediaFitMode.contain), isTrue);
        expect(await said(tester), [
          '$into · ${other.width}×${other.height}',
        ]);

        await import(tester);
        final session = opened.projects.sessions.last;
        expect(cutsOf(session)['12']?.$1, other);
        final made = session.repository
            .requireProject()
            .tracks
            .single
            .cuts
            .singleWhere((cut) => cut.name == '12');
        final cels = made.layers.singleWhere((row) => row.name == 'A');
        final picture = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
          session.brushFrameKeyForCut(
            made,
            cels.id,
            PictureId.first(cels.frames.first.id),
          ),
        )!;
        expect(
          picture.tiles.values.first.pixels[3],
          isPositive,
          reason: 'stretched to its corner — 1:1 it stands two in',
        );
      });
    }

    testWidgets('…of every bundle picked, each making its own cut of it, and '
        'one of no picture opens on the size it would be', (tester) async {
      final session = (await open(
        tester,
        [
          await folder(
            tester,
            'c011',
            ['A1', 'A2'],
            sizes: {'A1': cel, 'A2': cel},
          ),
          await folder(tester, 'c012', const [], sheets: [
            cut('12', [a]),
          ]),
        ],
        cuts: [cut('1')],
      )).session;
      final [eleven, twelve] = [bundleKey(tester, 0), bundleKey(tester, 1)];
      expect(
        table(tester).rows.where((row) => row.resolution.isNotEmpty),
        isEmpty,
        reason: '⛔premise: no picture is measured yet',
      );
      table(tester).bundles!.onSize([twelve, eleven]);
      await settle(tester);
      expect(
        tester.widget<SizeWindow>(find.byType(SizeWindow)).initialSize,
        const CanvasSize(width: 8, height: 8),
        reason: 'the cut stood in',
      );
      await sizedAs(tester, other);
      final size = ' · ${other.width}×${other.height}';
      final sized = [
        '${strings.imIntoNewCutOf('11')}$size',
        '${strings.imIntoNewCutOf('12')}$size',
      ];
      expect(
        [
          for (final row in table(tester).rows)
            if (row.bundle case final line?) line.into,
        ],
        sized,
        reason: 'said by hand, it waits for no picture',
      );
      expect(await said(tester), sized);
      await turnInto(tester, eleven, ImportBundleKind.folder);
      await turnInto(tester, eleven, ImportBundleKind.cut);
      expect(await said(tester), sized, reason: 'the bundle\'s own');
      await import(tester);
      expect(cutsOf(session)['11']?.$1, other);
      expect(cutsOf(session)['12']?.$1, other);
    });

    testWidgets('one that goes in a cut that is there, or in none, asks no '
        'size', (tester) async {
      await open(
        tester,
        [
          await folder(tester, 'c012', ['A1', 'A2']),
        ],
        cuts: [cut('1'), cut('12')],
      );
      final bundle = bundleKey(tester, 0);
      final size = find.byKey(ValueKey<String>('import-bundle-size-$bundle'));
      expect(size, findsNothing);
      for (final kind in [ImportBundleKind.folder, ImportBundleKind.media]) {
        await turnInto(tester, bundle, kind);
        expect(size, findsNothing, reason: kind.name);
      }
    });

    testWidgets('a cut that is there keeps its size, and its line says none',
        (tester) async {
      final session = (await open(
        tester,
        [
          await folder(
            tester,
            'c012',
            ['A1', 'A2'],
            sizes: {'A1': cel, 'A2': cel},
          ),
        ],
        cuts: [cut('1'), cut('12')],
      )).session;
      expect(await said(tester), [strings.imIntoThatCut('12')]);
      await import(tester);
      expect(cutsOf(session)['12']?.$1, const CanvasSize(width: 8, height: 8));
    });

    testWidgets('a bundle of a sheet alone makes one of the size of the cut '
        'stood in, whatever was made before it, and says none', (tester) async {
      final session = (await open(
        tester,
        [
          await folder(
            tester,
            'c011',
            ['A1', 'A2'],
            sizes: {'A1': cel, 'A2': cel},
          ),
          await folder(tester, 'c012', const [], sheets: [
            cut('12', [a]),
          ]),
        ],
        cuts: [cut('1')],
      )).session;
      expect((await said(tester)).last, strings.imIntoNewCutOf('12'));
      await import(tester);
      expect(cutsOf(session)['11']?.$1, cel);
      expect(cutsOf(session)['12']?.$1, const CanvasSize(width: 8, height: 8));
    });

    testWidgets('nor does one of a sound alone', (tester) async {
      final alone = await folder(tester, 'c012', const []);
      File('$alone/A.wav').writeAsBytesSync(
        encodeConform(samples: Float32List(480), channels: 1, sampleRate: 48000),
      );
      final session = (await open(
        tester,
        [
          await folder(
            tester,
            'c011',
            ['A1', 'A2'],
            sizes: {'A1': cel, 'A2': cel},
          ),
          alone,
        ],
        cuts: [cut('1')],
      )).session;
      await import(tester);
      expect(cutsOf(session)['11']?.$1, cel);
      expect(cutsOf(session)['12']?.$1, const CanvasSize(width: 8, height: 8));
    });

    testWidgets('🎯its line says a size once every picture of it is measured, '
        'in the room its column has', (tester) async {
      const page = CanvasSize(width: 2340, height: 1654);
      final held = Completer<void>();
      ImportDialog.readFacts = (kind, path, hold) async {
        final cels = !path.contains('_BG');
        if (cels) {
          await held.future;
        }
        return (size: cels ? page : wide, pictures: 1, rate: null);
      };
      addTearDown(() => ImportDialog.readFacts = readMediaFacts);
      ImportDialog.readSize = (path, hold) async => page;
      addTearDown(() => ImportDialog.readSize = readPictureSize);
      await open(
        tester,
        [
          await folder(tester, 'c012', ['_BG', 'A1', 'A2']),
        ],
        cuts: [cut('1')],
      );
      await settle(tester);
      final line = find.byKey(
        ValueKey<String>('import-bundle-into-${bundleKey(tester, 0)}'),
      );
      expect(
        tester.widget<EllipsisText>(line).data,
        strings.imIntoNewCutOf('12'),
      );

      held.complete();
      await settle(tester);
      await settle(tester);
      expect(
        tester.widget<EllipsisText>(line).data,
        '${strings.imIntoNewCutOf('12')} · 2340×1654',
      );
      expect(
        tester.renderObject<RenderParagraph>(line).didExceedMaxLines,
        isFalse,
        reason: 'not one digit of it cut off',
      );
    });

    testWidgets('and has room for four digits each way, in a cut of three, in '
        'every language', (tester) async {
      const page = CanvasSize(width: 9999, height: 9999);
      ImportDialog.readFacts = (kind, path, hold) async =>
          (size: page, pictures: 1, rate: null);
      addTearDown(() => ImportDialog.readFacts = readMediaFacts);
      ImportDialog.readSize = (path, hold) async => page;
      addTearDown(() => ImportDialog.readSize = readPictureSize);
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      final handed = await folder(tester, 'c999', ['A1', 'A2']);
      for (final language in AppLanguage.values) {
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
        await tester.pumpWidget(const SizedBox());
        await open(tester, [handed], cuts: [cut('1')]);
        await settle(tester);
        final line = find.byKey(
          ValueKey<String>('import-bundle-into-${bundleKey(tester, 0)}'),
        );
        expect(
          tester.widget<EllipsisText>(line).data,
          '${AppText.strings.imIntoNewCutOf('999')} · 9999×9999',
        );
        expect(
          tester.renderObject<RenderParagraph>(line).didExceedMaxLines,
          isFalse,
          reason: language.name,
        );
      }
    });

    testWidgets('nor does a movie that brings its sound alone: it makes no '
        'picture', (tester) async {
      ImportDialog.readFacts = (kind, path, hold) async => (
        size: path.contains('A1') ? wide : cel,
        pictures: 1,
        rate: null,
      );
      addTearDown(() => ImportDialog.readFacts = readMediaFacts);
      final handed = await folder(tester, 'c012', ['BG']);
      File('$handed/A1.mov').writeAsBytesSync(standInMovieBytes);
      await open(tester, [handed], cuts: [cut('1')]);
      String of(CanvasSize size) =>
          '${strings.imIntoNewCutOf('12')} · ${size.width}×${size.height}';
      expect(await said(tester), [of(wide)], reason: 'its picture, numbered');

      table(tester).columns
          .singleWhere((column) => column.id == 'option')
          .onPick([rowKey(tester, 'A1')], MovieParts.sound);
      await settle(tester);
      expect(await said(tester), [of(cel)]);
    });

    testWidgets('a picture switched off says nothing of it', (tester) async {
      final session = (await open(
        tester,
        [
          await folder(
            tester,
            'c012',
            ['A1', 'A2', 'B1', 'B2'],
            sizes: {'A1': wide, 'A2': wide, 'B1': cel, 'B2': cel},
          ),
        ],
        cuts: [cut('1')],
      )).session;
      final run = rowKeyIn(tester, bundleKey(tester, 0));
      table(tester).onSwitched!([run], false);
      await settle(tester);
      expect(await said(tester), [
        '${strings.imIntoNewCutOf('12')} · ${cel.width}×${cel.height}',
      ]);
      await import(tester);
      expect(cutsOf(session)['12']?.$1, cel);
    });

    testWidgets('🎯two dropped between two cuts stand there one after the '
        'other, each of its own cels\' size', (tester) async {
      final session = (await open(
        tester,
        [
          await folder(
            tester,
            'c012',
            ['_BG', 'A1', 'A2'],
            sizes: {'_BG': wide, 'A1': cel, 'A2': cel},
          ),
          await folder(
            tester,
            'c013',
            ['_BG', 'A1', 'A2'],
            sizes: {'_BG': wide, 'A1': other, 'A2': other},
          ),
        ],
        cuts: [cut('1'), cut('2'), cut('3')],
        spot: const NewCutSpot(index: 2, leadingGapFrames: 0),
      )).session;
      await import(tester);
      expect(
        [for (final MapEntry(:key, :value) in cutsOf(session).entries) (key, value.$1)],
        [
          ('1', const CanvasSize(width: 8, height: 8)),
          ('2', const CanvasSize(width: 8, height: 8)),
          ('12', cel),
          ('13', other),
          ('3', const CanvasSize(width: 8, height: 8)),
        ],
      );
    });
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
      ' → ${strings.imIntoCutsNewFolder}',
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
          ' → ${strings.imIntoMediaNewFolder}',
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

  testWidgets('🎯the cuts stand as the list does: a folder of a sheet alone in '
      'its turn, and the sheets in no bundle before them all', (tester) async {
    final a = row('A', ['1']);
    final session = (await open(
      tester,
      [
        await folder(tester, 'c022', ['A1']),
        await folder(tester, 'c025', const [], sheets: [
          cut('25', [a]),
        ]),
        await folder(tester, 'c026', ['A1']),
        '${await folder(tester, 'loose', const [], sheets: [
          cut('30', [a]),
          cut('31', [a]),
        ])}/loose.tdts',
      ],
      cuts: [cut('1'), cut('2')],
    )).session;
    expect([
      for (final row in table(tester).rows)
        row.bundle?.name ?? (row.inBundle == null ? row.name : '-'),
    ], ['loose · 30', 'loose · 31', '22', '-', '25', '-', '26', '-']);

    await import(tester);
    expect(
      [for (final line in made(session)) line.split(':').first],
      ['1', '30', '31', '22', '25', '26', '2'],
    );
  });

  testWidgets('a cut 겸용 of a bundle\'s stands beside it, with the rows a '
      'later folder of that cut brings', (tester) async {
    final session = (await open(
      tester,
      [
        await folder(
          tester,
          'c007_009',
          ['A1'],
          sheets: [
            cut('7', [
              row('A', ['1']),
            ]),
            cut('9', [
              row('A', ['1']),
            ]),
          ],
        ),
        await folder(tester, 'c008', ['A1']),
        await folder(tester, 'c007', ['B1']),
      ],
      cuts: [cut('2')],
    )).session;

    // The sheets call no B: its row has a blank there.
    await import(tester, allIn: false);
    expect(made(session), [
      '2: ',
      '7: B(1 -) A(1)',
      '9: B(1 -) A(1)',
      '8: A(1)',
    ]);
  });

  testWidgets('the menu of a bundle\'s kind opens at its chip', (
    tester,
  ) async {
    await open(
      tester,
      [await folder(tester, 'c001', ['A1'])],
      cuts: [cut('1')],
    );
    final chip = find.byKey(
      ValueKey<String>('import-cell-bundle-kind-${bundleKey(tester, 0)}'),
    );
    final at = tester.getRect(chip);
    await tester.tap(chip);
    await settle(tester);
    final menu = tester.getRect(
      find.byKey(const ValueKey<String>('import-option-bundle-kind-media')),
    );
    expect(menu.right, at.right, reason: 'as every cell\'s is on its cell');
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

  testWidgets('🎯a row is taken out under the last one, the list longer than '
      'the window and every row of it in a bundle', (tester) async {
    await open(
      tester,
      [
        await folder(tester, 'c014', [
          for (var at = 0; at < 60; at += 1) 'memo${'x' * at}',
        ]),
      ],
      cuts: [cut('1')],
    );
    final list = find.descendant(
      of: find.byType(ImportFileTable),
      matching: find.bySubtype<ListView>(),
    );
    final scrolled = tester.widget<ListView>(list).controller!;
    expect(scrolled.position.maxScrollExtent, greaterThan(0));
    final bar = tester.widget<AppScrollbar>(
      find.descendant(
        of: find.byType(ImportFileTable),
        matching: find.byWidgetPredicate(
          (it) => it is AppScrollbar && it.axis == Axis.vertical,
        ),
      ),
    );
    expect(
      bar.contentExtent - bar.viewportExtent,
      scrolled.position.maxScrollExtent,
      reason: 'the bar\'s end is the list\'s',
    );
    scrolled.jumpTo(scrolled.position.maxScrollExtent);
    await tester.pump();

    final last = table(tester).rows.last;
    expect(last.inBundle, isNotNull, reason: '⛔premise');
    final row = tester.getRect(nameOf(last.path));
    final view = tester.getRect(list);
    table(tester).picked.rows.value = [last.path];
    await tester.pump();
    await dragOnto(
      tester,
      nameOf(last.path),
      Offset(row.center.dx, view.bottom - 4),
    );
    expect(
      [
        for (final row in table(tester).rows)
          if (row.bundle == null && row.inBundle == null) row.path,
      ],
      [last.path],
    );
  });

  testWidgets('a size of a run moved into another bundle is a row of its own '
      'there: the rest of the run is another cut\'s, and runs on without it', (
    tester,
  ) async {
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
    expect(
      [
        for (final row in table(tester).rows)
          if (row.inBundle == bundleKey(tester, 0)) row.name,
      ],
      [strings.imRunSpan('A1', 'A3', 2), 'c001'],
    );
  });

  testWidgets('🎯one picture taken out of a media bundle leaves the rest of '
      'its run there: none of them comes in with it', (tester) async {
    final session = (await open(
      tester,
      [await folder(tester, 'c002', ['A1', 'A2', 'A3', 'B1'])],
      cuts: [cut('1')],
    )).session;
    final bundle = bundleKey(tester, 0);
    table(tester).bundles!.kind.onPick([bundle], ImportBundleKind.media);
    await settle(tester);
    expect(
      [for (final row in table(tester).rows) row.name],
      [bundle, 'A1', 'A2', 'A3', 'B1'],
      reason: '⛔premise: a row each in the pool',
    );

    table(tester).bundles!.onMoved([rowKey(tester, 'A1')], null);
    await settle(tester);
    expect(
      [for (final row in table(tester).rows) (row.name, row.inBundle)],
      [
        ('A1', null),
        (bundle, null),
        ('A2', bundle),
        ('A3', bundle),
        ('B1', bundle),
      ],
    );

    // Out too, the next is its run's again — and no more than those out.
    table(tester).bundles!.onMoved([rowKey(tester, 'A3')], null);
    await settle(tester);
    expect(
      [
        for (final row in table(tester).rows)
          if (row.inBundle == null && row.bundle == null) row.name,
      ],
      [strings.imRunSpan('A1', 'A3', 2)],
    );
    await import(tester);
    expect(made(session), ['1: A(1 3)']);
    expect(
      [
        for (final asset in session.repository.requireProject().mediaAssets)
          if (asset.folderId != null) mediaFileNameParts(asset.path).name,
      ],
      unorderedEquals(['A2', 'B1']),
    );
  });

  testWidgets('and with the bundle let out, they run together again', (
    tester,
  ) async {
    await open(
      tester,
      [await folder(tester, 'c002', ['A1', 'A2', 'A3'])],
      cuts: [cut('1')],
    );
    final bundle = bundleKey(tester, 0);
    table(tester).bundles!.kind.onPick([bundle], ImportBundleKind.media);
    await settle(tester);
    table(tester).bundles!.onMoved([rowKey(tester, 'A1')], null);
    await settle(tester);
    expect(
      [for (final row in table(tester).rows) row.name],
      ['A1', bundle, 'A2', 'A3'],
      reason: '⛔premise: A1 is alone',
    );

    table(tester).bundles!.onLetOut([bundle]);
    await settle(tester);
    expect(
      [for (final row in table(tester).rows) row.name],
      [strings.imRunSpan('A1', 'A3', 3)],
    );
  });

  testWidgets('a bundle\'s line gives its name the room of the cells it has '
      'nothing for', (tester) async {
    await open(
      tester,
      [await folder(tester, 'c001_together', ['A1', 'A2'])],
      cuts: [cut('1')],
    );
    final bundle = bundleKey(tester, 0);
    table(tester).bundles!.kind.onPick([bundle], ImportBundleKind.newProject);
    await settle(tester);
    final note = find.descendant(
      of: find.byKey(ValueKey<String>('import-bundle-name-$bundle')),
      matching: find.text('c001_together'),
    );
    expect(
      tester.renderObject<RenderParagraph>(note).didExceedMaxLines,
      isFalse,
    );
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
      final sorted = await sortOpened(await handedPaths([at]));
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
