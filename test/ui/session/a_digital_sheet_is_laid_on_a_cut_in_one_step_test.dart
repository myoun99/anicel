import 'dart:collection';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/digital_sheet.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_laying_settings.dart';
import 'package:anicel/src/models/sheet_memo_side.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/import/digital_sheet_reader.dart';
import 'package:anicel/src/services/import/digital_sheet_rows.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timesheet/cut_sheet_document.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/draw_on_current_frame.dart';

/// A DIGITAL TIMESHEET LAID ON A CUT: its length, its name, its rows, its
/// lines, its camera and its screen changes, in ONE undo step — and a sheet
/// of ours laid on the cut it was written of changes nothing
/// (🗣️유저 2026-12-19, card a-digital-timesheet-comes-in-and-goes-out-whole).
void main() {
  const cut301 = CutId('301');
  const cut302 = CutId('302');

  Layer celRow(String id, String name, {LayerProcess? process}) => Layer(
    id: LayerId(id),
    name: name,
    mark: LayerMark(process: process ?? LayerProcess.key),
    frames: [
      for (final number in ['1', '2'])
        Frame(id: FrameId('$id-$number'), duration: 1, name: number),
    ],
    timeline: {
      0: TimelineExposure.drawing(FrameId('$id-1'), length: 12),
      12: TimelineExposure.drawing(FrameId('$id-2'), length: 12),
    },
  );

  Cut cut(CutId id, List<Layer> layers) => Cut(
    id: id,
    name: id.value,
    duration: 24,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: layers,
  );

  /// Two 24-frame cuts with an O.L over frames 18..29, and a sound on S1
  /// that runs from the first into the second, where a line of its own runs on
  /// past its end.
  EditorSessionManager session() {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'T',
            seLayers: [
              Layer(
                id: const LayerId('s1'),
                name: 'S1',
                kind: LayerKind.se,
                frames: [
                  Frame(
                    id: const FrameId('line'),
                    duration: 1,
                    name: '行くぞ',
                    seName: 'TARO',
                  ),
                  Frame(
                    id: const FrameId('answer'),
                    duration: 1,
                    name: 'おう',
                    seName: 'JIRO',
                  ),
                ],
                timeline: const {
                  20: TimelineExposure.drawing(FrameId('line'), length: 8),
                  44: TimelineExposure.drawing(FrameId('answer'), length: 8),
                },
                audioClips: [
                  AudioClip(
                    filePath: 'go.wav',
                    frameId: const FrameId('line'),
                  ),
                ],
              ),
            ],
            cuts: [
              cut(cut301, [
                celRow('a', 'A'),
                celRow('b', 'B'),
                celRow('t', 'A', process: LayerProcess.inbetween),
              ]),
              cut(cut302, [celRow('c', 'A')]),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    s.transitions.updateTransitionInstructions({
      18: const InstructionEvent(instructionId: 'ol', length: 12),
    });
    s.selectCut(cut301);
    return s;
  }

  Cut cutOf(EditorSessionManager s, [CutId id = cut301]) => s.cutById(id)!;

  Layer rowNamed(EditorSessionManager s, String name) =>
      cutOf(s).layers.firstWhere((layer) => layer.name == name);

  DigitalSheetCel cel(int start, int length, String number) => (
    start: start,
    length: length,
    number: number,
    headMark: null,
    marks: const {},
  );

  Map<int, int> blocks(Layer layer) => {
    for (final MapEntry(key: at, value: exposure) in layer.timeline.entries)
      if (!exposure.ghost) at: exposure.length!,
  };

  testWidgets('🎯a blank frame nobody named writes no mark on the sheets until '
      'it is drawn on — and the sheet laid on it changes nothing', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame();
    final open = s.requireActiveCut;
    final blank = open.layers.firstWhere((row) => row.name == 'A');
    expect(
      (blank.timeline.values.single.length, blank.frames.single.celNumber),
      (1, null),
      reason: 'premise',
    );
    List<String> sheets() => [
      cutXdtsContent(s, cut: open, half: XdtsSheetHalf.genga, cutStartFrame: 0),
      cutsTdtsContent(s, cuts: [open], cutStartFrameOf: (_) => 0),
    ];
    final before = s.repository.requireProject();
    for (final sheet in sheets()) {
      expect(sheet, isNot(contains('SYMBOL_TICK')));
      s.digitalSheets.lay(
        readDigitalSheets(sheet, half: XdtsSheetHalf.genga)!.single.single,
        cutId: open.id,
      );
      expect(s.repository.requireProject(), before);
    }
    inkTheCurrentCel(s);
    expect(sheets(), everyElement(contains('SYMBOL_TICK')));
  });

  testWidgets('what a sheet takes off its frames is said once, not by the '
      'same sheet laid again', (tester) async {
    final s = session();
    for (final cel in ['a-1', 'b-1', 't-1']) {
      inkCel(
        s,
        s.brushFrameKeyForCut(
          cutOf(s),
          LayerId(cel.split('-').first),
          PictureId.first(FrameId(cel)),
        ),
        canvasSize: cutOf(s).canvasSize,
        at: CanvasPoint(x: 10, y: 10),
        size: 4,
      );
    }
    final sheet = DigitalSheet(
      cut: '301',
      duration: 24,
      action: [
        (name: 'A', cels: [cel(0, 24, '2')]),
        (name: 'B', cels: [cel(0, 24, '1')]),
      ],
      cell: [
        (name: 'A', cels: [cel(0, 24, '2')]),
      ],
    );
    List<({String row, int count})> off() => s.digitalSheets.picturesOnNoFrame(
      cut301,
      s.digitalSheets.lay(sheet, cutId: cut301).picturesOff,
    );
    expect(
      off(),
      [(row: 'A', count: 1), (row: 'A', count: 1)],
      reason: 'the 원화 A and the 동화 A, once each — B lost a blank cel',
    );
    expect(off(), isEmpty);
  });

  // 🐛2026-12-22 (상담): the A it had stayed an LO.
  testWidgets('🎯a 원화 sheet laid in a new project makes 원화 rows of all of '
      'them, the A it had and in the cut 겸용 with it too — in one undo step', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final open = s.requireActiveCut.id;
    final linked = s.digitalSheets.makeLinkedCut(of: open);
    Map<String, LayerProcess?> labels(CutId cut) => {
      for (final layer in s.cutById(cut)!.layers)
        if (layer.kind == LayerKind.animation) layer.name: layer.mark.process,
    };
    expect(labels(open), {'A': LayerProcess.layout}, reason: 'premise');
    final before = s.repository.requireProject();
    s.digitalSheets.lay(
      DigitalSheet(
        cut: '',
        duration: 24,
        action: [
          for (final name in ['A', 'B']) (name: name, cels: [cel(0, 24, '1')]),
        ],
      ),
      cutId: open,
    );
    for (final cut in [open, linked]) {
      expect(labels(cut), {'A': LayerProcess.key, 'B': LayerProcess.key});
    }
    s.historyManager.undo();
    expect(s.repository.requireProject(), before);
  });

  testWidgets('🎯a sheet of ours laid on its own cut changes nothing — in a cut an '
      'O.L leaves and in the one it arrives into', (tester) async {
    final s = session();
    final before = s.repository.requireProject();
    for (final (id, start) in [(cut301, 0), (cut302, 24)]) {
      for (final half in XdtsSheetHalf.values) {
        final sheet = readDigitalSheets(
          cutXdtsContent(s, cut: cutOf(s, id), half: half, cutStartFrame: start),
          half: half,
        )!.single.single;
        expect(sheet.duration, 30, reason: 'fixture: the のりしろ is on it');
        expect(s.digitalSheets.lay(sheet, cutId: id).soundsLost, isEmpty);
      }
      final both = readDigitalSheets(
        cutsTdtsContent(
          s,
          cuts: [cutOf(s, id)],
          cutStartFrameOf: (_) => start,
        ),
        half: XdtsSheetHalf.genga,
      )!.single.single;
      s.digitalSheets.lay(both, cutId: id);
    }
    expect(s.repository.requireProject(), before);
  });

  // 🚨F-730: a TDTS has its seven cel columns and its two of camerawork
  // whatever the cut has, so ours names `B` and `2` of a cut whose rows of
  // those names are switched off.
  testWidgets('🚨a sheet of ours laid on its own cut leaves the rows that are '
      'off it as they were — the columns it has in their names are blank', (
    tester,
  ) async {
    final s = session();
    s.repository.updateProject((project) {
      final track = project.tracks.single;
      return project.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              cut(cut301, [
                celRow('a', 'A'),
                celRow('b', 'B').copyWith(onTimesheet: false),
                Layer(
                  id: const LayerId('direction'),
                  name: '2',
                  kind: LayerKind.instruction,
                  onTimesheet: false,
                  frames: const [],
                  timeline: const {},
                  instructions: SplayTreeMap.of({
                    0: const InstructionEvent(instructionId: 'fix', length: 6),
                  }),
                ),
              ]),
              track.cuts.last,
            ],
          ),
        ],
      );
    });
    final before = s.repository.requireProject();
    final ours = readDigitalSheets(
      cutsTdtsContent(s, cuts: [cutOf(s)], cutStartFrameOf: (_) => 0),
      half: XdtsSheetHalf.genga,
    )!.single.single;
    expect(
      [for (final column in ours.action!) column.name],
      ['A', 'B', 'C', 'D', 'E', 'F', 'G'],
      reason: 'premise: the sheet has a column of the row\'s name',
    );
    expect(
      [for (final column in ours.cameraworks) column.name],
      contains('2'),
      reason: 'premise',
    );
    s.digitalSheets.lay(ours, cutId: cut301);
    expect(s.repository.requireProject(), before);
  });

  for (final (onSheet, left) in [(true, 0), (false, 1)]) {
    testWidgets('a camerawork column that holds the camera\'s move alone says '
        'nothing of the direction row of its name — '
        '${onSheet ? 'which empties' : 'which is off the sheet, and stays'}', (
      tester,
    ) async {
      final s = session();
      const row = LayerId('direction');
      s.repository.updateProject((project) {
        final track = project.tracks.single;
        return project.copyWith(
          tracks: [
            track.copyWith(
              cuts: [
                cut(cut301, [
                  Layer(
                    id: row,
                    name: '1',
                    kind: LayerKind.instruction,
                    onTimesheet: onSheet,
                    frames: const [],
                    timeline: const {},
                    instructions: SplayTreeMap.of({
                      0: const InstructionEvent(
                        instructionId: 'fix',
                        length: 6,
                      ),
                    }),
                  ),
                ]),
                track.cuts.last,
              ],
            ),
          ],
        );
      });
      s.digitalSheets.lay(
        DigitalSheet(
          cut: '301',
          duration: cutOf(s).duration,
          cameraworks: [
            (
              name: '1',
              works: [
                (
                  start: 0,
                  length: 13,
                  term: 'PAN',
                  text: '',
                  endA: null,
                  endB: null,
                  camera: [
                    for (var i = 0; i < 13; i += 1)
                      (
                        x: 320.0 + i * 10,
                        y: 180.0,
                        scale: 100.0,
                        rotation: 0.0,
                        pivotX: 320.0,
                        pivotY: 180.0,
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
        cutId: cut301,
      );
      expect(cutOf(s).camera.track.position.keys.keys, [0, 12]);
      expect(
        cutOf(s).layers.firstWhere((layer) => layer.id == row).instructions,
        hasLength(left),
      );
    });
  }

  testWidgets('🎯another sheet changes the cut as it says, in one undo step', (tester) async {
    final s = session();
    s.cutVerbs.updateCutNote(
      cutId: cut301,
      side: SheetMemoSide.right,
      note: 'its own',
    );
    final before = s.repository.requireProject();
    final steps = s.historyManager.undoCount;

    final laid = s.digitalSheets.lay(
      DigitalSheet(
        cut: '301A',
        scene: '4',
        memo: 'リテイク',
        books: const [(boundary: 2, label: 'BOOK')],
        duration: 48,
        action: [
          (name: 'A', cels: [cel(0, 30, '1'), cel(30, 18, '7')]),
          (name: 'C', cels: [cel(0, 48, '1')]),
        ],
        cell: const [
          (name: 'A', cels: []),
          (name: 'B', cels: []),
        ],
        dialogs: const [
          (
            name: 'S1',
            lines: [(start: 2, length: 6, speaker: 'JIRO', words: 'マテ')],
          ),
        ],
        cameraworks: [
          (
            name: '1',
            works: [
              (
                start: 0,
                length: 13,
                term: 'PAN',
                text: '',
                endA: null,
                endB: null,
                camera: [
                  for (var i = 0; i < 13; i += 1)
                    (
                      x: 320.0 + i * 10,
                      y: 180.0,
                      scale: 100.0,
                      rotation: 0.0,
                      pivotX: 320.0,
                      pivotY: 180.0,
                    ),
                ],
              ),
              (
                start: 20,
                length: 6,
                term: 'FIX',
                text: '',
                endA: null,
                endB: null,
                camera: null,
              ),
            ],
          ),
        ],
      ),
      cutId: cut301,
    );

    expect(s.historyManager.undoCount, steps + 1);
    final cut = cutOf(s);
    expect((cut.name, cut.metadata.scene), ('301A', '4'));
    expect(
      (cut.metadata.memo, cut.metadata.rightMemo),
      ('リテイク', ''),
      reason: 'the sheet\'s one memo is all of the cut\'s',
    );
    expect(cut.duration, 48, reason: 'it writes no O.L: as long as it says');
    expect(
      s.activeTrack.transitionLayer.instructions.keys,
      [42],
      reason: 'and rides the cut\'s end',
    );
    expect(blocks(rowNamed(s, 'A')), {0: 30, 30: 18});
    expect(blocks(rowNamed(s, 'C')), {0: 48});
    expect(
      cut.layers.indexWhere((layer) => layer.name == 'BOOK'),
      cut.layers.indexWhere((layer) => layer.name == 'C') + 1,
      reason: 'over the second column',
    );
    expect(
      [
        for (final layer in cut.layers)
          if (layer.kind == LayerKind.animation) layer.name,
      ],
      ['A', 'C', 'B', 'A'],
    );
    expect(
      blocks(cut.layers.firstWhere((layer) => layer.id.value == 't')),
      {0: 12, 12: 12},
      reason: 'a blank CELL block says nothing of the 動画',
    );
    expect(cut.camera.track.position.keys.keys, [0, 12]);
    expect(
      cut.layers
          .firstWhere((layer) => layer.kind == LayerKind.instruction)
          .instructions,
      {20: const InstructionEvent(instructionId: 'fix', length: 6)},
    );
    expect(
      blocks(s.activeTrack.seLayers.first),
      {2: 6, 44: 8},
      reason: 'the line of the cut after stays where it is on the track',
    );
    expect(laid.soundsLost, ['go.wav']);

    s.historyManager.undo();
    expect(s.repository.requireProject(), before);
  });

  testWidgets('🚨a sheet on a cut of its own leaves the lines it lands over', (
    tester,
  ) async {
    final s = session();
    const sheet = DigitalSheet(
      cut: '301B',
      duration: 24,
      dialogs: [
        (
          name: 'S1',
          lines: [(start: 14, length: 3, speaker: '', words: 'マテ')],
        ),
      ],
    );
    final made = s.digitalSheets.makeCutFor(
      sheet,
      landing: (trackId: const TrackId('t'), index: 1, leadingGapFrames: 0),
    );
    s.digitalSheets.lay(
      sheet,
      cutId: made,
      together: (
        rows: const {},
        sheets: const [],
        cutIsNew: true,
      ),
    );
    expect([for (final cut in s.activeTrack.cuts) cut.name], [
      '301',
      '301B',
      '302',
    ], reason: 'fixture: it stands over the ends of both lines');
    expect(
      blocks(s.activeTrack.seLayers.first),
      {20: 8, 32: 3, 44: 8},
      reason: 'its own counts from the のりしろ the O.L gives it, as its cels',
    );
  });

  testWidgets('a scene the cut writes its own way is left so, and another is '
      'the sheet\'s', (tester) async {
    for (final (said, scene) in [('1', '01'), ('2', '2'), ('', '01')]) {
      final s = session();
      s.cutVerbs.renameCut(cut301, '301', scene: '01');
      s.digitalSheets.lay(
        DigitalSheet(cut: '301', scene: said, duration: 24),
        cutId: cut301,
      );
      expect(cutOf(s).metadata.scene, scene, reason: 'a sheet of "$said"');
    }
  });

  testWidgets('the rows it does not name are asked about: let be, hidden or deleted', (tester) async {
    final sheet = DigitalSheet(
      cut: '301',
      duration: 30,
      action: [
        (name: 'A', cels: [cel(0, 30, '1')]),
      ],
    );
    for (final (others, left) in [
      (RowsNotOnSheet.leave, ['A', 'B', 'A']),
      (RowsNotOnSheet.hide, ['A', 'A']),
      (RowsNotOnSheet.delete, ['A', 'A']),
    ]) {
      final s = session();
      final rows = s.digitalSheets.rowsNotOn(sheet, cutId: cut301);
      expect(rows, [const LayerId('b')]);
      s.digitalSheets.lay(
        sheet,
        cutId: cut301,
        others: (become: others, rows: rows),
      );
      expect(
        [
          for (final layer in cutOf(s).layers)
            if (layer.kind == LayerKind.animation && layer.isVisible)
              layer.name,
        ],
        left,
        reason: '$others',
      );
      expect(
        cutOf(s).layers.any((layer) => layer.id.value == 'b'),
        others != RowsNotOnSheet.delete,
      );
    }
  });

  /// The rows of the first cut that show the drawing [number] alone.
  List<String> rowsShowing(EditorSessionManager s, String number) => [
    for (final layer in cutOf(s).layers)
      if (layer.kind != LayerKind.instruction &&
          layer.kind != LayerKind.camera &&
          blocks(layer).length == 1 &&
          layer.frames
                  .singleWhere(
                    (frame) => frame.id == layer.timeline[0]?.frameId,
                    orElse: () => layer.frames.first,
                  )
                  .name ==
              number)
        layer.id.value,
  ];

  // 🗣️(판단 = 관제 2026-12-22): 「함께 온 행 — 라벨을 묻지 않는다」 · 「이번
  // 놓기에서 다른 시트나 다른 칸이 이미 가진 행은 후보가 아니다」.
  group('🎯two blocks and the rows that came in for them', () {
    DigitalSheetCelRow one(String number) =>
        (name: 'A', cels: [cel(0, 30, number)]);
    const duration = 30;

    testWidgets('one sheet of both: the 동화 A that came in is not had by the '
        'ACTION block, laid first', (tester) async {
      final s = session();
      s.digitalSheets.lay(
        DigitalSheet(
          cut: '301',
          duration: duration,
          action: [one('G')],
          cell: [one('D')],
        ),
        cutId: cut301,
        together: (rows: {const LayerId('t')}, sheets: const [], cutIsNew: false),
      );
      expect(rowsShowing(s, 'G'), ['a']);
      expect(rowsShowing(s, 'D'), ['t']);
    });

    testWidgets('one that came in alone goes to the block that writes on it, '
        'and the other finds its own', (tester) async {
      final s = session();
      s.digitalSheets.lay(
        DigitalSheet(
          cut: '301',
          duration: duration,
          action: const [(name: 'A', cels: []), (name: 'Z', cels: [])],
          cell: [one('D')],
        ),
        cutId: cut301,
        together: (rows: {const LayerId('a')}, sheets: const [], cutIsNew: false),
      );
      expect(rowsShowing(s, 'D'), ['a']);
      expect(blocks(cutOf(s).layers.byId(const LayerId('t'))!), {0: 12, 12: 12});
    });

    testWidgets('two sheets of a cut, one laid after the other: each on its '
        'own, and neither on the other\'s', (tester) async {
      final genga = DigitalSheet(
        cut: '301',
        duration: duration,
        action: [one('G')],
      );
      final douga = DigitalSheet(
        cut: '301',
        duration: duration,
        cell: [one('D')],
      );
      for (final came in [
        {const LayerId('t')},
        {const LayerId('a')},
        {const LayerId('a'), const LayerId('t')},
      ]) {
        final s = session();
        for (final sheet in [genga, douga]) {
          s.digitalSheets
              .lay(
                sheet,
                cutId: cut301,
                together: (
                  rows: came,
                  sheets: [genga, douga],
                  cutIsNew: false,
                ),
              );
        }
        expect(rowsShowing(s, 'G'), ['a'], reason: '$came');
        expect(rowsShowing(s, 'D'), ['t'], reason: '$came');
        expect(cutOf(s).layers, hasLength(3), reason: '$came');
      }
    });

    // 🐛캔버스 베이스 패널 2026-12-22, on this lane before it landed: a cut's
    // TDTS and its two XDTS, opened together, made a row of every name each.
    testWidgets('sheets of one cut that say the same block are on one row, the '
        'later over the former — and one that says none is on theirs', (
      tester,
    ) async {
      final both = DigitalSheet(
        cut: '301',
        duration: duration,
        action: [one('G')],
        cell: [one('D')],
      );
      DigitalSheet of(DigitalSheetBlock? block, String number) => DigitalSheet(
        cut: '301',
        duration: duration,
        action: block == DigitalSheetBlock.action ? [one(number)] : null,
        cell: block == DigitalSheetBlock.cell ? [one(number)] : null,
        eitherBlock: block == null ? [one(number)] : null,
      );
      for (final (sheets, a, t) in [
        (
          [
            both,
            of(DigitalSheetBlock.action, 'H'),
            of(DigitalSheetBlock.cell, 'E'),
          ],
          'H',
          'E',
        ),
        ([both, of(null, 'H')], 'H', 'D'),
        ([of(null, 'H'), both], 'G', 'D'),
      ]) {
        final s = session();
        for (final sheet in sheets) {
          s.digitalSheets
              .lay(
                sheet,
                cutId: cut301,
                together: (rows: const {}, sheets: sheets, cutIsNew: false),
              );
        }
        expect(cutOf(s).layers, hasLength(3));
        expect(rowsShowing(s, a), ['a']);
        expect(rowsShowing(s, t), ['t']);
      }
    });

    testWidgets('a sheet with nothing on a column leaves the row that came in '
        'for it to the one of its own block that writes there', (tester) async {
      final s = session();
      final sheets = [
        DigitalSheet(cut: '301', duration: duration, action: [one('G')]),
        const DigitalSheet(
          cut: '301',
          duration: duration,
          action: [
            (name: 'A', cels: []),
            (name: 'Z', cels: [
              (start: 0, length: 30, number: '1', headMark: null, marks: {}),
            ]),
          ],
        ),
      ];
      for (final sheet in sheets) {
        s.digitalSheets
            .lay(
              sheet,
              cutId: cut301,
              together: (
                rows: {const LayerId('a')},
                sheets: sheets,
                cutIsNew: false,
              ),
            );
      }
      expect(rowsShowing(s, 'G'), ['a']);
    });
  });

  // 🐛캔버스 베이스 패널 2026-12-22: 「타이밍이 하나도 안 놓임: 받는 A 가 이미지
  // 행일 때」.
  testWidgets('🎯a sheet laid on an image row lays its timing: the row is an '
      'animation\'s from there, and an image\'s again undone', (tester) async {
    final s = session();
    s.repository.updateProject((project) {
      final track = project.tracks.single;
      return project.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              cut(cut301, [
                celRow('a', 'A').copyWith(kind: LayerKind.image),
                celRow('a1', 'A+1').copyWith(
                  kind: LayerKind.image,
                  attachedToLayerId: const LayerId('a'),
                ),
              ]),
              ...track.cuts.skip(1),
            ],
          ),
        ],
      );
    });
    final before = s.repository.requireProject();
    expect(blocks(rowNamed(s, 'A')), {0: 1}, reason: 'fixture: one, held');
    s.digitalSheets.lay(
      DigitalSheet(
        cut: '301',
        duration: 30,
        action: [
          (name: 'A', cels: [cel(0, 6, '1'), cel(6, 6, '2')]),
        ],
      ),
      cutId: cut301,
    );
    expect(rowNamed(s, 'A').kind, LayerKind.animation);
    expect(rowNamed(s, 'A+1').kind, LayerKind.animation, reason: 'it rides A');
    expect(blocks(rowNamed(s, 'A')), {0: 6, 6: 6});
    s.historyManager.undo();
    expect(s.repository.requireProject(), before);
  });

  testWidgets('🎯an O.L and a fade on the sheet stand on the track\'s transitions, '
      'the cut shorter by what the O.L runs past it', (tester) async {
    final s = session();
    s.transitions.updateTransitionInstructions({});
    DigitalSheetCamerawork change(String term, int start, int length) => (
      start: start,
      length: length,
      term: term,
      text: '',
      endA: null,
      endB: null,
      camera: null,
    );
    s.digitalSheets.lay(
      DigitalSheet(
        cut: '301',
        duration: 36,
        cameraworks: [
          (name: '1', works: [change('FI', 0, 6), change('OL', 24, 12)]),
        ],
      ),
      cutId: cut301,
    );
    expect(cutOf(s).duration, 30);
    expect(s.activeTrack.transitionLayer.instructions, {
      0: const InstructionEvent(instructionId: 'fi', length: 6),
      24: const InstructionEvent(instructionId: 'ol', length: 12),
    });

    // The next cut's own sheet says the same O.L from its side.
    s.digitalSheets.lay(
      DigitalSheet(
        cut: '302',
        duration: 30,
        cameraworks: [
          (name: '1', works: [change('OL', 0, 12)]),
        ],
      ),
      cutId: cut302,
    );
    expect(cutOf(s, cut302).duration, 24);
    expect(s.activeTrack.transitionLayer.instructions.keys, [0, 24]);
  });
}
