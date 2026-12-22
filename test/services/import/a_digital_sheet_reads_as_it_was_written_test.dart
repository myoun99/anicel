import 'dart:collection';
import 'dart:convert';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/digital_sheet.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/digital_sheet_spans.dart'
    show xdtsHyphen;
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';
import 'package:anicel/src/services/import/digital_sheet_reader.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-digital-timesheet-comes-in-and-goes-out-whole: an XDTS and a TDTS
/// are read by one reader into one model, and what our writers write of a
/// cut comes back as it was. The files other programs write are made here
/// after what was read in them (관제 2026-12-19, test sheets of the Toei
/// digital timesheet and Clip Studio) — never a sample.
void main() {
  Layer cel(
    String name,
    Map<int, TimelineExposure> timeline, {
    LayerProcess process = LayerProcess.key,
    InbetweenMark? ringOnFirst,
  }) => Layer(
    id: LayerId('$name-${process.name}'),
    name: name,
    mark: LayerMark(process: process),
    frames: [
      Frame(
        id: const FrameId('one'),
        duration: 1,
        name: '1',
        headMark: ringOnFirst,
      ),
      Frame(id: const FrameId('two'), duration: 1, name: '2a'),
      Frame(id: const FrameId('none'), duration: 1),
    ],
    timeline: timeline,
  );

  final cut = Cut(
    id: const CutId('c'),
    name: '39A',
    duration: 12,
    canvasSize: const CanvasSize(width: 64, height: 36),
    metadata: const CutMetadata(scene: 'S2'),
    layers: [
      cel('A', {
        1: const TimelineExposure.drawing(
          FrameId('one'),
          length: 5,
          breakdownMarks: {2: InbetweenMark.one, 3: InbetweenMark.two},
        ),
        8: const TimelineExposure.drawing(FrameId('two'), length: 2),
      }, ringOnFirst: InbetweenMark.one),
      cel('B', {0: const TimelineExposure.drawing(FrameId('none'), length: 3)}),
      cel('C', const {}),
      cel('a', {
        0: const TimelineExposure.drawing(FrameId('two'), length: 12),
      }, process: LayerProcess.inbetween),
      Layer(
        id: const LayerId('se'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(
            id: const FrameId('line'),
            duration: 1,
            name: 'あい',
            seName: '甲',
          ),
          Frame(id: const FrameId('noise'), duration: 1, seName: '乙'),
        ],
        timeline: {
          2: const TimelineExposure.drawing(FrameId('line'), length: 3),
          5: const TimelineExposure.drawing(FrameId('noise'), length: 1),
        },
      ),
      Layer(
        id: const LayerId('cam'),
        name: 'CAM',
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
        instructions: SplayTreeMap.of({
          0: const InstructionEvent(
            instructionId: 'pan',
            length: 3,
            text: 'ゆっくり',
            valueA: 'A',
            valueB: 'B',
          ),
          3: const InstructionEvent(
            instructionId: 'df',
            length: 2,
            strength: InstructionStrength.strong,
          ),
          7: const InstructionEvent(instructionId: 'ol', length: 1),
        }),
      ),
    ],
  );

  /// A sheet's parts as text, one a thing on it — a record compares the
  /// lists in it by identity.
  List<String> celsOf(List<DigitalSheetCelRow>? rows) => [
    for (final (:name, :cels) in rows ?? const <DigitalSheetCelRow>[]) ...[
      '$name:',
      for (final cel in cels)
        '${cel.start}+${cel.length} ${cel.number} '
            '${cel.headMark?.name} ${cel.marks}',
    ],
  ];
  List<String> linesOf(DigitalSheet sheet) => [
    for (final (:name, :lines) in sheet.dialogs) ...[
      '$name:',
      for (final line in lines)
        '${line.start}+${line.length} ${line.speaker}/${line.words}',
    ],
  ];
  List<String> worksOf(DigitalSheet sheet) => [
    for (final (:name, :works) in sheet.cameraworks) ...[
      '$name:',
      for (final work in works)
        '${work.start}+${work.length} ${work.term}/${work.text}'
            '/${work.endA}/${work.endB}/${work.camera}',
    ],
  ];

  DigitalSheet xdtsOf(XdtsSheetHalf half) => readDigitalSheets(
    buildXdtsContent(
      cut: cut,
      half: half,
      cutLabel: cut.name,
      unnamedMark: InbetweenMark.two,
      instructionDefById: CameraInstructionSet.standard.defById,
    ),
    half: half,
  )!.single.single;

  final tdts = readDigitalSheets(
    tdtsFileContent([
      tdtsTimeSheet(
        cut: cut,
        cutLabel: cut.name,
        episode: '5',
        unnamedMark: InbetweenMark.two,
        instructionDefById: CameraInstructionSet.standard.defById,
      ),
    ]),
    half: XdtsSheetHalf.genga,
  )!.single.single;

  const action = [
    'A:',
    '1+5 1 one {2: InbetweenMark.one, 3: InbetweenMark.two}',
    '8+2 2a null {}',
    'B:',
    '0+3 null two {}',
    'C:',
  ];
  const cell = ['a:', '0+12 2a null {}'];

  test('🎯what the writers write of a cut reads back — an XDTS its one '
      'block, a TDTS both', () {
    final genga = xdtsOf(XdtsSheetHalf.genga);
    expect(celsOf(genga.action), action);
    expect(genga.cell, isNull, reason: 'the file says nothing of it');
    final douga = xdtsOf(XdtsSheetHalf.douga);
    expect(douga.action, isNull);
    expect(celsOf(douga.cell), cell);
    // With the columns a fresh sheet has beside them, nothing on those.
    expect(celsOf(tdts.action), [...action, 'D:', 'E:', 'F:', 'G:']);
    expect(celsOf(tdts.cell), [...cell, 'b:', 'c:', 'd:', 'e:', 'f:', 'g:']);

    for (final sheet in [genga, douga, tdts]) {
      expect((sheet.cut, sheet.scene, sheet.duration), ('39A', 'S2', 12));
      expect(linesOf(sheet), [
        'S1:',
        '2+3 甲/あい',
        '5+1 乙/',
        if (sheet == tdts) 'S2:',
      ]);
    }
    expect((genga.episode, tdts.episode), ('', '5'));
  });

  test('the camerawork reads back in one set of words — an XDTS with what '
      'was written beside the term, which a TDTS has no place for', () {
    expect(worksOf(xdtsOf(XdtsSheetHalf.genga)), [
      'CAM:',
      '0+3 PAN/ゆっくり/A/B/null',
      '3+2 DF3//null/null/null',
      '7+1 OL//null/null/null',
    ]);
    expect(worksOf(tdts), [
      'CAM:',
      '0+3 PAN//null/null/null',
      '3+2 DF3//null/null/null',
      '7+1 OL//null/null/null',
      '2:',
    ]);
  });

  /// A sheet of one table [tracks] fill, as [identifier]'s file.
  DigitalSheet sheetOf(
    String identifier,
    Map<int, List<(int, List<String>)>> tracks, {
    int duration = 12,
    Map<String, Object> more = const {},
  }) {
    final table = {
      'duration': duration,
      'name': '',
      'timeTableHeaders': [
        for (final field in tracks.keys)
          {
            'fieldId': field,
            'names': ['N$field'],
          },
      ],
      'fields': [
        for (final MapEntry(key: field, value: frames) in tracks.entries)
          {
            'fieldId': field,
            'tracks': [
              {
                'trackNo': 0,
                'frames': [
                  for (final (frame, values) in frames)
                    {
                      'frame': frame,
                      'data': [
                        {'id': 0, 'values': values},
                      ],
                    },
                ],
              },
            ],
          },
      ],
      ...more,
    };
    final header = {'cut': '1', 'scene': ''};
    final json = identifier == xdtsFileIdentifier
        ? {
            'header': header,
            'timeTables': [table],
          }
        : {
            'timeSheets': [
              {
                'header': header,
                'timeTables': [table],
              },
            ],
          };
    return readDigitalSheets(
      '$identifier\n${jsonEncode(json)}',
      half: XdtsSheetHalf.genga,
    )!.single.single;
  }

  test('🎯where a camera stands is read off either file, a term by its word '
      'or its number', () {
    // Clip Studio's: what it writes of a camera with two keys under a label.
    final clip = sheetOf(xdtsFileIdentifier, {
      5: [
        (6, ['PAN', '476.0', '350.5', '125.0', '15.0', '360.0', '270.0']),
        (
          7,
          [xdtsHyphen, '486.9', '357.1', '131.2', '18.7', '360.0', '270.0'],
        ),
      ],
    }).cameraworks.single.works.single;
    expect((clip.start, clip.length, clip.term, clip.text), (6, 2, 'PAN', ''));
    expect((clip.endA, clip.endB), (null, null));
    expect(clip.camera, [
      (
        x: 476.0,
        y: 350.5,
        scale: 125.0,
        rotation: 15.0,
        pivotX: 360.0,
        pivotY: 270.0,
      ),
      (
        x: 486.9,
        y: 357.1,
        scale: 131.2,
        rotation: 18.7,
        pivotX: 360.0,
        pivotY: 270.0,
      ),
    ]);

    // The Toei's, its term a place in its list.
    final toei = sheetOf(tdtsFileIdentifier, {
      5: [
        (0, ['39', '0.0', '0.0', '100.0', '0.0', '0.0', '0.0']),
      ],
    }).cameraworks.single.works.single;
    expect(toei.term, 'DF1');
    expect(toei.camera!.single.scale, 100);

    // Numbers on some of its frames say nowhere the camera is on the rest.
    final broken = sheetOf(tdtsFileIdentifier, {
      5: [
        (0, ['12', '0.0', '0.0', '100.0', '0.0', '0.0', '0.0']),
        (1, [xdtsHyphen]),
      ],
    }).cameraworks.single.works.single;
    expect((broken.length, broken.camera), (2, null));
  });

  test('a file of ours from 1.0.0 reads as one from now: its gaps opened by '
      'null cells, its ends after the name', () {
    final sheet = sheetOf(xdtsFileIdentifier, {
      3: [
        (0, [xdtsNullCell]),
        (2, ['甲', 'あい']),
        (3, [xdtsHyphen]),
        (4, [xdtsNullCell]),
      ],
      5: [
        (0, ['PAN (A→B)']),
        (1, [xdtsHyphen]),
        (2, [xdtsNullCell]),
        (6, ['(→C)']),
        (7, [xdtsNullCell]),
      ],
    });
    expect(linesOf(sheet), ['N3:', '2+2 甲/あい']);
    expect(worksOf(sheet), [
      'N5:',
      '0+2 PAN//A/B/null',
      '6+1 //null/C/null',
    ]);
  });

  test('a column as any writer holds it: to the next value and the sheet\'s '
      'end', () {
    final rows = sheetOf(tdtsFileIdentifier, {
      tdtsFieldAction: [
        (9, ['3']),
        (0, ['1']),
        (1, [xdtsHyphen]),
        (4, ['1']),
        (6, [xdtsNullCell]),
      ],
    }).action;
    expect(celsOf(rows), [
      'N0:',
      '0+4 1 null {}',
      '4+2 1 null {}',
      '9+3 3 null {}',
    ]);
  });

  // 🔬The Toei's program keeps what is under its sheet, and saves it
  // (검증/메인PC 2026-12-22); seven of the studios' own files have some.
  test('🎯what is written past the sheet\'s end is there as it is written: a '
      'drawing before it runs out to it, and the last is a frame', () {
    List<String> celsWith(List<(int, List<String>)> frames) =>
        celsOf(sheetOf(tdtsFileIdentifier, {0: frames}).action).sublist(1);
    expect(
      celsWith([
        (0, ['1']),
        (6, ['2']),
        (15, ['3']),
        (17, [xdtsTick1]),
        (20, ['4']),
      ]),
      [
        '0+6 1 null {}',
        '6+9 2 null {}',
        '15+5 3 null {2: InbetweenMark.one}',
        '20+1 4 null {}',
      ],
    );
    expect(
      celsWith([
        (6, ['2']),
        (12, [xdtsNullCell]),
        (15, ['3']),
        (18, [xdtsNullCell]),
      ]),
      ['6+6 2 null {}', '15+3 3 null {}'],
    );
    // A line and a direction have no frame there.
    final beside = sheetOf(tdtsFileIdentifier, {
      3: [
        (10, ['甲', 'あ']),
        for (var frame = 11; frame < 16; frame += 1) (frame, [xdtsHyphen]),
        (18, ['乙', 'い']),
      ],
      5: [
        (14, ['12']),
      ],
    });
    expect(linesOf(beside), ['N3:', '10+2 甲/あ']);
    expect(worksOf(beside), ['N5:']);
  });

  test('🎯and what stands past our own cut\'s end goes out with it, and is '
      'read back the same', () {
    final long = cut.copyWith(
      layers: [
        cel('A', {
          0: const TimelineExposure.drawing(FrameId('one'), length: 12),
          15: const TimelineExposure.drawing(FrameId('two'), length: 4),
        }),
        cel('B', {
          8: const TimelineExposure.drawing(FrameId('one'), length: 9),
        }),
        cel('C', {
          2: const TimelineExposure.drawing(FrameId('one'), length: 10),
        }),
      ],
    );
    const written = [
      'A:',
      '0+12 1 null {}',
      '15+4 2a null {}',
      'B:',
      '8+9 1 null {}',
      'C:',
      '2+10 1 null {}',
    ];
    final xdts = readDigitalSheets(
      buildXdtsContent(
        cut: long,
        half: XdtsSheetHalf.genga,
        cutLabel: long.name,
        unnamedMark: InbetweenMark.two,
      ),
      half: XdtsSheetHalf.genga,
    )!.single.single;
    final tdts = readDigitalSheets(
      tdtsFileContent([
        tdtsTimeSheet(
          cut: long,
          cutLabel: long.name,
          unnamedMark: InbetweenMark.two,
        ),
      ]),
      half: null,
    )!.single.single;
    for (final sheet in [xdts, tdts]) {
      expect(sheet.duration, 12);
      expect(celsOf(sheet.action).take(7), written);
    }
    expect(
      [
        for (final cel in celsOnSheetOf(
          long.layers.first,
          duration: 12,
          playbackFrameCount: 12,
          unnamedMark: InbetweenMark.two,
        ))
          (cel.start, cel.length, cel.number),
      ],
      [(0, 12, '1'), (15, 4, '2a')],
    );
  });

  // 🐛2026-12-22 (상담), on sheets made by hand.
  test('🚨of a frame written on twice the later is it; the number of a frame '
      'is the one beside its ring, whichever is first; and blanks are '
      'nothing', () {
    List<String> celsWith(List<(int, List<String>)> frames) =>
        celsOf(sheetOf(xdtsFileIdentifier, {0: frames}).action).sublist(1);
    expect(
      celsWith([
        (0, ['1']),
        (6, ['2']),
        (6, ['3']),
        for (var frame = 11; frame > 6; frame -= 1) (frame, ['$frame']),
        (6, ['4']),
      ]).take(3),
      ['0+6 1 null {}', '6+1 4 null {}', '7+1 7 null {}'],
    );
    expect(
      celsWith([
        (0, ['1']),
        (6, ['2']),
        (6, [xdtsNullCell]),
      ]),
      ['0+6 1 null {}'],
    );
    for (final blank in ['', ' ', '\u3000 ']) {
      expect(
        celsWith([
          (0, ['1']),
          (6, [blank]),
        ]),
        ['0+12 1 null {}'],
      );
    }
    expect(
      linesOf(
        sheetOf(xdtsFileIdentifier, {
          3: [
            (2, [' ', 'あ']),
            (6, [' ', '\u3000']),
          ],
        }),
      ),
      ['N3:', '2+1 /あ'],
    );

    final ringFirst = readDigitalSheets(
      '$xdtsFileIdentifier\n{"timeTables": [{"duration": 4, "fields": '
      '[{"fieldId": 0, "tracks": [{"trackNo": 0, "frames": [{"frame": 0, '
      '"data": [{"id": 1, "values": ["$xdtsCelMark1"]}, '
      '{"id": 0, "values": ["5"]}]}]}]}]}]}',
      half: XdtsSheetHalf.genga,
    )!.single.single;
    expect(celsOf(ringFirst.action), [':', '0+4 5 one {}']);
  });

  test('a term is a number in a TDTS alone, and what stands by itself beside '
      'one is writing, a number too', () {
    const works = {
      5: [
        (0, ['3']),
        (1, [xdtsHyphen]),
        (4, ['12', '30']),
        (8, ['PAN', '30']),
      ],
    };
    expect(worksOf(sheetOf(xdtsFileIdentifier, works)), [
      'N5:',
      '0+2 3//null/null/null',
      '4+1 12/30/null/null/null',
      '8+1 PAN/30/null/null/null',
    ]);
    expect(worksOf(sheetOf(tdtsFileIdentifier, works)), [
      'N5:',
      '0+2 WO//null/null/null',
      '4+1 PAN/30/null/null/null',
      '8+1 PAN/30/null/null/null',
    ]);
  });

  // 🐛2026-12-22 (상담): OpenToonz met these in files Clip Studio wrote
  // (`xdtsio.cpp`, 「Handle negative frame data (CSP export anomaly)」).
  test('🚨what is written before the first frame runs on into the sheet, short '
      'of the frames before it', () {
    List<String> celsWith(List<(int, List<String>)> frames) =>
        celsOf(sheetOf(xdtsFileIdentifier, {0: frames}).action);
    for (final (frames, cels) in [
      (
        [
          (-3, ['1']),
          (6, ['2']),
        ],
        ['0+6 1 null {}', '6+6 2 null {}'],
      ),
      (
        [
          (-5, ['1']),
        ],
        ['0+12 1 null {}'],
      ),
      // The last of them is the one, and only where the first frame has none
      // of its own.
      (
        [
          (-9, ['1']),
          (-2, ['2']),
          (4, ['3']),
        ],
        ['0+4 2 null {}', '4+8 3 null {}'],
      ),
      (
        [
          (-2, ['1']),
          (0, ['2']),
        ],
        ['0+12 2 null {}'],
      ),
      (
        [
          (-4, ['1']),
          (-1, [xdtsNullCell]),
          (6, ['2']),
        ],
        ['6+6 2 null {}'],
      ),
      // A mark is counted from the drawing's first frame on the sheet.
      (
        [
          (-4, ['1']),
          (-2, [xdtsTick1]),
          (3, [xdtsTick2]),
        ],
        ['0+12 1 null {3: InbetweenMark.two}'],
      ),
    ]) {
      expect(celsWith(frames).skip(1), cels, reason: '$frames');
    }

    final sheet = sheetOf(xdtsFileIdentifier, {
      3: [
        (-6, ['乙', 'う']),
        (-2, ['甲', 'あい']),
        for (var frame = -1; frame < 4; frame += 1) (frame, [xdtsHyphen]),
      ],
      5: [
        for (var frame = -2; frame < 2; frame += 1)
          (
            frame,
            [
              if (frame == -2) 'PAN' else xdtsHyphen,
              '$frame', '0', '100', '0', '0', '0', //
            ],
          ),
      ],
    });
    expect(linesOf(sheet), ['N3:', '0+4 甲/あい']);
    final pan = sheet.cameraworks.single.works.single;
    expect((pan.start, pan.length, pan.term), (0, 2, 'PAN'));
    expect([for (final stood in pan.camera!) stood.x], [0, 1]);
  });

  test('🎯a mark the Toei\'s program spells as a cel of its column is the mark, '
      'inside the cel before it — and any other is a cel', () {
    // Its XDTS of a CELL block, 「セル名の書式を変換する」 on (2026-12-22).
    expect(
      celsOf(
        sheetOf(xdtsFileIdentifier, {
          0: [
            (0, ['N00002']),
            (3, ['N0CK_1']),
            (5, ['N0CK_2']),
            (7, ['ACK_1']),
            (9, ['N0CK_3']),
          ],
        }).action,
      ),
      [
        'N0:',
        '0+7 N00002 null {3: InbetweenMark.one, 5: InbetweenMark.two}',
        '7+2 ACK_1 null {}',
        '9+3 N0CK_3 null {}',
      ],
    );
  });

  test('a TDTS of several sheets is each of them, with its books', () {
    Map<String, dynamic> sheet(String name) => tdtsTimeSheet(
      cut: cut,
      cutLabel: name,
      unnamedMark: InbetweenMark.two,
    );
    final second = sheet('57');
    (second['timeTables'] as List).cast<Map<String, dynamic>>().single['books'] =
        [
          {
            'fieldId': tdtsFieldAction,
            'tracks': [
              {
                'trackNo': 2,
                'texts': ['BOOK1'],
              },
            ],
          },
        ];
    final read = [
      for (final tabs in readDigitalSheets(
        tdtsFileContent([sheet('12'), second]),
        half: XdtsSheetHalf.genga,
      )!)
        tabs.single,
    ];
    expect([for (final sheet in read) sheet.cut], ['12', '57']);
    expect(read.first.books, isEmpty);
    expect(read.last.books, [(boundary: 2, label: 'BOOK1')]);
  });

  test('🎯a cut\'s timetables are one sheet\'s tabs, each by its name and '
      'whether anything is on it', () {
    Map<String, dynamic> tables(String cut, List<(String, int, bool)> tabs) => {
      'header': {'cut': cut},
      'timeTables': [
        for (final (name, duration, written) in tabs)
          {
            'name': name,
            'duration': duration,
            'timeTableHeaders': [
              {
                'fieldId': tdtsFieldAction,
                'names': ['A'],
              },
            ],
            'fields': [
              if (written)
                {
                  'fieldId': tdtsFieldAction,
                  'tracks': [
                    {
                      'trackNo': 0,
                      'frames': [
                        {
                          'frame': 0,
                          'data': [
                            {
                              'id': 0,
                              'values': ['1'],
                            },
                          ],
                        },
                      ],
                    },
                  ],
                },
            ],
          },
      ],
    };
    final json = {
      'timeSheets': [
        tables('12', [('LO', 24, true), ('LOe', 30, true), ('', 24, false)]),
        tables('57', [('none', 0, true)]),
        tables('58', [('G', 12, true)]),
      ],
    };
    final read = readDigitalSheets(
      '$tdtsFileIdentifier\n${jsonEncode(json)}',
      half: null,
    )!;
    expect(
      [
        for (final tabs in read)
          [
            for (final sheet in tabs)
              (sheet.cut, sheet.tab, sheet.duration, sheet.isWrittenOn),
          ],
      ],
      [
        [('12', 'LO', 24, true), ('12', 'LOe', 30, true), ('12', '', 24, false)],
        [('58', 'G', 12, true)],
      ],
    );
  });

  test('a tab with anything on it at all is written on, and one with its '
      'columns\' names alone is not', () {
    const blank = DigitalSheet(
      cut: '12',
      duration: 24,
      action: [(name: 'A', cels: [])],
      dialogs: [(name: 'S1', lines: [])],
      cameraworks: [(name: 'CAM', works: [])],
    );
    expect(blank.isWrittenOn, isFalse);
    for (final (what, sheet) in [
      (
        'a line',
        const DigitalSheet(
          cut: '12',
          duration: 24,
          dialogs: [
            (
              name: 'S1',
              lines: [(start: 0, length: 3, speaker: '', words: 'マテ')],
            ),
          ],
        ),
      ),
      (
        'a camerawork',
        const DigitalSheet(
          cut: '12',
          duration: 24,
          cameraworks: [
            (
              name: 'CAM',
              works: [
                (
                  start: 0,
                  length: 24,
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
      ),
      (
        'a book',
        const DigitalSheet(
          cut: '12',
          duration: 24,
          books: [(boundary: 1, label: 'BOOK')],
        ),
      ),
      ('a memo', const DigitalSheet(cut: '12', duration: 24, memo: 'O.L')),
    ]) {
      expect(sheet.isWrittenOn, isTrue, reason: what);
    }
  });

  test('an XDTS\'s tables are all there, though no other program reads past '
      'its first', () {
    Map<String, Object> table(String name) => {'name': name, 'duration': 4};
    final read = readDigitalSheets(
      '$xdtsFileIdentifier\n'
      '${jsonEncode({
        'timeTables': [table('LO'), table('LOe')],
      })}',
      half: null,
    )!;
    expect([for (final sheet in read.single) sheet.tab], ['LO', 'LOe']);
  });

  test('its first line ends as whoever wrote it ends one, or not at all', () {
    for (final end in ['\n', '\r\n', '\r', ' \n', '']) {
      final read = readDigitalSheets(
        '$xdtsFileIdentifier$end{"timeTables": [{"duration": 4}]}',
        half: null,
      );
      expect(read?.single.single.duration, 4, reason: jsonEncode(end));
    }
  });

  // 🐛2026-12-22 (상담): the app ran out of memory over these.
  test('🚨a file whose numbers no sheet has is none', () {
    List<List<DigitalSheet>>? read({
      Object duration = 4,
      Object trackNo = 0,
      Object frame = 0,
    }) => readDigitalSheets(
      '$xdtsFileIdentifier\n'
      '${jsonEncode({
        'timeTables': [
          {
            'duration': duration,
            'fields': [
              {
                'fieldId': 0,
                'tracks': [
                  {
                    'trackNo': trackNo,
                    'frames': [
                      {
                        'frame': frame,
                        'data': [
                          {
                            'values': ['1'],
                          },
                        ],
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      })}',
      half: null,
    );
    for (final much in [1e308, 100001]) {
      expect(read(duration: much), isNull);
      expect(read(frame: much), isNull);
    }
    for (final many in [1e308, 1001]) {
      expect(read(trackNo: many), isNull);
    }
    expect(read(duration: 20000, trackNo: 60, frame: 30000), isNotNull);
  });

  test('what is no sheet is said so, and a sheet holding the wrong kinds '
      'reads without them', () {
    List<List<DigitalSheet>>? read(String content) =>
        readDigitalSheets(content, half: XdtsSheetHalf.genga);
    expect(read(''), isNull);
    expect(read('{"timeTables": []}'), isNull);
    expect(read('$xdtsFileIdentifier\n{"timeTables": ['), isNull);
    expect(read('$xdtsFileIdentifier\n[]'), isEmpty);
    expect(read('$tdtsFileIdentifier\n{"timeSheets": [3, {}]}'), isEmpty);
    final odd = read(
      '\uFEFF$xdtsFileIdentifier\r\n'
      '{"header": 3, "timeTables": [{"duration": 4, "fields": '
      '[{"fieldId": 0, "tracks": [null, {"trackNo": 0, "frames": '
      '[{"frame": "x"}, {"frame": 1, "data": [{"values": [7]}]}]}]}]}]}',
    )!.single.single;
    expect((odd.cut, odd.duration), ('', 4));
    expect(celsOf(odd.action), [':', '1+3 7 null {}']);
  });

  test('an XDTS\'s block is the one its name is marked for, and neither said '
      'with no mark', () {
    expect(xdtsHalfNamed('TS301_douga_ts.xdts'), XdtsSheetHalf.douga);
    expect(xdtsHalfNamed('TS301_DOUGA_TS.XDTS'), XdtsSheetHalf.douga);
    expect(xdtsHalfNamed('TS301_genga_ts.xdts'), XdtsSheetHalf.genga);
    expect(xdtsHalfNamed('cut301.xdts'), isNull);

    DigitalSheet read(XdtsSheetHalf? half) => readDigitalSheets(
      '$xdtsFileIdentifier\n{"timeTables": [{"duration": 4, "timeTableHeaders": '
      '[{"fieldId": 0, "names": ["A"]}]}]}',
      half: half,
    )!.single.single;
    for (final (half, action, cell, either) in [
      (XdtsSheetHalf.genga, true, false, false),
      (XdtsSheetHalf.douga, false, true, false),
      (null, false, false, true),
    ]) {
      final sheet = read(half);
      expect(
        (sheet.action != null, sheet.cell != null, sheet.eitherBlock != null),
        (action, cell, either),
        reason: '$half',
      );
      expect(sheet.celRows.single.name, 'A');
    }
  });
}
