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
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_laying_settings.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/menu/opened_files_door.dart'
    show intoTheImportWindow, sortOpened;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart'
    show redOfCel, standUpTheCanvasOn;
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/import_warnings.dart';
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

  /// The window on [paths], over a project of [cuts], the first open.
  Future<EditorSessionManager> open(
    WidgetTester tester,
    List<String> paths, {
    required List<Cut> cuts,
    bool poolOnly = false,
    void Function(EditorSessionManager session)? before,
  }) async {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [Track(id: const TrackId('t'), name: 'T', cuts: cuts)],
      ),
    );
    addTearDown(session.dispose);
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
                  poolOnly: poolOnly,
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
    expect(says(tester, 'option', key), '—', reason: 'it names every row');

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
            session.brushFrameKeyForCut(laid, first.id, first.frames.first.id),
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
    // folder of the column's, and the stage is the one's over it.
    for (final (folder, stage) in [
      ('02_原画・原画修正', LayerProcess.key),
      ('03_動画・動画修正', LayerProcess.inbetween),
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
        ('all · 2', strings.imIntoNewCut),
        ('all · 3', strings.imIntoNewCut),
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
      expect(says(tester, 'option', key), strings.imRowsNotOnSheetLeave);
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
        strings.imRowsNotOnSheetDelete,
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
              FrameId('$inked-1'),
            ),
            canvasSize: session.requireActiveCut.canvasSize,
            at: CanvasPoint(x: 4, y: 4),
            size: 4,
          ),
        );
        final key = '$path#sheet-1';
        expect(says(tester, 'option', key), strings.imRowsNotOnSheetLeave);
        expect(answers(tester, 'option', key), [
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
      named(intoTheImportWindow(await sortOpened([handedPath(folder.path)]))),
      ['A1.png', 'c012.xdts', 'c012'],
    );
    File('${folder.path}/A1.png').deleteSync();
    expect(
      named(intoTheImportWindow(await sortOpened([handedPath(folder.path)]))),
      ['c012.xdts', 'c012'],
    );
  });

  testWidgets('a window that registers files for later lays nothing until '
      'the person says where', (tester) async {
    final path = writeXdts('sheet.xdts', cut('1', const []));
    await open(tester, [path], cuts: [cut('1', const [])], poolOnly: true);
    expect(says(tester, 'into', '$path#sheet-1'), strings.imExcluded);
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
