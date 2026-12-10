import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_counts.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';

/// The cut envelope's 担当 rows: one per cel name, each stage's drawings in
/// its own column — 原画 the sheet's ACTION block, 動画 and 仕上げ its CELL
/// block, by the rows' colour labels (F-498).
Layer _layer(
  String name, {
  String? id,
  LayerKind kind = LayerKind.animation,
  LayerMark mark = LayerMark.none,
  bool onTimesheet = true,
  int frames = 0,
  Map<int, TimelineExposure>? timeline,
  String? attachedTo,
}) {
  final rowId = id ?? name;
  return Layer(
    id: LayerId(rowId),
    name: name,
    kind: kind,
    mark: mark,
    onTimesheet: onTimesheet,
    attachedToLayerId: attachedTo == null ? null : LayerId(attachedTo),
    frames: [
      for (var index = 1; index <= frames; index += 1)
        Frame(
          id: FrameId('$rowId$index'),
          duration: 1,
          name: '$index',
        ),
    ],
    timeline: timeline ?? const {},
  );
}

Cut _cut(List<Layer> layers) => Cut(
  id: const CutId('cut-1'),
  name: '20',
  layers: layers,
  duration: 48,
  canvasSize: const CanvasSize(width: 1280, height: 720),
);

const _inbetween = LayerMark(process: LayerProcess.inbetween);
const _finish = LayerMark(process: LayerProcess.finish);
const _art = LayerMark(process: LayerProcess.art);

/// The first [count] pictures of the row [rowId] names ([_layer]'s frame
/// ids), each shown once, in order.
Map<int, TimelineExposure> _shown(String rowId, int count) => {
  for (var index = 1; index <= count; index += 1)
    index - 1: TimelineExposure.drawing(FrameId('$rowId$index'), length: 1),
};

void main() {
  test('rows are the timesheet\'s cel rows, in stack order', () {
    final rows = cutEnvelopeCelCounts(
      _cut([
        _layer('A', frames: 3),
        _layer('B', frames: 2),
      ]),
    );

    expect(rows.map((row) => row.name), ['A', 'B']);
    expect(rows.map((row) => row.genga), [3, 2]);
  });

  test('🗣️H103: a book is not a cel — a row labelled 美術, image row or '
      'animation row, marked between the columns or written in one', () {
    // 유저 2026-11-30 (Q4): 「셀로서 숫자를 세는것도 아니고」. BG/BOOK are
    // not cels (user, 2026-08-06) — by their label now, not their kind.
    final timed = _layer(
      'BOOK',
      mark: _art,
      frames: 2,
      timeline: _shown('BOOK', 2),
    );
    final rows = cutEnvelopeCelCounts(
      _cut([
        _layer('A', frames: 3),
        _layer(
          'BG',
          kind: LayerKind.image,
          mark: _art,
          frames: 1,
          timeline: _shown('BG', 1),
        ),
        _layer('HOLD', mark: _art, frames: 1, timeline: _shown('HOLD', 1)),
        timed,
      ]),
    );

    expect(layerTakesSheetCelColumn(timed), isTrue, reason: 'its timing');
    expect(
      layerMarksSheetBook(timed),
      isFalse,
      reason: 'a book written in a column is not marked between them too',
    );
    expect(rows.map((row) => row.name), ['A']);
  });

  test('🗣️H103-Q3: an image row that is not labelled 美術 is a cel as an '
      'animation row is — one drawing, the picture its lane shows', () {
    // 유저 2026-11-30: 「애니메이션레이어이랑 동일 규칙 적용. 즉 셀로서 등장」.
    // ↩️F-578: an image row was the book, and no cel.
    final rows = cutEnvelopeCelCounts(
      _cut([
        _layer('A', frames: 3),
        // Its bank holds a 겸용 cut's picture of the row too (F-98).
        _layer(
          'STILL',
          kind: LayerKind.image,
          frames: 2,
          timeline: _shown('STILL', 1),
        ),
        _layer('EMPTY', kind: LayerKind.image, frames: 1),
        _layer(
          'PAINT',
          kind: LayerKind.image,
          mark: _finish,
          frames: 1,
          timeline: _shown('PAINT', 1),
        ),
      ]),
    );

    expect(
      [for (final row in rows) (row.name, row.genga, row.douga, row.shiage)],
      [
        ('A', 3, null, null),
        ('STILL', 1, null, null),
        ('EMPTY', 0, null, null),
        ('PAINT', null, null, 1),
      ],
    );
  });

  test('a row kept OFF the timesheet is off the envelope too', () {
    final rows = cutEnvelopeCelCounts(
      _cut([
        _layer('A', frames: 3),
        _layer('memo', frames: 5, onTimesheet: false),
      ]),
    );

    expect(rows.map((row) => row.name), ['A']);
  });

  group('🗣️F-498: each stage counts only its own rows', () {
    test('a cel\'s 原画 and 動画 rows are one envelope row', () {
      final rows = cutEnvelopeCelCounts(
        _cut([
          _layer('A', id: 'A-key', frames: 3),
          _layer('B', frames: 2),
          _layer('A', id: 'A-douga', mark: _inbetween, frames: 7),
        ]),
      );

      expect(rows.map((row) => row.name), ['A', 'B']);
      expect(
        rows.first.genga,
        3,
        reason: 'the 動画 row is the CELL block\'s, not 原画',
      );
      expect(rows.first.douga, 7);
      expect(
        rows.last.douga,
        isNull,
        reason: 'B has no 動画 row yet — none, not 0 (F-674)',
      );
    });

    test('a 動画 label counts as 動画 whatever its revise', () {
      final rows = cutEnvelopeCelCounts(
        _cut([
          _layer(
            'A',
            mark: const LayerMark(
              process: LayerProcess.inbetween,
              revise: LayerRevise.inbetweenCheck,
            ),
            frames: 4,
          ),
        ]),
      );

      expect(rows.single.genga, isNull);
      expect(rows.single.douga, 4);
    });

    test('a 仕上げ row counts under 仕上げ alone', () {
      final rows = cutEnvelopeCelCounts(
        _cut([
          _layer('A', id: 'A-key', frames: 3),
          _layer('A', id: 'A-finish', mark: _finish, frames: 5),
        ]),
      );

      expect(rows.single.genga, 3);
      expect(rows.single.douga, isNull);
      expect(rows.single.shiage, 5);
    });

    test('in-between dots are not drawings — no column counts them', () {
      final rows = cutEnvelopeCelCounts(
        _cut([
          _layer(
            'A',
            frames: 2,
            timeline: {
              0: const TimelineExposure.drawing(
                FrameId('A1'),
                length: 6,
                breakdownMarks: {2: InbetweenMark.two, 4: InbetweenMark.two},
              ),
            },
          ),
        ]),
      );

      expect(rows.single.genga, 2);
      expect(rows.single.douga, isNull, reason: '動画 is no longer estimated');
    });

    test('🗣️F-578 · H103: a row counts where the sheet prints it — 原画 for '
        'LO, ラフ原, 原画 and no label, 動画 and 仕上げ for theirs, nowhere '
        'for the conte\'s, the paper\'s and 美術 — an image row as an '
        'animation row', () {
      // 유저 2026-11-10: 「레이아웃,러프원,원화 이외 공정이면 북쪽에 안넣음.
      // 이건 애니메이션레이어도 마찬가지임」 · Q5 「라벨없음도 액션란 취급 …
      // 컷봉투의 원화 갯수 샌다던가 그런거도 다 법 통일」 · 2026-11-30
      // (H103): 「이미지레이어 … 애니메이션레이어이랑 동일 규칙 적용」.
      const counted = <LayerProcess?, (int?, int?, int?)?>{
        null: (1, null, null),
        LayerProcess.layout: (1, null, null),
        LayerProcess.roughKey: (1, null, null),
        LayerProcess.key: (1, null, null),
        LayerProcess.inbetween: (null, 1, null),
        LayerProcess.finish: (null, null, 1),
        LayerProcess.conte: null,
        LayerProcess.paper: null,
        LayerProcess.art: null,
      };
      expect(counted.keys, containsAll(LayerProcess.values));
      for (final kind in const [LayerKind.animation, LayerKind.image]) {
        for (final process in [null, ...LayerProcess.values]) {
          final layer = _layer(
            'A',
            kind: kind,
            mark: process == null ? LayerMark.none : labelsOf(process).first,
            frames: 1,
            timeline: _shown('A', 1),
          );
          final rows = cutEnvelopeCelCounts(_cut([layer]));
          final reason = '$kind $process';

          expect(
            [for (final row in rows) (row.genga, row.douga, row.shiage)],
            [?counted[process]],
            reason: reason,
          );
          expect(celStageOf(layer) != null, counted[process] != null);
          expect(
            layerTakesSheetCelColumn(layer),
            counted[process] != null,
            reason: '$reason: the envelope and the sheet read one law',
          );
          expect(
            layerTakesSheetCelColumn(layer) && !layerTakesTheCelBlock(layer),
            counted[process]?.$1 == 1,
            reason: '$reason: 原画 is the ACTION block',
          );
          expect(
            layerMarksSheetBook(layer),
            process == LayerProcess.art,
            reason: '$reason: one picture of 美術 is the book',
          );
        }
      }
    });
  });

  test('the 計 row adds every cel up, stage by stage', () {
    final rows = cutEnvelopeCelCounts(
      _cut([
        _layer('A', frames: 3),
        _layer('B', frames: 2),
        _layer('A', id: 'A-douga', mark: _inbetween, frames: 6),
        _layer('B', id: 'B-finish', mark: _finish, frames: 4),
      ]),
    );

    final total = cutEnvelopeCelTotal(rows);

    expect(total.name, '計');
    expect(total.genga, 5);
    expect(total.douga, 6);
    expect(total.shiage, 4);
  });

  test('🚨an attach row is not a 担当 row — it rides its base, and the '
      'envelope must not bill its drawings a second time', () {
    final rows = cutEnvelopeCelCounts(
      _cut([
        _layer('A', frames: 3),
        _layer('A색', frames: 3, attachedTo: 'A'),
        _layer('B', frames: 2),
      ]),
    );

    expect(
      rows.map((row) => row.name),
      ['A', 'B'],
      reason: 'the sheet prints no attach columns — the envelope asks the '
          'one gate and nothing else',
    );
    expect(cutEnvelopeCelTotal(rows).genga, 5);
  });

  test('a cut with no cels totals to nothing rather than throwing', () {
    final rows = cutEnvelopeCelCounts(_cut(const []));

    expect(rows, isEmpty);
    expect(cutEnvelopeCelTotal(rows).genga, isNull);
  });

  test('🗣️F-674: a stage counts only where the cel has a row in it — a '
      'row with no drawings yet is 0, no row is none', () {
    // 유저 2026-12-09: 「동화란이나 트레스/페인트란, 액션란에 셀 생기면
    // 거기도 숫자 0으로 채워지는데 안채워지도록. 해당 공정의 셀이
    // 존재해야만 채워지도록」.
    final rows = cutEnvelopeCelCounts(
      _cut([
        _layer('A', id: 'A-key', frames: 3),
        _layer('A', id: 'A-douga', mark: _inbetween),
        _layer('B', frames: 2),
      ]),
    );

    expect(
      [for (final row in rows) (row.name, row.genga, row.douga, row.shiage)],
      [('A', 3, 0, null), ('B', 2, null, null)],
    );
    final total = cutEnvelopeCelTotal(rows);
    expect((total.genga, total.douga, total.shiage), (5, 0, null));
  });
}
