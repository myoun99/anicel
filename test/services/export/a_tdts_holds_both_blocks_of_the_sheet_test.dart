import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/exposure_instruction.dart'
    show InstructionStrength;
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_warning.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart'
    show sheetArtistMark;
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/digital_sheet_spans.dart'
    show xdtsHyphen;
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';

/// 🗣️I-161-Q12 (유저 2026-11-07): 「TDTS 를 더한다」 — one file of a cut's
/// sheet, its ACTION block (원화) in field 0 and its CELL block (동화) in
/// field 4, in the shape of the user's own 66 TDTS sheets (card
/// a-timesheet-exports-as-tdts) — and 🗣️-Q1 (유저 2026-12-18): 「이거바탕으로
/// 재현」, its dialog (3), camerawork (5), rings and books in the shape of
/// the nine sheets the user handed over. The fixture is made here, never a
/// sample.
void main() {
  Layer cel(
    String id,
    List<(String name, int start, int length)> drawings, {
    LayerProcess process = LayerProcess.key,
    InbetweenMark? ringOnFirst,
  }) => Layer(
    id: LayerId(id),
    name: id,
    mark: LayerMark(process: process),
    frames: [
      for (final (index, (name, _, length)) in drawings.indexed)
        Frame(
          id: FrameId('$id$name'),
          duration: length,
          name: name,
          headMark: index == 0 ? ringOnFirst : null,
        ),
    ],
    timeline: {
      for (final (name, start, length) in drawings)
        start: TimelineExposure.drawing(FrameId('$id$name'), length: length),
    },
  );

  Cut cutOf(List<Layer> rows) => Cut(
    id: const CutId('tdts-cut'),
    name: '12',
    duration: 12,
    canvasSize: const CanvasSize(width: 64, height: 36),
    metadata: const CutMetadata(scene: '3'),
    layers: [
      ...rows,
      Layer(
        id: const LayerId('se'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(
            id: const FrameId('se-f'),
            duration: 3,
            name: 'あい',
            seName: '甲',
          ),
          Frame(id: const FrameId('se-g'), duration: 2, name: 'う'),
        ],
        timeline: {
          2: const TimelineExposure.drawing(FrameId('se-f'), length: 3),
          8: const TimelineExposure.drawing(FrameId('se-g'), length: 2),
        },
      ),
      Layer(
        id: const LayerId('cam'),
        name: 'CAM',
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
        instructions: SplayTreeMap.of({
          0: const InstructionEvent(instructionId: 'pan', length: 3),
          // An effect the TDTS's list names by level only: not written
          // (-Q2 → c, no sample writes a level).
          4: const InstructionEvent(instructionId: 'df', length: 2),
          // What a span writes beside its term has no place in the field.
          7: const InstructionEvent(
            instructionId: 'ol',
            length: 3,
            text: 'O.L',
            valueA: 'A',
            valueB: 'B',
          ),
        }),
      ),
    ],
  );

  final both = cutOf([
    cel('A', [('1', 0, 3), ('2', 5, 4)]),
    cel('B', [('1', 0, 12)]),
    cel(
      'a',
      [('1', 0, 2), ('2', 2, 2), ('3', 4, 2)],
      process: LayerProcess.inbetween,
    ),
  ]);

  String tdtsOf(Cut cut) => tdtsFileContent([
    tdtsTimeSheet(
      cut: cut,
      cutLabel: cut.name,
      episode: 'EP',
      unnamedMark: InbetweenMark.one,
    ),
  ]);

  Map<String, dynamic> jsonOf(String content) =>
      jsonDecode(content.substring(content.indexOf('\n') + 1))
          as Map<String, dynamic>;

  Map<String, dynamic> sheetOf(String content) =>
      (jsonOf(content)['timeSheets'] as List).single as Map<String, dynamic>;

  Map<String, dynamic> tableOf(String content) =>
      (sheetOf(content)['timeTables'] as List).single as Map<String, dynamic>;

  /// Each track of [fieldId] in [table]'s fields: its frames as written.
  List<List<Map<String, dynamic>>> tracksOf(
    Map<String, dynamic> table,
    int fieldId,
  ) => [
    for (final track
        in ((table['fields'] as List).cast<Map<String, dynamic>>().singleWhere(
                  (field) => field['fieldId'] == fieldId,
                )['tracks']
                as List)
            .cast<Map<String, dynamic>>())
      (track['frames'] as List).cast<Map<String, dynamic>>(),
  ];

  /// What a track says: each frame it writes on, with its values joined
  /// (a record compares a list by identity).
  List<(int, String)> said(List<Map<String, dynamic>> frames) => [
    for (final frame in frames)
      (
        frame['frame'] as int,
        (((frame['data'] as List).first as Map<String, dynamic>)['values']
                as List<Object?>)
            .join(' '),
      ),
  ];

  test('the file is the TDTS identifier line, then its JSON at version 11',
      () {
    final content = tdtsOf(both);

    expect(content.split('\n').first, 'toeiDigitalTimeSheet Save Data');
    expect(jsonOf(content)['version'], 11);
  });

  test('🎯field 0 is the ACTION block as the XDTS 原画 file writes it, field '
      '4 the CELL block as the 動画 file does — one file of both', () {
    final table = tableOf(tdtsOf(both));
    List<List<(int, String)>> xdtsTracks(XdtsSheetHalf half) => [
      for (final track in tracksOf(
        // An XDTS holds its one table at the top.
        (jsonOf(
                  buildXdtsContent(
                    cut: both,
                    half: half,
                    cutLabel: both.name,
                    unnamedMark: InbetweenMark.one,
                  ),
                )['timeTables']
                as List)
            .single as Map<String, dynamic>,
        xdtsFieldCell,
      ))
        // The XDTS alone closes a column on the frame past the sheet's last.
        [
          for (final (frame, value) in said(track))
            if (frame < both.duration) (frame, value),
        ],
    ];

    final action = [for (final track in tracksOf(table, 0)) said(track)];
    final cell = [for (final track in tracksOf(table, 4)) said(track)];

    expect(action, xdtsTracks(XdtsSheetHalf.genga));
    expect(cell, xdtsTracks(XdtsSheetHalf.douga));
    expect(action, hasLength(2), reason: 'A and B');
    expect(cell.single, [
      (0, '1'),
      (2, '2'),
      (4, '3'),
      (6, 'SYMBOL_NULL_CELL'),
    ]);
  });

  test('a value is one data item of id 0 in font colour 0, with no ring', () {
    final table = tableOf(tdtsOf(both));

    for (final fieldId in [0, 3, 4, 5]) {
      for (final track in tracksOf(table, fieldId)) {
        for (final frame in track) {
          expect(frame['data'], [
            {
              'fontColorId': 0,
              'id': 0,
              'values': ((frame['data'] as List).single as Map)['values'],
            },
          ]);
        }
      }
    }
  });

  /// Field [fieldId]'s columns by name.
  List<String> namesIn(Map<String, dynamic> table, int fieldId) =>
      ((table['timeTableHeaders'] as List)
                  .cast<Map<String, dynamic>>()
                  .singleWhere((heading) => heading['fieldId'] == fieldId)
              ['names']
              as List)
          .cast<String>();

  // 🗣️F-730 (유저 2026-12-20): 「지금 셀 갯수만큼만 딱 만들어지는데, TDTS 기본
  // 상태처럼 A셀만 있더라도 G셀까지 목록 존재하도록. CAM도 2까지 있고 SE도 2까지
  // 있음」. ↩️The headers named the rows there were and no more.
  test('🎯the headers name fields 0 to 5 with the columns a fresh sheet has — '
      'the rows there are and, with nothing on them, the rest — and each '
      'field with a row is written', () {
    final table = tableOf(tdtsOf(both));

    expect(table['timeTableHeaders'], [
      {'fieldId': 0, 'names': ['A', 'B', 'C', 'D', 'E', 'F', 'G']},
      {'fieldId': 1, 'names': <String>[]},
      {'fieldId': 2, 'names': <String>[]},
      {'fieldId': 3, 'names': ['S1', 'S2']},
      {'fieldId': 4, 'names': ['a', 'b', 'c', 'd', 'e', 'f', 'g']},
      {'fieldId': 5, 'names': ['CAM', '2']},
    ]);
    expect([for (final field in table['fields'] as List) (field as Map)['fieldId']], [
      0,
      3,
      4,
      5,
    ]);
  });

  test('🎯a row stands in the column of its own name, its track with it', () {
    final table = tableOf(
      tdtsOf(
        cutOf([
          cel('B', [('1', 0, 12)]),
          cel('D', [('2', 0, 12)]),
        ]),
      ),
    );

    expect(namesIn(table, 0), ['A', 'B', 'C', 'D', 'E', 'F', 'G']);
    expect([
      for (final track
          in (((table['fields'] as List).first as Map)['tracks'] as List)
              .cast<Map<String, dynamic>>())
        '${track['trackNo']}: ${said((track['frames'] as List).cast()).first}',
    ], ['1: (0, 1)', '3: (0, 2)']);
  });

  // 🗣️F-730 (유저 2026-12-20): 「셀이 없는 경우(그런 컷은 BGonly 컷이락 함.)도
  // 있으니 그런거도 문제없도록」 — the shape of the sample that has no cel.
  test('🎯a cut of no cel has a fresh sheet\'s columns, and nothing on them',
      () {
    final table = tableOf(
      tdtsOf(
        Cut(
          id: const CutId('tdts-bg-only'),
          name: '8',
          duration: 6,
          canvasSize: const CanvasSize(width: 64, height: 36),
          layers: [
            Layer(
              id: const LayerId('bg'),
              name: 'BG',
              kind: LayerKind.image,
              mark: const LayerMark(process: LayerProcess.art),
              frames: [Frame(id: const FrameId('bg-f'), duration: 1)],
            ),
          ],
        ),
      ),
    );

    expect(
      [for (final id in [0, 3, 4, 5]) namesIn(table, id).join(' ')],
      ['A B C D E F G', 'S1 S2', 'a b c d e f g', '1 2'],
    );
    expect(table['fields'], isEmpty);
    expect(table['duration'], 6);
  });

  test('a block with no rows writes no field', () {
    final table = tableOf(
      tdtsOf(
        cutOf([
          cel('A', [('1', 0, 12)]),
        ]),
      ),
    );

    expect([for (final field in table['fields'] as List) (field as Map)['fieldId']], [
      0,
      3,
      5,
    ]);
  });

  test('-Q1: a row with nothing on it writes no track, and a field none of '
      'whose rows writes anything is not written, as the samples', () {
    Layer se(String id, Map<int, TimelineExposure> timeline) => Layer(
      id: LayerId(id),
      name: id,
      kind: LayerKind.se,
      frames: [Frame(id: FrameId('$id-f'), duration: 2, name: 'え')],
      timeline: timeline,
    );
    final table = tableOf(
      tdtsOf(
        Cut(
          id: const CutId('tdts-sparse'),
          name: '7',
          duration: 6,
          canvasSize: const CanvasSize(width: 64, height: 36),
          layers: [
            cel('A', [('1', 0, 6)]),
            se('S1', const {}),
            se('S2', {
              1: const TimelineExposure.drawing(FrameId('S2-f'), length: 2),
            }),
            Layer(
              id: const LayerId('cam'),
              name: 'CAM',
              kind: LayerKind.instruction,
              frames: const [],
              timeline: const {},
              instructions: SplayTreeMap.of({
                0: const InstructionEvent(instructionId: 'df', length: 2),
              }),
            ),
          ],
        ),
      ),
    );

    // Each field as `id: its tracks' trackNo` (a record compares a list by
    // identity).
    String tracksIn(Map<dynamic, dynamic> field) => [
      for (final track in (field['tracks'] as List).cast<Map>())
        track['trackNo'],
    ].join(',');
    expect([
      for (final field in (table['fields'] as List).cast<Map>())
        '${field['fieldId']}: ${tracksIn(field)}',
    ], ['0: 0', '3: 1']);
  });

  test('🎯-Q1: the dialog field writes the XDTS\'s dialog — speaker and '
      'line where a block starts, lasting in hyphens — with no null cell '
      'between or after, as the samples', () {
    final dialog = said(tracksOf(tableOf(tdtsOf(both)), 3).single);
    final xdts = said(
      tracksOf(
        (jsonOf(
                  buildXdtsContent(
                    cut: both,
                    half: XdtsSheetHalf.genga,
                    cutLabel: both.name,
                    unnamedMark: InbetweenMark.one,
                  ),
                )['timeTables']
                as List)
            .single as Map<String, dynamic>,
        xdtsFieldDialog,
      ).single,
    );

    expect(dialog, xdts, reason: 'the two files write one dialog');
    expect(dialog, [
      (2, '甲 あい'),
      (3, xdtsHyphen),
      (4, xdtsHyphen),
      (8, ' う'),
      (9, xdtsHyphen),
    ]);
  });

  test('🎯-Q1: the camerawork field writes a term\'s number in the TDTS\'s '
      'list where its span starts, lasting in hyphens — a term the list '
      'does not name as it is, and what a span writes beside its term, '
      'not at all', () {
    final camerawork = said(tracksOf(tableOf(tdtsOf(both)), 5).single);

    expect(camerawork, [
      (0, '12'),
      (1, xdtsHyphen),
      (2, xdtsHyphen),
      (7, '4'),
      (8, xdtsHyphen),
      (9, xdtsHyphen),
    ]);
  });

  test('🗣️I-185: a ringed number writes its ring as the samples do, the '
      'option alone; the number beside it none', () {
    final action = tracksOf(
      tableOf(
        tdtsOf(
          cutOf([
            cel(
              'A',
              [('1', 0, 3), ('2', 3, 3)],
              ringOnFirst: InbetweenMark.one,
            ),
          ]),
        ),
      ),
      0,
    ).single;

    expect([for (final frame in action.take(2)) frame['data']], [
      [
        {
          'fontColorId': 0,
          'id': 0,
          'values': ['1'],
          'options': [xdtsOptionKeyframe],
        },
      ],
      [
        {
          'fontColorId': 0,
          'id': 0,
          'values': ['2'],
        },
      ],
    ]);
  });

  test('-Q1: the ACTION block\'s books are written at the cel column each '
      'stands before, tagged as the sheet tags them; a sheet of none '
      'writes no books', () {
    Layer book(String name) => Layer(
      id: LayerId('book-$name'),
      name: name,
      kind: LayerKind.image,
      mark: const LayerMark(process: LayerProcess.art),
      frames: [Frame(id: FrameId('book-$name-f'), duration: 1)],
    );
    final table = tableOf(
      tdtsOf(
        cutOf([
          cel('A', [('1', 0, 12)]),
          book('BG'),
          cel('B', [('1', 0, 12)]),
          book('BOOK'),
          book('BOOK'),
        ]),
      ),
    );

    expect(table['books'], [
      {
        'fieldId': 0,
        'tracks': [
          {
            'texts': ['BG'],
            'trackNo': 1,
          },
          {
            'texts': ['BOOK'],
            'trackNo': 2,
          },
        ],
      },
    ]);
    expect(tableOf(tdtsOf(both)).containsKey('books'), isFalse);

    // The book between B and D, C standing empty: right over B (F-730).
    final apart = tableOf(
      tdtsOf(
        cutOf([
          cel('B', [('1', 0, 12)]),
          book('BOOK'),
          cel('D', [('1', 0, 12)]),
        ]),
      ),
    );
    expect(
      (((apart['books'] as List).single as Map)['tracks'] as List).single,
      {
        'texts': ['BOOK'],
        'trackNo': 2,
      },
    );
  });

  test('-Q1: a file holds the sheets it is handed, each its own cut\'s — a '
      '겸용 group\'s, as the samples\' `12-57`', () {
    final second = Cut(
      id: const CutId('tdts-second'),
      name: '57',
      duration: 5,
      canvasSize: const CanvasSize(width: 64, height: 36),
      layers: [
        cel('A', [('1', 0, 5)]),
      ],
    );
    final sheets =
        (jsonOf(
                  tdtsFileContent([
                    for (final cut in [both, second])
                      tdtsTimeSheet(
                        cut: cut,
                        cutLabel: cut.name,
                        unnamedMark: InbetweenMark.one,
                      ),
                  ]),
                )['timeSheets']
                as List)
            .cast<Map<String, dynamic>>();

    expect(
      [
        for (final sheet in sheets)
          (
            (sheet['header'] as Map)['cut'],
            ((sheet['timeTables'] as List).single as Map)['duration'],
          ),
      ],
      [('12', 12), ('57', 5)],
    );
  });

  test('the sheet is a fresh one: the cut, its episode and scene, the '
      'samples\' colours and an empty work slip of seven columns', () {
    final content = tdtsOf(both);
    final header = sheetOf(content)['header'] as Map<String, dynamic>;
    final table = tableOf(content);
    final slip = header['workSlip'] as Map<String, dynamic>;

    expect(sheetOf(content)['free'], isEmpty);
    expect(header['cut'], '12');
    expect(header['episode'], 'EP');
    expect(header['scene'], '3');
    expect(header['showHeadDummy'], false);
    expect(header['timeTableFontColors'], tdtsFontColors);
    expect(slip['memo'], '');
    expect(slip['processes'], hasLength(3));
    expect([
      for (final work in slip['works'] as List)
        ((work as Map)['tracks'] as List).length,
    ], [7, 7]);
    expect(table['duration'], 12);
    expect(table['name'], '12');
    expect(table['headDummykomas'], 24);
    expect(table['footDummykomas'], 24);
    expect(table['color'], 0);
    expect(table['operatorName'], '');
  });

  // 🗣️F-731 (유저 2026-12-20): 「tdts의 화수/서브타이틀칸엔 화수랑 타이틀을
  // 붙여서 쓰게하고 … 작업자도 지금 시트에서 설정했는데 안들어감(결과적으로
  // 시트에 작업자로 표시되는 칸의 글자가 들어가야함)」.
  test('🎯the episode and the title share the sheet\'s one box, and its '
      'worker is who the printed sheet says', () {
    Map<String, dynamic> sheetWith({String episode = '', String title = ''}) =>
        tdtsTimeSheet(
          cut: both.copyWith(
            metadata: both.metadata
                .withStaffName(sheetArtistMark, '甲')
                .withStaffName(const LayerMark(process: LayerProcess.key), '乙'),
          ),
          cutLabel: '12',
          episode: episode,
          title: title,
          unnamedMark: InbetweenMark.one,
        );
    String boxOf(Map<String, dynamic> sheet) =>
        (sheet['header'] as Map)['episode'] as String;

    expect(boxOf(sheetWith(episode: '5', title: '題')), '5 題');
    expect(boxOf(sheetWith(episode: '5')), '5');
    expect(boxOf(sheetWith(title: '題')), '題');
    expect(boxOf(sheetWith()), '');
    expect(
      ((sheetWith()['timeTables'] as List).single as Map)['operatorName'],
      '甲',
    );
  });

  // 🚨(관제 2026-12-20, a-digital-timesheet-comes-in-and-goes-out-whole):
  // 「조용히 빠지는 것은 안 된다」 — ↩️a DF no strength was picked for was in
  // the XDTS and on paper, in no TDTS, and nothing said so.
  test('what the file has no place for is said of its cut, once each — and '
      'nothing of what it writes, or of a span past its frames', () {
    Layer rowOf(String id, Map<int, InstructionEvent> spans) => Layer(
      id: LayerId(id),
      name: id,
      kind: LayerKind.instruction,
      frames: const [],
      timeline: const {},
      instructions: SplayTreeMap.of(spans),
    );

    Iterable<ImportWarning> leftOutOf(
      Map<int, InstructionEvent> spans, {
      Map<int, InstructionEvent> transitions = const {},
    }) {
      var said = const Iterable<ImportWarning>.empty();
      tdtsTimeSheet(
        cut: cutOf([
          rowOf('direction', spans),
        ]).copyWith(duration: 12),
        cutLabel: '12',
        unnamedMark: InbetweenMark.one,
        instructionDefById: CameraInstructionSet.standard.defById,
        transitionRow: rowOf('T', transitions),
        onLeftOut: (leftOut) => said = leftOut.toList(),
      );
      return said;
    }

    // The sheet's own row beside it: a DF of no strength, an O.L's A → B.
    final ofTheSheet = [
      tdtsHasTermByStrength('12', 'DF'),
      tdtsHasNoWritingBeside('12'),
    ];
    expect(
      leftOutOf({
        0: const InstructionEvent(instructionId: 'pan', length: 2),
        2: const InstructionEvent(
          instructionId: 'df',
          length: 2,
          strength: InstructionStrength.weak,
        ),
        // A span with nothing written is nothing left out.
        4: const InstructionEvent(instructionId: null, length: 2),
        12: const InstructionEvent(instructionId: 'si', length: 2),
      }),
      unorderedEquals(ofTheSheet),
    );
    expect(
      leftOutOf({
        0: const InstructionEvent(instructionId: 'si', length: 2),
        2: const InstructionEvent(instructionId: 'si', length: 2),
        4: const InstructionEvent(instructionId: 'blur', length: 2),
        6: const InstructionEvent(
          instructionId: null,
          length: 2,
          text: 'ここで止め',
        ),
        8: const InstructionEvent(
          instructionId: 'pan',
          length: 2,
          text: 'ゆっくり',
        ),
      }),
      unorderedEquals([
        ...ofTheSheet,
        tdtsHasNoSuchTerm('12', 'S.I'),
        tdtsHasTermByStrength('12', 'Blur'),
        tdtsHasNoSuchTerm('12', 'ここで止め'),
      ]),
    );
    expect(
      leftOutOf(
        const {},
        transitions: {
          0: const InstructionEvent(
            instructionId: null,
            length: 2,
            text: 'ワイプ風',
          ),
        },
      ),
      unorderedEquals([...ofTheSheet, tdtsHasNoSuchTerm('12', 'ワイプ風')]),
      reason: 'the transition row is on the sheet as well',
    );
  });
}
