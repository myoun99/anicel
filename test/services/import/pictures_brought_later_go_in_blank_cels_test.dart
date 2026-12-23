import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/import/blank_cels.dart';
import 'package:flutter_test/flutter_test.dart';

/// THE BLANK CELS A TIMESHEET LEFT ARE DRAWN BY THE PICTURES BROUGHT LATER
/// (🗣️유저 2026-12-22, a-digital-sheet-is-checked-from-every-side-Q2: 「빈
/// 셀에 채운다」) — which row's, and which cel each picture is of.
void main() {
  const genga = LayerMark(process: LayerProcess.key);
  const douga = LayerMark(process: LayerProcess.inbetween);
  const layout = LayerMark(process: LayerProcess.layout);

  /// A row with a cel for each of [cels], [shown] of them on its timeline.
  Layer row(
    String id,
    List<String> cels, {
    String name = 'A',
    LayerMark mark = genga,
    List<String>? shown,
  }) => Layer(
    id: LayerId(id),
    name: name,
    mark: mark,
    frames: [
      for (final cel in cels)
        Frame(id: FrameId('$id-$cel'), duration: 1, name: cel),
    ],
    timeline: {
      for (final (at, cel) in (shown ?? cels).indexed)
        at: TimelineExposure.drawing(FrameId('$id-$cel'), length: 1),
    },
  );

  test('🎯a picture is the cel\'s of its number, however the row spells it — '
      'and none\'s where the row has none', () {
    List<Object?> drawn(List<String> cels, List<String> pictures) => [
      for (final cel in celsDrawnBy(pictures, row: row('r', cels))) cel?.value,
    ];
    expect(drawn(['1', '2', '3a'], ['3a', '1', '4']), ['r-3a', 'r-1', null]);
    expect(drawn(['A0001', '0002', '３'], ['1', '2', '3']), [
      'r-A0001',
      'r-0002',
      'r-３',
    ]);
    expect(drawn(['1', 'A1'], ['1']), ['r-1'], reason: 'the first of two');
  });

  group('the row they go in', () {
    String? filled(
      List<Layer> rows, {
      List<String> pictures = const ['1', '2', '3'],
      LayerMark said = LayerMark.none,
      Set<String> pictured = const {},
    }) => rowOfTheBlankCelsOf(
      (row: 'A', frames: pictures),
      said: said,
      rows: rows,
      holdsAPicture: (row, cel) => pictured.contains(cel.value),
    )?.id.value;

    test('🎯is the one of their name, in either case — with a cel standing for '
        'one of them at least', () {
      expect(filled([row('b', ['1'], name: 'B'), row('a', ['1'])]), 'a');
      expect(filled([row('small', ['1', '2'], name: 'a')]), 'small');
      expect(filled([row('b', ['1'], name: 'B')]), isNull);
      expect(filled([row('a', ['7'])]), isNull);
      expect(
        filled([row('a', ['1', '2'], shown: [])]),
        isNull,
        reason: 'cels on no frame: the pictures would be seen nowhere',
      );
    });

    test('🚨none where a cel of theirs is drawn: not that row, nor another of '
        'the name beside it', () {
      final one = [row('a', ['1', '2'])];
      expect(filled(one, pictured: {'a-2'}), isNull);
      expect(
        filled([row('a', ['1', '2', '9'])], pictured: {'a-9'}),
        'a',
        reason: 'another cel of the row is no matter',
      );
      expect(
        filled(
          [...one, row('t', ['1', '2'], mark: douga)],
          pictured: {'a-1'},
        ),
        isNull,
      );
      expect(
        filled(one, pictures: ['1', '1']),
        isNull,
        reason: 'two pictures of one cel: one would be over the other',
      );
    });

    test('🎯of a 원화 and a 동화 the one their names say; where they say none '
        'the one with more of their cels, and alike the 원화', () {
      final both = [
        row('t', ['1', '2', '3'], mark: douga),
        row('g', ['1', '3']),
      ];
      expect(filled(both, said: layout), 'g', reason: 'LO is the 원화\'s block');
      expect(filled(both, said: douga), 't');
      expect(filled(both), 't');
      expect(filled(both, pictures: ['1', '3']), 'g');
      expect(
        filled(both, said: layout, pictured: {'t-1'}),
        'g',
        reason: 'what the other block has drawn says nothing of theirs',
      );
    });

    test('a correction\'s pictures go in the row that is one, and no others '
        'there', () {
      const sakkan = LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      );
      final both = [row('a', ['1']), row('s', ['1'], mark: sakkan)];
      expect(filled(both, said: sakkan), 's');
      expect(filled(both), 'a');
      expect(filled([both.last]), isNull);
    });
  });

  test('🎯whether a file comes in to fill them is asked once of each, however '
      'many rows ask who does — and one that does not is told whether it '
      'would', () {
    final a = row('a', ['1', '2', '3']);
    final b = row('b', ['1'], name: 'B');
    final asked = <String>[];
    final wanted = BlankCelsWanted<String>({
      for (final (file, layer, said, frames) in [
        ('lo', a, layout, ['1']),
        ('key 1', a, genga, ['1']),
        ('key 1 again', a, genga, ['1']),
        ('key 2', a, genga, ['2']),
        ('sent away', a, genga, ['2', '3']),
        ('b', b, layout, ['1']),
      ])
        file: (row: layer, pictures: (frames: frames, said: said)),
    }, comesToFill: (file) {
      asked.add(file);
      return file != 'sent away';
    });
    for (var time = 0; time < 5; time += 1) {
      expect(
        {
          for (final file in [
            'lo',
            'key 1',
            'key 1 again',
            'key 2',
            'sent away',
            'b',
            'no pictures of a row',
          ])
            file: switch (wanted.spotOf(file)) {
              final spot? => (spot.layerId.value, spot.said),
              null => null,
            },
        },
        {
          'lo': null,
          'key 1': ('a', genga),
          'key 1 again': null,
          'key 2': ('a', genga),
          'sent away': null,
          'b': ('b', layout),
          'no pictures of a row': null,
        },
      );
    }
    expect(asked, [
      'lo',
      'key 1',
      'key 1 again',
      'key 2',
      'sent away',
      'b',
    ]);
    expect(wanted.spotOf('b'), same(wanted.spotOf('b')));
    // It would, were the other not to come in.
    expect(
      BlankCelsWanted<String>({
        for (final file in ['key 2', 'sent away'])
          file: (row: a, pictures: (frames: ['2'], said: genga)),
      }, comesToFill: (_) => false).spotOf('sent away')?.layerId.value,
      'a',
    );
  });

  group('🎯the pieces a run is cut in by its sizes, with their sheet', () {
    Map<String, String?> bringers(
      Map<String, List<String>> pieces, {
      Set<String> out = const {},
      Set<String> apart = const {},
    }) {
      final asked = <String>[];
      final row = PiecesOfARow<String>(
        pieces,
        comesIn: (piece) {
          asked.add(piece);
          return !out.contains(piece);
        },
        joins: (piece) => !apart.contains(piece),
      );
      final said = {
        for (var time = 0; time < 3; time += 1)
          for (final piece in pieces.keys) piece: row.bringerOf(piece),
      };
      expect(asked, pieces.keys, reason: 'each asked once, whoever asks');
      return said;
    }

    const pieces = {
      'a': ['1', '2'],
      'b': ['3'],
      'c': ['4', '5'],
    };

    test('are the first\'s row', () {
      expect(bringers(pieces), {'a': null, 'b': 'a', 'c': 'a'});
    });

    test('are the next\'s where the first stays out — which is told whose it '
        'would be', () {
      expect(bringers(pieces, out: {'a'}), {'a': null, 'b': null, 'c': 'b'});
      expect(bringers(pieces, out: {'b'}), {'a': null, 'b': 'a', 'c': 'a'});
      expect(
        bringers(pieces, out: {'a', 'b', 'c'}),
        {'a': null, 'b': null, 'c': null},
      );
    });

    test('but one said to be a layer of its own is told whose it would be, and '
        'brings the row where it is the first', () {
      expect(bringers(pieces, apart: {'b'}), {'a': null, 'b': 'a', 'c': 'a'});
      expect(bringers(pieces, apart: {'a'}), {'a': null, 'b': 'a', 'c': 'a'});
    });

    test('🚨and one of a cel that another before it has is a row of its own: '
        'the one would be over the other', () {
      expect(
        bringers({
          'a': ['1'],
          'again': ['1', '2'],
          'b': ['2'],
        }),
        {'a': null, 'again': null, 'b': 'a'},
      );
      expect(
        bringers(
          {
            'a': ['1'],
            'apart': ['2'],
            'b': ['2'],
          },
          apart: {'apart'},
        ),
        {'a': null, 'apart': 'a', 'b': 'a'},
        reason: 'one that is a layer of its own takes no cel of theirs',
      );
    });
  });

  // 상담 2026-12-22: the LO filled the 원화's cels.
  test('🎯of several that would fill a row, those of the stage its block is a '
      'sheet of do, else of its own, else the first listed\'s — each cel by '
      'the first of it', () {
    List<String> fill(
      List<(String, LayerMark, List<String>)> all, {
      LayerMark of = genga,
    }) => [
      ...fillersOf(row('r', ['1', '2', '3'], mark: of), {
        for (final (key, said, frames) in all) key: (frames: frames, said: said),
      }),
    ];
    expect(
      fill([
        ('lo', layout, ['1', '2']),
        ('key', genga, ['1', '2']),
      ]),
      ['key'],
    );
    const finish = LayerMark(process: LayerProcess.finish);
    const roughKey = LayerMark(process: LayerProcess.roughKey);
    expect(
      fill([
        ('lo', layout, ['1', '2']),
        ('key', genga, ['1', '2']),
      ], of: layout),
      ['key'],
      reason: 'the A a new cut has is an LO',
    );
    expect(
      fill([
        ('finished', finish, ['1']),
        ('inbetween', douga, ['1']),
      ], of: finish),
      ['inbetween'],
    );
    expect(
      fill([
        ('rough', roughKey, ['1']),
        ('lo', layout, ['1']),
      ], of: layout),
      ['lo'],
      reason: 'none of the block\'s own: the row\'s',
    );
    expect(
      fill([
        ('rough', roughKey, ['1']),
        ('lo', layout, ['1']),
      ]),
      ['rough'],
      reason: 'nor of the row\'s: the first listed',
    );
    expect(
      fill([
        ('lo', layout, ['3']),
        ('key', genga, ['1', '2']),
      ]),
      ['key'],
      reason: 'a row holds one stage, whatever cels are left',
    );
    expect(
      fill([
        ('lo', layout, ['1']),
        ('none', LayerMark.none, ['2']),
        ('another lo', layout, ['3']),
      ]),
      ['lo', 'another lo'],
    );
    expect(
      fill([
        ('a1', LayerMark.none, ['1']),
        ('a2', LayerMark.none, ['2']),
        ('a2 again', LayerMark.none, ['2', '3']),
      ]),
      ['a1', 'a2'],
    );
  });
}
