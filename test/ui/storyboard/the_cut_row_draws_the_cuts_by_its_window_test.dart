import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameAt, timelineFrameEdge;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../timeline/timeline_frame_geometry_probe.dart';

/// 🔬a-storyboard-drag-asks-every-cut-at-every-step (2026-12-28): the V row
/// placed every cut of the film to find the few its window keeps, at every
/// paint and at every comparison of two painters. It finds them by halving
/// now, and draws the blocks it drew.
void main() {
  const trackId = TrackId('t');
  final asked = _Asked();

  // Cuts of a frame or two among long ones, with gaps: at a cell under a
  // pixel a short one is drawn wider than its frames.
  List<StoryboardTimelineLayoutEntry> film({int from = 0}) => [
    for (final entry in buildStoryboardTimelineLayout(
      Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026, 12, 28),
        tracks: [
          Track(
            id: trackId,
            name: 'T',
            cuts: [
              for (var i = 0; i < 900; i += 1)
                Cut(
                  id: CutId('c$i'),
                  name: 'c$i',
                  duration: const [1, 2, 90, 1, 1, 7, 31][i % 7],
                  leadingGapFrames: i == 0
                      ? from
                      : const [0, 0, 3, 0, 1][i % 5],
                  canvasSize: const CanvasSize(width: 8, height: 8),
                  layers: const [],
                ),
            ],
          ),
        ],
      ),
    ))
      _CountedEntry(entry, asked),
  ];

  final entries = film();

  StoryboardCutBlocksPainter row({
    List<StoryboardTimelineLayoutEntry>? of,
    required double cell,
    required double devicePixelRatio,
    required ValueListenable<int>? bucket,
  }) => StoryboardCutBlocksPainter(
    entries: of ?? entries,
    geometry: testFrameGeometry(
      frameCellExtent: cell,
      frameEndIndexExclusive: (of ?? entries).last.endFrame,
      viewExtentPx: 300,
    ),
    crossAxisExtent: 70,
    minBlockWidth: 1,
    selectedRange: null,
    rowAddress: const TrackRowAddress(trackId),
    colorScheme: const ColorScheme.dark(),
    baseTextStyle: const TextStyle(fontSize: 11),
    showSeconds: false,
    countingBase: 1,
    devicePixelRatio: devicePixelRatio,
    windowBucket: bucket,
  );

  // 0.7 of a pixel is a device pixel and a hair at 1.5: there the grid
  // rounds a block's end past where the next cut starts.
  for (final cell in [1 / 8, 0.4, 0.7, 1.0, 8.0]) {
    for (final devicePixelRatio in [1.0, 1.5]) {
      test('🚨at a cell of $cell and $devicePixelRatio device pixels, every '
          'window keeps the blocks that reach into it — of the whole row, '
          'those', () {
        // Begun a frame later each time, so a window's first frame falls on
        // every place about a cut's edge — where the grid's rounding shows.
        var windows = 0;
        for (var from = 0; from < 24; from += 1) {
          final cuts = film(from: from);
          final whole = row(
            of: cuts,
            cell: cell,
            devicePixelRatio: devicePixelRatio,
            bucket: null,
          ).blocks();
          expect(whole, hasLength(cuts.length), reason: '⛔전제');
          final bucket = ValueNotifier(0);
          final painter = row(
            of: cuts,
            cell: cell,
            devicePixelRatio: devicePixelRatio,
            bucket: bucket,
          );

          for (
            var window = painter.visibleFrameWindow();
            window.startIndex < cuts.last.endFrame;
            window = painter.visibleFrameWindow()
          ) {
            expect(
              [for (final block in painter.blocks()) block.cutId.value],
              [
                for (final block in whole)
                  if (block.startFrame < window.endIndexExclusive &&
                      _reachedBy(block, cell) > window.startIndex)
                    block.cutId.value,
              ],
              reason: 'from $from, $window',
            );
            windows += 1;
            bucket.value += 1;
          }
        }
        expect(windows, greaterThan(100), reason: '⛔전제');
      });
    }
  }

  test('🚨and only the cuts by the window are placed', () {
    final bucket = ValueNotifier(20);
    final painter = row(cell: 8, devicePixelRatio: 1.5, bucket: bucket);
    final kept = painter.blocks();
    expect(kept, isNotEmpty, reason: '⛔전제');

    asked.placed.clear();
    painter.blocks();

    expect(
      asked.placed.length,
      greaterThanOrEqualTo(kept.length),
      reason: '⛔CONTROL: counted at all',
    );
    expect(
      asked.placed.length,
      lessThanOrEqualTo(kept.length + 4),
      reason: 'of ${entries.length} cuts',
    );
  });

  test('the wash asked of a cut is on its own block — of every one the window '
      'keeps, and of none past it', () {
    final painter = row(
      cell: 8,
      devicePixelRatio: 1,
      bucket: ValueNotifier(20),
    );
    final kept = painter.blocks();
    expect(kept, hasLength(greaterThan(2)), reason: '⛔전제');

    expect(
      [for (final block in kept) painter.washOf(block.cutId)!.rect],
      [for (final block in kept) block.rect],
    );
    expect(painter.washOf(entries.first.cutId), isNull);
    expect(painter.washOf(entries.last.cutId), isNull);
  });

  test('🚨two of the row are compared by the cuts the window keeps: one of '
      'those changed paints it again, one past them reads as it did — until '
      'the window reaches it', () {
    final bucket = ValueNotifier(20);
    final painter = row(cell: 8, devicePixelRatio: 1, bucket: bucket);
    final kept = {for (final block in painter.blocks()) block.cutId};
    StoryboardCutBlocksPainter with_(CutId changed) => row(
      of: [
        for (final entry in entries)
          if (entry.cutId == changed)
            _CountedEntry(entry, asked, name: '!')
          else
            entry,
      ],
      cell: 8,
      devicePixelRatio: 1,
      bucket: bucket,
    );
    final past = entries
        .firstWhere(
          (entry) =>
              entry.startFrame > painter.visibleFrameWindow().endIndexExclusive,
        )
        .cutId;

    asked.names = 0;
    expect(with_(kept.last).shouldRepaint(painter), isTrue);
    expect(
      asked.names,
      inInclusiveRange(1, kept.length * 4),
      reason: 'of ${entries.length} cuts, two painters\'',
    );

    final changed = with_(past);
    expect(changed.shouldRepaint(painter), isFalse);
    var told = 0;
    changed.addListener(() => told += 1);
    while (!changed.blocks().any((block) => block.cutId == past)) {
      bucket.value += 1;
    }
    expect(told, greaterThan(0), reason: 'the window moving paints the row');
    expect(changed.shouldRepaint(painter), isTrue);
  });
}

/// The frame after the one [block], drawn [cell] wide a frame, reaches into.
int _reachedBy(StoryboardCutBlockVisual block, double cell) =>
    timelineFrameAt(
      timelineFrameEdge(block.startFrame, cell) + block.rect.width - 1e-6,
      cell,
    ) +
    1;

final class _Asked {
  int names = 0;
  final Set<CutId> placed = {};
}

/// A cut in its place that says when its end is asked — a block placed —
/// and hands its cut out as one drawn from.
class _CountedEntry extends StoryboardTimelineLayoutEntry {
  _CountedEntry(StoryboardTimelineLayoutEntry of, this._asked, {String? name})
    : super(
        trackId: of.trackId,
        cutId: of.cutId,
        trackIndex: of.trackIndex,
        cutIndex: of.cutIndex,
        startFrame: of.startFrame,
        endFrame: of.endFrame,
        duration: of.duration,
        cut: _CountedCut(of.cut, _asked, name: name),
      );

  final _Asked _asked;

  @override
  int get endFrame {
    _asked.placed.add(cutId);
    return super.endFrame;
  }
}

class _CountedCut extends Cut {
  _CountedCut(Cut of, this._asked, {String? name})
    : super(
        id: of.id,
        name: name ?? of.name,
        duration: of.duration,
        leadingGapFrames: of.leadingGapFrames,
        canvasSize: of.canvasSize,
        layers: of.layers,
      );

  final _Asked _asked;

  @override
  String get name {
    _asked.names += 1;
    return super.name;
  }
}
