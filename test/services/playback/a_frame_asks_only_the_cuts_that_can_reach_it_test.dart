import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transition_geometry.dart';
import 'package:anicel/src/services/playback/playback_frame_mapping.dart';
import 'package:flutter_test/flutter_test.dart';

// 2026-12-03, the 1500-cut conte playback: a frame's pictures are found
// among the cuts that can reach it — halving to them — and no longer by
// asking every cut of the track for its のりしろ. The answer must stay the
// definition's: every cut whose MATERIAL holds the frame, near or far.

const _ol = CameraInstructionMarkType.ol;

Cut _cut(String id, int duration, {int gap = 0}) => Cut(
  id: CutId(id),
  name: id,
  layers: const [],
  duration: duration,
  leadingGapFrames: gap,
  canvasSize: const CanvasSize(width: 8, height: 8),
);

Track _track(String id, List<Cut> cuts) =>
    Track(id: TrackId(id), name: id, cuts: cuts);

Project _project(List<Track> tracks) => Project(
  id: const ProjectId('project'),
  name: 'Project',
  tracks: tracks,
  createdAt: DateTime.utc(2026),
);

/// a [0,4) · b [6,12) · c [12,13) · d [13,23) · e [23,26) · f [31,33).
Track _manyKinds() => _track('t0', [
  _cut('a', 4),
  _cut('b', 6, gap: 2),
  _cut('c', 1),
  _cut('d', 10),
  _cut('e', 3),
  _cut('f', 2, gap: 5),
]);

/// An O.L from a into the gap, one across b · c · d's three boundaries, an
/// F.O inside d, an O.L from d into e with an F.I inside e, and a long
/// O.L over the whole of f — longer than f itself.
const List<TransitionSpan> _manyKindsSpans = [
  (start: 2, length: 3, mark: _ol),
  (start: 10, length: 4, mark: _ol),
  (start: 18, length: 3, mark: CameraInstructionMarkType.fo),
  (start: 20, length: 6, mark: _ol),
  (start: 23, length: 2, mark: CameraInstructionMarkType.fi),
  (start: 29, length: 12, mark: _ol),
];

/// The definition, cut by cut — every cut asked, near or far: a cut gives
/// the frame a picture where its MEDIA range holds it.
List<(CutId, int)> _everyCutWhoseMaterialHolds(
  Iterable<StoryboardTimelineLayoutEntry> entries,
  List<TransitionSpan> spans,
  int frame,
) => [
  for (final entry in entries)
    if (cutMediaRange(
          cutStart: entry.startFrame,
          cutEnd: entry.endFrame,
          handles: cutTransitionHandles(
            cutStart: entry.startFrame,
            cutEnd: entry.endFrame,
            spans: spans,
          ),
        )
        case final media when frame >= media.start && frame < media.end)
      (entry.cutId, frame - media.start),
];

/// How many times the entries' places were read.
class _Reads {
  var count = 0;
}

/// A layout entry that counts each read of its place.
class _Counted extends StoryboardTimelineLayoutEntry {
  _Counted(StoryboardTimelineLayoutEntry entry, this._reads)
    : super(
        trackId: entry.trackId,
        cutId: entry.cutId,
        trackIndex: entry.trackIndex,
        cutIndex: entry.cutIndex,
        startFrame: entry.startFrame,
        endFrame: entry.endFrame,
        duration: entry.duration,
        cut: entry.cut,
      );

  final _Reads _reads;

  @override
  int get startFrame {
    _reads.count += 1;
    return super.startFrame;
  }

  @override
  int get endFrame {
    _reads.count += 1;
    return super.endFrame;
  }

  @override
  int get trackIndex {
    _reads.count += 1;
    return super.trackIndex;
  }
}

/// [tracks] tracks of 4000 two-frame cuts, each read counted.
List<StoryboardTimelineLayoutEntry> _longTracks(int tracks, _Reads reads) => [
  for (final entry in buildStoryboardTimelineLayout(
    _project([
      for (var t = 0; t < tracks; t += 1)
        _track('t$t', [for (var i = 0; i < 4000; i += 1) _cut('t$t-c$i', 2)]),
    ]),
  ))
    _Counted(entry, reads),
];

void main() {
  test('a frame answers every cut whose material holds it — and only those, '
      'in track order', () {
    final playlist = buildStoryboardTimelineLayout(
      _project([_manyKinds()]),
    );
    for (final spans in [const <TransitionSpan>[], _manyKindsSpans]) {
      for (var frame = -15; frame < 50; frame += 1) {
        final contributions = resolveTransitionContributions(
          playlist: playlist,
          spans: spans,
          globalFrameIndex: frame,
        );
        expect(
          [for (final c in contributions) (c.cut.id, c.localFrameIndex)],
          _everyCutWhoseMaterialHolds(playlist, spans, frame),
          reason: 'frame $frame, ${spans.length} spans',
        );
      }
    }
  });

  test('every track of the stack answers as its own cuts do, bottom up, the '
      'stage on the lowest track with a picture', () {
    final project = _project([
      _manyKinds(),
      _track('t1', [_cut('x', 3, gap: 10), _cut('y', 5)]),
      _track('t2', [_cut('z', 40)]),
    ]);
    final spansByTrack = <TrackId, List<TransitionSpan>>{
      const TrackId('t0'): _manyKindsSpans,
      const TrackId('t1'): const [(start: 12, length: 4, mark: _ol)],
      const TrackId('t2'): const [],
    };
    final layout = buildStoryboardTimelineLayout(project);
    for (var frame = -15; frame < 50; frame += 1) {
      final expected = <(int, CutId, int)>[
        for (final (trackIndex, track) in project.tracks.indexed)
          for (final (cutId, local) in _everyCutWhoseMaterialHolds(
            layout.where((entry) => entry.trackIndex == trackIndex),
            spansByTrack[track.id]!,
            frame,
          ))
            (trackIndex, cutId, local),
      ];
      final stack = resolveTrackStackContributions(
        layout: layout,
        spansOf: (trackId) => spansByTrack[trackId]!,
        globalFrameIndex: frame,
      );
      expect(
        [for (final c in stack) (c.trackIndex, c.cut.id, c.localFrameIndex)],
        expected,
        reason: 'frame $frame',
      );
      expect(
        [for (final c in stack) c.isBottomTrack],
        [for (final e in expected) e.$1 == expected.first.$1],
        reason: 'frame $frame',
      );
    }
  });

  test('a frame of a long track reads only the cuts near it', () {
    final reads = _Reads();
    final playlist = _longTracks(1, reads);
    // Across c1999's end into c2000: each owes two frames.
    const spans = <TransitionSpan>[(start: 3998, length: 4, mark: _ol)];
    reads.count = 0;
    final contributions = resolveTransitionContributions(
      playlist: playlist,
      spans: spans,
      globalFrameIndex: 4000,
    );
    final asked = reads.count;
    expect(
      [for (final c in contributions) (c.cut.id, c.localFrameIndex)],
      [(const CutId('t0-c1999'), 2), (const CutId('t0-c2000'), 2)],
    );
    expect(asked, lessThan(200), reason: '4000 cuts on the track');
  });

  test('a frame of a stack of long tracks reads only the cuts near it on '
      'each', () {
    final reads = _Reads();
    final layout = _longTracks(2, reads);
    reads.count = 0;
    final stack = resolveTrackStackContributions(
      layout: layout,
      spansOf: (_) => const [],
      globalFrameIndex: 4000,
    );
    final asked = reads.count;
    expect(
      [for (final c in stack) (c.trackIndex, c.cut.id, c.localFrameIndex)],
      [(0, const CutId('t0-c2000'), 0), (1, const CutId('t1-c2000'), 0)],
    );
    expect(asked, lessThan(400), reason: '8000 cuts on two tracks');
  });
}
