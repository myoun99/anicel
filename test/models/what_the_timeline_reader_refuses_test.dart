import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart' show InbetweenMark;
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/timeline_exposure.dart';

import '../helpers/run_edge_fixtures.dart';

/// 🚨WHAT THE TIMELINE READER REFUSES.
///
/// A file that says something impossible must be REFUSED, not read into a
/// project that then behaves strangely: an index twice means one of the two
/// entries silently disappears, and the reader is the last place that can
/// still tell the user which file was wrong.
///
/// The reader was split into its raw-items pass and its length resolution
/// during the audit (2026-09-05); these are the refusals that pass caught,
/// and the duplicate one had no test before.
///
/// Every entry below is a whole drawing but for the one thing its test is
/// about — so each refusal is the one it names, not a neighbour's.
void main() {
  Layer readWith(Object? timeline) => Layer.fromJson({
    'id': {'value': 'l'},
    'name': 'L',
    'kind': 'image',
    'frames': <Object?>[],
    'isVisible': true,
    'opacity': 1.0,
    'timeline': timeline,
  });

  Map<String, dynamic> drawing(String frameId, {int length = 1}) => {
    'type': 'drawing',
    'frameId': {'value': frameId},
    'length': length,
  };

  test('🚨an index that appears TWICE is refused — one of the two would '
      'silently disappear', () {
    expect(
      () => readWith([
        {'index': 3, 'exposure': drawing('a')},
        {'index': 3, 'exposure': drawing('b')},
      ]),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Duplicate'),
        ),
      ),
    );
  });

  test('⛔a NEGATIVE index is refused', () {
    expect(
      () => readWith([
        {'index': -1, 'exposure': drawing('a')},
      ]),
      throwsA(isA<FormatException>()),
    );
  });

  // ↩️An unknown exposure type was refused here, and the file with it, till
  // 🗣️-Q6 (12-10, files-open-across-versions-from-the-public-release):
  // 「빈 프레임처럼 다룬다」 — it is not guessed at still, but kept apart.
  test('an unknown exposure type is not guessed at: it is kept apart, as '
      'written — a `blank` too, which only formats refused by their number '
      'wrote', () {
    for (final type in ['somethingelse', 'blank']) {
      final row = readWith([
        {
          'index': 0,
          'exposure': {...drawing('a'), 'type': type},
        },
      ]);

      expect(row.timeline, isEmpty, reason: type);
      expect(
        [for (final entry in row.unreadEntries) entry.exposure.json['type']],
        [type],
      );
    }
  });

  test('⛔a drawing with no frameId is refused — there is no cel to show', () {
    expect(
      () => readWith([
        {
          'index': 0,
          'exposure': {'type': 'drawing', 'length': 1},
        },
      ]),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('frameId'),
        ),
      ),
    );
  });

  test('⛔a drawing with no length, or one that is not a whole number of '
      'frames, is refused — every build this format opens wrote one', () {
    for (final length in [null, 0, -2, 2.5, '3']) {
      expect(
        () => readWith([
          {
            'index': 0,
            'exposure': {...drawing('a'), 'length': length},
          },
        ]),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('length'),
          ),
        ),
        reason: '$length',
      );
    }
  });

  test('a length that runs into the next drawing is MENDED, not refused: '
      'the block ends where the next begins', () {
    // The one thing the reader mends — the invariant outranks the file
    // (the unified model, 2026-07-07).
    final layer = readWith([
      {'index': 0, 'exposure': drawing('a', length: 9)},
      {'index': 2, 'exposure': drawing('b')},
    ]);

    expect(layer.timeline[0]!.length, 2);
    expect(layer.timeline[2]!.length, 1);
  });

  test('…and what stood past its new end goes with it: its dots, its '
      'markers and a synced row\'s', () {
    final marks = [
      for (final at in [1, 5]) {'at': at},
    ];
    final block = readWith([
      {
        'index': 0,
        'exposure': {
          ...drawing('a', length: 9),
          'breakdown': [1, 5],
          'markers': marks,
          'mirrorMarkers': [
            {
              'cel': {'value': 'x'},
              'markers': marks,
            },
          ],
          'memo': const ExposureMemo(note: 'here').toJson(),
        },
      },
      {'index': 2, 'exposure': drawing('b')},
    ]).timeline[0]!;

    expect(block.breakdownOffsets, [1]);
    expect(block.markers.keys, [1]);
    expect(block.mirrorMarkers.values.single.keys, [1]);
    expect(block.memo?.note, 'here');
  });

  test("a ghost's entry reads as an edit of its run lays it: its dots, and "
      'nothing authored on a block', () {
    final block = readWith([
      {
        'index': 0,
        'exposure': {
          ...drawing('a', length: 4),
          'ghostOf': endHoldGhost.toJson(),
          'breakdown': [1],
          'markers': [
            {'at': 1},
          ],
          'mirrorMarkers': [
            {
              'cel': {'value': 'x'},
              'markers': [
                {'at': 1},
              ],
            },
          ],
          'memo': const ExposureMemo(note: 'here').toJson(),
          'instruction': const ExposureInstruction(instructionId: 'pan').toJson(),
          'startEdge': holdMark.toJson(),
          'endEdge': holdMark.toJson(),
        },
      },
    ]).timeline[0]!;

    expect(
      block,
      const TimelineExposure.drawing(
        FrameId('a'),
        length: 4,
        ghostOf: endHoldGhost,
        breakdownMarks: {1: InbetweenMark.two},
      ),
    );
  });

  test('⛔a timeline that is neither a list nor an object is refused', () {
    expect(() => readWith(7), throwsA(isA<FormatException>()));
  });

  test('⛔an object key that is not a number is refused, and NAMES the key', () {
    expect(
      () => readWith({'notanumber': drawing('a')}),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('notanumber'),
        ),
      ),
    );
  });

  test('🚨both spellings read the same — a list of index/exposure pairs and '
      'an object keyed by index', () {
    final fromList = readWith([
      {'index': 2, 'exposure': drawing('a', length: 3)},
    ]);
    final fromMap = readWith({'2': drawing('a', length: 3)});

    expect(fromList.timeline.keys, fromMap.timeline.keys);
    expect(fromList.timeline[2]!.length, fromMap.timeline[2]!.length);
  });
}
