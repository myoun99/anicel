import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/track_frame_axis.dart';
import 'package:anicel/src/models/track_id.dart';

/// 「Which cut is on this frame」 is ONE walk ([entryLaying]) —
/// near-miss-copies-in-the-timeline-and-conte ① (사본 인구조사, 유저
/// 2026-12-04 「사본같은건 프로들방식대로 잡고」): the snap's cut blocks, the
/// storyboard's V and conte rows, playback's position and its seeks each
/// walked the entries for it in their own words.
void main() {
  StoryboardTimelineLayoutEntry entry(String id, int start, int end) =>
      StoryboardTimelineLayoutEntry(
        trackId: const TrackId('track'),
        cutId: CutId(id),
        trackIndex: 0,
        cutIndex: 0,
        startFrame: start,
        endFrame: end,
        duration: end - start,
        cut: Cut(
          id: CutId(id),
          name: id,
          layers: const [],
          duration: end - start,
          canvasSize: const CanvasSize(width: 8, height: 8),
        ),
      );

  // A [0, 10) · a gap · B [15, 20) · C of no length at 20 · D [20, 30).
  final entries = [
    entry('a', 0, 10),
    entry('b', 15, 20),
    entry('c', 20, 20),
    entry('d', 20, 30),
  ];

  String? cutOn(int frame) => entryLaying(entries, frame)?.cutId.value;

  test('a frame is the cut that lays it — its end its own no more, a gap '
      'and either side of the track nobody\'s, a cut of no length none', () {
    expect(cutOn(-1), isNull);
    expect(cutOn(0), 'a');
    expect(cutOn(9), 'a');
    expect(cutOn(10), isNull, reason: 'the gap');
    expect(cutOn(14), isNull, reason: 'the gap');
    expect(cutOn(15), 'b');
    expect(cutOn(19), 'b');
    expect(cutOn(20), 'd', reason: 'a cut of no length lays no frame');
    expect(cutOn(29), 'd');
    expect(cutOn(30), isNull);
  });

  test('the snap\'s cut block is that cut, frame for frame', () {
    final axis = TrackFrameAxis(entries);
    for (var frame = -1; frame <= 31; frame += 1) {
      final laying = entryLaying(entries, frame);
      final block = axis.cutBlockAt(frame);
      expect(
        block == null ? null : (block.startIndex, block.endIndexExclusive),
        laying == null ? null : (laying.startFrame, laying.endFrame),
        reason: 'frame $frame',
      );
    }
  });
}
