import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_number_letters.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/run_edge_fixtures.dart';

/// 🗣️F-735 (유저 2026-12-20): what a cel number writes — 「마지막장이면 …
/// A25end」, the sheet's 止め 「타임시트에서 적는거랑 동일하게」 by the
/// sheet's own law, and the head ring 「이름에 동그라미나 삼각형 … 인식해서
/// 텍스트 표기하도록」.
void main() {
  Layer row(
    Map<int, TimelineExposure> timeline, {
    Map<String, InbetweenMark> marks = const {},
  }) => Layer(
    id: const LayerId('a'),
    name: 'A',
    frames: [
      for (final name in ['1', '2', '3'])
        Frame(
          id: FrameId('c$name'),
          name: name,
          duration: 1,
          headMark: marks[name],
        ),
    ],
    timeline: timeline,
  );

  TimelineExposure cel(String name, {int length = 2}) =>
      TimelineExposure.drawing(FrameId('c$name'), length: length);

  CelNumberWriting writingOf(Layer layer, String name) => celNumberWriting(
    row: layer,
    drawing: layer.frameById(FrameId('c$name')),
  );

  /// Whether the notation sheet prints its hold word in [layer]'s column.
  bool sheetHolds(Layer layer) => TimesheetDocument.fromCut(
    cut: Cut(
      id: const CutId('cut'),
      name: 'Cut',
      layers: [layer],
      duration: 12,
      canvasSize: const CanvasSize(width: 8, height: 6),
    ),
    projectName: 'Project',
    fps: 24,
    dataSheet: false,
  ).columns.first.cells.any((cell) => cell.kind == TimesheetCellKind.holdStart);

  group('the last of a row\'s cels writes end after its number', () {
    test('the cel shown last for the first time — A3end, the others bare', () {
      final layer = row({0: cel('1'), 2: cel('2'), 4: cel('3')});
      expect([for (final name in ['1', '2', '3']) writingOf(layer, name).text], [
        'A1',
        'A2',
        'A3end',
      ]);
    });

    test('a cel shown again brings no new sheet: 1 2 1 ends on 2', () {
      final layer = row({0: cel('1'), 2: cel('2'), 4: cel('1')});
      expect(writingOf(layer, '2').text, 'A2end');
      expect(writingOf(layer, '1').text, 'A1');
    });

    test('nor does a repeat run on after the last block', () {
      final layer = rederiveRunBehaviors(
        row({
          0: cel('1'),
          2: const TimelineExposure.drawing(
            FrameId('c2'),
            length: 2,
            endEdge: repeatMark,
          ),
        }),
        drawnFrameCount: 12,
      );
      expect(
        layer.timeline.values.where((exposure) => exposure.ghost),
        isNotEmpty,
        reason: '⛔premise: repeats run on',
      );
      expect(writingOf(layer, '2').text, 'A2end');
      expect(writingOf(layer, '1').text, 'A1');
    });

    test('nor does a repeat that leads in: the cel it begins with is still '
        'the last', () {
      final layer = rederiveRunBehaviors(
        row({
          2: const TimelineExposure.drawing(
            FrameId('c1'),
            length: 2,
            startEdge: repeatMark,
          ),
          4: cel('2'),
        }),
        drawnFrameCount: 12,
      );
      expect(
        layer.timeline[0]?.frameId,
        const FrameId('c2'),
        reason: '⛔premise: the lead-in shows the last cel first',
      );
      expect(writingOf(layer, '2').text, 'A2end');
      expect(writingOf(layer, '1').text, 'A1');
    });

    test('a frame drawn where nothing is exposed writes no end', () {
      final layer = row({0: cel('1')});
      expect(
        celNumberWriting(row: layer, drawing: null).text,
        isNot(contains('end')),
      );
    });
  });

  group('a row the sheet writes 止め on writes the sheet\'s hold word after '
      'its cel, by the sheet\'s law', () {
    final lanes = {
      'one cel the cut long, with no hold': row({0: cel('1', length: 12)}),
      'one cel held on to the end by its hold': rederiveRunBehaviors(
        row({
          0: const TimelineExposure.drawing(
            FrameId('c1'),
            length: 2,
            endEdge: holdMark,
          ),
        }),
        drawnFrameCount: 12,
      ),
      'one cel from the third frame': row({2: cel('1', length: 4)}),
      'one cel from the third frame, held on': rederiveRunBehaviors(
        row({
          2: const TimelineExposure.drawing(
            FrameId('c1'),
            length: 2,
            endEdge: holdMark,
          ),
        }),
        drawnFrameCount: 12,
      ),
      'two cels': row({0: cel('1'), 4: cel('2')}),
      'one cel twice': row({0: cel('1'), 6: cel('1')}),
    };
    for (final MapEntry(key: lane, value: layer) in lanes.entries) {
      test('$lane: the sheet and the cel number agree', () {
        final holds = sheetHolds(layer);
        expect(writingOf(layer, '1').holdIn != null, holds);
        expect(laneIsWrittenHeld(layer.timeline.entries), holds);
      });
    }

    test('⛔premise: the lanes hold both answers', () {
      expect(lanes.values.map(sheetHolds).toSet(), {true, false});
    });

    test('the held cel writes the hold word alone — no end, as the sheet '
        'writes 1止め (F-735-Q1)', () {
      final held = writingOf(
        lanes['one cel held on to the end by its hold']!,
        '1',
      );
      expect(held.text, 'A1');
      expect(held.holdIn, isNotNull);
      for (final lane in [
        'one cel from the third frame',
        'one cel the cut long, with no hold',
      ]) {
        final last = writingOf(lanes[lane]!, '1');
        expect((last.text, last.holdIn), ('A1end', null), reason: lane);
      }
    });

    test('in the notation picked now', () {
      addTearDown(
        () => AppLanguageSettings.settings.value = const AppLanguageSettings(),
      );
      final layer = lanes['one cel held on to the end by its hold']!;
      expect(writingOf(layer, '1').holdIn, AppLanguage.ja);
      AppLanguageSettings.settings.value = const AppLanguageSettings(
        notationLanguage: AppLanguage.ko,
      );
      expect(writingOf(layer, '1').holdIn, AppLanguage.ko);
      expect(celNumberReadsNow().$2, AppLanguage.ko);
    });
  });

  test('letters with another ring, or held in another notation, are other '
      'letters — a plate kept for one is not the other\'s', () {
    CelNumberLetters letters({CelNumberRing? ring, AppLanguage? holdIn}) =>
        CelNumberLetters(
          text: 'A1',
          color: 0xFF000000,
          center: CanvasPoint(x: 1, y: 2),
          scale: CanvasPoint(x: 1, y: 1),
          ring: ring,
          holdIn: holdIn,
        );
    const one = (mark: InbetweenMark.one, start: 1, end: 2);
    const two = (mark: InbetweenMark.two, start: 1, end: 2);
    expect(letters(ring: one), letters(ring: one));
    expect(letters(ring: one), isNot(letters(ring: two)));
    expect(letters(ring: one), isNot(letters()));
    expect(
      letters(holdIn: AppLanguage.ja),
      letters(holdIn: AppLanguage.ja),
    );
    expect(
      letters(holdIn: AppLanguage.ja),
      isNot(letters(holdIn: AppLanguage.ko)),
    );
    expect(letters(holdIn: AppLanguage.ja), isNot(letters()));
  });

  group('the number wears its head ring round it', () {
    test('mark 1 and mark 2 round the number, not the row\'s name nor '
        'the end', () {
      final layer = row(
        {0: cel('1'), 2: cel('2')},
        marks: {'1': InbetweenMark.one, '2': InbetweenMark.two},
      );
      expect(writingOf(layer, '1').ring, (
        mark: InbetweenMark.one,
        start: 1,
        end: 2,
      ));
      final last = writingOf(layer, '2');
      expect(last.text, 'A2end');
      expect(last.ring, (mark: InbetweenMark.two, start: 1, end: 2));
    });

    test('a number with no mark wears none', () {
      expect(writingOf(row({0: cel('1')}), '1').ring, isNull);
    });

    test('an unnamed drawing writes its mark, and wears no ring', () {
      final layer = Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [
          Frame(
            id: const FrameId('u'),
            duration: 1,
            headMark: InbetweenMark.two,
          ),
        ],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('u'), length: 2),
          4: TimelineExposure.drawing(FrameId('u'), length: 2),
        },
      );
      final writing = celNumberWriting(
        row: layer,
        drawing: layer.frameById(const FrameId('u')),
      );
      expect(writing.text, 'A${InbetweenMark.two.glyph}end');
      expect(writing.ring, isNull);
    });
  });
}
