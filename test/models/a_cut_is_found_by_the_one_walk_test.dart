import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_position.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_frame_axis.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transitions.dart';
import 'package:flutter_test/flutter_test.dart';

// 2026-12-03, the 1500-cut conte playback: what a cut is drawn for, where
// its own frame 0 stands, and an axis's entry for a cut were each a walk of
// every cut, asked per frame by the SE name tags. They are found by one
// walk now, made once, and read from then on.

/// How many times a cut's id was read.
class _Reads {
  int count = 0;
}

/// A cut that counts each read of its id.
class _CountedCut extends Cut {
  _CountedCut(String id, int duration, this._reads, {int gap = 0})
    : super(
        id: CutId(id),
        name: id,
        layers: const [],
        duration: duration,
        leadingGapFrames: gap,
        canvasSize: const CanvasSize(width: 8, height: 8),
      );

  final _Reads _reads;

  @override
  CutId get id {
    _reads.count += 1;
    return super.id;
  }
}

/// A layout entry that counts each read of its cut's id.
class _CountedEntry extends StoryboardTimelineLayoutEntry {
  _CountedEntry(StoryboardTimelineLayoutEntry entry, this._reads)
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
  CutId get cutId {
    _reads.count += 1;
    return super.cutId;
  }
}

Project _project(List<Cut> cuts) => Project(
  id: const ProjectId('project'),
  name: 'Project',
  tracks: [Track(id: const TrackId('t'), name: 't', cuts: cuts)],
  createdAt: DateTime.utc(2026),
);

void main() {
  test('a cut\'s place is where its track lays its block, gaps and all — '
      'and what it is drawn for and its own frame 0 are read there', () {
    final reads = _Reads();
    final project = _project([
      _CountedCut('a', 4, reads),
      _CountedCut('b', 6, reads, gap: 3),
      _CountedCut('c', 2, reads),
    ]);
    expect(
      [
        for (final id in ['a', 'b', 'c'])
          cutPositionOf(project, CutId(id))!.startFrame,
      ],
      [0, 7, 13],
    );
    expect(cutMediaStartFrame(project, const CutId('b')), 7);
    expect(cutDrawnFrameCount(project, const CutId('b')), 6);
    expect(cutMediaStartFrame(project, const CutId('nowhere')), isNull);
    expect(cutDrawnFrameCount(project, const CutId('nowhere')), isNull);
  });

  test('what a cut is drawn for and where its own frame 0 stands are read '
      'off the one walk — asking again reads no cut\'s id', () {
    final reads = _Reads();
    final project = _project([
      for (var i = 0; i < 600; i += 1) _CountedCut('c$i', 2, reads),
    ]);
    cutDrawnFrameCount(project, const CutId('c0'));
    reads.count = 0;
    for (var i = 500; i < 600; i += 1) {
      expect(cutDrawnFrameCount(project, CutId('c$i')), 2);
      expect(cutMediaStartFrame(project, CutId('c$i')), 2 * i);
    }
    expect(reads.count, lessThan(50), reason: '600 cuts, 200 asks');
  });

  test('an axis reads its entries once, however often a cut is asked of '
      'it', () {
    final reads = _Reads();
    final entries = [
      for (final entry in buildStoryboardTimelineLayout(
        _project([
          for (var i = 0; i < 600; i += 1) _CountedCut('c$i', 2, _Reads()),
        ]),
      ))
        _CountedEntry(entry, reads),
    ];
    final axis = TrackFrameAxis(entries);
    for (var i = 500; i < 600; i += 1) {
      expect(axis.entryFor(CutId('c$i'))!.startFrame, 2 * i);
    }
    expect(axis.entryFor(const CutId('nowhere')), isNull);
    expect(reads.count, lessThanOrEqualTo(entries.length));
  });

  test('🚨a cut on the current timeline is read off one walk — asking '
      'again, whichever cut, reads no cut\'s id', () {
    final reads = _Reads();
    final project = _project([
      for (var i = 0; i < 600; i += 1) _CountedCut('c$i', 2, reads),
    ]);
    cutPositionOnCurrentTimeline(project, const CutId('c0'));
    expect(
      reads.count,
      greaterThanOrEqualTo(600),
      reason: '⛔CONTROL: one walk reads every cut',
    );
    reads.count = 0;
    for (var i = 400; i < 600; i += 1) {
      expect(
        cutPositionOnCurrentTimeline(project, CutId('c$i'))?.cutIndex,
        i,
      );
    }
    expect(reads.count, 0, reason: '600 cuts, 200 asks — none walked again');
  });

  group('the current timeline\'s walk is that timeline\'s alone', () {
    Track trackOf(String id, List<Cut> cuts) =>
        Track(id: TrackId(id), name: id, cuts: cuts);
    Cut cutOf(String id, {int duration = 2}) => _CountedCut(
      id,
      duration,
      _Reads(),
    );
    final first = cutOf('x');
    final current = cutOf('x', duration: 5);
    final elsewhere = cutOf('only-in-the-first');
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      createdAt: DateTime.utc(2026),
      timelines: [
        ProjectTimeline(
          id: const TimelineId('one'),
          number: 1,
          tracks: [
            trackOf('a', [first, elsewhere]),
          ],
        ),
        ProjectTimeline(
          id: const TimelineId('two'),
          number: 2,
          tracks: [
            trackOf('b', [cutOf('y'), current]),
          ],
        ),
      ],
      currentTimelineId: const TimelineId('two'),
    );

    test('a cut of another timeline is none on it', () {
      expect(
        cutPositionOnCurrentTimeline(
          project,
          const CutId('only-in-the-first'),
        ),
        isNull,
      );
      expect(
        cutPositionOf(project, const CutId('only-in-the-first'))?.cut,
        same(elsewhere),
        reason: '⛔CONTROL: every timeline\'s walk finds it',
      );
    });

    test('an id an earlier timeline holds too is found where the current '
        'one holds it', () {
      final position = cutPositionOnCurrentTimeline(project, const CutId('x'));
      expect(position?.cut, same(current));
      expect(position?.cutIndex, 1);
      expect(position?.startFrame, 2);
      expect(
        cutPositionOf(project, const CutId('x'))?.cut,
        same(first),
        reason: '⛔CONTROL: every timeline\'s walk meets the first first',
      );
    });
  });

  test('an axis holding an id twice answers the first', () {
    final layout = buildStoryboardTimelineLayout(
      _project([
        _CountedCut('a', 4, _Reads()),
        _CountedCut('b', 6, _Reads()),
        _CountedCut('a', 2, _Reads()),
      ]),
    );
    final axis = TrackFrameAxis(layout);
    expect(identical(axis.entryFor(const CutId('a')), layout.first), isTrue);
  });

  group('the conte sheet finds a cut by one walk of its source (card '
      'conte-paper-scans-every-cut-for-each-picture, 2026-12-13)', () {
    ConteSheetSource sourceOf(int count, _Reads reads) => ConteSheetSource(
      cuts: [for (var i = 0; i < count; i += 1) _CountedConteCut(i, reads)],
    );

    test('🚨once a book is laid, asking every cut again reads no cut\'s '
        'id', () {
      final reads = _Reads();
      final source = sourceOf(600, reads);
      layoutConteBook(source, metrics: const ConteSheetMetrics());
      reads.count = 0;
      for (var i = 0; i < 600; i += 1) {
        expect(source.cutById('c$i').name, 'c$i');
      }
      expect(reads.count, 0);
    });

    test('🚨laying a book twice as long reads its cuts\' ids about twice '
        'as often — a band asks for its cut by the one walk, not by its '
        'own', () {
      int readsLaying(int count) {
        final reads = _Reads();
        layoutConteBook(
          sourceOf(count, reads),
          metrics: const ConteSheetMetrics(),
        );
        return reads.count;
      }

      expect(readsLaying(600), lessThan(3 * readsLaying(300)));
    });

    test('a source holding an id twice answers the first', () {
      final reads = _Reads();
      final first = _CountedConteCut(0, reads);
      final source = ConteSheetSource(
        cuts: [first, _CountedConteCut(1, reads), _CountedConteCut(0, reads)],
      );
      expect(source.cutById('c0'), same(first));
    });
  });
}

/// A conte cut of one 24-frame cell that counts each read of its id.
class _CountedConteCut extends ConteCutSource {
  _CountedConteCut(int index, this._reads)
    : super(
        cutId: CutId('c$index'),
        name: 'c$index',
        durationFrames: 24,
        cumulativeEndFrames: 24 * (index + 1),
        cells: const [
          ConteCellSource(
            startFrame: 0,
            endFrameExclusive: 24,
            pictureFrame: 0,
          ),
        ],
      );

  final _Reads _reads;

  @override
  CutId get cutId {
    _reads.count += 1;
    return super.cutId;
  }
}
