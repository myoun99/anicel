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
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/unread_json.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/run_edge_fixtures.dart';

/// What a cel number writes: its row's name and its number, the head ring
/// (🗣️F-735, 유저 2026-12-20: 「이름에 동그라미나 삼각형 … 인식해서 텍스트
/// 표기하도록」) and, under the last of the row's numbers, its word
/// (🗣️F-781, 유저 2027-01-01: 「셀의 마지막 번호에 end를 붙이는거고 … 한장밖에
/// 없을때만 … 토메」). Over its 겸용 cuts:
/// the_last_number_is_the_linked_cuts_last_test.dart.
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
  )!;

  /// What [layer] writes under each of its numbers.
  List<CelNumberLastWord?> underIn(Layer layer, [String names = '123']) => [
    for (final name in names.split('')) writingOf(layer, name).under,
  ];

  const end = (holdIn: null);

  group('the last number of a row writes end under it —', () {
    test('the number, and not the cel the lane shows last: 3 1 2 ends on '
        '3', () {
      expect(underIn(row({0: cel('3'), 2: cel('1'), 4: cel('2')})), [
        null,
        null,
        end,
      ]);
    });

    test('a number no block shows is none of them', () {
      expect(underIn(row({0: cel('2'), 2: cel('1')}), '12'), [null, end]);
    });

    test('nor is one a run only repeats into', () {
      final layer = rederiveRunBehaviors(
        row({
          0: cel('2'),
          2: const TimelineExposure.drawing(
            FrameId('c1'),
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
      expect(underIn(layer, '12'), [null, end]);
    });

    test('one a row linked with it shows is', () {
      final layer = row({0: cel('2'), 2: cel('1')});
      expect(
        underIn(layer.copyWith(celsShownBeside: {const FrameId('c3')})),
        [null, null, end],
      );
    });

    test('and still is over a copy of the row made in the hand, before any '
        'write tells it again', () {
      final told = row({
        0: cel('1'),
        2: cel('2'),
      }).copyWith(celsShownBeside: {const FrameId('c3')});
      final held = told.copyWith(timeline: {0: cel('2'), 2: cel('1')});
      expect(underIn(held), [null, null, end]);
    });

    test('in the order the export writes its files: 2a before 3, 10 after '
        '9, and not by the order they were drawn in', () {
      Layer named(List<String> names) => Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [
          for (final name in names)
            Frame(id: FrameId('c$name'), name: name, duration: 1),
        ],
        timeline: {
          for (final (at, name) in names.indexed)
            at: TimelineExposure.drawing(FrameId('c$name'), length: 1),
        },
      );
      String lastOf(List<String> names) {
        final layer = named(names);
        return names.singleWhere(
          (name) => writingOf(layer, name).under != null,
        );
      }

      expect(lastOf(['3', '1', '2', '2a']), '3');
      expect(lastOf(['10', '9']), '10');
    });

    test('an unnamed drawing is no number, wherever it stands', () {
      final layer = Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [
          Frame(id: const FrameId('c1'), name: '1', duration: 1),
          Frame(id: const FrameId('c2'), name: '2', duration: 1),
          Frame(id: const FrameId('u'), duration: 1),
        ],
        timeline: {
          0: cel('1'),
          2: cel('2'),
          4: const TimelineExposure.drawing(FrameId('u'), length: 2),
        },
      );
      expect(underIn(layer, '12'), [null, end]);
    });
  });

  group('the only number there is writes the sheet\'s hold word alone '
      '(F-735-Q1) —', () {
    const held = (holdIn: AppLanguage.ja);
    test('wherever its cel stands and however it is held', () {
      for (final lane in [
        {0: cel('1', length: 12)},
        {2: cel('1', length: 4)},
        {0: cel('1'), 6: cel('1')},
      ]) {
        expect(underIn(row(lane), '1'), [held], reason: '$lane');
      }
    });

    test('but not where a linked row shows another', () {
      final layer = row({0: cel('1')});
      expect(
        underIn(layer.copyWith(celsShownBeside: {const FrameId('c2')}), '12'),
        [null, end],
      );
      expect(
        underIn(layer.copyWith(celsShownBeside: {const FrameId('c1')}), '1'),
        [held],
      );
    });

    test('in the notation picked now', () {
      addTearDown(
        () => AppLanguageSettings.settings.value = const AppLanguageSettings(),
      );
      final layer = row({0: cel('1')});
      AppLanguageSettings.settings.value = const AppLanguageSettings(
        notationLanguage: AppLanguage.ko,
      );
      expect(underIn(layer, '1'), [(holdIn: AppLanguage.ko)]);
      expect(celNumberReadsNow(), AppLanguage.ko);
    });
  });

  test('⛔the sheet goes by its own law still: its cut\'s one cel held from '
      'the first frame, whatever a linked row shows', () {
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
    ).columns.first.cells.any(
      (cell) => cell.kind == TimesheetCellKind.holdStart,
    );
    Layer heldFrom(int at) => rederiveRunBehaviors(
      row({
        at: const TimelineExposure.drawing(
          FrameId('c1'),
          length: 2,
          endEdge: holdMark,
        ),
      }),
      drawnFrameCount: 12,
    );
    expect(sheetHolds(heldFrom(0)), isTrue);
    expect(sheetHolds(heldFrom(2)), isFalse);
    expect(
      sheetHolds(heldFrom(0).copyWith(celsShownBeside: {const FrameId('c2')})),
      isTrue,
    );
  });

  test('letters with another ring, or another word under them, are other '
      'letters — a plate kept for one is not the other\'s', () {
    CelNumberLetters letters({
      CelNumberRing? ring,
      CelNumberLastWord? under,
    }) => CelNumberLetters(
      text: 'A1',
      color: 0xFF000000,
      center: CanvasPoint(x: 1, y: 2),
      scale: CanvasPoint(x: 1, y: 1),
      ring: ring,
      under: under,
    );
    const one = (mark: InbetweenMark.one, start: 1, end: 2);
    const two = (mark: InbetweenMark.two, start: 1, end: 2);
    const ja = (holdIn: AppLanguage.ja);
    const ko = (holdIn: AppLanguage.ko);
    expect(letters(ring: one), letters(ring: one));
    expect(letters(ring: one), isNot(letters(ring: two)));
    expect(letters(ring: one), isNot(letters()));
    expect(letters(under: ja), letters(under: ja));
    expect(letters(under: ja), isNot(letters(under: ko)));
    expect(letters(under: ja), isNot(letters(under: end)));
    expect(letters(under: end), isNot(letters()));
  });

  group('the number wears its head ring round it', () {
    test('mark 1 and mark 2 round the number, not the row\'s name', () {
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
      expect((last.text, last.under), ('A2', end));
      expect(last.ring, (mark: InbetweenMark.two, start: 1, end: 2));
    });

    test('a number with no mark wears none', () {
      expect(writingOf(row({0: cel('1')}), '1').ring, isNull);
    });
  });

  // 🗣️F-742 (유저 2026-12-22): 「셀번호 fx에 블록인데 이름없거나 다른마크거나
  // 해서 동화마크인 경우 화면에 안찍히게. 수동으로 동화마크 지정했더라도」.
  group('an in-between is written nowhere —', () {
    Layer unnamed({
      String? name,
      InbetweenMark? headMark,
      LayerKind kind = LayerKind.animation,
    }) => Layer(
      id: const LayerId('a'),
      name: 'A',
      kind: kind,
      unread: kind == LayerKind.unread
          ? UnreadJson(const {'kind': 'later'}, kind: 'later')
          : null,
      frames: [
        Frame(
          id: const FrameId('u'),
          name: name,
          duration: 1,
          headMark: headMark,
        ),
      ],
      timeline: const {
        0: TimelineExposure.drawing(FrameId('u'), length: 2),
        4: TimelineExposure.drawing(FrameId('u'), length: 2),
      },
    );
    CelNumberWriting? writes(Layer layer) => celNumberWriting(
      row: layer,
      drawing: layer.frameById(const FrameId('u')),
    );

    /// Whether the notation sheet marks [layer]'s first cel an in-between:
    /// it prints no number there and a mark.
    bool sheetMarks(Layer layer) {
      final head = drawingHeadNow(
        layer.frameById(const FrameId('u')),
        kind: layer.kind,
      );
      return head.mark != null;
    }

    for (final headMark in [null, ...InbetweenMark.values]) {
      test('unnamed, its mark ${headMark == null ? 'its own' : 'given by '
          'hand, ${headMark.name}'}', () {
        for (final name in [null, '', '  ']) {
          final layer = unnamed(name: name, headMark: headMark);
          expect(sheetMarks(layer), isTrue, reason: '⛔premise');
          expect(writes(layer), isNull, reason: '«$name»');
        }
      });
    }

    test('nor a drawing the pen is only now making', () {
      expect(celNumberWriting(row: unnamed(), drawing: null), isNull);
    });

    test('a named drawing a hand marked is no in-between: it is written, '
        'ringed', () {
      final writing = writes(unnamed(name: '1', headMark: InbetweenMark.two))!;
      expect(writing.text, 'A1');
      expect(writing.ring?.mark, InbetweenMark.two);
    });

    test('where an unnamed drawing is no in-between, its row\'s name is '
        'written — as a sheet\'s book says it', () {
      for (final kind in LayerKind.values) {
        if (kind.unnamedDrawingIsInbetween) {
          expect(writes(unnamed(kind: kind)), isNull, reason: kind.name);
        } else {
          final writing = writes(unnamed(kind: kind));
          expect(writing?.text, 'A', reason: kind.name);
          expect(writing?.under, isNull, reason: '${kind.name}: no number');
        }
      }
    });
  });
}
