import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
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
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';

Cut _cut() {
  return Cut(
    id: const CutId('xdts-cut'),
    name: 'Cut 3',
    duration: 12,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      Layer(
        id: const LayerId('cel-a'),
        name: 'A',
        frames: [
          Frame(
            id: const FrameId('a1'),
            duration: 3,
            name: 'A1',
          ),
          Frame(id: const FrameId('a2'), duration: 4),
        ],
        timeline: {
          // A1 at 0..3, gap at 3..5, unnamed second frame at 5..9, empty on.
          0: const TimelineExposure.drawing(FrameId('a1'), length: 3),
          5: const TimelineExposure.drawing(FrameId('a2'), length: 4),
        },
      ),
      Layer(
        id: const LayerId('cel-hidden'),
        name: 'Hidden',
        frames: const [],
        timeline: const {},
        onTimesheet: false,
      ),
      Layer(
        id: const LayerId('se-1'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(
            id: const FrameId('se-f'),
            duration: 4,
            name: 'こんにちは',
            seName: 'ミカ',
          ),
        ],
        timeline: {
          // Starts past frame 0: nothing is written before it.
          2: const TimelineExposure.drawing(FrameId('se-f'), length: 4),
        },
      ),
      Layer(
        id: const LayerId('cam-inst'),
        name: 'CAM 1',
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
        instructions: SplayTreeMap.of({
          0: const InstructionEvent(
            instructionId: 'pan',
            length: 6,
            valueA: 'A',
            valueB: 'B',
          ),
          8: const InstructionEvent(
            instructionId: 'fi',
            length: 4,
            text: 'ゆっくりFI',
          ),
        }),
      ),
    ],
  );
}

/// The CELL track [content]'s one cel row writes: each frame it writes on,
/// with its one value.
List<(int, String)> _celValues(String content) {
  final json =
      jsonDecode(content.split('\n').skip(1).join('\n')) as Map<String, dynamic>;
  final field =
      (((json['timeTables'] as List<dynamic>).single
                  as Map<String, dynamic>)['fields']
              as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((field) => field['fieldId'] == xdtsFieldCell);
  return [
    for (final entry
        in (((field['tracks'] as List<dynamic>).single
                    as Map<String, dynamic>)['frames']
                as List<dynamic>)
            .cast<Map<String, dynamic>>())
      (
        entry['frame'] as int,
        (((entry['data'] as List<dynamic>).single
                        as Map<String, dynamic>)['values']
                    as List<dynamic>)
                .single
            as String,
      ),
  ];
}

/// [_celValues] of a cut 8 frames long whose one cel row is [timeline],
/// over the drawing `A1`.
List<(int, String)> _celValuesOfRow(Map<int, TimelineExposure> timeline) =>
    _celValues(
      buildXdtsContent(
        half: XdtsSheetHalf.genga,
        cut: Cut(
          id: const CutId('xdts-row'),
          name: 'Cut 7',
          duration: 8,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('cel-a'),
              name: 'A',
              frames: [
                Frame(
                  id: const FrameId('a1'),
                  duration: 1,
                  name: 'A1',
                ),
                Frame(
                  id: const FrameId('a2'),
                  duration: 1,
                  name: 'A2',
                ),
              ],
              timeline: timeline,
            ),
          ],
        ),
        cutLabel: '7',
        unnamedMark: InbetweenMark.two,
      ),
    );

void main() {
  test('the header writes the cut\'s own scene — 🗣️F-291-Q7 「컷의 신을 '
      '쓴다」', () {
    final cut = _cut();
    final inScene = cut.copyWith(
      metadata: cut.metadata.copyWith(scene: '12'),
    );
    final json =
        jsonDecode(
              buildXdtsContent(
                half: XdtsSheetHalf.genga,
                cut: inScene,
                cutLabel: '3',
                unnamedMark: InbetweenMark.two,
              ).split('\n').skip(1).join('\n'),
            )
            as Map<String, dynamic>;
    expect(json['header'], {'cut': '3', 'scene': '12'});
  });

  test('XDTS content: identifier line + spec-shaped JSON with CELL/DIALOG/'
      'CAMERAWORK fields', () {
    final content = buildXdtsContent(
      half: XdtsSheetHalf.genga,
      cut: _cut(),
      cutLabel: '3',
      unnamedMark: InbetweenMark.two,
      instructionDefById: CameraInstructionSet.standard.defById,
    );

    final lines = content.split('\n');
    expect(lines.first, 'exchangeDigitalTimeSheet Save Data');

    final json = jsonDecode(lines.skip(1).join('\n')) as Map<String, dynamic>;
    expect(json['version'], 5);
    expect(json['header'], {
      'cut': '3',
      'scene': '',
    }, reason: 'no scene written');

    final timeTable =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    expect(timeTable['duration'], 12);
    expect(timeTable['name'], 'Cut 3');

    final headers = (timeTable['timeTableHeaders'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    expect(headers, hasLength(3));
    // Hidden (onTimesheet=false) cels stay off the sheet.
    expect(headers[0], {
      'fieldId': 0,
      'names': ['A'],
    });
    expect(headers[1], {
      'fieldId': 3,
      'names': ['S1'],
    });
    expect(headers[2], {
      'fieldId': 5,
      'names': ['CAM 1'],
    });

    final fields = (timeTable['fields'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    Map<String, dynamic> fieldById(int id) =>
        fields.firstWhere((field) => field['fieldId'] == id);
    List<dynamic> trackFrames(int fieldId) =>
        ((fieldById(fieldId)['tracks'] as List<dynamic>).single
                as Map<String, dynamic>)['frames']
            as List<dynamic>;
    // A frame's values, joined by `|` where it carries two.
    (int, String) frameValue(Map<String, dynamic> entry) => (
      entry['frame'] as int,
      (((entry['data'] as List<dynamic>).single
                  as Map<String, dynamic>)['values']
              as List<dynamic>)
          .join('|'),
    );
    const hyphen = 'SYMBOL_HYPHEN';

    // CELL: only value-change frames — named cel, gap, the unnamed cel's
    // mark as its tick, trailing gap.
    final cel = trackFrames(0).cast<Map<String, dynamic>>();
    expect(cel.map(frameValue), [
      (0, 'A1'),
      (3, 'SYMBOL_NULL_CELL'),
      (5, 'SYMBOL_TICK_2'),
      (9, 'SYMBOL_NULL_CELL'),
    ]);

    // DIALOG: nothing on the empty stretch before the serifu — its speaker and
    // its line on its first frame, hyphens to its last (I-161-Q3).
    final dialog = trackFrames(3).cast<Map<String, dynamic>>();
    expect(dialog.map(frameValue), [
      (2, 'ミカ|こんにちは'),
      (3, hyphen),
      (4, hyphen),
      (5, hyphen),
    ]);

    // CAMERAWORK: the term alone, what the span writes beside it in the next
    // value — each lasting in hyphens, nothing between them.
    final camerawork = trackFrames(5).cast<Map<String, dynamic>>();
    expect(camerawork.map(frameValue), [
      (0, 'PAN|(A→B)'),
      for (var frame = 1; frame < 6; frame += 1) (frame, hyphen),
      (8, 'FI|ゆっくりFI'),
      (9, hyphen),
      (10, hyphen),
      (11, hyphen),
    ]);
  });

  // I-161: the CELL value is the head the printed sheet writes
  // (drawingHeadOf) — ↩️it was `name ?? index + 1`, a number the sheet
  // never prints.
  test('a cel writes the head its sheet prints: the cel number trimmed, and '
      'with none — blank or spaces alike — the picked mark as its tick', () {
    List<(int, String)> celValues(InbetweenMark unnamedMark) {
      final content = buildXdtsContent(
        half: XdtsSheetHalf.genga,
        cut: Cut(
          id: const CutId('xdts-heads'),
          name: 'Cut 5',
          duration: 8,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('cel-b'),
              name: 'B',
              frames: [
                Frame(
                  id: const FrameId('spaced'),
                  duration: 2,
                  name: ' B3 ',
                ),
                Frame(
                  id: const FrameId('blank'),
                  duration: 2,
                  name: '   ',
                ),
                Frame(
                  id: const FrameId('none'),
                  duration: 2,
                ),
              ],
              timeline: {
                0: const TimelineExposure.drawing(FrameId('spaced'), length: 2),
                2: const TimelineExposure.drawing(FrameId('blank'), length: 2),
                4: const TimelineExposure.drawing(FrameId('none'), length: 2),
              },
            ),
          ],
        ),
        cutLabel: '5',
        unnamedMark: unnamedMark,
      );
      return _celValues(content);
    }

    expect(celValues(InbetweenMark.two), [
      (0, 'B3'),
      (2, 'SYMBOL_TICK_2'),
      (4, 'SYMBOL_TICK_2'),
      (6, 'SYMBOL_NULL_CELL'),
    ]);
    expect(
      celValues(InbetweenMark.one),
      [
        (0, 'B3'),
        (2, 'SYMBOL_TICK_1'),
        (4, 'SYMBOL_TICK_1'),
        (6, 'SYMBOL_NULL_CELL'),
      ],
      reason: 'mark 1, the ○, is the format\'s first tick (I-130 order)',
    );
  });

  // 타임라인/콘티 (I-162, 2026-11-05): the XDTS sheet draws a block's
  // breakdown marks — the file wrote the block's head alone, so a viewer
  // drew the line on through them.
  test('a block\'s breakdown marks are written where the sheet draws them, '
      'each as its tick', () {
    expect(
      _celValuesOfRow({
        0: const TimelineExposure.drawing(
          FrameId('a1'),
          length: 6,
          breakdownMarks: {2: InbetweenMark.one, 4: InbetweenMark.two},
        ),
      }),
      [
        (0, 'A1'),
        (2, 'SYMBOL_TICK_1'),
        (4, 'SYMBOL_TICK_2'),
        (6, 'SYMBOL_NULL_CELL'),
      ],
    );
  });

  // R26 #26: a hold is the same cel exposed longer — one number, held on.
  test('a held cel is written once however its hold was made, and a '
      'repeat writes every round, as the sheet reads them', () {
    TimelineExposure ghost(
      FrameId id,
      int length,
      TimelineRunEdgeSide side,
      TimelineRunEdgeMode mode,
    ) => TimelineExposure.drawing(
      id,
      length: length,
      ghostOf: TimelineRunEdgeGhost(side: side, mode: mode),
    );
    const a1 = FrameId('a1');
    const a2 = FrameId('a2');

    expect(
      _celValuesOfRow({
        0: const TimelineExposure.drawing(a1, length: 2),
        2: ghost(a1, 3, TimelineRunEdgeSide.end, TimelineRunEdgeMode.hold),
      }),
      [(0, 'A1'), (5, 'SYMBOL_NULL_CELL')],
      reason: 'an end hold',
    );
    expect(
      _celValuesOfRow({
        0: ghost(a1, 2, TimelineRunEdgeSide.start, TimelineRunEdgeMode.hold),
        2: const TimelineExposure.drawing(a1, length: 2),
      }),
      [(0, 'A1'), (4, 'SYMBOL_NULL_CELL')],
      reason: 'a front hold',
    );
    expect(
      _celValuesOfRow({
        0: const TimelineExposure.drawing(a1, length: 2),
        2: const TimelineExposure.drawing(a2, length: 2),
        4: ghost(a1, 2, TimelineRunEdgeSide.end, TimelineRunEdgeMode.repeat),
        6: ghost(a2, 2, TimelineRunEdgeSide.end, TimelineRunEdgeMode.repeat),
      }),
      [(0, 'A1'), (2, 'A2'), (4, 'A1'), (6, 'A2'), (8, 'SYMBOL_NULL_CELL')],
      reason: 'an end repeat',
    );
  });

  // Harmony's import knows a cel's end by the next one alone (검증/메인PC
  // 2026-12-22).
  test('🎯a column held to the sheet\'s end says so on the frame past it; one '
      'that ended before says it once', () {
    expect(
      _celValuesOfRow({
        0: const TimelineExposure.drawing(FrameId('a1'), length: 8),
      }),
      [(0, 'A1'), (8, 'SYMBOL_NULL_CELL')],
    );
    expect(
      _celValuesOfRow({
        0: const TimelineExposure.drawing(FrameId('a1'), length: 7),
      }),
      [(0, 'A1'), (7, 'SYMBOL_NULL_CELL')],
    );
    expect(_celValuesOfRow({}), [(0, 'SYMBOL_NULL_CELL')]);
  });

  // 🗣️I-72-block-without-instruction: a span with no mark is 「(없음)」 —
  // 「없으면 아무 표시도 안함」.
  test('CAMERAWORK: a span that writes nothing writes no frame, '
      'and one with no mark writes only its A→B', () {
    final content = buildXdtsContent(
      half: XdtsSheetHalf.genga,
      cut: Cut(
        id: const CutId('xdts-none'),
        name: 'Cut 4',
        duration: 12,
        canvasSize: const CanvasSize(width: 640, height: 360),
        layers: [
          Layer(
            id: const LayerId('cam-inst'),
            name: 'CAM 1',
            kind: LayerKind.instruction,
            frames: const [],
            timeline: const {},
            instructions: SplayTreeMap.of({
              0: const InstructionEvent(instructionId: null, length: 2),
              2: const InstructionEvent(
                instructionId: null,
                length: 3,
                valueA: 'C',
                valueB: 'D',
              ),
              6: const InstructionEvent(instructionId: 'pan', length: 2),
            }),
          ),
        ],
      ),
      cutLabel: '4',
      unnamedMark: InbetweenMark.two,
      instructionDefById: CameraInstructionSet.standard.defById,
    );

    final json =
        jsonDecode(content.split('\n').skip(1).join('\n'))
            as Map<String, dynamic>;
    // CAMERAWORK is field 5, as in the content test above.
    final field =
        (((json['timeTables'] as List<dynamic>).single
                    as Map<String, dynamic>)['fields']
                as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .firstWhere((field) => field['fieldId'] == 5);
    final frames =
        ((field['tracks'] as List<dynamic>).single
                as Map<String, dynamic>)['frames']
            as List<dynamic>;
    expect(
      [
        for (final entry in frames.cast<Map<String, dynamic>>())
          (
            entry['frame'],
            (((entry['data'] as List<dynamic>).single
                        as Map<String, dynamic>)['values']
                    as List<dynamic>)
                .single,
          ),
      ],
      [
        (2, '(C→D)'),
        (3, 'SYMBOL_HYPHEN'),
        (4, 'SYMBOL_HYPHEN'),
        (6, 'PAN'),
        (7, 'SYMBOL_HYPHEN'),
      ],
    );
  });

  // 1da96c92 ("Unify layer controls across every kind") added
  // `&& layer.onTimesheet` to the print sheet's instruction filter and did
  // not touch this builder, which was written earlier — drift, not a
  // decision (be4c10ca/ba0656a2 later applied the same gate to XDTS's SE
  // rows). The two projections read the same sources now, so the one gate
  // reaches the CAMERAWORK field too.
  test('an instruction row toggled OFF the sheet writes no CAMERAWORK '
      'field — the sheet toggle is ONE gate', () {
    final cut = _cut();
    final hidden = Cut(
      id: cut.id,
      name: cut.name,
      duration: cut.duration,
      canvasSize: cut.canvasSize,
      layers: [
        for (final layer in cut.layers)
          if (layer.kind == LayerKind.instruction)
            layer.copyWith(onTimesheet: false)
          else
            layer,
      ],
    );

    final json =
        jsonDecode(
              buildXdtsContent(
                half: XdtsSheetHalf.genga,
                cut: hidden,
                cutLabel: '3',
                unnamedMark: InbetweenMark.two,
              ).split('\n').skip(1).join('\n'),
            )
            as Map<String, dynamic>;
    final timeTable =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    expect(
      (timeTable['timeTableHeaders'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .where((header) => header['fieldId'] == 5),
      isEmpty,
    );
    expect(
      (timeTable['fields'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .where((field) => field['fieldId'] == 5),
      isEmpty,
      reason: 'a row the sheet does not print is not exported either',
    );
  });

  test('🗣️H103: a book of one picture stays out of the CELL field with its '
      'sheet toggle ON, image row or animation row — one of more is written '
      'there, and an image row under another label is a cel '
      '(layerTakesSheetCelColumn is the ONE gate, D24)', () {
    // 유저 2026-11-30: 「이미지레이어 … 애니메이션레이어이랑 동일 규칙 적용.
    // 즉 셀로서 등장. 거기서 색라벨이 미술쪽이면 북으로서 등장」 · Q4 「북이긴
    // 한데, 타임시트 자체는 셀쪽에 적힘」.
    const art = LayerMark(process: LayerProcess.art);
    Layer row(
      String name, {
      LayerKind kind = LayerKind.animation,
      LayerMark mark = LayerMark.none,
      int pictures = 1,
    }) => Layer(
      id: LayerId(name),
      name: name,
      kind: kind,
      mark: mark,
      frames: [
        for (var i = 0; i < pictures; i += 1)
          Frame(id: FrameId('$name-$i'), duration: 1),
      ],
      timeline: {
        for (var i = 0; i < pictures; i += 1)
          i: TimelineExposure.drawing(FrameId('$name-$i'), length: 1),
      },
    );
    final cut = _cut();
    final withPictures = Cut(
      id: cut.id,
      name: cut.name,
      duration: cut.duration,
      canvasSize: cut.canvasSize,
      layers: [
        ...cut.layers,
        row('BG', kind: LayerKind.image, mark: art),
        row('HOLD', mark: art),
        row('BOOK', mark: art, pictures: 2),
        row('STILL', kind: LayerKind.image),
      ],
    );

    final content = buildXdtsContent(
      half: XdtsSheetHalf.genga,
      cut: withPictures,
      cutLabel: '3',
      unnamedMark: InbetweenMark.two,
    );
    final json =
        jsonDecode(content.split('\n').skip(1).join('\n'))
            as Map<String, dynamic>;
    final timeTable =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    final cellHeader = (timeTable['timeTableHeaders'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .firstWhere((header) => header['fieldId'] == 0);
    expect(cellHeader['names'], ['A', 'BOOK', 'STILL']);
  });

  test('🚨an ATTACH row takes no CELL column either — it has no sheet '
      'toggle to turn one off with', () {
    final cut = _cut();
    final withAttach = Cut(
      id: cut.id,
      name: cut.name,
      duration: cut.duration,
      canvasSize: cut.canvasSize,
      layers: [
        ...cut.layers,
        Layer(
          id: const LayerId('cel-a-color'),
          name: 'A색',
          attachedToLayerId: const LayerId('cel-a'),
          onTimesheet: true,
          frames: [
            Frame(id: const FrameId('ac1'), duration: 3),
          ],
          timeline: const {
            0: TimelineExposure.drawing(FrameId('ac1'), length: 3),
          },
        ),
      ],
    );

    final json =
        jsonDecode(
              buildXdtsContent(
                half: XdtsSheetHalf.genga,
                cut: withAttach,
                cutLabel: '3',
                unnamedMark: InbetweenMark.two,
              ).split('\n').skip(1).join('\n'),
            )
            as Map<String, dynamic>;
    final timeTable =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    final cellHeader = (timeTable['timeTableHeaders'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .firstWhere((header) => header['fieldId'] == 0);
    expect(
      cellHeader['names'],
      ['A'],
      reason: 'the attach row rides A — a second column would print A\'s '
          'timing twice under a name the studio does not shoot',
    );
  });

  test('TRACK SE lanes reach the DIALOG column through the cut window — '
      'spill-in rebased to 0, crossings kept whole, starts past the end '
      'clipped (the print sheet\'s own projection)', () {
    Layer trackLane(
      String id, {
      required Map<int, TimelineExposure> timeline,
      List<Frame> frames = const [],
      bool onTimesheet = true,
    }) => Layer(
      id: LayerId(id),
      name: id.toUpperCase(),
      kind: LayerKind.se,
      frames: frames,
      timeline: timeline,
      onTimesheet: onTimesheet,
    );

    final content = buildXdtsContent(
      half: XdtsSheetHalf.genga,
      cut: Cut(
        id: const CutId('windowed'),
        name: 'Cut 7',
        duration: 12,
        canvasSize: const CanvasSize(width: 100, height: 100),
        layers: [
          Layer(
            id: const LayerId('cel'),
            name: 'A',
            frames: const [],
            timeline: const {},
          ),
        ],
      ),
      cutLabel: '7',
      unnamedMark: InbetweenMark.two,
      // The cut starts at global 20 on its track's axis.
      cutStartFrame: 20,
      trackSeLayers: [
        trackLane(
          's1',
          frames: [
            Frame(
              id: const FrameId('spill'),
              duration: 1,
              name: 'ただいま',
            ),
            Frame(
              id: const FrameId('inside'),
              duration: 1,
              name: 'おかえり',
            ),
          ],
          timeline: {
            // Starts at global 18, BEFORE the cut: spills in, rebased to
            // local 0 with the remaining 6 frames.
            18: const TimelineExposure.drawing(FrameId('spill'), length: 8),
            // Entirely inside: global 26 = local 6.
            26: const TimelineExposure.drawing(FrameId('inside'), length: 4),
          },
        ),
        trackLane(
          's2',
          frames: [
            Frame(
              id: const FrameId('crossing'),
              duration: 1,
              name: 'いくぞ',
            ),
            Frame(id: const FrameId('past'), duration: 1),
          ],
          timeline: {
            // Starts inside (local 10) and runs past the cut end: kept,
            // true length — the hold simply carries off the sheet.
            30: const TimelineExposure.drawing(FrameId('crossing'), length: 8),
            // Starts past the cut end (local 18 ≥ 12): clipped off.
            38: const TimelineExposure.drawing(FrameId('past'), length: 2),
          },
        ),
        trackLane('hidden', timeline: const {}, onTimesheet: false),
      ],
    );

    final json =
        jsonDecode(content.split('\n').skip(1).join('\n'))
            as Map<String, dynamic>;
    final timeTable =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    final headers = (timeTable['timeTableHeaders'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    expect(headers[1], {
      'fieldId': 3,
      'names': ['S1', 'S2'],
    });

    final fields = (timeTable['fields'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final dialogTracks =
        (fields.firstWhere(
                  (field) => field['fieldId'] == 3,
                )['tracks']
                as List<dynamic>)
            .cast<Map<String, dynamic>>();
    // Where each line starts and stops, by its words — the hyphens that hold
    // it between are the content test's.
    List<(int, String)> frameValues(Map<String, dynamic> track) => [
      for (final entry in (track['frames'] as List<dynamic>)
          .cast<Map<String, dynamic>>())
        if ((((entry['data'] as List<dynamic>).single
                        as Map<String, dynamic>)['values']
                    as List<dynamic>)
                .last
            case final String words when words != 'SYMBOL_HYPHEN')
          (entry['frame'] as int, words),
    ];

    expect(frameValues(dialogTracks[0]), [
      (0, 'ただいま'),
      (6, 'おかえり'),
    ]);
    expect(frameValues(dialogTracks[1]), [
      (10, 'いくぞ'),
    ]);
    expect(
      [
        for (final entry in dialogTracks[1]['frames'] as List<dynamic>)
          (entry as Map<String, dynamic>)['frame'],
      ],
      [10, 11],
      reason: 'the line crossing the end lasts to the sheet\'s last frame, '
          'and no further',
    );
  });

  test('an empty cut still writes a valid sheet with a null-cell entry', () {
    final content = buildXdtsContent(
      half: XdtsSheetHalf.genga,
      cut: Cut(
        id: const CutId('empty'),
        name: 'Empty',
        duration: 6,
        canvasSize: const CanvasSize(width: 100, height: 100),
        layers: [
          Layer(
            id: const LayerId('cel'),
            name: 'A',
            frames: const [],
            timeline: const {},
          ),
        ],
      ),
      cutLabel: '1',
      unnamedMark: InbetweenMark.two,
    );

    final json =
        jsonDecode(content.split('\n').skip(1).join('\n'))
            as Map<String, dynamic>;
    final timeTable =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    final fields = (timeTable['fields'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final frames =
        ((fields.single['tracks'] as List<dynamic>).single
                as Map<String, dynamic>)['frames']
            as List<dynamic>;
    expect(frames, hasLength(1));
    expect((frames.single as Map<String, dynamic>)['frame'], 0);
  });

  // 🗣️I-162-Q6 (유저 2026-11-05): 「나누고, 내보내기도 원화 · 동화 두 파일로」.
  test('a cut is two files by its sheet\'s blocks: the 原画 one holds the '
      'ACTION rows, the 動画 one the CELL rows, and each the whole of the '
      'rest', () {
    final cut = _cut();
    final withInbetween = cut.copyWith(
      layers: [
        ...cut.layers,
        Layer(
          id: const LayerId('cel-b'),
          name: 'B',
          mark: const LayerMark(process: LayerProcess.inbetween),
          frames: [
            Frame(
              id: const FrameId('b1'),
              duration: 2,
              name: 'B1',
            ),
          ],
          timeline: {
            1: const TimelineExposure.drawing(FrameId('b1'), length: 2),
          },
        ),
      ],
    );
    Map<String, dynamic> tableOf(XdtsSheetHalf half) {
      final content = buildXdtsContent(
        half: half,
        cut: withInbetween,
        cutLabel: '3',
        unnamedMark: InbetweenMark.two,
        instructionDefById: CameraInstructionSet.standard.defById,
      );
      final json =
          jsonDecode(content.split('\n').skip(1).join('\n'))
              as Map<String, dynamic>;
      return (json['timeTables'] as List<dynamic>).single
          as Map<String, dynamic>;
    }

    List<dynamic> fieldOf(Map<String, dynamic> table, int fieldId) => [
      for (final field in table['fields'] as List<dynamic>)
        if ((field as Map<String, dynamic>)['fieldId'] == fieldId)
          field['tracks'],
    ];
    List<String> celNames(Map<String, dynamic> table) => [
      for (final header in table['timeTableHeaders'] as List<dynamic>)
        if ((header as Map<String, dynamic>)['fieldId'] == xdtsFieldCell)
          ...(header['names'] as List<dynamic>).cast<String>(),
    ];

    final genga = tableOf(XdtsSheetHalf.genga);
    final douga = tableOf(XdtsSheetHalf.douga);
    expect(celNames(genga), ['A']);
    expect(celNames(douga), ['B']);
    expect(genga['duration'], douga['duration']);
    for (final field in [xdtsFieldDialog, xdtsFieldCamerawork]) {
      expect(fieldOf(genga, field), hasLength(1), reason: 'field $field');
      expect(
        fieldOf(douga, field),
        fieldOf(genga, field),
        reason: 'field $field',
      );
    }
    expect(
      [for (final half in XdtsSheetHalf.values) half.nameMark],
      ['_genga_ts', '_douga_ts'],
      reason: 'the marks the viewer finds a file\'s block by',
    );
  });

  // I-161 ④ (서피스 검증 2026-11-07): XDTS Viewer v1.3.0 closed on a 動画
  // file written without a cel field, and on its 原画 pair too.
  // 🗣️I-185 (유저 2026-12-01 「XDTS 출력도 마찬가지로 지원하게」): a ringed
  // number writes its ring both ways the viewer reads (Q2 「둘 다」), on
  // every block of its drawing (Q1 「그림마다」) — and a number no hand
  // ringed writes neither (Q3 「단 것만」).
  test('🗣️I-185: a ringed cel number writes its ring both ways, on every '
      'block of its drawing; an unringed one and a ringed tick write none', () {
    Frame drawing(String id, String? name, InbetweenMark? headMark) =>
        Frame(id: FrameId(id), duration: 1, name: name, headMark: headMark);
    Map<String, dynamic> fileOf(List<Frame> frames) =>
        jsonDecode(
              buildXdtsContent(
                half: XdtsSheetHalf.genga,
                cut: Cut(
                  id: const CutId('xdts-rings'),
                  name: 'Cut 9',
                  duration: 12,
                  canvasSize: const CanvasSize(width: 640, height: 360),
                  layers: [
                    Layer(
                      id: const LayerId('cel-r'),
                      name: 'R',
                      frames: frames,
                      timeline: {
                        for (var at = 0; at < frames.length; at += 1)
                          at * 2: TimelineExposure.drawing(
                            frames[at].id,
                            length: 2,
                          ),
                        // The ringed key drawing exposed once more.
                        frames.length * 2: TimelineExposure.drawing(
                          frames.first.id,
                          length: 2,
                        ),
                      },
                    ),
                  ],
                ),
                cutLabel: '9',
                unnamedMark: InbetweenMark.two,
              ).split('\n').skip(1).join('\n'),
            )
            as Map<String, dynamic>;
    List<dynamic> framesOf(Map<String, dynamic> file) {
      final table =
          (file['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
      final cel = (table['fields'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((field) => field['fieldId'] == xdtsFieldCell);
      final track =
          (cel['tracks'] as List<dynamic>).single as Map<String, dynamic>;
      return track['frames'] as List<dynamic>;
    }

    final ringed = fileOf([
      drawing('key', 'R1', InbetweenMark.one),
      drawing('ref', 'R2', InbetweenMark.two),
      drawing('plain', 'R3', null),
      drawing('tick', null, InbetweenMark.one),
    ]);
    expect(framesOf(ringed), [
      {
        'frame': 0,
        'data': [
          {
            'id': 0,
            'values': ['R1'],
            'options': [xdtsOptionKeyframe],
          },
          {
            'id': 1,
            'values': [xdtsCelMark1],
          },
        ],
      },
      {
        'frame': 2,
        'data': [
          {
            'id': 0,
            'values': ['R2'],
            'options': [xdtsOptionReferenceframe],
          },
          {
            'id': 1,
            'values': [xdtsCelMark2],
          },
        ],
      },
      {
        'frame': 4,
        'data': [
          {
            'id': 0,
            'values': ['R3'],
          },
        ],
      },
      {
        'frame': 6,
        'data': [
          {
            'id': 0,
            'values': [xdtsTick1],
          },
        ],
      },
      {
        'frame': 8,
        'data': [
          {
            'id': 0,
            'values': ['R1'],
            'options': [xdtsOptionKeyframe],
          },
          {
            'id': 1,
            'values': [xdtsCelMark1],
          },
        ],
      },
      {
        'frame': 10,
        'data': [
          {
            'id': 0,
            'values': ['SYMBOL_NULL_CELL'],
          },
        ],
      },
    ]);
    expect(ringed['subversion'], xdtsRingSubversion);

    final plain = fileOf([
      drawing('plain', 'R3', null),
      drawing('tick', null, InbetweenMark.one),
    ]);
    expect(
      plain.containsKey('subversion'),
      isFalse,
      reason: 'a file of no ring writes the format OpenToonz reads plain',
    );
  });

  test('🎯a blank frame nobody named, marked or drew on is left out of a '
      'digital sheet — and nothing else is', () {
    Layer row(
      Map<int, TimelineExposure> timeline, {
      String? name,
      InbetweenMark? mark,
      LayerKind kind = LayerKind.animation,
    }) => Layer(
      id: const LayerId('a'),
      name: 'A',
      kind: kind,
      frames: [
        Frame(
          id: const FrameId('a1'),
          duration: 1,
          name: name,
          headMark: mark,
        ),
        Frame(id: const FrameId('a2'), duration: 1, name: '2'),
      ],
      timeline: timeline,
    );
    const one = TimelineExposure.drawing(FrameId('a1'), length: 1);
    const second = TimelineExposure.drawing(FrameId('a2'), length: 1);
    Layer runsOn(TimelineRunEdgeMode mode) => rederiveRunBehaviors(
      row({0: one.copyWith(endEdge: TimelineRunEdgeMark(mode: mode))}),
      drawnFrameCount: 12,
    );
    Layer written(Layer row, {bool drawn = false}) =>
        withoutUnsaidDrawings(row, holdsAPicture: (_) => drawn);

    expect(written(row({0: one, 5: second})).timeline.keys, [5]);
    expect(written(row({0: one}, name: '  ')).timeline, isEmpty);
    for (final (what, said, drawn) in [
      ('drawn on', row({0: one}), true),
      ('named', row({0: one}, name: '1'), false),
      ('marked by hand', row({0: one}, mark: InbetweenMark.one), false),
      (
        'two frames long',
        row(const {0: TimelineExposure.drawing(FrameId('a1'), length: 2)}),
        false,
      ),
      ('held on', runsOn(TimelineRunEdgeMode.hold), false),
      ('repeated, to the last of it', runsOn(TimelineRunEdgeMode.repeat), false),
      ('a picture row\'s', row({0: one}, kind: LayerKind.image), false),
    ]) {
      expect(written(said, drawn: drawn), same(said), reason: what);
    }
  });

  test('a file whose block has no row still writes the cel field, empty — '
      'the viewer has no sheet without one', () {
    // _cut() has its one picture row in the ACTION block: the 動画 file
    // holds no row.
    final content = buildXdtsContent(
      half: XdtsSheetHalf.douga,
      cut: _cut(),
      cutLabel: '3',
      unnamedMark: InbetweenMark.two,
      instructionDefById: CameraInstructionSet.standard.defById,
    );
    final json =
        jsonDecode(content.split('\n').skip(1).join('\n'))
            as Map<String, dynamic>;
    final timeTable =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    List<Map<String, dynamic>> cel(String key) => [
      for (final entry in timeTable[key] as List<dynamic>)
        if ((entry as Map<String, dynamic>)['fieldId'] == xdtsFieldCell) entry,
    ];
    expect(cel('timeTableHeaders'), [
      {'fieldId': xdtsFieldCell, 'names': <String>[]},
    ]);
    expect(cel('fields'), [
      {'fieldId': xdtsFieldCell, 'tracks': <Map<String, dynamic>>[]},
    ]);
  });
}
