import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transitions.dart';
import 'package:anicel/src/ui/timeline/instruction_span_editing.dart';

/// 🗣️I-186-Q2 (유저 2026-12-04): 「블록이 있는 모든 행(SE · 연출 · 트랜지션
/// 포함)」 — the transition row's blocks are its stored spans, so a span
/// holds markers by the cell as a drawing block does, and they move by the
/// block's rule: they ride its back edge and stand where they are under its
/// front edge (F-519 · I-186, `TimelineExposure.atLengthKeepingCellsToItsEnd`).
void main() {
  const yellow = BlockMarker();
  const pinkNote = BlockMarker(text: 'ここ', color: RulerMarkerColor.pink);

  /// Where [map]'s markers stand, by frame.
  Map<int, BlockMarker> byFrame(Map<int, InstructionEvent> map) => {
    for (final MapEntry(key: start, value: span) in map.entries)
      for (final MapEntry(key: offset, value: marker) in span.markers.entries)
        start + offset: marker,
  };

  test('a span\'s markers round-trip through its JSON and its row\'s — the '
      'head cell too — and a span without one writes none', () {
    const span = InstructionEvent(
      instructionId: 'ol',
      length: 6,
      markers: {0: yellow, 4: pinkNote},
    );
    expect(span.toJson()['markers'], [
      {'at': 0},
      {'at': 4, 'text': 'ここ', 'color': 'pink'},
    ]);
    expect(InstructionEvent.fromJson(span.toJson()), span);
    expect(
      const InstructionEvent(instructionId: 'ol', length: 6).toJson(),
      isNot(contains('markers')),
    );

    final row = Track(
      id: const TrackId('t'),
      name: 'T',
      cuts: const [],
    ).transitionLayer.copyWith(instructions: {12: span});
    expect(Layer.fromJson(row.toJson()).instructions[12], span);
  });

  test('a span keeps the markers on its cells: none past its end, and they '
      'take part in its equality', () {
    const span = InstructionEvent(
      instructionId: 'ol',
      length: 6,
      markers: {1: yellow, 5: pinkNote},
    );
    expect(span.copyWith(length: 3).markers, {1: yellow});
    expect(
      InstructionEvent.fromJson({
        'instructionId': 'ol',
        'length': 2,
        'markers': [
          {'at': 1},
          {'at': 7},
        ],
      }).markers,
      {1: yellow},
    );
    expect(span, isNot(span.copyWith(markers: const {})));
    expect(span.hashCode, isNot(span.copyWith(markers: const {}).hashCode));
  });

  test('its back edge drawn out and pulled in: each marker rides it', () {
    final spans = SplayTreeMap.of({
      0: const InstructionEvent(
        instructionId: 'fo',
        length: 4,
        markers: {1: yellow, 3: pinkNote},
      ),
    });
    final drawn = instructionMapWithEdgeShifted(
      spans,
      spanStartIndex: 0,
      startEdge: false,
      delta: 2,
    )!;
    expect(byFrame(drawn), {3: yellow, 5: pinkNote});

    final pulled = instructionMapWithEdgeShifted(
      spans,
      spanStartIndex: 0,
      startEdge: false,
      delta: -2,
    )!;
    expect(byFrame(pulled), {1: pinkNote}, reason: 'the one it passed, gone');
  });

  test('its front edge drawn out over the span in front: its own markers '
      'stand where they are, and the one in front, giving frames off its '
      'back, keeps its markers to its end', () {
    final spans = SplayTreeMap.of({
      0: const InstructionEvent(
        instructionId: 'fo',
        length: 6,
        markers: {4: yellow},
      ),
      6: const InstructionEvent(
        instructionId: 'fi',
        length: 4,
        markers: {1: pinkNote},
      ),
    });
    final drawn = instructionMapWithEdgeShifted(
      spans,
      spanStartIndex: 6,
      startEdge: true,
      delta: -3,
    )!;
    expect(drawn.keys, [0, 3], reason: '⛔premise: the front edge\'s law');
    expect(drawn[0]!.length, 3, reason: '⛔premise');
    expect(byFrame(drawn), {1: yellow, 7: pinkNote});
  });

  test('a span\'s writing replaced from its window keeps its markers — they '
      'are written on their own cells', () {
    final spans = SplayTreeMap.of({
      2: const InstructionEvent(
        instructionId: 'fo',
        length: 4,
        markers: {2: pinkNote},
      ),
    });
    final replaced = instructionMapWithEventReplaced(
      spans,
      spanStartIndex: 2,
      event: const InstructionEvent(instructionId: 'wo', length: 1),
    )!;
    expect(replaced[2]!.instructionId, 'wo', reason: '⛔premise');
    expect(byFrame(replaced), {4: pinkNote});
  });

  test('a span its cuts carry before frame 0 loses its head there, its '
      'markers kept to its end', () {
    Cut cut({int gap = 0}) => Cut(
      id: const CutId('a'),
      name: 'a',
      duration: 24,
      leadingGapFrames: gap,
      canvasSize: const CanvasSize(width: 64, height: 36),
      layers: const [],
    );
    final bare = Track(id: const TrackId('t'), name: 'T', cuts: [cut(gap: 10)]);
    final before = bare.copyWith(
      transitionLayer: bare.transitionLayer.copyWith(
        instructions: {
          4: const InstructionEvent(
            instructionId: 'fi',
            length: 10,
            markers: {2: yellow, 8: pinkNote},
          ),
        },
      ),
    );
    final carried = transitionRowFollowingItsCuts(
      before: before,
      after: before.copyWith(cuts: [cut()]),
    );
    expect(carried.instructions[0]?.length, 4, reason: '⛔premise: 14 - 10');
    expect(byFrame(carried.instructions), {2: pinkNote});
  });
}
