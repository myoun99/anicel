import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/core/path_names.dart' show fileNameOfPath;
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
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
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_laying_settings.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';
import 'package:anicel/src/services/import/digital_sheet_cuts.dart';
import 'package:anicel/src/services/import/digital_sheet_rows.dart'
    show BlocksOfRuns;
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show standingPicturesOf;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/import/own_row_texts.dart'
    show OwnRowTexts, ownRowTextsOf;
import 'package:anicel/src/ui/menu/opened_files_door.dart'
    show intoTheImportWindow, sortOpened;
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart'
    show redOfCel, standUpTheCanvasOn;
import '../../helpers/cloud_placeholder.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/import_preview_probe.dart';
import '../../helpers/import_span.dart';
import '../../helpers/import_warnings.dart';
import '../../helpers/psd_fixture.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// A DIGITAL TIMESHEET IN THE IMPORT WINDOW (card
/// a-digital-timesheet-comes-in-and-goes-out-whole): a row a sheet, on by
/// itself, whether it is opened alone or with the pictures it is for —
/// 🗣️유저 2026-12-19: 「xdts같은 디지털 타임시트 포맷은 임포트시 같이있으면
/// 반영 옵션항목 두고 기본값 반영」.
void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('anicel-sheet-rows'));
  tearDown(() => deleteTempQuietly(temp));
  tearDown(
    () => SheetLayingSettings.settings.value = const SheetLayingSettings(),
  );

  /// A cel row called [name], its drawings [shown] by their number, each
  /// held for so long from the first frame on.
  Layer row(String name, List<(String, int)> shown) {
    var at = 0;
    return Layer(
      id: LayerId('row-$name'),
      name: name,
      mark: const LayerMark(process: LayerProcess.key),
      frames: [
        for (final number in {for (final (number, _) in shown) number})
          Frame(id: FrameId('$name-$number'), duration: 1, name: number),
      ],
      timeline: {
        for (final (number, held) in shown)
          (at += held) - held: TimelineExposure.drawing(
            FrameId('$name-$number'),
            length: held,
          ),
      },
    );
  }

  Cut cut(String name, List<Layer> rows, {int duration = 24}) => Cut(
    id: CutId('cut-$name'),
    name: name,
    duration: duration,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: rows,
  );

  String writeXdts(String file, Cut of) => (File('${temp.path}/$file')
        ..writeAsStringSync(
          buildXdtsContent(
            cut: of,
            half: XdtsSheetHalf.genga,
            cutLabel: of.name,
            unnamedMark: InbetweenMark.two,
            instructionDefById: CameraInstructionSet.standard.defById,
          ),
        ))
      .path;

  String writeTdts(String file, List<Cut> cuts) => (File('${temp.path}/$file')
        ..writeAsStringSync(
          tdtsFileContent([
            for (final of in cuts)
              tdtsTimeSheet(
                cut: of,
                cutLabel: of.name,
                unnamedMark: InbetweenMark.two,
                instructionDefById: CameraInstructionSet.standard.defById,
              ),
          ]),
        ))
      .path;

  /// The window on [paths], over a project of [cuts], the first open — what
  /// its sheets hold handed in as the door hands it, or [texts].
  Future<EditorSessionManager> open(
    WidgetTester tester,
    List<String> paths, {
    required List<Cut> cuts,
    List<Layer> seLayers = const [],
    bool poolOnly = false,
    ImportLayerSpot? spot,
    ImportWindowInbox? inbox,
    OwnRowTexts? texts,
    void Function(EditorSessionManager session)? before,
  }) async {
    final ownRowTexts = texts ?? await ownRowTextsOf(paths);
    // The tabs, for a file that comes in as a project of its own.
    final projects = OpenProjects(
      first: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'T',
            cuts: cuts,
            seLayers: seLayers,
          ),
        ],
      ),
      openSession: (project) => EditorSessionManager(initialProject: project),
      letGo: (session) => session.dispose(),
    );
    addTearDown(projects.dispose);
    final session = projects.active;
    before?.call(session);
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
                  session: session,
                  initialPaths: paths,
                  ownRowTexts: ownRowTexts,
                  poolOnly: poolOnly,
                  spot: spot,
                  inbox: inbox,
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
    return session;
  }

  ImportFileTable table(WidgetTester tester) =>
      tester.widget<ImportFileTable>(find.byType(ImportFileTable));

  /// What [key]'s cell of the [id] column says, or a dash where it asks
  /// nothing.
  String says(WidgetTester tester, String id, String key) {
    final column = table(tester).columns.singleWhere(
      (column) => column.id == id,
    );
    return column.appliesTo(key) ? column.cellWordOf(key) : '—';
  }

  /// Every answer [key]'s cell of the [id] column has a place for, one it
  /// cannot be given here with them ([answers]).
  List<Object?> offered(WidgetTester tester, String id, String key) => table(
    tester,
  ).columns.singleWhere((column) => column.id == id).answersFor(key);

  List<Object?> answers(WidgetTester tester, String id, String key) {
    final column = table(tester).columns.singleWhere(
      (column) => column.id == id,
    );
    return [
      for (final answer in column.answersFor(key))
        if (column.enabledFor(key, answer)) answer,
    ];
  }

  /// A popup's way in or out. ⛔No settling: the preview turns its spinner
  /// until the picture is read, which the fake clock never sees.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> answer(
    WidgetTester tester,
    String id,
    String key,
    String option,
  ) async {
    await tester.tap(find.byKey(ValueKey<String>('import-cell-$id-$key')));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey<String>('import-option-$id-$option')));
    await settle(tester);
  }

  Future<void> import(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// [layer] as the blocks laid on it: where each starts, how long, which
  /// drawing.
  List<String> blocks(Layer layer) => [
    for (final MapEntry(key: at, value: block) in layer.timeline.entries)
      if (!block.ghost)
        '$at+${block.length} '
            '${layer.frames.singleWhere((cel) => cel.id == block.frameId).name}',
  ];

  Layer rowA(Cut cut) => cut.layers.singleWhere((row) => row.name == 'A');

  /// The pictures `A1` … in a folder [of] theirs, one after the last [red].
  Future<List<String>> drawn(
    WidgetTester tester,
    String of,
    List<String> names, {
    int red = 0x10,
  }) async => (await tester.runAsync(
    () async => [
      for (final (index, name) in names.indexed)
        await writeSolidPng(
          await Directory('${temp.path}/$of').create(recursive: true),
          '$name.png',
          rgba: (red + index) << 24 | 0x2233FF,
        ),
    ],
  ))!;

  Cut cutNamed(EditorSessionManager session, String name) => session.repository
      .requireProject()
      .tracks
      .expand((track) => track.cuts)
      .singleWhere((cut) => cut.name == name);

  final strings = AppText.strings;

  testWidgets('a sheet opened by itself is a row that goes on the open cut, '
      'and is laid there', (tester) async {
    final path = writeXdts(
      'c012.xdts',
      cut('12', [
        row('A', [('1', 6), ('2', 6)]),
      ], duration: 12),
    );
    final session = await open(
      tester,
      [path],
      cuts: [
        cut('1', [
          row('A', [('1', 24)]),
        ]),
      ],
    );
    final key = '$path#sheet-1';
    expect(
      table(tester).rows.map((row) => (row.path, row.name, row.extension)),
      [(key, 'c012', '.xdts')],
    );
    expect(says(tester, 'into', key), strings.imOntoOpenCut);
    expect(says(tester, 'bake', key), '—');
    expect(says(tester, 'option', key), '12', reason: 'its tab: it names all');
    expect(offered(tester, 'into', key), isNot(contains(SheetSeat.linked)));

    await import(tester);
    expect(find.byType(ImportDialog), findsNothing);
    final laid = session.requireActiveCut;
    expect((laid.name, laid.duration), ('12', 12));
    expect(blocks(laid.layers.single), ['0+6 1', '6+6 2']);
    session.historyManager.undo();
    expect(blocks(cutNamed(session, '1').layers.single), ['0+24 1']);
  });

  testWidgets('🎯with the pictures it is for: each is on the row of its '
      'column, as the sheet holds it — the lone one too — in one undo step', (
    tester,
  ) async {
    final pictures = (await tester.runAsync(
      () async => [
        await writeSolidPng(temp, 'A0001.png', rgba: 0x112233FF),
        await writeSolidPng(temp, 'A0002.png', rgba: 0x445566FF),
        await writeSolidPng(temp, 'B0001.png', rgba: 0x778899FF),
        await writeSolidPng(temp, 'BG1.png', rgba: 0xAABBCCFF),
      ],
    ))!;
    final sheet = writeXdts(
      'c012.xdts',
      cut('12', [
        row('A', [('2', 6), ('1', 6)]),
        row('B', [('1', 12)]),
      ], duration: 12),
    );
    final session = await open(
      tester,
      [...pictures, sheet],
      cuts: [
        cut('1', [
          row('A', [('1', 24)]),
        ]),
      ],
    );
    final before = session.repository.requireProject();
    final key = '$sheet#sheet-1';
    expect(says(tester, 'into', key), strings.imOntoOpenCut);

    await import(tester);
    final laid = session.requireActiveCut;
    expect((laid.name, laid.duration), ('12', 12));
    expect(
      {
        for (final layer in laid.layers)
          if (layer.id != const LayerId('row-A')) layer.name: blocks(layer),
      },
      {
        'A': ['0+6 2', '6+6 1'],
        'B': ['0+12 1'],
        'BG': [anything],
      },
    );
    expect(
      blocks(laid.layers.singleWhere((row) => row.id.value == 'row-A')),
      ['0+24 1'],
      reason: 'the row that was there is not the pictures\' row',
    );
    for (final (name, number) in [('A', '1'), ('B', '1')]) {
      final brought = laid.layers.singleWhere(
        (layer) => layer.name == name && layer.id.value != 'row-A',
      );
      expect(
        session.layerStack.celHoldsAPicture(
          laid,
          brought.id,
          brought.frames.singleWhere((cel) => cel.name == number).id,
        ),
        isTrue,
        reason: 'the sheet holds the picture itself on $name',
      );
    }
    session.historyManager.undo();
    expect(session.repository.requireProject(), before);
  });

  // 🗣️F-741 (유저 2026-12-21): 「xdts랑 연번그림 임포트할때 제대로 이어지는지
  // 확인하고싶음. 특히 셀 이름이 A0001 일 경우도 프레임이름 1로서 인식하고
  // 그거대로 배치되는지 등」. Clip Studio writes a layer's cels in a folder of
  // the layer's name, their files named one of four ways, and its XDTS says a
  // cel as the cel is called (its own export, 2026-12-22).
  group('🎯as Clip Studio writes them, a folder a layer', () {
    for (final (way, fileOf) in <(String, String Function(String, int))>[
      ('A/1.png', (row, cel) => '$cel'),
      ('A/0001.png', (row, cel) => '000$cel'),
      ('A/A1.png', (row, cel) => '$row$cel'),
      ('A/A0001.png', (row, cel) => '${row}000$cel'),
    ]) {
      for (final (said, celOf) in <(String, String Function(String, int))>[
        ('1', (row, cel) => '$cel'),
        ('A0001', (row, cel) => '${row}000$cel'),
      ]) {
        testWidgets('$way under a sheet that says $said: each cel is its own '
            'picture, and no row takes another\'s', (tester) async {
          const reds = {
            'A': [0x11, 0x44, 0x77],
            'B': [0xAA],
          };
          final pictures = (await tester.runAsync(
            () async => [
              for (final MapEntry(key: row, value: cels) in reds.entries)
                for (final (index, red) in cels.indexed)
                  await writeSolidPng(
                    await Directory('${temp.path}/$row').create(),
                    '${fileOf(row, index + 1)}.png',
                    rgba: red << 24 | 0x2233FF,
                  ),
            ],
          ))!;
          final sheet = writeXdts(
            'c012.xdts',
            cut('12', [
              row('A', [
                for (final cel in [1, 2, 3, 1]) (celOf('A', cel), 6),
              ]),
              row('B', [(celOf('B', 1), 24)]),
            ]),
          );
          final session = await open(
            tester,
            [...pictures, sheet],
            cuts: [cut('1', const [])],
          );

          await import(tester);
          final laid = session.requireActiveCut;
          expect(
            {for (final layer in laid.layers) layer.name: blocks(layer)},
            {
              'A': ['0+6 1', '6+6 2', '12+6 3', '18+6 1'],
              'B': ['0+24 1'],
            },
          );
          expect(laid.layers, hasLength(2));
          final first = laid.layers.first;
          standUpTheCanvasOn(
            session,
            session.brushFrameKeyForCut(
              laid,
              first.id,
              PictureId.first(first.frames.first.id),
            ),
          );
          for (final layer in laid.layers) {
            expect(
              [
                for (final frame in layer.frames)
                  (frame.name, redOfCel(session, layer.id, frame.id)),
              ],
              [
                for (final (index, red) in reds[layer.name]!.indexed)
                  ('${index + 1}', red),
              ],
              reason: layer.name,
            );
          }
        });
      }
    }
  });

  // 🐛검증/서피스 2026-12-22, on the studios' own sheets: a 동화 folder's
  // pictures were laid by the 원화's timing, the 동화's cels all blank.
  group('🎯whose drawings the pictures are, the sheet says', () {
    const cel = LayerMark(process: LayerProcess.inbetween);
    const layout = LayerMark(process: LayerProcess.layout);

    /// [name]'s 동화 row, beside the 원화 one of the same name ([row]).
    Layer inbetweens(String name, List<(String, int)> shown) =>
        row(name, shown).copyWith(id: LayerId('cell-$name'), mark: cel);

    /// Each row of the open cut: its stage, what it shows, and which of its
    /// cels have a picture.
    List<(LayerProcess?, String, String)> shown(EditorSessionManager session) {
      final cut = session.requireActiveCut;
      return [
        for (final layer in cut.layers)
          (
            layer.mark.process,
            '${layer.name} ${blocks(layer).join(' ')}',
            [
              for (final frame in layer.frames)
                if (session.layerStack.celHoldsAPicture(
                  cut,
                  layer.id,
                  frame.id,
                ))
                  frame.name,
            ].join(' '),
          ),
      ];
    }

    LayerMark? labelled(WidgetTester tester, String path) =>
        table(tester).labelOf!(path)?.mark;

    final both = cut('12', [
      row('A', [('1', 12), ('2', 12)]),
      inbetweens('A', [('1', 6), ('2', 6), ('3', 12)]),
    ]);

    testWidgets('the 동화 column writes the more of them: they come in 동화, '
        'said on their row, and lie as it says', (tester) async {
      final pictures = await drawn(tester, 'A', ['A0001', 'A0002', 'A0003']);
      final sheet = writeTdts('c012.tdts', [both]);
      final session = await open(
        tester,
        [...pictures, sheet],
        cuts: [cut('12', const [])],
      );
      expect(labelled(tester, pictures.first), cel);
      await import(tester);
      expect(shown(session), unorderedEquals([
        (LayerProcess.key, 'A 0+12 1 12+12 2', ''),
        (LayerProcess.inbetween, 'A 0+6 1 6+6 2 12+12 3', '1 2 3'),
      ]));
    });

    testWidgets('🐛which of the two is worked out once for all of a run each '
        'time the window is shown, not once a picture', (tester) async {
      final pictures = await drawn(tester, 'A', [
        for (var i = 1; i <= 30; i += 1) 'A$i',
      ]);
      await open(
        tester,
        [...pictures, writeTdts('c012.tdts', [both])],
        cuts: [cut('12', const [])],
      );
      final before = BlocksOfRuns.debugWorkedOut;
      table(tester).onStand(table(tester).rows.last.path);
      await tester.pump();
      expect(BlocksOfRuns.debugWorkedOut - before, 1);
    });

    testWidgets('and they lie on the 원화 where the person says so', (
      tester,
    ) async {
      final pictures = await drawn(tester, 'A', ['A0001', 'A0002', 'A0003']);
      final session = await open(
        tester,
        [...pictures, writeTdts('c012.tdts', [both])],
        cuts: [cut('12', const [])],
      );
      table(tester).onLabelEdited!([pictures.first], (_) => layout);
      await tester.pump();
      expect(labelled(tester, pictures.first), layout);
      await import(tester);
      expect(shown(session), unorderedEquals([
        (LayerProcess.layout, 'A 0+12 1 12+12 2', '1 2 3'),
        (LayerProcess.inbetween, 'A 0+6 1 6+6 2 12+12 3', ''),
      ]));
    });

    testWidgets('both columns write them all: the 원화\'s, as LO', (
      tester,
    ) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [...pictures, writeTdts('c012.tdts', [both])],
        cuts: [cut('12', const [])],
      );
      expect(labelled(tester, pictures.first), layout);
      await import(tester);
      expect(shown(session), unorderedEquals([
        (LayerProcess.layout, 'A 0+12 1 12+12 2', '1 2'),
        (LayerProcess.inbetween, 'A 0+6 1 6+6 2 12+12 3', ''),
      ]));
    });

    // 검증/서피스 2026-12-22: 원화 C of a studio's 겸용 is 14 on one cut and 4
    // on the other, and its 동화 18 on one.
    testWidgets('🎯the cuts of a 겸용 write them between them: the 원화\'s, '
        'who have as many — but one that stays out writes none', (
      tester,
    ) async {
      final pictures = await drawn(tester, '061', ['A1', 'A2', 'A3']);
      final sheet = writeTdts('c061.tdts', [
        cut('61', [
          row('A', [('1', 12), ('2', 12)]),
          inbetweens('A', [('1', 6), ('2', 6), ('3', 12)]),
        ]),
        cut('63', [row('A', [('3', 24)])]),
      ]);
      await open(tester, [...pictures, sheet], cuts: [cut('61', const [])]);
      expect(labelled(tester, pictures.first), layout);
      table(tester).onSwitched!(['$sheet#sheet-2'], false);
      await tester.pump();
      expect(labelled(tester, pictures.first), cel);
    });

    testWidgets('and the sheet of another of its cuts, brought into the '
        'window as it stands, is asked with it', (tester) async {
      final pictures = await drawn(tester, '061', ['A1', 'A2', 'A3']);
      final inbox = ImportWindowInbox();
      await open(
        tester,
        [
          ...pictures,
          writeTdts('061/c061.tdts', [
            cut('61', [
              row('A', [('1', 12), ('2', 12)]),
              inbetweens('A', [('1', 6), ('2', 6), ('3', 12)]),
            ]),
          ]),
        ],
        inbox: inbox,
        cuts: [cut('61', const [])],
      );
      expect(labelled(tester, pictures.first), cel);
      final other = writeTdts('061/c063.tdts', [
        cut('63', [row('A', [('3', 24)])]),
      ]);
      final texts = await ownRowTextsOf([other]);
      unawaited(
        inbox.takeIn(
          [
            FolderGrant(
              status: FolderPickStatus.granted,
              path: other,
              kind: GrantKind.file,
            ),
          ],
          const [],
          texts,
        ),
      );
      await settle(tester);
      expect(labelled(tester, pictures.first), layout);
    });

    testWidgets('and another cut\'s sheet, with pictures of its own, says '
        'nothing of these', (tester) async {
      final byKeys = await drawn(tester, '012', ['A1', 'A2', 'A3']);
      final byInbetweens = await drawn(tester, '013', ['A1', 'A2', 'A3']);
      final wholly = [('1', 6), ('2', 6), ('3', 12)];
      await open(
        tester,
        [
          ...byKeys,
          ...byInbetweens,
          writeTdts('012/c012.tdts', [
            cut('12', [row('A', wholly), inbetweens('A', [('1', 24)])]),
          ]),
          writeTdts('013/c013.tdts', [
            cut('13', [row('A', [('1', 24)]), inbetweens('A', wholly)]),
          ]),
        ],
        cuts: [cut('12', const []), cut('13', const [])],
      );
      expect(
        [labelled(tester, byKeys.first), labelled(tester, byInbetweens.first)],
        [layout, cel],
      );
    });

    testWidgets('a folder that names their stage speaks first (H96)', (
      tester,
    ) async {
      final pictures = await drawn(
        tester,
        'csm_13_085_gen',
        ['A1', 'A2', 'A3'],
      );
      await open(
        tester,
        [...pictures, writeTdts('c012.tdts', [both])],
        cuts: [cut('12', const [])],
      );
      expect(
        labelled(tester, pictures.first),
        const LayerMark(process: LayerProcess.key),
      );
    });

    // 🗣️(판단 = 관제 2026-12-22): a studio keeps a column's pictures in a
    // folder of the column's, and the stage is the one's over it — over the
    // cut's number, where that stands between them.
    for (final (folder, stage) in [
      ('02_原画・原画修正', LayerProcess.key),
      ('03_動画・動画修正', LayerProcess.inbetween),
      ('05_仕上げ（.tga）/12', LayerProcess.finish),
    ]) {
      testWidgets('🎯and where it is the column\'s, the folder over it does — '
          '$folder', (tester) async {
        final pictures = await drawn(tester, '$folder/A', ['A1', 'A2', 'A3']);
        await open(
          tester,
          [...pictures, writeTdts('c012.tdts', [both])],
          cuts: [cut('12', const [])],
        );
        expect(labelled(tester, pictures.first), LayerMark(process: stage));
      });
    }

    // 상담 2026-12-22: the timing went to the LO, which is listed first.
    testWidgets('🎯the LO and the 원화 of a cut with its 원화 sheet: the 원화 is '
        'the one timed', (tester) async {
      final lo = await drawn(tester, '01_LO', ['A1', 'A2'], red: 0x30);
      final key = await drawn(tester, '02_原画', ['A1', 'A2']);
      final session = await open(
        tester,
        [
          ...lo,
          ...key,
          writeXdts(
            'c012.xdts',
            cut('12', [
              row('A', [('2', 6), ('1', 6)]),
            ], duration: 12),
          ),
        ],
        cuts: [cut('12', const [], duration: 12)],
      );
      await import(tester);
      expect(
        {
          for (final came in session.requireActiveCut.layers)
            came.mark.process: blocks(came),
        },
        {
          LayerProcess.layout: ['0+1 1', '1+1 2'],
          LayerProcess.key: ['0+6 2', '6+6 1'],
        },
      );
    });

    testWidgets('a cel whose letter could be a corrector\'s, of a size of its '
        'own, is still its column\'s', (tester) async {
      final pictures = (await tester.runAsync(
        () async => [
          await writeSolidPng(temp, 'C6d.png', width: 4, height: 4),
          await writeSolidPng(temp, 'C6e.png'),
        ],
      ))!;
      final session = await open(
        tester,
        [
          pictures.last,
          writeXdts('c012.xdts', cut('12', [row('C', [('6e', 24)])])),
        ],
        cuts: [cut('12', const [])],
      );
      await import(tester);
      final drawn = [
        for (final layer in session.requireActiveCut.layers)
          if (layer.kind == LayerKind.animation)
            '${layer.name} ${blocks(layer).join(' ')}',
      ];
      expect(drawn, ['C 0+24 6e']);
    });

    testWidgets('our own file of the 동화 alone beside them: it is laid on '
        'theirs, and no blank row is made', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final sheet = writeXdts(
        'c012_douga_ts.xdts',
        cut('12', [
          row('A', [('2', 12), ('1', 12)]),
        ]),
      );
      final session = await open(
        tester,
        [...pictures, sheet],
        cuts: [cut('12', const [])],
      );
      expect(labelled(tester, pictures.first), cel);
      await import(tester);
      expect(shown(session), [
        (LayerProcess.inbetween, 'A 0+12 2 12+12 1', '1 2'),
      ]);
    });

    testWidgets('a folder of each beside our two files: each its own', (
      tester,
    ) async {
      final genga = await drawn(tester, 'genga', ['A1', 'A2']);
      final douga = await drawn(tester, 'douga', ['A1', 'A2', 'A3'], red: 0x80);
      final session = await open(
        tester,
        [
          ...genga,
          ...douga,
          writeXdts('c012_genga_ts.xdts', cut('12', [both.layers.first])),
          writeXdts(
            'c012_douga_ts.xdts',
            cut('12', [
              both.layers.last.copyWith(
                mark: const LayerMark(process: LayerProcess.key),
              ),
            ]),
          ),
        ],
        cuts: [cut('12', const [])],
      );
      await import(tester);
      final rows = shown(session);
      expect(rows.map((row) => (row.$2, row.$3)), unorderedEquals([
        ('A 0+12 1 12+12 2', '1 2'),
        ('A 0+6 1 6+6 2 12+12 3', '1 2 3'),
      ]));
    });

    testWidgets('a column called in small letters has the pictures in '
        'capitals, and a cel slipped in between two its own', (tester) async {
      final pictures = await drawn(
        tester,
        'A',
        ['A0001', 'A0002', 'A0002a', 'A0003'],
      );
      final sheet = writeXdts(
        'c012.xdts',
        cut('12', [
          row('a', [('1', 6), ('2', 6), ('2a', 6), ('3', 6)]),
        ]),
      );
      final session = await open(
        tester,
        [...pictures, sheet],
        cuts: [cut('12', const [])],
      );
      expect(table(tester).rows, hasLength(2));
      await import(tester);
      expect(shown(session), [
        (LayerProcess.layout, 'A 0+6 1 6+6 2 12+6 2a 18+6 3', '1 2 2a 3'),
      ]);
    });
  });

  // 🗣️유저 2026-12-22 (F-741): 「xdts같은거만 하나만 임포트해서 타임라인
  // 바꾸는것도 포함된거지」 — in a new project, whose own blank A is still
  // there beside the A the pictures came in as.
  testWidgets('🎯a sheet opened by itself goes on the A with the pictures, not '
      'the blank one beside it, in one undo step', (tester) async {
    final path = writeXdts(
      'c012.xdts',
      cut('12', [
        row('A', [('1', 6), ('2', 6)]),
      ], duration: 12),
    );
    late Project before;
    final session = await open(
      tester,
      [path],
      cuts: [
        cut('1', [
          row('A', [('1', 24)]).copyWith(id: const LayerId('blank')),
          row('A', [('1', 1), ('2', 1)]),
        ]),
      ],
      before: (session) {
        session.selectLayer(const LayerId('row-A'));
        inkTheCurrentCel(session);
        before = session.repository.requireProject();
      },
    );

    await import(tester);
    expect(
      [
        for (final layer in session.requireActiveCut.layers)
          (layer.id.value, '${blocks(layer)}'),
      ],
      [
        ('blank', '[0+24 1]'),
        ('row-A', '[0+6 1, 6+6 2]'),
      ],
    );

    session.historyManager.undo();
    expect(session.repository.requireProject(), before);
  });

  testWidgets('🎯another program\'s XDTS goes on the cut\'s one A, a 동화 row — '
      'and our two files of a cut, opened together, each on a row of its own '
      'block', (tester) async {
    final douga = row('A', [('1', 24)]).copyWith(
      mark: const LayerMark(process: LayerProcess.inbetween),
    );
    Cut said(String number) => cut('12', [
      row('A', [(number, 24)]),
    ]);
    for (final (files, there, laid) in [
      (
        [('c012.xdts', '2')],
        [douga],
        {LayerProcess.inbetween: '[0+24 2]'},
      ),
      (
        [('c012_genga_ts.xdts', '2'), ('c012_douga_ts.xdts', '3')],
        const <Layer>[],
        {LayerProcess.key: '[0+24 2]', LayerProcess.inbetween: '[0+24 3]'},
      ),
    ]) {
      final session = await open(
        tester,
        [for (final (file, number) in files) writeXdts(file, said(number))],
        cuts: [cut('12', there)],
      );
      await import(tester);
      final layers = session.requireActiveCut.layers;
      expect(
        {for (final layer in layers) layer.mark.process: '${blocks(layer)}'},
        laid,
      );
      expect(layers, hasLength(laid.length));
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  // 🐛캔버스 베이스 패널 2026-12-22, on this lane before it landed: a row of
  // every name was made for each file.
  testWidgets('🎯a cut\'s three files opened together — what an export of ours '
      'writes of it — are laid on its own rows, beside its pictures or not', (
    tester,
  ) async {
    const inbetweened = LayerMark(process: LayerProcess.inbetween);
    final genga = row('A', [('1', 12), ('2', 12)]);
    final douga = row('A', [('1', 6), ('2', 6), ('3', 12)]);
    final rows = [
      genga,
      douga.copyWith(id: const LayerId('cell-A'), mark: inbetweened),
    ];
    for (final (there, pictures, tdts) in [
      (rows, const <String>[], true),
      (const <Layer>[], const <String>[], true),
      (const <Layer>[], ['A1', 'A2', 'A3'], true),
      // The two halves alone: the pictures are the 동화's, as its file writes
      // more of them, and the 원화's leaves it them.
      (const <Layer>[], ['A1', 'A2', 'A3'], false),
    ]) {
      final session = await open(
        tester,
        [
          for (final name in pictures)
            (await tester.runAsync(() => writeSolidPng(temp, '$name.png')))!,
          if (tdts) writeTdts('c012.tdts', [cut('12', rows)]),
          writeXdts('c012_genga_ts.xdts', cut('12', [genga])),
          writeXdts('c012_douga_ts.xdts', cut('12', [douga])),
        ],
        cuts: [cut('12', there)],
      );
      final before = session.repository.requireProject();
      await import(tester);
      if (there.isNotEmpty) {
        expect(session.repository.requireProject(), before);
      }
      expect(
        [
          for (final layer in session.requireActiveCut.layers)
            (layer.mark.process, '${blocks(layer)}'),
        ],
        unorderedEquals([
          (LayerProcess.key, '[0+12 1, 12+12 2]'),
          (LayerProcess.inbetween, '[0+6 1, 6+6 2, 12+12 3]'),
        ]),
        reason: '$pictures $tdts',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('and its book stands over the A its column went on: the one with '
      'the pictures, or the one that came in with it', (tester) async {
    final a1 = (await tester.runAsync(() => writeSolidPng(temp, 'A1.png')))!;
    final sheet = writeTdts('c012.tdts', [
      cut('12', [
        row('A', [('1', 24)]),
        Layer(
          id: const LayerId('book'),
          name: 'BOOK1',
          kind: LayerKind.image,
          mark: const LayerMark(process: LayerProcess.art),
          frames: const [],
          timeline: const {},
        ),
      ]),
    ]);
    final blank = row('A', [('1', 24)]).copyWith(id: const LayerId('blank'));
    for (final (paths, inked, order) in [
      ([sheet], 'row-A', ['blank', 'row-A', 'BOOK1']),
      ([a1, sheet], 'blank', ['blank', 'row-A', 'A', 'BOOK1']),
    ]) {
      final session = await open(
        tester,
        paths,
        cuts: [
          cut('1', [
            blank,
            row('A', [('1', 1)]),
          ]),
        ],
        before: (session) {
          session.selectLayer(LayerId(inked));
          inkTheCurrentCel(session);
          session.selectLayer(const LayerId('row-A'));
        },
      );
      await import(tester);
      expect(
        [
          for (final layer in session.requireActiveCut.layers)
            if ({'blank', 'row-A'}.contains(layer.id.value))
              layer.id.value
            else
              layer.name,
        ],
        order,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  // 🗣️유저 2026-12-22 (-Q2): 「빈 셀에 채운다」 · 「클튜동작 확인하면서」.
  group('🎯pictures of a row that is there and not drawn', () {
    /// A cut a sheet was laid on with no pictures: A shows 1 · 2 · 1.
    Cut timed() => cut('1', [
      row('A', [('1', 6), ('2', 6), ('1', 12)]),
      row('B', [('1', 24)]),
    ]);
    const timing = ['0+6 1', '6+6 2', '12+12 1'];

    /// The window on [paths] over [timed], with a canvas to draw on.
    Future<EditorSessionManager> brought(
      WidgetTester tester,
      List<String> paths, {
      List<Cut>? cuts,
      void Function(EditorSessionManager session)? before,
    }) => open(
      tester,
      paths,
      cuts: cuts ?? [timed()],
      before: (session) {
        final first = session.requireActiveCut.layers.first;
        standUpTheCanvasOn(
          session,
          session.brushFrameKeyForCut(
            session.requireActiveCut,
            first.id,
            PictureId.first(first.frames.first.id),
          ),
        );
        before?.call(session);
      },
    );

    /// The red each cel of the row [id] is drawn in, by its name.
    Map<String?, int> drawnIn(EditorSessionManager session, String id) => {
      for (final cel in session.layerById(LayerId(id))!.frames)
        cel.name: redOfCel(session, LayerId(id), cel.id),
    };

    testWidgets('go in its blank cels, the timing as it was — in one undo '
        'step', (tester) async {
      final pictures = await drawn(tester, 'A', ['A0001', 'A0002']);
      late Project before;
      final session = await brought(
        tester,
        pictures,
        before: (session) => before = session.repository.requireProject(),
      );
      final key = pictures.first;
      expect(says(tester, 'into', key), strings.imIntoBlankCelsOf('A'));
      expect(says(tester, 'bake', key), strings.commonOn);
      expect(says(tester, 'option', key), '—', reason: 'a row that is there');
      expect(table(tester).labelOf!(key)!.asked, isFalse);

      await import(tester);
      expect(find.byType(ImportDialog), findsNothing);
      expect(session.repository.requireProject(), before);
      expect(drawnIn(session, 'row-A'), {'1': 0x10, '2': 0x11});
      expect(session.activeLayerId, const LayerId('row-A'));
      expect(
        session.layerById(const LayerId('row-A'))!.mark,
        const LayerMark(process: LayerProcess.key),
        reason: 'their names say no stage: the row\'s own stands',
      );

      session.historyManager.undo();
      expect(drawnIn(session, 'row-A'), {'1': 0, '2': 0});
      expect(
        session.historyManager.canUndo,
        isFalse,
        reason: 'one press, one step',
      );
      session.historyManager.redo();
      expect(drawnIn(session, 'row-A'), {'1': 0x10, '2': 0x11});
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('one alone goes in its own', (tester) async {
      final alone = (await tester.runAsync(
        () => writeSolidPng(temp, 'B1.png', rgba: 0x212233FF),
      ))!;
      final session = await brought(tester, [alone]);
      expect(says(tester, 'into', alone), strings.imIntoBlankCelsOf('B'));
      await import(tester);
      expect(session.requireActiveCut.layers, hasLength(2));
      expect(drawnIn(session, 'row-B'), {'1': 0x21});
    });

    // 상담 2026-12-22: a sheet laid first, and the LO and the 원화 of its cut
    // brought after it.
    // The A a new cut has is an LO, and a 원화 sheet's A is laid on it
    // (검증/서피스 2026-12-22, 16 real cuts of 16).
    testWidgets('🎯of two stages of a row, the one its block is a sheet of goes '
        'in them, whichever is listed first and whatever the row is labelled — '
        'the other is a layer of its own', (tester) async {
      final lo = await drawn(tester, '01_LO', ['A1', 'A2'], red: 0x30);
      final key = await drawn(tester, '02_原画', ['A1', 'A2']);
      final born = timed();
      for (final (paths, label) in [
        ([...lo, ...key], LayerProcess.key),
        ([...key, ...lo], LayerProcess.key),
        ([...lo, ...key], LayerProcess.layout),
      ]) {
        final session = await brought(
          tester,
          paths,
          cuts: [
            born.copyWith(
              layers: [
                for (final layer in born.layers)
                  layer.copyWith(mark: LayerMark(process: label)),
              ],
            ),
          ],
        );
        expect(says(tester, 'into', key.first), strings.imIntoBlankCelsOf('A'));
        expect(says(tester, 'into', lo.first), strings.imIntoNewLayer);
        expect([
          for (final answer in offered(tester, 'into', lo.first)) '$answer',
        ], isNot(contains('blank-cels')));
        await import(tester);
        expect(drawnIn(session, 'row-A'), {'1': 0x10, '2': 0x11});
        expect(
          session.layerById(const LayerId('row-A'))!.mark.process,
          LayerProcess.key,
        );
        final came = session.requireActiveCut.layers.singleWhere(
          (layer) =>
              layer.name == 'A' && layer.mark.process == LayerProcess.layout,
        );
        expect(drawnIn(session, came.id.value), {'1': 0x30, '2': 0x31});
        expect(session.requireActiveCut.layers, hasLength(3));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('and the other goes in them where that one is sent elsewhere, '
        'or is not to come in', (tester) async {
      final lo = await drawn(tester, '01_LO', ['A1', 'A2'], red: 0x30);
      final key = await drawn(tester, '02_原画', ['A1', 'A2']);
      final session = await brought(tester, [...lo, ...key]);
      final fills = strings.imIntoBlankCelsOf('A');
      await answer(
        tester,
        'into',
        key.first,
        ImportDestination.activeCutLayer.name,
      );
      expect(says(tester, 'into', lo.first), fills);
      await answer(tester, 'into', key.first, 'blank-cels');
      expect(says(tester, 'into', lo.first), strings.imIntoNewLayer);
      table(tester).onSwitched!([key.first], false);
      await tester.pump();
      expect(says(tester, 'into', lo.first), fills);
      await import(tester);
      expect(drawnIn(session, 'row-A'), {'1': 0x30, '2': 0x31});
      expect(
        session.layerById(const LayerId('row-A'))!.mark,
        const LayerMark(process: LayerProcess.layout),
        reason: 'it holds the LO, as the row they come in as does',
      );
      session.historyManager.undo();
      expect(
        session.layerById(const LayerId('row-A'))!.mark,
        const LayerMark(process: LayerProcess.key),
      );
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('🚨two of one name that are no run, each of a size of its '
        'own, are each in its own cel — pressed before their sizes are read '
        'too', (tester) async {
      final pictures = (await tester.runAsync(
        () async => [
          await writeSolidPng(temp, 'A1.png', rgba: 0x102233FF),
          await writeSolidPng(temp, 'A2.png', rgba: 0x112233FF, width: 16),
          await writeSolidPng(temp, 'B1.png', rgba: 0x212233FF),
        ],
      ))!;
      final session = await brought(tester, pictures);
      await import(tester);
      expect(drawnIn(session, 'row-A'), {'1': 0x10, '2': 0x11});
      expect(drawnIn(session, 'row-B'), {'1': 0x21});
      expect(session.requireActiveCut.layers, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());

      await brought(tester, pictures);
      final measured = await settleAsync(
        tester,
        () => table(tester).rows.length == 3,
        step: const Duration(milliseconds: 50),
      );
      expect(measured, isTrue, reason: 'the premise: three rows');
      for (final (path, name) in [
        (pictures.first, 'A'),
        (pictures[1], 'A'),
        (pictures.last, 'B'),
      ]) {
        expect(
          says(tester, 'into', path),
          strings.imIntoBlankCelsOf(name),
          reason: path,
        );
      }
    });

    testWidgets('and one there is no cel for is in the row on no frame, and '
        'said', (tester) async {
      final pictures = await drawn(tester, 'A', ['A2', 'A3']);
      final session = await brought(tester, pictures);
      await import(tester);
      final came = session.layerById(const LayerId('row-A'))!;
      expect(blocks(came), timing);
      expect(drawnIn(session, 'row-A'), {'1': 0, '2': 0x10, '3': 0x11});
      final notice = await openImportWarnings(tester);
      expect(
        find.descendant(of: notice, matching: find.textContaining('3')),
        findsWidgets,
      );
      session.historyManager.undo();
      expect(session.layerById(const LayerId('row-A'))!.frames, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('are a layer of their own where the person says so', (
      tester,
    ) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await brought(tester, pictures);
      final key = pictures.first;
      await answer(tester, 'into', key, ImportDestination.activeCutLayer.name);
      expect(says(tester, 'into', key), strings.imIntoNewLayer);
      expect(table(tester).labelOf!(key)!.asked, isTrue);
      expect(
        [for (final answer in answers(tester, 'into', key)) '$answer'],
        contains('blank-cels'),
        reason: 'and may be sent back',
      );
      await import(tester);
      expect(session.requireActiveCut.layers, hasLength(3));
      expect(drawnIn(session, 'row-A'), {'1': 0, '2': 0});
    });

    testWidgets('sent to a new cut they may be sent back, and go in the '
        'cels', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await brought(tester, pictures);
      final key = pictures.first;
      await answer(tester, 'into', key, ImportDestination.newCut.name);
      expect(says(tester, 'into', key), strings.imIntoNewCut);
      await answer(tester, 'into', key, 'blank-cels');
      expect(says(tester, 'into', key), strings.imIntoBlankCelsOf('A'));
      await import(tester);
      expect(drawnIn(session, 'row-A'), {'1': 0x10, '2': 0x11});
      expect(session.activeTrack.cuts, hasLength(1));
    });

    testWidgets('as far as their span keeps them — one drawn already is none '
        'of those that come in', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2', 'A3']);
      final session = await brought(
        tester,
        pictures,
        cuts: [
          cut('1', [
            row('A', [('3', 6), ('1', 6), ('2', 12)]),
          ]),
        ],
        before: (session) {
          session.selectLayer(const LayerId('row-A'));
          inkTheCurrentCel(session);
        },
      );
      final key = pictures.first;
      expect(says(tester, 'into', key), strings.imIntoNewLayer);
      await keepImportSpan(tester, 1, 2);
      expect(says(tester, 'into', key), strings.imIntoBlankCelsOf('A'));
      final inked = drawnIn(session, 'row-A')['3'];
      await import(tester);
      expect(
        drawnIn(session, 'row-A'),
        {'3': inked, '1': 0x10, '2': 0x11},
      );
    });

    testWidgets('fitted as their row says', (tester) async {
      final small = (await tester.runAsync(
        () => writeSolidPng(
          temp,
          'B1.png',
          rgba: 0x212233FF,
          width: 2,
          height: 2,
        ),
      ))!;
      final session = await brought(tester, [small]);
      await answer(tester, 'fit', small, MediaFitMode.stretch.name);
      await import(tester);
      expect(drawnIn(session, 'row-B'), {'1': 0x21});
    });

    testWidgets('a drop says where they go, and a row of one picture has no '
        'cels to fill', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      await open(
        tester,
        pictures,
        cuts: [timed()],
        spot: const LayerSlotSpot(1),
      );
      List<String> offered() => [
        for (final answer in answers(tester, 'into', pictures.first)) '$answer',
      ];
      expect(offered(), isNot(contains('blank-cels')));
      await tester.pumpWidget(const SizedBox.shrink());

      final session = await open(
        tester,
        pictures,
        cuts: [
          cut('1', [
            row('A', [('1', 24)]).copyWith(kind: LayerKind.image),
          ]),
        ],
      );
      expect(offered(), isNot(contains('blank-cels')));
      expect(
        [
          for (final answer
              in table(tester)
                  .columns
                  .singleWhere((column) => column.id == 'into')
                  .values)
            '$answer',
        ],
        isNot(contains('blank-cels')),
        reason: 'nor in the header\'s list',
      );
      expect(
        await session.importDoors.fillBlankCels(
          files: [(path: pictures.first, label: '1')],
          spot: const BlankCelsSpot(LayerId('row-A')),
          fit: MediaFitMode.none,
        ),
        isNull,
        reason: 'and the door turns them away before any read',
      );
    });

    testWidgets('a stack that comes in as its layers fills none, and merged '
        'it does', (tester) async {
      final psd = (await tester.runAsync(() async {
        final file = File('${temp.path}/B1.psd');
        await file.writeAsBytes(
          buildPsd(
            width: 4,
            height: 4,
            layers: [
              PsdTestLayer(
                name: 'art',
                left: 0,
                top: 0,
                right: 4,
                bottom: 4,
                planes: psdSolidPlanes(4, 4, [10, 20, 30]),
              ),
            ],
            compositePlanes: psdSolidPlanes(4, 4, [10, 20, 30]),
          ),
        );
        return file.path;
      }))!;
      await brought(tester, [psd]);
      // Its preview reads it whole: let go of only once it is shown.
      expect(
        await settleAsync(tester, () => tester.importPreviewImage != null),
        isTrue,
      );
      expect(says(tester, 'into', psd), strings.imIntoNewLayer);
      await answer(tester, 'option', psd, PsdPlaceMode.merge.name);
      expect(says(tester, 'into', psd), strings.imIntoBlankCelsOf('B'));
    });

    testWidgets('🚨are one where any cel of theirs is drawn, and it is not '
        'written over', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await brought(
        tester,
        pictures,
        before: (session) {
          session.selectLayer(const LayerId('row-A'));
          inkTheCurrentCel(session);
        },
      );
      final key = pictures.first;
      expect(says(tester, 'into', key), strings.imIntoNewLayer);
      expect(
        [for (final answer in answers(tester, 'into', key)) '$answer'],
        isNot(contains('blank-cels')),
      );
      final inked = drawnIn(session, 'row-A');
      await import(tester);
      expect(session.requireActiveCut.layers, hasLength(3));
      expect(drawnIn(session, 'row-A'), inked);
    });

    testWidgets('and with a sheet beside them they are the sheet\'s, on a row '
        'of their own', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final sheet = writeXdts('c1.xdts', timed());
      await brought(tester, [...pictures, sheet]);
      expect(says(tester, 'into', pictures.first), isNot(contains('A · ')));
    });
  });

  // 🐛2026-12-23 (검증/서피스): a drawing on a row's first cel, which nobody
  // had named, was nowhere on the timeline under a sheet, and nothing said so.
  group('a picture the sheet has no cel for', () {
    Future<void> says(WidgetTester tester, String rows) async {
      final notice = await openImportWarnings(tester);
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining(': $rows', findRichText: true),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
    }

    Cut said(String number, List<(String, int)> cels) => cut(number, [
      row('A', cels),
    ], duration: 12);

    for (final (how, inked) in [
      ('drawn on is in its row, on no frame — and said', true),
      ('blank is said of nowhere', false),
    ]) {
      testWidgets('one $how', (tester) async {
        final session = await open(
          tester,
          [writeXdts('c012.xdts', said('12', [('2', 12)]))],
          cuts: [said('12', [('1', 12)])],
          before: (session) {
            if (inked) {
              session.selectLayer(const LayerId('row-A'));
              inkTheCurrentCel(session);
            }
          },
        );
        await import(tester);
        final laid = session.layerById(const LayerId('row-A'))!;
        expect(blocks(laid), ['0+12 2']);
        expect(laid.frames.map((cel) => cel.name), ['1', '2']);
        if (inked) {
          await says(tester, 'A ${strings.exCelCount(1)}');
        } else {
          expect(importWarningsButton, findsNothing);
        }
      });
    }

    testWidgets('brought with the sheet is said as well', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2', 'A3', 'A4']);
      await open(
        tester,
        [
          ...pictures,
          writeXdts('c012.xdts', said('12', [('1', 6), ('2', 6)])),
        ],
        cuts: [cut('1', const [])],
      );
      await import(tester);
      await says(tester, 'A ${strings.exCelCount(2)}');
    });

    testWidgets('is said of nowhere where the sheet of a cut 겸용 with it has '
        'one', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2', 'A3']);
      final session = await open(
        tester,
        [
          ...pictures,
          writeTdts('all.tdts', [
            said('12', [('1', 6), ('2', 6)]),
            said('57', [('3', 12)]),
          ]),
        ],
        cuts: [cut('1', const [])],
      );
      await import(tester);
      expect(blocks(cutNamed(session, '57').layers.first), ['0+12 3']);
      expect(importWarningsButton, findsNothing);
    });
  });

  // 상담 2026-12-22 · 검증/서피스, a real cut of 55 pictures: the first size
  // took the sheet, and the rest stood a row a picture beside its blank cels.
  group('🎯a run its pictures\' sizes cut up, with its sheet', () {
    /// `A1` … as [wide] as each is, one after another in red from 0x10 on.
    Future<List<String>> sized(
      WidgetTester tester,
      Map<String, int> wide, {
      String folder = 'cut',
    }) async => (await tester.runAsync(
      () async => [
        for (final (index, MapEntry(key: name, value: width))
            in wide.entries.indexed)
          await writeSolidPng(
            await Directory('${temp.path}/$folder').create(recursive: true),
            '$name.png',
            rgba: (0x10 + index) << 24 | 0x2233FF,
            width: width,
          ),
      ],
    ))!;

    Cut timed() => cut('1', [
      row('A', [('1', 6), ('3', 6), ('2', 6), ('1', 6)]),
    ]);
    const timing = ['0+6 1', '6+6 3', '12+6 2', '18+6 1'];
    const mixed = {'A1': 8, 'A2': 16, 'A3': 8};

    /// The window on [paths] once every size is read — a row for each of the
    /// [pieces] the sizes cut the pictures in, and one a sheet.
    Future<EditorSessionManager> brought(
      WidgetTester tester,
      List<String> paths, {
      int pieces = 3,
      List<Cut>? cuts,
    }) async {
      final session = await open(
        tester,
        paths,
        cuts: cuts ?? [cut('1', const [])],
      );
      expect(
        await settleAsync(
          tester,
          () =>
              table(tester).rows.length == pieces + 1 &&
              table(tester).rows.every((row) => !row.reading),
          step: const Duration(milliseconds: 50),
        ),
        isTrue,
        reason: '⛔premise: ${table(tester).rows.length} rows',
      );
      return session;
    }

    /// The rows called A of the open cut, each with the red its cels are
    /// drawn in by their names.
    List<Map<String?, int>> rowsOfA(EditorSessionManager session) {
      final open = session.requireActiveCut;
      final rows = [
        for (final row in open.layers)
          if (row.name == 'A') row,
      ];
      final first = rows.first;
      standUpTheCanvasOn(
        session,
        session.brushFrameKeyForCut(
          open,
          first.id,
          PictureId.first(first.frames.first.id),
        ),
      );
      return [
        for (final row in rows)
          {
            for (final cel in row.frames)
              cel.name: redOfCel(session, row.id, cel.id),
          },
      ];
    }

    testWidgets('is one row: every picture in the cel of its number, in one '
        'undo step — and the window says so, a line a size', (tester) async {
      final pictures = await sized(tester, mixed);
      final session = await brought(
        tester,
        [...pictures, writeXdts('c001.xdts', timed())],
        cuts: [
          cut('1', [
            row('X', [('1', 24)]),
          ]),
        ],
      );
      final [first, second, third] = pictures;
      expect(says(tester, 'into', first), strings.imIntoNewLayer);
      expect(table(tester).labelOf!(first)!.asked, isTrue);
      for (final piece in [second, third]) {
        expect(says(tester, 'into', piece), strings.imIntoBlankCelsOf('A'));
        expect(table(tester).labelOf!(piece)!.asked, isFalse);
        expect(says(tester, 'bake', piece), strings.commonOn);
      }
      final before = session.repository.requireProject();

      await import(tester);
      expect(rowsOfA(session), [
        {'1': 0x10, '2': 0x11, '3': 0x12},
      ]);
      expect(blocks(rowA(session.requireActiveCut)), timing);
      expect(importWarningsButton, findsNothing);

      session.historyManager.undo();
      expect(session.repository.requireProject(), before);
      expect(session.historyManager.canUndo, isFalse);
      session.historyManager.redo();
      expect(rowsOfA(session), [
        {'1': 0x10, '2': 0x11, '3': 0x12},
      ]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('is one in the cut its folder makes', (tester) async {
      final pictures = await sized(tester, mixed, folder: 'c007');
      final session = await brought(
        tester,
        [...pictures, writeXdts('c007.xdts', cut('7', timed().layers))],
        cuts: [cut('1', const [])],
      );
      await import(tester);
      session.selectCut(cutNamed(session, '7').id);
      expect(rowsOfA(session), [
        {'1': 0x10, '2': 0x11, '3': 0x12},
      ]);
      expect(blocks(rowA(session.requireActiveCut)), timing);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('is one of every cut 겸용 with it, timed in each by its own '
        'sheet — more pictures than the cut has frames', (tester) async {
      final pictures = await sized(tester, {
        ...mixed,
        for (var number = 4; number < 10; number += 1)
          'A$number': number.isEven ? 16 : 8,
      });
      Cut said(String number, List<(String, int)> cels) => cut(number, [
        row('A', cels),
      ], duration: 6);
      final session = await brought(
        tester,
        [
          ...pictures,
          writeTdts('both.tdts', [
            said('12', [
              for (final number in ['1', '4', '9', '5', '6', '7']) (number, 1),
            ]),
            said('57', [('2', 1), ('3', 4), ('8', 1)]),
          ]),
        ],
        pieces: 10,
        cuts: [cut('12', const [], duration: 6)],
      );
      await import(tester);
      expect(
        [
          for (final name in ['12', '57'])
            blocks(rowA(cutNamed(session, name))).join(' '),
        ],
        ['0+1 1 1+1 4 2+1 9 3+1 5 4+1 6 5+1 7', '0+1 2 1+4 3 5+1 8'],
      );
      expect(rowsOfA(session), [
        {
          for (final (index, name) in '123456789'.split('').indexed)
            name: 0x10 + index,
        },
      ]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('and its corrections, on no column, are a row a size as '
        'before', (tester) async {
      final pictures = await sized(tester, {
        'A1s': 8,
        'A2s': 8,
        'A3s': 16,
        'A4s': 16,
      });
      await brought(
        tester,
        [...pictures, writeXdts('c001.xdts', timed())],
        pieces: 2,
      );
      for (final piece in [pictures.first, pictures[2]]) {
        expect(says(tester, 'into', piece), strings.imIntoNewLayer);
      }
    });

    testWidgets('a size is a layer of its own where the person says so, and '
        'the ones after it go where they went', (tester) async {
      final pictures = await sized(tester, mixed);
      final session = await brought(
        tester,
        [...pictures, writeXdts('c001.xdts', timed())],
      );
      await answer(tester, 'into', pictures[1], 'activeCutLayer');
      expect(says(tester, 'into', pictures[1]), strings.imIntoNewLayer);
      expect(
        says(tester, 'into', pictures[2]),
        strings.imIntoBlankCelsOf('A'),
      );
      await import(tester);
      expect(rowsOfA(session), unorderedEquals([
        {'1': 0x10, '3': 0x12, '2': 0},
        {'2': 0x11},
      ]));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('🚨the next brings the row where the first is switched off, or '
        'is gone when it is asked for', (tester) async {
      final pictures = await sized(tester, mixed);
      final sheet = writeXdts('c001.xdts', timed());
      await brought(tester, [...pictures, sheet]);
      table(tester).onSwitched!([pictures.first], false);
      await tester.pump();
      expect(says(tester, 'into', pictures[1]), strings.imIntoNewLayer);
      expect(
        says(tester, 'into', pictures[2]),
        strings.imIntoBlankCelsOf('A'),
      );
      await tester.pumpWidget(const SizedBox.shrink());

      final session = await brought(tester, [...pictures, sheet]);
      File(pictures.first).deleteSync();
      await import(tester);
      expect(rowsOfA(session), [
        {'1': 0, '2': 0x11, '3': 0x12},
      ]);
      expect(blocks(rowA(session.requireActiveCut)), timing);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('one the sheet has no cel for is said, as of a run of one '
        'size', (tester) async {
      final pictures = await sized(tester, {
        'A1': 8,
        'A2': 8,
        'A3': 16,
        'A4': 16,
        'A5': 16,
      });
      final session = await brought(
        tester,
        [
          ...pictures,
          writeXdts(
            'c001.xdts',
            cut('1', [row('A', [('1', 1), ('3', 1)])], duration: 2),
          ),
        ],
        pieces: 2,
        cuts: [cut('1', const [], duration: 2)],
      );
      await import(tester);
      expect(rowsOfA(session), [
        {'1': 0x10, '2': 0x11, '3': 0x12, '4': 0x13, '5': 0x14},
      ]);
      final notice = await openImportWarnings(tester);
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining(
            ': A ${strings.exCelCount(3)}',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('is a row of the sizes left where the first is sent to a cut '
        'of its own', (tester) async {
      final pictures = await sized(tester, mixed);
      final session = await brought(
        tester,
        [...pictures, writeXdts('c001.xdts', timed())],
      );
      await answer(tester, 'into', pictures.first, 'newCut');
      expect(says(tester, 'into', pictures[1]), strings.imIntoNewLayer);
      expect(
        says(tester, 'into', pictures[2]),
        strings.imIntoBlankCelsOf('A'),
      );
      await import(tester);
      expect(importWarningsButton, findsNothing);
      session.selectCut(const CutId('cut-1'));
      expect(rowsOfA(session), [
        {'2': 0x11, '3': 0x12},
      ]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('is a row a size where its sheet stays out, or has none of a '
        'size\'s numbers', (tester) async {
      final pictures = await sized(tester, {...mixed, 'A7': 24, 'A8': 24});
      final sheet = writeXdts('c001.xdts', timed());
      await brought(tester, [...pictures, sheet], pieces: 4);
      expect(says(tester, 'into', pictures[3]), strings.imIntoNewLayer);
      expect(
        says(tester, 'into', pictures[1]),
        strings.imIntoBlankCelsOf('A'),
      );
      table(tester).onSwitched!(['$sheet#sheet-1'], false);
      await tester.pump();
      for (final picture in pictures.take(4)) {
        expect(says(tester, 'into', picture), strings.imIntoNewLayer);
      }
    });
  });

  testWidgets('a sheet switched off leaves the pictures as they come in '
      'alone', (tester) async {
    final picture = (await tester.runAsync(
      () => writeSolidPng(temp, 'B1.png'),
    ))!;
    final sheet = writeXdts(
      'c012.xdts',
      cut('12', [
        row('B', [('1', 12)]),
      ], duration: 12),
    );
    final session = await open(
      tester,
      [picture, sheet],
      cuts: [cut('1', const [])],
    );
    final key = '$sheet#sheet-1';
    expect(says(tester, 'option', picture), '—', reason: 'a column\'s drawing');
    await answer(tester, 'into', key, 'left-out');
    expect(says(tester, 'into', key), strings.imExcluded);
    expect(says(tester, 'option', picture), isNot('—'));

    await import(tester);
    final laid = session.requireActiveCut;
    expect((laid.name, laid.duration), ('1', 24));
    expect(laid.layers.map((layer) => layer.name), ['B']);
  });

  // 🗣️유저 2026-12-20: 「심플하게 A만 두는거야」 — B1.png and B1s.png are two
  // rows called B, and the sheet's B is the drawing, not its correction.
  testWidgets('🎯a correction that comes in beside the drawing of a column is '
      'not the column\'s: it comes in as a picture alone does', (tester) async {
    final pictures = (await tester.runAsync(
      () async => [
        await writeSolidPng(temp, 'B1s.png', rgba: 0x112233FF),
        await writeSolidPng(temp, 'B1.png', rgba: 0x445566FF),
      ],
    ))!;
    final sheet = writeXdts(
      'c012.xdts',
      cut('12', [
        row('B', [('1', 12)]),
      ], duration: 12),
    );
    final session = await open(
      tester,
      [...pictures, sheet],
      cuts: [cut('1', const [])],
    );
    expect(says(tester, 'option', pictures.last), '—');
    expect(
      says(tester, 'option', pictures.first),
      isNot('—'),
      reason: 'asked its kind, as a picture alone is',
    );

    await import(tester);
    final laid = session.requireActiveCut;
    expect(
      {
        for (final layer in laid.layers)
          (layer.name, layer.kind, layer.mark.revise): '${blocks(layer)}',
      },
      {
        ('B', LayerKind.animation, null): '[0+12 1]',
        // One frame, held to the cut's end: a picture row's block (D22).
        ('B', LayerKind.image, LayerRevise.animationDirector): '[0+1 1]',
      },
    );
  });

  testWidgets('a sheet of another cut\'s number goes on that cut, and the '
      'open one is left as it is', (tester) async {
    final path = writeXdts(
      'sheet.xdts',
      cut('302', [
        row('A', [('1', 8), ('2', 4)]),
      ], duration: 12),
    );
    final session = await open(
      tester,
      [path],
      cuts: [cut('301', const []), cut('302', const [])],
    );
    final key = '$path#sheet-1';
    expect(says(tester, 'into', key), strings.imOntoCutNamed('302'));
    await import(tester);
    expect(session.requireActiveCut.name, '301');
    expect(session.requireActiveCut.layers, isEmpty);
    expect(blocks(cutNamed(session, '302').layers.single), ['0+8 1', '8+4 2']);
  });

  testWidgets('a TDTS of several cuts is a row each: the ones the project '
      'has on theirs, the others on cuts of their own, in their order', (
    tester,
  ) async {
    final path = writeTdts('all.tdts', [
      for (final (name, length) in [('1', 12), ('2', 8), ('3', 6)])
        cut(name, [
          row('A', [('1', length)]),
        ], duration: length),
    ]);
    final session = await open(tester, [path], cuts: [cut('1', const [])]);
    expect(
      [
        for (final row in table(tester).rows)
          (row.name, says(tester, 'into', row.path)),
      ],
      [
        ('all · 1', strings.imOntoOpenCut),
        ('all · 2', strings.imOntoLinkedTo('1')),
        ('all · 3', strings.imOntoLinkedTo('1')),
      ],
    );
    await import(tester);
    expect(
      [
        for (final cut in session.activeTrack.cuts)
          '${cut.name} ${cut.duration} ${blocks(rowA(cut))}',
      ],
      [
        '1 12 [0+12 1]',
        '2 8 [0+8 1]',
        '3 6 [0+6 1]',
      ],
    );
    session.historyManager.undo();
    expect(session.activeTrack.cuts.map((cut) => cut.name), ['1']);
  });

  // 🗣️유저 2026-12-22: 「겸용컷 제대로 들어오는지도 확인했는지. tdts등으로
  // 겸용이면 알아서」 — and 관제's law of which cut (「법 가」, the same day):
  // the pictures go where their sheet does.
  group('🎯the cut a sheet goes on, and its pictures with it', () {
    /// Every cut as `number length`, its rows by their blocks, and which of
    /// their cels have a picture.
    Map<String, List<String>> cutsOf(EditorSessionManager session) => {
      for (final cut in session.activeTrack.cuts)
        '${cut.name} ${cut.duration}': [
          for (final layer in cut.layers)
            if (layer.kind == LayerKind.animation)
              '${layer.name} ${blocks(layer)} ${[
                for (final frame in layer.frames)
                  if (session.layerStack.celHoldsAPicture(
                    cut,
                    layer.id,
                    frame.id,
                  ))
                    frame.name,
              ].join(' ')}'.trim(),
        ],
    };

    bool linked(EditorSessionManager session, String a, String b) => session
        .repository
        .requireProject()
        .linkRegistry
        .groupOf(
          cutId: cutNamed(session, a).id,
          layerId: rowA(cutNamed(session, a)).id,
        )
            ?.members
            .any((member) => member.cutId == cutNamed(session, b).id) ??
        false;

    Cut timed(String number, List<(String, int)> held) => cut(
      number,
      [row('A', held)],
      duration: held.fold(0, (sum, cel) => sum + cel.$2),
    );
    final twelve = timed('12', [('1', 6), ('2', 6)]);
    final fifty = timed('57', [('2', 8), ('1', 8)]);
    final last = timed('58', [('2', 4)]);

    testWidgets('a file of three cuts: 겸용, one set of drawings, each timed by '
        'its own sheet — in one undo step', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final sheet = writeTdts('all.tdts', [twelve, fifty, last]);
      final session = await open(
        tester,
        [...pictures, sheet],
        cuts: [cut('1', const []), cut('2', const [])],
      );
      final before = session.repository.requireProject();
      expect(
        [for (final at in [1, 2, 3]) says(tester, 'into', '$sheet#sheet-$at')],
        [
          strings.imOntoOpenCut,
          strings.imOntoLinkedTo('12'),
          strings.imOntoLinkedTo('12'),
        ],
      );
      await import(tester);
      expect(cutsOf(session), {
        '12 12': ['A [0+6 1, 6+6 2] 1 2'],
        '57 16': ['A [0+8 2, 8+8 1] 1 2'],
        '58 4': ['A [0+4 2] 1 2'],
        '2 24': isEmpty,
      });
      expect(linked(session, '12', '57') && linked(session, '12', '58'), isTrue);
      expect(session.requireActiveCut.name, '58', reason: 'the last made');
      session.historyManager.undo();
      expect(session.repository.requireProject(), before);
    });

    testWidgets('the cuts made in one press stand in the order they are made, '
        'whatever cut was opened between', (tester) async {
      Cut of(String number) => cut(number, [
        row('A', [('1', 12)]),
      ]);
      final pictures = await drawn(tester, 'loose', ['BG', 'effect']);
      final linked = writeTdts('c007_009.tdts', [of('7'), of('9')]);
      final alone = writeXdts('c011.xdts', of('11'));
      final session = await open(
        tester,
        [...pictures, linked, alone],
        cuts: [
          cut('1', [
            row('A', [('1', 24)]),
          ]),
          cut('2', const []),
        ],
      );
      await answer(tester, 'into', pictures.first, 'newCut');
      for (final (key, into) in [
        ('$linked#sheet-1', 'newCut'),
        ('$linked#sheet-2', 'linked'),
        ('$alone#sheet-1', 'newCut'),
      ]) {
        await answer(tester, 'into', key, into);
      }
      await import(tester);
      expect(
        [
          for (final cut
              in session.repository.requireProject().tracks.single.cuts)
            cut.name,
        ],
        ['1', 'BG', '7', '9', '11', '2'],
      );
    });

    testWidgets('a sheet\'s new cut stands after the one a picture made, not '
        'after the one a new layer went back to', (tester) async {
      final pictures = await drawn(tester, 'loose', ['BG', 'effect']);
      final open12 = writeXdts('c012.xdts', twelve);
      final new57 = writeXdts('c057.xdts', fifty);
      final session = await open(
        tester,
        [...pictures, open12, new57],
        cuts: [cut('1', const []), cut('2', const [])],
      );
      await answer(tester, 'into', pictures.first, 'newCut');
      await answer(tester, 'into', '$open12#sheet-1', 'open');
      await answer(tester, 'into', '$new57#sheet-1', 'newCut');
      await import(tester);
      expect(
        [
          for (final cut in session.activeTrack.cuts)
            (
              cut.name,
              [
                for (final row in cut.layers)
                  if (const {'A', 'BG', 'effect'}.contains(row.name)) row.name,
              ],
            ),
        ].map((cut) => '${cut.$1} ${(cut.$2..sort()).join(' ')}'.trim()),
        ['1 effect', '12 A BG', '57 A', '2'],
      );
    });

    testWidgets('files of two cuts beside one folder of pictures are 겸용 as '
        'well, and never laid one over the other', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [
          ...pictures,
          writeXdts('012.xdts', twelve),
          writeXdts('057.xdts', fifty),
        ],
        cuts: [cut('1', const [])],
      );
      await import(tester);
      expect(cutsOf(session), {
        '12 12': ['A [0+6 1, 6+6 2] 1 2'],
        '57 16': ['A [0+8 2, 8+8 1] 1 2'],
      });
      expect(linked(session, '12', '57'), isTrue);
    });

    testWidgets('…and not, where each has a folder of its own: the pictures '
        'follow the sheet beside them, each into its own cut', (tester) async {
      final session = await open(
        tester,
        [
          ...await drawn(tester, 'c012/A', ['A1', 'A2']),
          ...await drawn(tester, 'c057/A', ['A1', 'A2'], red: 0x80),
          writeXdts('c012/012.xdts', twelve),
          writeXdts('c057/057.xdts', fifty),
        ],
        cuts: [cut('1', const [])],
      );
      expect(
        [
          for (final row in table(tester).rows)
            says(tester, 'into', row.path),
        ],
        [
          strings.imIntoNewLayer,
          strings.imOntoCutNamed('57'),
          strings.imOntoOpenCut,
          strings.imIntoNewCut,
        ],
      );
      await import(tester);
      expect(cutsOf(session), {
        '12 12': ['A [0+6 1, 6+6 2] 1 2'],
        '57 16': ['A [0+8 2, 8+8 1] 1 2'],
      });
      expect(linked(session, '12', '57'), isFalse);
      for (final (number, red) in [('12', 0x10), ('57', 0x80)]) {
        final its = cutNamed(session, number);
        final one = rowA(its).frames.singleWhere((cel) => cel.name == '1');
        session.selectCut(its.id);
        standUpTheCanvasOn(
          session,
          session.brushFrameKeyForCut(
            its,
            rowA(its).id,
            PictureId.first(one.id),
          ),
        );
        expect(redOfCel(session, rowA(its).id, one.id), red, reason: number);
      }
    });

    testWidgets('a cut of the number that is not open: the pictures go there '
        'with the sheet, and the open one is left as it is', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final sheet = writeXdts('c012.xdts', twelve);
      final session = await open(
        tester,
        [...pictures, sheet],
        cuts: [
          timed('1', [('1', 24)]),
          cut('012', const []),
        ],
      );
      expect(says(tester, 'into', pictures.first), strings.imOntoCutNamed('012'));
      expect(
        says(tester, 'into', '$sheet#sheet-1'),
        strings.imOntoCutNamed('012'),
      );
      await import(tester);
      expect(
        cutsOf(session),
        {
          '1 24': ['A [0+24 1]'],
          '012 12': ['A [0+6 1, 6+6 2] 1 2'],
        },
        reason: 'and the cut keeps its own way of writing its number',
      );
      expect(session.requireActiveCut.name, '012');
    });

    testWidgets('🚨…and there though the canvas has no picture of that cut yet, '
        'for which a hand\'s way into it waits', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [...pictures, writeXdts('c012.xdts', twelve)],
        cuts: [
          timed('1', [('1', 24)]),
          cut('012', [
            row('B', [('1', 24)]),
          ]),
        ],
        before: (session) {
          final there = cutNamed(session, '012');
          final cel = there.layers.single.frames.single;
          inkCelIn(
            session.renderCaches.brushFrameStore,
            session.brushFrameKeyForCut(
              there,
              there.layers.single.id,
              PictureId.first(cel.id),
            ),
            canvasSize: there.canvasSize,
            at: CanvasPoint(x: 4, y: 4),
            size: 4,
          );

          session.standsWithItsPicture.shownBy(Object());
          session.selectCut(there.id);
          expect(session.requireActiveCut.name, '1', reason: '⛔premise');
          // A move of the hand's after it: that one is let go of.
          session.selectFrameIndex(0);
          expect(session.standsWithItsPicture.cutWaitedFor, isNull);
          // The app makes it while the files are read: it is let go of again
          // at every frame, the one stood on kept.
          var holdsBack = true;
          addTearDown(() => holdsBack = false);
          tester.binding.addPersistentFrameCallback((_) {
            if (!holdsBack || session.requireActiveCut.name != '1') {
              return;
            }
            final pictures = session.playbackRig.framePictures;
            final shown = standingPicturesOf(
              session.requireActiveCut,
              session.currentFrameIndex,
              session.onionSkin.settings.value.placement,
            );
            final stood = {
              pictures.keyOf(shown.frame),
              if (shown.over case final over?) pictures.keyOf(over),
            };
            session.renderCaches.framePictureStore.letGoUnpinnedWhere(
              (key) => !stood.contains(key),
            );
          });
        },
      );
      await import(tester);
      expect(cutsOf(session), {
        '1 24': ['A [0+24 1]'],
        '012 12': [
          'B [0+24 1] 1',
          'A [0+6 1, 6+6 2] 1 2',
        ],
      });
    });

    testWidgets('…and they stay where the person sends the sheet: on the open '
        'cut, or — the sheet left out — in it', (tester) async {
      for (final to in ['open', null]) {
        final pictures = await drawn(tester, 'A', ['A1', 'A2']);
        final sheet = writeXdts('c012.xdts', twelve);
        final session = await open(
          tester,
          [...pictures, sheet],
          cuts: [cut('1', const []), cut('12', const [])],
        );
        final key = '$sheet#sheet-1';
        if (to != null) {
          await answer(tester, 'into', key, to);
        } else {
          table(tester).onSwitched!([key], false);
          await tester.pump();
        }
        expect(says(tester, 'into', pictures.first), strings.imIntoNewLayer);
        await import(tester);
        expect(session.activeTrack.cuts.last.layers, isEmpty);
        expect(session.requireActiveCut.layers.single.name, 'A');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('two cuts of the file that are there already: the pictures go '
        'to the first, the other is timed, and neither is linked', (
      tester,
    ) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [...pictures, writeTdts('all.tdts', [twelve, fifty])],
        cuts: [
          cut('1', const []),
          cut('12', const []),
          timed('57', [('1', 24)]),
        ],
      );
      await import(tester);
      expect(cutsOf(session), {
        '1 24': isEmpty,
        '12 12': ['A [0+6 1, 6+6 2] 1 2'],
        '57 16': ['A [0+8 2, 8+8 1]'],
      });
      expect(linked(session, '12', '57'), isFalse);
    });

    testWidgets('a row a sheet makes in a 겸용 cut is every one\'s, and its '
        'timing that cut\'s alone', (tester) async {
      final session = await open(
        tester,
        [
          writeTdts('all.tdts', [
            twelve,
            cut('57', [
              row('A', [('2', 8), ('1', 8)]),
              row('B', [('1', 16)]),
            ], duration: 16),
          ]),
        ],
        cuts: [cut('1', const [])],
      );
      await import(tester);
      expect(cutsOf(session), {
        '1 24': isEmpty,
        '12 12': ['A [0+6 1, 6+6 2]', 'B []'],
        '57 16': ['A [0+8 2, 8+8 1]', 'B [0+16 1]'],
      });
    });

    testWidgets('the 원화\'s file and the 동화\'s of each of two cuts: a cut a '
        'number', (tester) async {
      final session = await open(
        tester,
        [
          for (final (number, held) in [('012', twelve), ('057', fifty)])
            for (final half in ['genga', 'douga'])
              writeXdts('${number}_${half}_ts.xdts', held),
        ],
        cuts: [cut('1', const [])],
      );
      expect(
        [for (final row in table(tester).rows) says(tester, 'into', row.path)],
        everyElement(strings.imIntoNewCut),
      );
      await import(tester);
      expect(
        {
          for (final MapEntry(:key, :value) in cutsOf(session).entries)
            key: value.where((row) => !row.contains('[]')),
        },
        {
          '1 24': isEmpty,
          '12 12': ['A [0+6 1, 6+6 2]', 'A [0+6 1, 6+6 2]'],
          '57 16': ['A [0+8 2, 8+8 1]', 'A [0+8 2, 8+8 1]'],
        },
      );
    });

    testWidgets('a file that says a cut there is after one to be made of it: '
        'the new one is 겸용 of the other, as its sheet leaves it', (
      tester,
    ) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [...pictures, writeTdts('all.tdts', [fifty, twelve])],
        cuts: [cut('12', const []), cut('2', const [])],
      );
      await import(tester);
      expect([for (final cut in session.activeTrack.cuts) cut.name], [
        '12',
        '57',
        '2',
      ]);
      expect(cutsOf(session), {
        '12 12': ['A [0+6 1, 6+6 2] 1 2'],
        '57 16': ['A [0+8 2, 8+8 1] 1 2'],
        '2 24': isEmpty,
      });
      expect(linked(session, '12', '57'), isTrue);
    });

    testWidgets('겸용 is offered beside another number, and shut where there is '
        'none to be it of — and the pictures go in the one it is of', (
      tester,
    ) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final sheet = writeTdts('all.tdts', [twelve, fifty]);
      final session = await open(
        tester,
        [...pictures, sheet],
        cuts: [timed('1', [('1', 24)])],
      );
      final (first, second) = ('$sheet#sheet-1', '$sheet#sheet-2');
      expect(offered(tester, 'into', first), contains(SheetSeat.linked));
      expect(answers(tester, 'into', first), isNot(contains(SheetSeat.linked)));
      expect(answers(tester, 'into', second), contains(SheetSeat.linked));
      await answer(tester, 'into', second, 'newCut');
      await answer(tester, 'into', first, 'linked');
      expect(
        [for (final key in [pictures.first, first, second]) says(tester, 'into', key)],
        [
          strings.imOntoCutNamed('57'),
          strings.imOntoLinkedTo('57'),
          strings.imIntoNewCut,
        ],
      );
      await import(tester);
      expect(cutsOf(session), {
        '1 24': ['A [0+24 1]'],
        '57 16': ['A [0+8 2, 8+8 1] 1 2'],
        '12 12': ['A [0+6 1, 6+6 2] 1 2'],
      });
    });

    testWidgets('two of a cut each stand one after the other, after the open '
        'one — or where they were dropped', (tester) async {
      for (final (spot, order) in [
        (null, ['1', '12', '57', '2']),
        (
          const NewCutSpot(index: 2, leadingGapFrames: 0),
          ['1', '2', '12', '57'],
        ),
      ]) {
        final session = await open(
          tester,
          [writeXdts('012.xdts', twelve), writeXdts('057.xdts', fifty)],
          cuts: [cut('1', const []), cut('2', const [])],
          spot: spot,
        );
        await import(tester);
        expect(
          [for (final cut in session.activeTrack.cuts) cut.name],
          order,
          reason: '$spot',
        );
        expect(session.requireActiveCut.name, '57', reason: 'the last made');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('files that write no number: the two halves of one name are '
        'one cut\'s, and two names two', (tester) async {
      for (final (names, into) in [
        (['a_genga_ts', 'a_douga_ts'], strings.imOntoOpenCut),
        (['a_genga_ts', 'b_genga_ts'], strings.imIntoNewCut),
      ]) {
        await open(
          tester,
          [
            for (final name in names)
              writeXdts('$name.xdts', timed('', [('1', 6)])),
          ],
          cuts: [cut('1', const [])],
        );
        expect(
          [for (final row in table(tester).rows) says(tester, 'into', row.path)],
          [into, into],
          reason: '$names',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('pictures sent to a cut of their own take the sheet of the '
        'open cut with them', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [...pictures, writeXdts('c012.xdts', twelve)],
        cuts: [timed('1', [('1', 24)])],
      );
      await answer(tester, 'into', pictures.first, 'newCut');
      await import(tester);
      expect(cutsOf(session), {
        '1 24': ['A [0+24 1]'],
        '12 12': ['A [0+6 1, 6+6 2] 1 2'],
      });
    });

    testWidgets('…and stand after the open cut, not after the one of the '
        'sheet\'s number', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [...pictures, writeXdts('c012.xdts', twelve)],
        cuts: [cut('1', const []), cut('2', const []), cut('12', const [])],
      );
      await answer(tester, 'into', pictures.first, 'newCut');
      await import(tester);
      expect(
        [
          for (final cut in session.activeTrack.cuts)
            [
              for (final layer in cut.layers)
                if (layer.kind == LayerKind.animation) blocks(layer).join(' '),
            ],
        ],
        [
          isEmpty,
          ['0+1 1 1+1 2'],
          isEmpty,
          ['0+6 1 6+6 2'],
        ],
      );
    });

    testWidgets('pictures dropped in a place of the open cut stay there, and '
        'ones dropped on its canvas go with their sheet, on top', (
      tester,
    ) async {
      for (final (spot, rows) in [
        (const LayerSlotSpot(0), (['A', 'X', 'Y'], ['X', 'Y', 'A'])),
        (const AboveActiveLayerSpot(), (['X', 'Y'], ['X', 'Y', 'A'])),
      ]) {
        final pictures = await drawn(tester, 'A', ['A1', 'A2']);
        final session = await open(
          tester,
          [...pictures, writeXdts('c012.xdts', twelve)],
          cuts: [
            for (final name in ['1', '12'])
              cut(name, [
                for (final row in [row('X', [('1', 24)]), row('Y', [('1', 24)])])
                  row.copyWith(id: LayerId('$name-${row.name}')),
              ]),
          ],
          spot: spot,
        );
        await import(tester);
        final (inTheOpen, inItsOwn) = rows;
        expect(
          [
            for (final cut in session.activeTrack.cuts)
              [for (final layer in cut.layers) layer.name],
          ],
          [inTheOpen, inItsOwn],
          reason: '$spot',
        );
        expect(
          session.layerStack.rowHoldsAPicture(
            session.activeTrack.cuts.last,
            rowA(session.activeTrack.cuts.last),
          ),
          spot is AboveActiveLayerSpot,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('a line of the cut before that runs on under a new cut is left '
        'as it is by its sheet', (tester) async {
      Layer lines(Map<int, int> held) => Layer(
        id: const LayerId('s1'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          for (final at in held.keys)
            Frame(id: FrameId('line-$at'), duration: 1, name: 'line $at'),
        ],
        timeline: {
          for (final MapEntry(key: at, value: length) in held.entries)
            at: TimelineExposure.drawing(FrameId('line-$at'), length: length),
        },
      );
      final sheet = File('${temp.path}/c012.xdts')
        ..writeAsStringSync(
          buildXdtsContent(
            cut: twelve,
            half: XdtsSheetHalf.genga,
            cutLabel: '12',
            unnamedMark: InbetweenMark.two,
            trackSeLayers: [lines({8: 3})],
          ),
        );
      final session = await open(
        tester,
        [sheet.path, writeXdts('c013.xdts', timed('13', [('1', 6)]))],
        cuts: [cut('1', const [])],
        seLayers: [lines({20: 10})],
      );
      await import(tester);
      expect([for (final cut in session.activeTrack.cuts) cut.name], [
        '1',
        '12',
        '13',
      ]);
      expect(
        {
          for (final MapEntry(key: at, value: block)
              in session.activeTrack.seLayers.first.timeline.entries)
            at: block.length,
        },
        {20: 10, 32: 3},
      );
    });

    // 🗣️(판단 = 관제 2026-12-22): 「함께 온 행 — 라벨을 묻지 않는다」 is of the
    // rows the press brought, and these no picture and no sheet of 57's did.
    group('two cuts that are 겸용, each with its sheet', () {
      Layer inbetweens(List<(String, int)> held) => row('A', held).copyWith(
        id: const LayerId('cell-A'),
        mark: const LayerMark(process: LayerProcess.inbetween),
      );

      void link(EditorSessionManager session) {
        final first = session.requireActiveCut.id;
        final made = session.digitalSheets.makeLinkedCut(of: first);
        session.cutVerbs.renameCut(made, '57');
        session.selectCut(first);
      }

      for (final (how, before) in [
        ('that are there', link),
        ('one made of the other', null),
      ]) {
        testWidgets('a row the one makes in both came in for neither: the '
            'other\'s 동화 lies on the 동화 — $how', (tester) async {
          final session = await open(
            tester,
            [
              writeTdts('all.tdts', [
                cut('12', [
                  row('A', [('1', 12)]),
                  inbetweens([('1', 6), ('2', 6)]),
                ], duration: 12),
                cut('57', [inbetweens([('2', 8), ('1', 8)])], duration: 16),
              ]),
            ],
            cuts: [cut('12', [inbetweens([('1', 24)])])],
            before: before,
          );
          await import(tester);
          expect(
            {
              for (final cut in session.activeTrack.cuts)
                cut.name: {
                  for (final layer in cut.layers)
                    if (layer.kind == LayerKind.animation)
                      layer.mark.process: blocks(layer).join(' '),
                },
            },
            {
              '12': {
                LayerProcess.key: '0+12 1',
                LayerProcess.inbetween: '0+6 1 6+6 2',
              },
              '57': {
                LayerProcess.key: '',
                LayerProcess.inbetween: '0+8 2 8+8 1',
              },
            },
          );
        });
      }

      // 캔버스 베이스 패널 2026-12-22: the pictures' row was laid a frame a
      // picture in 57 too, which no sheet had timed.
      for (final (how, sheets, laid) in [
        (
          'with the sheet of the one, a row of both and timed in that one '
              'alone',
          (Cut open, Cut _) => [open],
          {
            '12 12': ['A [0+12 1]', 'B [0+6 1, 6+6 2] 1 2'],
            '57 24': ['A []', 'B [] 1 2'],
          },
        ),
        (
          'with a sheet of each, timed in each by its own',
          (Cut open, Cut other) => [open, other],
          {
            '12 12': ['A [0+12 1]', 'B [0+6 1, 6+6 2] 1 2'],
            '57 16': ['A [0+16 1]', 'B [0+8 2, 8+8 1] 1 2'],
          },
        ),
        (
          'with no sheet, as they came in the one they were brought to',
          null,
          {
            '12 24': ['A [0+24 1]', 'B [0+1 1, 1+1 2] 1 2'],
            '57 24': ['A []', 'B [] 1 2'],
          },
        ),
      ]) {
        testWidgets('🎯pictures brought $how — in one undo step', (
          tester,
        ) async {
          final pictures = await drawn(tester, 'B', ['B1', 'B2']);
          late Project before;
          final session = await open(
            tester,
            [
              ...pictures,
              if (sheets != null)
                writeTdts(
                  'all.tdts',
                  sheets(
                    cut('12', [
                      row('A', [('1', 12)]),
                      row('B', [('1', 6), ('2', 6)]),
                    ], duration: 12),
                    cut('57', [
                      row('A', [('1', 16)]),
                      row('B', [('2', 8), ('1', 8)]),
                    ], duration: 16),
                  ),
                ),
            ],
            cuts: [
              cut('12', [
                row('A', [('1', 24)]),
              ]),
            ],
            before: (session) {
              link(session);
              before = session.repository.requireProject();
            },
          );
          await import(tester);
          expect(cutsOf(session), laid);
          session.historyManager.undo();
          expect(session.repository.requireProject(), before);
        });
      }

      testWidgets('a row that was there, timed alike in both, is timed anew in '
          'the one the sheet is laid on', (tester) async {
        final session = await open(
          tester,
          [writeXdts('c012.xdts', twelve)],
          cuts: [
            cut('12', [row('A', [('1', 24)])]),
          ],
          before: (session) {
            link(session);
            final other = rowA(cutNamed(session, '57'));
            session.repository.replaceLayer(
              layer: other.copyWith(
                timeline: rowA(session.requireActiveCut).timeline,
              ),
            );
          },
        );
        await import(tester);
        expect(cutsOf(session), {
          '12 12': ['A [0+6 1, 6+6 2]'],
          '57 24': ['A [0+24 1]'],
        });
      });

      testWidgets('🚨and the rows a sheet does not name are those it was asked '
          'of: one the other just made is not deleted', (tester) async {
        SheetLayingSettings.settings.value = const SheetLayingSettings(
          rowsNotOnSheet: RowsNotOnSheet.delete,
        );
        final session = await open(
          tester,
          [
            writeTdts('all.tdts', [
              cut('12', [
                row('A', [('1', 6), ('2', 6)]),
                row('B', [('1', 12)]),
              ], duration: 12),
              fifty,
            ]),
          ],
          cuts: [
            cut('12', [row('A', [('1', 24)]), row('LO', [('1', 24)])]),
          ],
          before: link,
        );
        await import(tester);
        expect(cutsOf(session), {
          '12 12': ['A [0+6 1, 6+6 2]', 'B [0+12 1]'],
          '57 16': ['A [0+8 2, 8+8 1]', 'B []'],
        });
      });
    });

    testWidgets('a 겸용 cut made for the pictures\' second sheet is timed on '
        'their row, not on the one that was there', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final session = await open(
        tester,
        [...pictures, writeTdts('all.tdts', [twelve, fifty])],
        cuts: [timed('12', [('1', 24)])],
        before: (session) => inkCel(
          session,
          session.brushFrameKeyForCut(
            session.requireActiveCut,
            const LayerId('row-A'),
            const PictureId.first(FrameId('A-1')),
          ),
          canvasSize: session.requireActiveCut.canvasSize,
          at: CanvasPoint(x: 4, y: 4),
          size: 4,
        ),
      );
      await import(tester);
      expect(cutsOf(session).values.map((rows) => rows.toSet()), [
        {'A [0+24 1] 1', 'A [0+6 1, 6+6 2] 1 2'},
        {'A [] 1', 'A [0+8 2, 8+8 1] 1 2'},
      ]);
    });

    testWidgets('the rows it does not name are hidden in the cut it is laid '
        'on, open or not', (tester) async {
      SheetLayingSettings.settings.value = const SheetLayingSettings(
        rowsNotOnSheet: RowsNotOnSheet.hide,
      );
      final session = await open(
        tester,
        [writeXdts('c012.xdts', twelve)],
        cuts: [
          cut('1', const []),
          cut('12', [row('A', [('1', 24)]), row('LO', [('1', 24)])]),
        ],
      );
      await import(tester);
      expect(
        {
          for (final layer in cutNamed(session, '12').layers)
            layer.name: layer.isVisible,
        },
        {'A': true, 'LO': false},
      );
    });

    testWidgets('pictures that go to a project of their own: the sheet stays '
        'out of this one', (tester) async {
      final pictures = await drawn(tester, 'A', ['A1', 'A2']);
      final sheet = writeXdts('c012.xdts', twelve);
      await open(
        tester,
        [...pictures, sheet],
        cuts: [cut('1', const [])],
      );
      await answer(tester, 'into', pictures.first, 'newProject');
      expect(says(tester, 'into', '$sheet#sheet-1'), strings.imExcluded);
    });
  });

  // 🗣️유저 2026-12-22: 「임포트창에서 임포트할 탭 고르도록. 옵션같은항목에서.
  // 기본값은 마지막탭 둠. 해당 항목에서 탭의 이름 표시하도록」.
  group('🎯a sheet of several tabs', () {
    /// A TDTS of [cuts], each a list of its tabs by their names.
    String writeTabs(String file, List<List<(String, Cut)>> cuts) {
      final path = writeTdts(file, [for (final tabs in cuts) tabs.first.$2]);
      final written = File(path).readAsStringSync();
      final head = written.indexOf('\n') + 1;
      final json = jsonDecode(written.substring(head)) as Map<String, dynamic>;
      for (final (index, tabs) in cuts.indexed) {
        final sheet = (json['timeSheets'] as List)[index] as Map;
        sheet['timeTables'] = [
          for (final (name, of) in tabs)
            {
              ...(tdtsTimeSheet(
                    cut: of,
                    cutLabel: of.name,
                    unnamedMark: InbetweenMark.two,
                    instructionDefById: CameraInstructionSet.standard.defById,
                  )['timeTables']
                  as List)
                  .single as Map,
              'name': name,
            },
        ];
      }
      File(path).writeAsStringSync(
        '${written.substring(0, head)}${jsonEncode(json)}',
      );
      return path;
    }

    Cut tab(int length) => cut('12', [
      if (length > 0) row('A', [('$length', length)]),
    ], duration: length == 0 ? 24 : length);

    testWidgets('is one row, on the last anything is written on — and lays '
        'the one the person picks', (tester) async {
      for (final (pick, laid) in [(null, 8), (0, 6)]) {
        final path = writeTabs('c012.tdts', [
          [('LO', tab(6)), ('LOe', tab(8)), ('', tab(0))],
        ]);
        final key = '$path#sheet-1';
        final session = await open(
          tester,
          [path],
          cuts: [cut('1', const [])],
        );
        expect(table(tester).rows, hasLength(1));
        expect(says(tester, 'into', key), strings.imOntoOpenCut);
        expect(says(tester, 'option', key), 'LOe');
        await tester.tap(
          find.byKey(ValueKey<String>('import-cell-option-$key')),
        );
        await settle(tester);
        for (final (index, name) in ['LO', 'LOe', '3'].indexed) {
          expect(
            find.descendant(
              of: find.byKey(ValueKey<String>('import-option-option-tab-$index')),
              matching: find.text(name),
            ),
            findsOneWidget,
          );
        }
        await tester.tap(
          find.byKey(ValueKey<String>('import-option-option-tab-${pick ?? 1}')),
        );
        await settle(tester);
        expect(says(tester, 'option', key), pick == null ? 'LOe' : 'LO');
        await import(tester);
        expect(session.requireActiveCut.duration, laid);
        expect(blocks(rowA(session.requireActiveCut)), ['0+$laid $laid']);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('each cut of a file its own, beside what becomes of the rows '
        'the picked one does not name', (tester) async {
      final path = writeTabs('all.tdts', [
        [('G', tab(6)), ('D', tab(8))],
        [('only', cut('57', [row('B', [('1', 4)])], duration: 4))],
      ]);
      final session = await open(
        tester,
        [path],
        cuts: [
          cut('12', [row('A', [('1', 24)]), row('LO', [('1', 24)])]),
          cut('57', [row('B', [('1', 24)])]),
        ],
      );
      final (first, second) = ('$path#sheet-1', '$path#sheet-2');
      expect(says(tester, 'option', second), 'only');
      expect(
        table(tester).columns
            .singleWhere((column) => column.id == 'option')
            .lockedFor(second),
        isTrue,
        reason: 'one tab, and nothing else to ask',
      );
      expect(
        says(tester, 'option', first),
        'D · ${strings.imRowsNotOnSheetLeave}',
      );
      // The two questions of the cell, a line between them, each with its
      // own answer lit.
      final options = table(tester).columns.singleWhere(
        (column) => column.id == 'option',
      );
      expect(
        [
          for (final value in options.answersFor(first))
            if (options.hasGiven(first, value)) '$value',
        ],
        ['tab-1', '${RowsNotOnSheet.leave}'],
      );
      await tester.tap(
        find.byKey(ValueKey<String>('import-cell-option-$first')),
      );
      await settle(tester);
      final popup = find.ancestor(
        of: find.byKey(const ValueKey<String>('import-option-option-tab-0')),
        matching: find.byType(Column),
      );
      expect(
        find.descendant(of: popup.first, matching: find.byType(Divider)),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('import-option-option-tab-0')),
      );
      await settle(tester);
      await answer(tester, 'option', first, RowsNotOnSheet.hide.name);
      expect(
        says(tester, 'option', first),
        'G · ${strings.imRowsNotOnSheetHide}',
      );
      await import(tester);
      expect(blocks(rowA(cutNamed(session, '12'))), ['0+6 6']);
      expect(
        [
          for (final layer in cutNamed(session, '12').layers) layer.isVisible,
        ],
        [true, false],
      );
    });
  });

  group('the rows of the cut the sheet does not name', () {
    String sheetOfA() => writeXdts(
      'sheet.xdts',
      cut('1', [
        row('A', [('1', 24)]),
      ]),
    );

    testWidgets('are left alone until the person says otherwise, and what '
        'they said is what the next sheet is offered', (tester) async {
      final path = sheetOfA();
      final session = await open(
        tester,
        [path],
        cuts: [
          cut('1', [
            row('A', [('1', 24)]),
            row('LO', [('1', 24)]),
          ]),
        ],
      );
      final key = '$path#sheet-1';
      expect(
        says(tester, 'option', key),
        '1 · ${strings.imRowsNotOnSheetLeave}',
      );
      await answer(tester, 'option', key, RowsNotOnSheet.hide.name);
      await import(tester);
      expect(
        {
          for (final layer in session.requireActiveCut.layers)
            layer.name: layer.isVisible,
        },
        {'A': true, 'LO': false},
      );
      expect(
        SheetLayingSettings.settings.value.rowsNotOnSheet,
        RowsNotOnSheet.hide,
      );
    });

    testWidgets('are deleted where none holds a picture', (tester) async {
      SheetLayingSettings.settings.value = const SheetLayingSettings(
        rowsNotOnSheet: RowsNotOnSheet.delete,
      );
      final path = sheetOfA();
      final session = await open(
        tester,
        [path],
        cuts: [
          cut('1', [
            row('A', [('1', 24)]),
            row('LO', [('1', 24)]),
          ]),
        ],
      );
      expect(
        says(tester, 'option', '$path#sheet-1'),
        '1 · ${strings.imRowsNotOnSheetDelete}',
      );
      await import(tester);
      expect(session.requireActiveCut.layers.map((layer) => layer.name), ['A']);
    });

    // A row riding one goes with it, so a picture on that is one as well.
    for (final (where, inked, mode) in [
      ('one', 'LO', AttachedMode.free),
      ('a row riding one', 'LO+1', AttachedMode.free),
      ('a synced row riding one', 'LO+1', AttachedMode.synced),
    ]) {
      testWidgets('🚨and never where $where does: the answer is shut, and says '
          'why', (tester) async {
        SheetLayingSettings.settings.value = const SheetLayingSettings(
          rowsNotOnSheet: RowsNotOnSheet.delete,
        );
        final path = sheetOfA();
        final session = await open(
          tester,
          [path],
          cuts: [
            cut('1', [
              row('LO', [('1', 24)]),
              row('LO+1', [('1', 24)]).copyWith(
                attachedToLayerId: const LayerId('row-LO'),
                attachedMode: mode,
              ),
              row('A', [('1', 24)]),
            ]),
          ],
          before: (session) => inkCel(
            session,
            session.brushFrameKeyForCut(
              session.requireActiveCut,
              LayerId('row-$inked'),
              PictureId.first(FrameId('$inked-1')),
            ),
            canvasSize: session.requireActiveCut.canvasSize,
            at: CanvasPoint(x: 4, y: 4),
            size: 4,
          ),
        );
        final key = '$path#sheet-1';
        expect(
          says(tester, 'option', key),
          '1 · ${strings.imRowsNotOnSheetLeave}',
        );
        expect(answers(tester, 'option', key).skip(1), [
          RowsNotOnSheet.leave,
          RowsNotOnSheet.hide,
        ]);
        await tester.tap(
          find.byKey(ValueKey<String>('import-cell-option-$key')),
        );
        await tester.pumpAndSettle();
        expect(find.text(strings.imRowsNotOnSheetHoldPictures), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        await import(tester);
        expect(session.requireActiveCut.layers.map((layer) => layer.name), [
          'LO',
          'LO+1',
          'A',
        ]);
      });
    }
  });

  test('the one door hands the window the sheets of a folder with its pictures, '
      'and the folder for its token', () async {
    final folder = Directory('${temp.path}/c012')..createSync();
    File('${folder.path}/A1.png').writeAsBytesSync(const []);
    writeXdts('c012/c012.xdts', cut('12', const []));
    List<String> named(List<FolderGrant> picked) => [
      for (final grant in picked) fileNameOfPath(grant.path!),
    ];
    expect(
      named(
        intoTheImportWindow(
          await sortOpened(await handedPaths([folder.path])),
        ),
      ),
      ['A1.png', 'c012.xdts', 'c012'],
    );
    File('${folder.path}/A1.png').deleteSync();
    expect(
      named(
        intoTheImportWindow(
          await sortOpened(await handedPaths([folder.path])),
        ),
      ),
      ['c012.xdts', 'c012'],
    );
  });

  testWidgets('a window that registers files for later lays nothing until '
      'the person says where', (tester) async {
    final path = writeXdts('sheet.xdts', cut('1', const []));
    await open(tester, [path], cuts: [cut('1', const [])], poolOnly: true);
    expect(says(tester, 'into', '$path#sheet-1'), strings.imExcluded);
  });

  testWidgets('🎯two pictures alike are two cels where a sheet that comes in '
      'has a column of theirs — and one held on where none does', (
    tester,
  ) async {
    final pictures = (await tester.runAsync(
      () async => [
        for (final name in ['A1', 'A2'])
          await writeSolidPng(temp, '$name.png', rgba: 0x112233FF),
      ],
    ))!;
    final sheet = writeXdts(
      'c012.xdts',
      cut('12', [
        row('A', [('2', 6), ('1', 6)]),
      ], duration: 12),
    );
    final ofB = cut('13', [
      row('B', [('1', 12)]),
    ], duration: 12);
    for (final (files, laid, cels) in [
      ([...pictures, sheet], ['0+6 2', '6+6 1'], 2),
      (pictures, ['0+2 1'], 1),
      ([...pictures, writeXdts('c013.xdts', ofB)], ['0+2 1'], 1),
      // This one has a column for A with nothing on it (F-730): the next sheet
      // of the cut may name either.
      ([...pictures, writeTdts('c013.tdts', [ofB])], <String>[], 2),
    ]) {
      final session = await open(tester, files, cuts: [cut('1', const [])]);
      await import(tester);
      final came = rowA(session.requireActiveCut);
      expect((blocks(came), came.frames.length).toString(), '($laid, $cels)');
      expect(
        came.frames.map(
          (cel) => session.layerStack.celHoldsAPicture(
            session.requireActiveCut,
            came.id,
            cel.id,
          ),
        ),
        everyElement(isTrue),
      );
    }
  });

  testWidgets('🎯a sheet whose bytes are still in the cloud is waited for as a '
      'picture is, and is a row once they are here', (tester) async {
    final path = writeXdts(
      'c012.xdts',
      cut('12', [
        row('A', [('1', 12)]),
      ], duration: 12),
    );
    final bytes = File(path).readAsBytesSync();
    final cloudLine = strings.openWaitingCloudTemplate.split('{sec}').first;
    await tester.runAsync(() => emptyWhenFree(File(path)));
    await open(tester, [path], cuts: [cut('1', const [])]);
    expect(table(tester).rows, isEmpty);
    expect(
      await settleAsync(
        tester,
        () => find.textContaining(cloudLine).evaluate().isNotEmpty,
        step: const Duration(milliseconds: 300),
      ),
      isTrue,
      reason: 'the status line says whose work the wait is',
    );
    await tester.runAsync(() => File(path).writeAsBytes(bytes));
    expect(
      await settleAsync(
        tester,
        () => table(tester).rows.isNotEmpty,
        step: const Duration(milliseconds: 300),
      ),
      isTrue,
    );
    expect(says(tester, 'into', '$path#sheet-1'), strings.imOntoOpenCut);
    expect(find.textContaining(cloudLine), findsNothing);
  });

  testWidgets('…and one that never comes is named, once the wait is stopped', (
    tester,
  ) async {
    final path = '${temp.path}/never.xdts';
    File(path).writeAsStringSync('');
    await open(tester, [path], cuts: [cut('1', const [])]);
    final cloudLine = strings.openWaitingCloudTemplate.split('{sec}').first;
    expect(
      await settleAsync(
        tester,
        () => find.textContaining(cloudLine).evaluate().isNotEmpty,
        step: const Duration(milliseconds: 300),
      ),
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey<String>('import-cancel-button')));
    expect(
      await settleAsync(
        tester,
        () => find.textContaining(cloudLine).evaluate().isEmpty,
        step: const Duration(milliseconds: 300),
      ),
      isTrue,
    );
    expect(table(tester).rows, isEmpty);
    final notice = await openImportWarnings(tester);
    expect(
      find.descendant(of: notice, matching: find.textContaining('never')),
      findsOneWidget,
    );
  });

  testWidgets('a file that is no sheet is named, and no row is made', (
    tester,
  ) async {
    final path = '${temp.path}/broken.xdts';
    File(path).writeAsStringSync('not a sheet');
    await open(tester, [path], cuts: [cut('1', const [])]);
    expect(table(tester).rows, isEmpty);
    final notice = await openImportWarnings(tester);
    expect(
      find.descendant(of: notice, matching: find.textContaining('broken')),
      findsOneWidget,
    );
  });
}
