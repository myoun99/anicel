import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/services/playback/playback_lap.dart';

/// THE ORDER FRAMES ARE WANTED IN — the one order the warmer makes pictures
/// by and the budget lets go by (유저 2026-10-08, the playback rework).
///
/// Everything here is the order itself: which frame is at which step, and
/// the same read backwards. What the two readers do with it is theirs to
/// pin (`playback_prerender_scheduler_test`, `playback_cache_budget_test`).
void main() {
  const a = CutId('a');
  const b = CutId('b');

  Cut cutOf(CutId id) => Cut(
    id: id,
    name: id.value,
    duration: 4,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: const [],
  );

  /// The frames [demand] wants, in order, each named `cut:frame` — by the
  /// pictures of them; the ghosts over a frame are pinned on their own.
  List<String> wanted(FrameDemand demand) => [
    for (var step = 0; step < demand.length; step += 1)
      for (final picture in demand.picturesAt(step)!)
        if (picture.ghosts == FrameGhosts.none)
          '${picture.cut.id.value}:${picture.frameIndex}',
  ];

  group('while nothing plays', () {
    StandingDemand standing({
      int frameCount = 5,
      int around = 1,
      CutId? next = b,
      int nextFrameCount = 3,
      OnionSkinPlacement placement = OnionSkinPlacement.onTop,
    }) => StandingDemand(
      cutId: a,
      frameCount: frameCount,
      around: around,
      nextCutId: next,
      nextFrameCount: nextFrameCount,
      resolveCut: cutOf,
      placement: placement,
    );

    test('the cut is wanted from the playhead outwards, and then the cut '
        'after it from its first frame', () {
      final demand = standing();
      expect(wanted(demand), [
        'a:1', 'a:2', 'a:0', 'a:3', 'a:4', //
        'b:0', 'b:1', 'b:2',
      ]);
      expect(demand.length, 8);
      expect(demand.picturesAt(8), isNull, reason: 'past the last step');
      expect(demand.picturesAt(-1), isNull);
    });

    test('stepOf is the same order read backwards — and null for a frame '
        'no step shows', () {
      final demand = standing();
      for (var step = 0; step < demand.length; step += 1) {
        final picture = demand.picturesAt(step)!.first;
        expect(
          demand.stepOf(picture.cut.id, picture.frameIndex),
          step,
          reason: '${picture.cut.id.value}:${picture.frameIndex}',
        );
      }
      expect(demand.stepOf(a, 5), isNull, reason: 'past the cut');
      expect(demand.stepOf(a, -1), isNull);
      expect(demand.stepOf(b, 3), isNull, reason: 'past the next cut');
      expect(demand.stepOf(const CutId('elsewhere'), 0), isNull);
    });

    test('each frame of the cut is wanted as a run plays it — on its paper '
        '— and with the ghosts of a canvas standing on it: off it, over the '
        'frame, or in the frame on its paper (onion-ghosts-in-place) — and '
        'its shot\'s name tags (F-651)', () {
      for (final placement in OnionSkinPlacement.values) {
        final demand = standing(placement: placement);
        for (var step = 0; step < 5; step += 1) {
          final [frame, onion, tags] = demand.picturesAt(step)!;
          expect(
            tags,
            nameTagsPictureOf(frame.cut, frame.frameIndex),
            reason: placement.name,
          );
          expect(frame.cut.id, a, reason: '⛔premise: the cut stood on');
          expect((frame.paintPaper, frame.ghosts), (true, FrameGhosts.none));
          expect(
            (onion.paintPaper, onion.ghosts),
            switch (placement) {
              OnionSkinPlacement.onTop => (false, FrameGhosts.alone),
              OnionSkinPlacement.inPlace => (true, FrameGhosts.inPlace),
            },
            reason: placement.name,
          );
          expect(identical(onion.cut, frame.cut), isTrue);
          expect(onion.frameIndex, frame.frameIndex);
        }
      }
    });

    test('🚨the cut shown next is wanted as a run plays it — its shot\'s '
        'name tags with it — and no more — '
        'its ghosts are made once a canvas stands on it (card '
        'one-cut-of-fnk02-holds-nine-gigabytes, Q2)', () {
      for (final placement in OnionSkinPlacement.values) {
        final demand = standing(placement: placement);
        for (var step = 5; step < demand.length; step += 1) {
          final pictures = demand.picturesAt(step)!;
          expect(pictures, hasLength(2), reason: placement.name);
          final [played, tags] = pictures;
          expect(
            tags,
            nameTagsPictureOf(played.cut, played.frameIndex),
            reason: 'its shot\'s name tags, laid over it on any screen',
          );
          expect(played.cut.id, b);
          expect((played.paintPaper, played.ghosts), (
            true,
            FrameGhosts.none,
          ));
        }
      }
    });

    test('the pictures it wants are the ones a canvas standing on the frame '
        'shows ([standingPicturesOf])', () {
      for (final placement in OnionSkinPlacement.values) {
        final demand = standing(placement: placement);
        final [_, onion, _] = demand.picturesAt(0)!;
        final shown = standingPicturesOf(
          onion.cut,
          onion.frameIndex,
          placement,
        );
        expect(onion, shown.over ?? shown.frame, reason: placement.name);
      }
    });

    test('a playhead past either end starts at the nearest frame', () {
      expect(wanted(standing(around: 99, next: null)).first, 'a:4');
      expect(wanted(standing(around: -3, next: null)).first, 'a:0');
    });

    test('a cut does not follow itself', () {
      final demand = standing(next: a);
      expect(demand.length, 5);
      expect(demand.stepOf(a, 0), 2, reason: 'its own step, not a second one');
    });

    test('the cut is read as it is NOW — an edit is a new cut, and a cut '
        'that is gone shows nothing', () {
      Cut? now = cutOf(a);
      final demand = StandingDemand(
        cutId: a,
        frameCount: 2,
        around: 0,
        resolveCut: (_) => now,
      );
      expect(identical(demand.picturesAt(0)!.first.cut, now), isTrue);

      final edited = cutOf(a);
      now = edited;
      expect(identical(demand.picturesAt(0)!.first.cut, edited), isTrue);

      now = null;
      expect(demand.picturesAt(0), isEmpty);
    });

    test('it stands still, gives way to the editor and takes no lead', () {
      final demand = standing();
      expect(demand.advanced(), 0);
      expect(demand.yieldsToEditing, isTrue);
      expect(demand.leadFor(const Duration(seconds: 3)), 0);
    });
  });

  /// The standing order is read both ways round by two functions — a cut's
  /// frames and a document's pages share them — so the two are pinned to
  /// the order's own definition, every centre of every short run.
  test('the standing order: every frame once, from the centre outwards, '
      'the frame after first at each distance — and read back', () {
    for (var count = 1; count <= 9; count += 1) {
      for (var center = 0; center < count; center += 1) {
        final at = '$count frames round $center';
        final order = [
          for (var step = 0; step < count; step += 1)
            standingFrameAt(step, center: center, count: count)!,
        ];
        expect(order.toSet(), {
          for (var frame = 0; frame < count; frame += 1) frame,
        }, reason: at);
        expect(order.first, center, reason: at);
        for (var step = 1; step < count; step += 1) {
          final before = (order[step - 1] - center).abs();
          final here = (order[step] - center).abs();
          expect(
            here,
            greaterThanOrEqualTo(before),
            reason: '$at, step $step',
          );
          if (here == before) {
            expect(
              order[step - 1],
              greaterThan(center),
              reason: '$at: the frame after first',
            );
          }
          expect(
            standingStepOf(order[step], center: center, count: count),
            step,
            reason: '$at: read back',
          );
        }
        expect(standingFrameAt(count, center: center, count: count), isNull);
        expect(standingFrameAt(-1, center: center, count: count), isNull);
        expect(standingStepOf(count, center: center, count: count), isNull);
        expect(standingStepOf(-1, center: center, count: count), isNull);
      }
    }
  });

  group('while a run plays', () {
    var playhead = 0;
    var loops = true;

    setUp(() {
      playhead = 0;
      loops = true;
    });

    /// A run of five frames showing cut `a`, frame for frame.
    PlayingDemand playing({
      int Function(Duration)? lead,
      int Function(int frame)? alikeTo,
    }) => PlayingDemand(
      lap: const PlaybackLap.whole(5),
      loops: () => loops,
      playhead: () => playhead,
      picturesOf: (frame) => [(
        cut: cutOf(a),
        frameIndex: frame,
        paintPaper: true,
        ghosts: FrameGhosts.none,
      )],
      playlistFrameOf: (cutId, frameIndex) => cutId == a ? frameIndex : null,
      alikeTo: alikeTo,
      lead: lead,
    );

    test('the frames on from a step that show what it does are counted to '
        'where that changes, and no further than the lap\'s end', () {
      playhead = 3;
      // The first two frames are one picture; the third is held past the end.
      final demand = playing(alikeTo: (frame) => frame < 2 ? 2 : 9);
      expect(
        [for (var step = 0; step < 5; step += 1) demand.alikeFrom(step)],
        [2, 1, 2, 1, 3],
        reason: 'frames 3, 4, 0, 1, 2',
      );
      expect(playing().alikeFrom(0), 1, reason: 'nothing more is known');
    });

    test('a run that loops wants a lap from the playhead, round to the '
        'frame behind it', () {
      playhead = 3;
      final demand = playing();
      expect(wanted(demand), ['a:3', 'a:4', 'a:0', 'a:1', 'a:2']);
      expect(demand.picturesAt(5), isNull, reason: 'one lap is all of it');
    });

    test('a run that plays once wants only what is left of it', () {
      playhead = 3;
      loops = false;
      final demand = playing();
      expect(wanted(demand), ['a:3', 'a:4']);
      expect(demand.stepOf(a, 4), 1);
      expect(
        demand.stepOf(a, 2),
        isNull,
        reason: 'a frame behind the playhead is not shown again',
      );
    });

    test('🎯a run round the frames selected wants those alone — round to '
        'their first, never past them (playback-plays-the-selected-range)',
        () {
      playhead = 3;
      PlayingDemand selected() => PlayingDemand(
        lap: const PlaybackLap(start: 2, endExclusive: 5),
        loops: () => loops,
        playhead: () => playhead,
        picturesOf: (frame) => [(
          cut: cutOf(a),
          frameIndex: frame,
          paintPaper: true,
          ghosts: FrameGhosts.none,
        )],
        playlistFrameOf: (cutId, frameIndex) => cutId == a ? frameIndex : null,
      );
      expect(wanted(selected()), ['a:3', 'a:4', 'a:2']);
      expect(selected().stepOf(a, 2), 2, reason: 'the frame behind is last');
      expect(selected().stepOf(a, 0), isNull, reason: 'before the lap');
      expect(selected().stepOf(a, 5), isNull, reason: 'past the lap');

      loops = false;
      expect(wanted(selected()), ['a:3', 'a:4'], reason: 'to its end');
    });

    test('stepOf counts on from the playhead as it stands NOW', () {
      playhead = 3;
      final demand = playing();
      expect(demand.stepOf(a, 3), 0);
      expect(demand.stepOf(a, 2), 4, reason: 'the frame just behind is last');

      playhead = 4;
      expect(demand.stepOf(a, 2), 3);
      expect(demand.stepOf(b, 0), isNull, reason: 'a cut it does not show');
      expect(demand.stepOf(a, 5), isNull, reason: 'past the run');
    });

    test('advanced says how far the playhead has moved since it was '
        'asked', () {
      playhead = 1;
      final demand = playing();
      expect(demand.advanced(), 0);

      playhead = 3;
      expect(demand.advanced(), 2);
      expect(demand.advanced(), 0, reason: 'asked again, it has not moved');

      playhead = 0;
      expect(demand.advanced(), 2, reason: '3 → 4 → 0: the lap wraps');
    });

    test('a step back in a run that plays once is a seek: everything walked '
        'is behind it', () {
      loops = false;
      playhead = 3;
      final demand = playing();
      playhead = 1;
      expect(demand.advanced(), 5);
    });

    test('the loop button pressed under a run changes what it wants', () {
      playhead = 3;
      final demand = playing();
      expect(demand.length, 5);
      loops = false;
      expect(demand.length, 2);
      expect(demand.picturesAt(2), isNull);
    });

    test('a run does not stand aside for the editor, and leads by what it '
        'is told — told nothing, its clock waits, and where the walk starts '
        'is the warmer\'s to say', () {
      expect(playing().yieldsToEditing, isFalse);
      expect(playing().leadFor(const Duration(seconds: 1)), isNull);
      expect(
        playing(
          lead: (composeTime) => composeTime.inMilliseconds ~/ 100,
        ).leadFor(const Duration(milliseconds: 250)),
        2,
      );
    });
  });
}
