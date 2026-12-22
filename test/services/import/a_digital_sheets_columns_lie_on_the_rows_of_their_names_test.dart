import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/digital_sheet.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/services/import/digital_sheet_reader.dart';
import 'package:anicel/src/services/import/digital_sheet_rows.dart';
import 'package:flutter_test/flutter_test.dart';

/// A SHEET'S CEL COLUMNS LIE ON A CUT'S ROWS BY THEIR NAMES, as Clip Studio
/// lays them (관제 2026-12-19, the program itself — card a-digital-timesheet-
/// comes-in-and-goes-out-whole).
void main() {
  /// A row holding its blocks, each `number: length` laid end to end.
  Layer row(
    String name,
    List<(String, int)> held, {
    LayerProcess process = LayerProcess.key,
    bool shown = true,
    List<String> more = const [],
  }) {
    var at = 0;
    return Layer(
      id: LayerId(process == LayerProcess.key ? 'row-$name' : 'cell-$name'),
      name: name,
      mark: LayerMark(process: process),
      isVisible: shown,
      onTimesheet: shown,
      frames: [
        for (final number in {for (final (number, _) in held) number, ...more})
          Frame(id: FrameId('$name$number'), duration: 1, name: number),
      ],
      timeline: {
        for (final (number, length) in held)
          (at += length) - length: TimelineExposure.drawing(
            FrameId('$name$number'),
            length: length,
          ),
      },
    );
  }

  DigitalSheetCelRow column(String name, List<(String?, int)> held) {
    var at = 0;
    return (
      name: name,
      cels: [
        for (final (number, length) in held)
          (
            start: (at += length) - length,
            length: length,
            number: number,
            headMark: number == null ? InbetweenMark.one : null,
            marks: const {},
          ),
      ],
    );
  }

  RowsUnderASheet rowsOn(
    List<Layer> layers, {
    Set<LayerId> brought = const {},
    Set<LayerId> pictured = const {},
  }) => (layers: layers, brought: brought, pictured: pictured);

  List<Layer> lay(
    List<DigitalSheetCelRow> columns,
    List<Layer> layers, {
    DigitalSheetBlock? block = DigitalSheetBlock.action,
    int duration = 24,
    Set<LayerId> brought = const {},
    Set<LayerId> pictured = const {},
  }) {
    var rows = 0;
    var cels = 0;
    return layCelColumns(
      columns,
      block: block,
      on: rowsOn(layers, brought: brought, pictured: pictured),
      playbackFrameCount: duration,
      drawnFrameCount: duration,
      unnamedMark: InbetweenMark.one,
      nextLayerId: () => LayerId('made${rows += 1}'),
      nextFrameId: (_) => FrameId('cel${cels += 1}'),
    );
  }

  List<String> names(List<Layer> laid) => [
    for (final layer in laid) layer.name,
  ];

  /// What [layer] shows: each block's number from its first frame, for its
  /// length.
  List<(int, String?, int)> held(Layer layer) => [
    for (final MapEntry(key: at, value: exposure) in layer.timeline.entries)
      if (!exposure.ghost)
        (at, layer.frameById(exposure.frameId!)!.name, exposure.length!),
  ];

  test('🎯a column goes to the row of its name, whatever their orders, and '
      'what the row held is replaced whole', () {
    final laid = lay([
      column('B', [('2', 24)]),
      column('A', [('1', 8), ('3', 16)]),
    ], [
      row('A', [('1', 12), ('2', 12)]),
      row('B', [('1', 24)], more: ['2']),
    ]);
    expect(names(laid), ['A', 'B'], reason: 'the cut\'s order is the cut\'s');
    expect(held(laid[0]), [(0, '1', 8), (8, '3', 16)]);
    expect(held(laid[1]), [(0, '2', 24)]);
  });

  // 🗣️유저 2026-12-20: 「그런건 라벨로 표시하는게 우리 컨셉이니 심플하게 A만
  // 두는거야」 — `A1` · `A2` and `A1s` · `A2s` are two rows called A.
  test('🎯of two rows of a column\'s name it goes to the one that corrects '
      'nothing, wherever they stand and whichever came in with the sheet — '
      'and to the correction where it is the only one', () {
    Layer corrected(String id) => row('A', [('1', 24)]).copyWith(
      id: LayerId(id),
      mark: const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      ),
    );
    final plain = row('A', [('1', 24)]);
    final columns = [
      column('A', [('2', 24)]),
    ];
    for (final (layers, brought) in [
      ([corrected('s'), plain], const <LayerId>{}),
      ([plain, corrected('s')], const <LayerId>{}),
      ([corrected('s'), plain], {const LayerId('s')}),
      ([corrected('s'), plain], {const LayerId('s'), const LayerId('row-A')}),
    ]) {
      final laid = lay(columns, layers, brought: brought);
      expect(
        {for (final layer in laid) layer.id.value: held(layer)},
        {
          's': [(0, '1', 24)],
          'row-A': [(0, '2', 24)],
        },
        reason: '$brought',
      );
    }
    expect(held(lay(columns, [corrected('s')]).single), [(0, '2', 24)]);
  });

  group('🗣️유저 2026-12-22 「xdts같은거만 하나만 임포트해서 타임라인 바꾸는것도 '
      '포함된거지」: of a new project\'s blank A and the A of the pictures', () {
    Layer named(String id, List<(String, int)> held) =>
        row('A', held).copyWith(id: LayerId(id));
    final blank = named('blank', [('1', 24)]);
    final drawn = named('drawn', [('1', 1), ('2', 1)]);
    final pictured = {const LayerId('drawn')};

    /// What each row shows, by its id.
    Map<String, List<(int, String?, int)>> shown(List<Layer> laid) => {
      for (final layer in laid) layer.id.value: held(layer),
    };

    test('🎯the sheet\'s one A is the pictures\', wherever they stand', () {
      final columns = [
        column('A', [('1', 12), ('2', 12)]),
      ];
      for (final layers in [
        [blank, drawn],
        [drawn, blank],
      ]) {
        final laid = lay(columns, layers, pictured: pictured);
        expect(shown(laid), {
          'blank': [(0, '1', 24)],
          'drawn': [(0, '1', 12), (12, '2', 12)],
        });
        expect(laid, hasLength(2));
      }
    });

    test('and the blank one\'s where that is the only one', () {
      expect(
        shown(
          lay([
            column('A', [('2', 24)]),
          ], [blank], pictured: pictured),
        ),
        {
          'blank': [(0, '2', 24)],
        },
      );
    });

    test('🚨a sheet with a column for each lays them in their order: ours, '
        'laid again, changes nothing', () {
      final ours = [
        column('A', [('1', 24)]),
        column('A', [('1', 1), ('2', 1)]),
      ];
      final laid = lay(ours, [blank, drawn], pictured: pictured);
      expect(laid, [same(blank), same(drawn)]);
    });

    test('one that came in with the sheet is still before one that was '
        'there', () {
      final laid = lay(
        [
          column('A', [('2', 24)]),
        ],
        [drawn, blank],
        brought: {const LayerId('blank')},
        pictured: pictured,
      );
      expect(shown(laid), {
        'drawn': [(0, '1', 1), (1, '2', 1)],
        'blank': [(0, '2', 24)],
      });
    });
  });

  test('🎯a cel finds its drawing by the number it spells: a sheet\'s 1 is '
      'the row\'s 0001, and a sheet\'s 0002 the row\'s 2', () {
    // 🗣️F-741 (유저 2026-12-21): 「셀 이름이 A0001 일 경우도 프레임이름 1로서
    // 인식하고 그거대로 배치되는지」 — a row drawn before, its frames named as
    // their files were, against a sheet that writes the number alone; and
    // a sheet that pads it, against frames named alone.
    final laid = lay([
      column('A', [('1', 12), ('0002', 12)]),
    ], [
      row('A', [('0001', 12)], more: ['2']),
    ]).single;
    expect(
      [for (final frame in laid.frames) (frame.id.value, frame.name)],
      [('A0001', '0001'), ('A2', '2')],
      reason: 'no cel is made for a number the row already draws',
    );
    expect(held(laid), [(0, '0001', 12), (12, '2', 12)]);
  });

  test('🎯a cel that wears its column\'s name is the row\'s frame of its '
      'number, one made for it is called by the number — and a cel that wears '
      'another\'s is neither', () {
    // 🗣️F-741 — Clip Studio's own XDTS of cels called A0001 (2026-12-22):
    // every one was made anew and empty beside the picture it is of.
    final laid = lay([
      column('A', [('A0001', 6), ('A0002', 6), ('A0009', 6), ('B0001', 6)]),
    ], [
      row('A', [('1', 6)], more: ['A2']),
    ]).single;
    expect(
      [for (final frame in laid.frames) (frame.id.value, frame.name)],
      [('A1', '1'), ('AA2', 'A2'), ('cel1', '9'), ('cel2', 'B1')],
    );
    expect(held(laid), [(0, '1', 6), (6, 'A2', 6), (12, '9', 6), (18, 'B1', 6)]);
  });

  // 🐛검증 2026-12-22: on a column a, 6a was laid as 6 a second time.
  test('🚨a cel between two others is its own, on a column called by the '
      'letter it wears too', () {
    for (final (name, letter) in [('a', 'a'), ('A', 'A'), ('b', 'a')]) {
      final said = [('5', 4), ('6', 4), ('6$letter', 4), ('7', 4), ('7$letter', 8)];
      for (final there in [
        const <Layer>[],
        [
          row(name, [('5', 24)], more: ['6', '7']),
        ],
      ]) {
        final laid = lay([column(name, said)], there).single;
        expect(
          [for (final (_, number, length) in held(laid)) (number, length)],
          said,
          reason: '$name over $there',
        );
      }
    }
  });

  test('a cel is the frame spelled as it is before the one of its number, '
      'and the first of those where none is', () {
    final laid = lay([
      column('A', [('A0001', 6), (' 0001 ', 6), ('1', 6), ('01', 6)]),
    ], [
      row('A', [('1', 24)], more: ['0001', 'A0001']),
    ]).single;
    expect(laid.frames, hasLength(3));
    expect(
      held(laid),
      [(0, 'A0001', 6), (6, '0001', 6), (12, '1', 6), (18, '1', 6)],
    );
  });

  test('🚨a drawing the sheet does not place stays in the bank, and a number '
      'with no drawing is its name alone', () {
    final laid = lay([
      column('A', [('1', 12), ('9', 12)]),
    ], [
      row('A', [('1', 12), ('2', 12)]),
    ]).single;
    expect(
      [for (final frame in laid.frames) (frame.id.value, frame.name)],
      [('A1', '1'), ('A2', '2'), ('cel1', '9')],
    );
  });

  test('🎯a column no row has is a new row, at its place in the sheet — an '
      'empty one none', () {
    final laid = lay([
      column('C', [('1', 24)]),
      column('A', [('1', 24)]),
      column('D', []),
      column('E', [('1', 24)]),
      column('F', [('1', 24)]),
    ], [
      row('A', [('1', 24)]),
      row('Z', [('1', 24)]),
    ]);
    expect(names(laid), ['C', 'A', 'E', 'F', 'Z']);
    expect(laid.first.mark.process, LayerProcess.key);
    expect(held(laid.first), [(0, '1', 24)]);
  });

  test('a row switched off is still the row of its name, and a row off the '
      'sheet is not asked about', () {
    final laid = lay([
      column('A', [('2', 24)]),
    ], [
      row('A', [('1', 24)], shown: false),
      row('B', [('1', 24)], shown: false),
    ]);
    expect(names(laid), ['A', 'B']);
    expect(held(laid.first), [(0, '2', 24)]);
  });

  test('the rows a sheet does not name are the ones the cut\'s own sheet '
      'prints in its block', () {
    final layers = <Layer>[
      row('A', [('1', 24)]),
      row('Z', [('1', 24)]),
      row('OFF', [('1', 24)], shown: false),
      row('T', [('1', 24)], process: LayerProcess.inbetween),
    ];
    final on = rowsOn(layers);
    final columns = [
      column('A', [('1', 24)]),
    ];
    expect(
      rowsNotNamed(columns, block: DigitalSheetBlock.action, on: on),
      [const LayerId('row-Z')],
    );
    expect(
      rowsNotNamed(columns, block: DigitalSheetBlock.cell, on: on),
      [const LayerId('cell-T')],
    );
  });

  test('the two blocks keep to their own rows', () {
    final layers = [
      row('A', [('1', 24)]),
      row('A', [('1', 24)], process: LayerProcess.inbetween),
    ];
    final laid = lay(
      [
        column('A', [('5', 24)]),
        column('B', [('1', 24)]),
      ],
      layers,
      block: DigitalSheetBlock.cell,
    );
    expect(laid[0], layers[0]);
    expect(held(laid[1]), [(0, '5', 24)]);
    expect(laid[2].mark.process, LayerProcess.inbetween);
  });

  // 🐛2026-12-22 (상담): an XDTS by another program says neither block, and was
  // laid on the 원화 rows alone: a cut whose one A is a 동화 row had a second A
  // made beside it, blank.
  group('a file that does not say which block it is', () {
    Layer cell(String name, List<(String, int)> held) =>
        row(name, held, process: LayerProcess.inbetween);

    /// What each row shows, by its id.
    Map<String, List<(int, String?, int)>> shown(List<Layer> laid) => {
      for (final layer in laid) layer.id.value: held(layer),
    };
    final columns = [
      column('A', [('2', 24)]),
    ];
    const was = [(0, '1', 24)];
    const said = [(0, '2', 24)];

    test('🎯goes to the one row of its name, whichever block that is of', () {
      for (final layer in [row('A', [('1', 24)]), cell('A', [('1', 24)])]) {
        expect(
          shown(lay(columns, [layer], block: null)),
          {layer.id.value: said},
        );
      }
    });

    test('a row made for it is a 원화 one, on a blank cut and beside rows of '
        'both it writes on', () {
      for (final there in [
        const <Layer>[],
        [row('A', [('1', 24)]), cell('B', [('1', 24)])],
      ]) {
        final laid = lay([
          ...columns,
          column('B', [('2', 24)]),
          column('C', [('2', 24)]),
        ], there, block: null);
        expect(names(laid), ['A', 'B', 'C'], reason: '$there');
        expect(laid.map(held), everyElement(said), reason: '$there');
        expect(laid.last.mark.process, LayerProcess.key, reason: '$there');
      }
    });

    test('and of one in each, to the 원화 one — but the one with a picture '
        'where the other is blank, and the one that came in with it', () {
      final both = [cell('A', [('1', 24)]), row('A', [('1', 24)])];
      for (final (brought, pictured, taken) in [
        (<String>{}, <String>{}, 'row-A'),
        (<String>{}, {'row-A', 'cell-A'}, 'row-A'),
        (<String>{}, {'cell-A'}, 'cell-A'),
        ({'cell-A'}, {'row-A', 'cell-A'}, 'cell-A'),
      ]) {
        expect(
          shown(
            lay(
              columns,
              both,
              block: null,
              brought: {for (final id in brought) LayerId(id)},
              pictured: {for (final id in pictured) LayerId(id)},
            ),
          ),
          {
            for (final id in ['cell-A', 'row-A']) id: id == taken ? said : was,
          },
          reason: 'brought $brought, pictured $pictured',
        );
      }
    });

    test('on a cut of 동화 rows it is of theirs: a new row is born one, a '
        'blank column blanks one, and the rows it does not name are theirs', () {
      final layers = [
        for (final name in ['A', 'B', 'Z']) cell(name, [('1', 24)]),
      ];
      final sheet = [
        ...columns,
        column('B', []),
        column('C', [('1', 24)]),
      ];
      final laid = lay(sheet, layers, block: null);
      expect(names(laid), ['A', 'B', 'C', 'Z']);
      expect(laid[2].mark.process, LayerProcess.inbetween);
      expect(held(laid[0]), said);
      expect(held(laid[1]), isEmpty);
      expect(held(laid[3]), was);
      expect(
        rowsNotNamed(sheet, block: null, on: rowsOn(layers)),
        [const LayerId('cell-Z')],
      );
    });

    // F-730: a sheet prints its seven columns whatever the cut has.
    test('🚨one that writes on a 원화 row is of theirs: its blank B is no word '
        'of the 동화 B', () {
      final layers = [
        row('A', [('1', 24)]),
        row('Y', [('1', 24)]),
        cell('B', [('1', 24)]),
        cell('Z', [('1', 24)]),
      ];
      final sheet = [
        ...columns,
        column('B', []),
        column('C', [('1', 24)]),
      ];
      final laid = lay(sheet, layers, block: null);
      expect(shown(laid), {
        'row-A': said,
        'made1': [(0, '1', 24)],
        'row-Y': was,
        'cell-B': was,
        'cell-Z': was,
      });
      expect(
        laid.firstWhere((layer) => layer.name == 'C').mark.process,
        LayerProcess.key,
      );
      expect(
        rowsNotNamed(sheet, block: null, on: rowsOn(layers)),
        [const LayerId('row-Y')],
      );
    });
  });

  test('a file that says its block keeps to it, a lone row of the other\'s or '
      'not', () {
    for (final (block, process) in [
      (DigitalSheetBlock.action, LayerProcess.inbetween),
      (DigitalSheetBlock.cell, LayerProcess.key),
    ]) {
      final other = row('A', [('1', 24)], process: process);
      final laid = lay([
        column('A', [('2', 24)]),
      ], [other], block: block);
      expect(laid, hasLength(2));
      expect(laid, contains(same(other)));
    }
  });

  // 🐛2026-12-22 (상담): the block kept the hold it wore, and the hold filled
  // the frames the sheet had left empty.
  test('🚨a frame the sheet leaves empty is empty, whatever held or repeated '
      'over it', () {
    const plain = TimelineExposure.drawing(
      FrameId('A1'),
      length: 6,
      memo: ExposureMemo(note: 'careful'),
    );
    for (final side in TimelineRunEdgeSide.values) {
      for (final mode in TimelineRunEdgeMode.values) {
        final block = plain.withEdgeMark(side, TimelineRunEdgeMark(mode: mode));
        final ran = rederiveRunBehaviors(
          row('A', [('1', 6)]).copyWith(timeline: {8: block}),
          drawnFrameCount: 24,
        );
        expect(
          ran.timeline.values.where((block) => block.ghost),
          isNotEmpty,
          reason: 'fixture: $side $mode fills the frames beside it',
        );
        final laid = lay([
          (
            name: 'A',
            cels: [
              (
                start: 8,
                length: 6,
                number: '1',
                headMark: null,
                marks: const {},
              ),
            ],
          ),
        ], [ran]).single;
        expect(
          laid.timeline,
          {8: plain},
          reason: '$side $mode',
        );
      }
    }
  });

  test('a ring the sheet draws is put on the cel; one it does not draw is left', () {
    final ringed = row('A', [('1', 24)]);
    final cel = ringed.frames.single.copyWith(headMark: InbetweenMark.two);
    final layers = [
      ringed.copyWith(frames: [cel]),
    ];
    expect(lay([column('A', [('1', 12)])], layers).single.frames, [cel]);
    final drawn = lay([
      (
        name: 'A',
        cels: [
          (
            start: 0,
            length: 24,
            number: '1',
            headMark: InbetweenMark.one,
            marks: const {},
          ),
        ],
      ),
    ], layers);
    expect(drawn.single.frames.single.headMark, InbetweenMark.one);
  });

  test('🎯what a row writes, laid on it again, changes nothing: its hold, its '
      'notes, its nameless drawing', () {
    final plain = row('A', [('1', 6), ('2', 6)]);
    final held = rederiveRunBehaviors(
      plain.copyWith(
        frames: [
          plain.frames.first,
          plain.frames.last.copyWith(name: null),
        ],
        timeline: {
          0: plain.timeline[0]!.copyWith(
            memo: () => const ExposureMemo(note: 'careful'),
            breakdownMarks: {2: InbetweenMark.two},
          ),
          10: plain.timeline[6]!.copyWith(
            endEdge: const TimelineRunEdgeMark(
              mode: TimelineRunEdgeMode.hold,
            ),
          ),
        },
      ),
      drawnFrameCount: 24,
    );
    final written = celsOnSheetOf(
      held,
      duration: 24,
      playbackFrameCount: 24,
      unnamedMark: InbetweenMark.one,
    );
    expect(written.last.length, 14, reason: 'fixture: the hold is on the sheet');
    expect(lay([(name: 'A', cels: written)], [held]).single, same(held));
    expect(
      lay([
        (
          name: 'A',
          cels: [
            for (final (:start, :length, :number, :headMark, :marks) in written)
              (
                start: start,
                length: length,
                number: number == null ? null : 'A000$number',
                headMark: headMark,
                marks: marks,
              ),
          ],
        ),
      ], [held]).single,
      same(held),
      reason: 'the same cels, however the sheet spells their numbers',
    );
  });

  test('a block the sheet leaves as it was keeps its note beside one that moved', () {
    final plain = row('A', [('1', 6), ('2', 6)]);
    final noted = plain.copyWith(
      timeline: {
        ...plain.timeline,
        0: plain.timeline[0]!.copyWith(
          memo: () => const ExposureMemo(note: 'careful'),
        ),
      },
    );
    final laid = lay([
      column('A', [('1', 6), ('2', 18)]),
    ], [noted]).single;
    expect(laid.timeline[0]!.memo?.note, 'careful');
    expect(laid.timeline[6]!.length, 18);
  });
}
