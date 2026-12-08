import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:anicel/src/models/timeline_splice.dart';

/// 🗣️I-186 (유저 2026-12-01): a frame block holds MARKERS by the cell — one
/// cell each, a colour and a note — and they move by the inbetween dots'
/// rule (「마크 움직이는건 중간나누기 마크랑 동일규칙」). Unlike a dot, one
/// may stand on the drawing's own cell.
void main() {
  const yellow = BlockMarker();
  const pinkNote = BlockMarker(text: 'ここ', color: RulerMarkerColor.pink);

  test('a marker round-trips through its block\'s JSON — the head cell '
      'too — and writes nothing it holds by default', () {
    const block = TimelineExposure.drawing(
      FrameId('a'),
      length: 4,
      markers: {0: yellow, 2: pinkNote},
    );

    expect(block.toJson()['markers'], [
      {'at': 0},
      {'at': 2, 'text': 'ここ', 'color': 'pink'},
    ]);
    expect(TimelineExposure.fromJson(block.toJson()), block);
    expect(
      const TimelineExposure.drawing(FrameId('a'), length: 4).toJson(),
      isNot(contains('markers')),
    );
  });

  test('a block keeps the markers on its cells: the head\'s, and none past '
      'its end', () {
    final json = const TimelineExposure.drawing(
      FrameId('a'),
      length: 6,
      markers: {5: pinkNote, 0: yellow, 3: yellow},
    ).toJson();

    expect(TimelineExposure.fromJson(json).markers.keys, [0, 3, 5]);
    expect(
      TimelineExposure.fromJson({...json, 'length': 4}).markers.keys,
      [0, 3],
      reason: 'a file cannot put one past the block',
    );
    final block = TimelineExposure.fromJson(json);
    expect(block.copyWith(length: 1).markers, {0: yellow});
  });

  test('🗣️the dots\' rule: a length kept to the end moves each marker with '
      'the end — and a marker the head comes to stays, on the head, where '
      'a dot is gone', () {
    const block = TimelineExposure.drawing(
      FrameId('a'),
      length: 4,
      breakdownMarks: {1: InbetweenMark.two},
      markers: {1: pinkNote, 3: yellow},
    );

    expect(block.atLengthKeepingCellsToItsEnd(6).markers, {
      3: pinkNote,
      5: yellow,
    });
    final cut = block.atLengthKeepingCellsToItsEnd(3);
    expect(cut.markers, {0: pinkNote, 2: yellow});
    expect(cut.breakdownMarks, isEmpty, reason: 'offset 0 is the drawing');
    expect(block.atLengthKeepingCellsToItsEnd(1).markers, {0: yellow});
  });

  test('a block split in two leaves each marker on its cell — the one on '
      'the cut heads the back half', () {
    final split = splitTimelineAt({
      0: const TimelineExposure.drawing(
        FrameId('a'),
        length: 6,
        markers: {0: yellow, 2: pinkNote, 4: yellow},
      ),
    }, 2);

    expect(split[0]!.markers, {0: yellow});
    expect(split[2]!.markers, {0: pinkNote, 2: yellow});
  });

  test('markers survive the LAYER round trip, and a ghost read from a file '
      'holds none', () {
    final layer = Layer(
      id: const LayerId('A'),
      name: 'A',
      frames: [Frame(id: const FrameId('a1'), duration: 1)],
      timeline: {
        0: const TimelineExposure.drawing(
          FrameId('a1'),
          length: 3,
          markers: {1: pinkNote},
        ),
      },
    );
    final restored = Layer.fromJson(layer.toJson());
    expect(restored.timeline[0]!.markers, {1: pinkNote});

    final json = layer.toJson();
    final timeline = json['timeline'] as List<dynamic>;
    final exposure =
        (timeline.single as Map<String, dynamic>)['exposure']
            as Map<String, dynamic>;
    exposure['ghostOf'] = const TimelineRunEdgeGhost(
      side: TimelineRunEdgeSide.end,
      mode: TimelineRunEdgeMode.hold,
    ).toJson();
    expect(Layer.fromJson(json).timeline[0]!.markers, isEmpty);
  });

  test('markers take part in equality', () {
    const plain = TimelineExposure.drawing(FrameId('a'), length: 3);
    const marked = TimelineExposure.drawing(
      FrameId('a'),
      length: 3,
      markers: {1: yellow},
    );

    expect(marked, isNot(plain));
    expect(marked, isNot(plain.copyWith(markers: {1: pinkNote})));
    expect(marked, plain.copyWith(markers: {1: yellow}));
    expect(marked.hashCode, plain.copyWith(markers: {1: yellow}).hashCode);
  });
}
