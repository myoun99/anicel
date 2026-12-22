import 'dart:collection';

import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/camera_instruction.dart';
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
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timesheet/cut_sheet_document.dart';
import 'package:flutter_test/flutter_test.dart';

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

  testWidgets('🎯a sheet of ours laid on its own cut changes nothing — in a cut an '
      'O.L leaves and in the one it arrives into', (tester) async {
    final s = session();
    final before = s.repository.requireProject();
    for (final (id, start) in [(cut301, 0), (cut302, 24)]) {
      for (final half in XdtsSheetHalf.values) {
        final sheet = readDigitalSheets(
          cutXdtsContent(s, cut: cutOf(s, id), half: half, cutStartFrame: start),
          half: half,
        )!.single;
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
      )!.single;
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
    )!.single;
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
    s.digitalSheets.layOnANewCut(
      const DigitalSheet(
        cut: '301B',
        duration: 24,
        dialogs: [
          (
            name: 'S1',
            lines: [(start: 14, length: 3, speaker: '', words: 'マテ')],
          ),
        ],
      ),
      landing: (trackId: const TrackId('t'), index: 1, leadingGapFrames: 0),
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
      expect(s.digitalSheets.rowsNotOn(sheet, cutId: cut301), [
        const LayerId('b'),
      ]);
      s.digitalSheets.lay(sheet, cutId: cut301, others: others);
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
