import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineLaneSelection;
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/theme/lane_curve_palette.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/lane_graph.dart' show LaneGraphMode;
import 'package:anicel/src/ui/timeline/lane_graph_seats.dart'
    show LaneGraphLine;
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/property_lanes_for_row.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show timelineLayerRowHeight;
import 'package:anicel/src/ui/timeline/timeline_lane_graph.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

/// **I-89 ③ — a header graph draws its handles, After Effects' way.**
///
/// A graph shows the handles of the segments beside the keys picked (12-22;
/// ↩️the mock's 5판 wore every ease's always): a value graph on each number
/// that eases by itself — a position, which walks a path, has none — where
/// that side bends the segment (↩️I-89-Q-a put them on a line of one number
/// alone); a press takes one in the 16px disc it is drawn as big as under
/// the hand (H79, after F-262); a handle pulled reads its side back off the
/// point the picture draws, and the key's other side with it where the two
/// are one.
void main() {
  /// Rotation: 0 leaves at Easy Ease (and arrives at one from nowhere), 6
  /// arrives at a half-way ease and leaves straight, 12 arrives smooth and
  /// holds, 18 arrives at a quick ease after the hold and leaves at one
  /// toward nowhere. Position eases both ways.
  final track = TransformTrack.empty().copyWith(
    rotation: PropertyTrack<double>()
        .withKey(0, 0, incoming: const EaseSide(), outgoing: const EaseSide())
        .withKey(6, 30, incoming: const EaseSide(influence: 0.5, speed: 1))
        .withKey(12, 10, incoming: KeySide.auto, outgoing: KeyExit.hold)
        .withKey(
          18,
          40,
          incoming: const EaseSide(influence: 0.25, speed: 2),
          outgoing: const EaseSide(),
        ),
    position: PropertyTrack<CanvasPoint>()
        .withKey(0, CanvasPoint(x: 0, y: 0), outgoing: const EaseSide())
        .withKey(8, CanvasPoint(x: 40, y: 20), incoming: const EaseSide()),
  );
  final layer = Layer(
    id: const LayerId('a'),
    name: 'A',
    frames: const [],
    transformTrack: track,
  );
  LaneGraphLine lineOf(String laneId, {Layer? on}) {
    final row = on ?? layer;
    final lanes = propertyLanesForRow(
      layer: row,
      rows: [row],
      expandedGroupKeys: {
        laneGroupKey(row.id, transformGroupHeaderLane.laneId),
      },
      valueSourceAt: (frame) => (layer: row, frame: frame),
      poseCentre: const CanvasSize(width: 400, height: 300),
      hasPlugin: null,
      pluginOutcomes: null,
    );
    return (
      layer: row,
      lane: lanes.firstWhere((lane) => lane.laneId == laneId),
      reach: null,
    );
  }

  /// A cell no whole number of pixels, so the middles the keys stand on are
  /// not a cell apart everywhere.
  const cell = 13.7;
  late ValueNotifier<TimelineFrameGeometry> geometry;
  late ValueNotifier<int> bucket;

  /// The layer's keys from [start] on, up to [end], picked on every lane.
  TimelineLaneSelection picked(int start, int end) => TimelineLaneSelection(
    layerId: layer.id,
    laneId: 'rotation',
    startIndex: start,
    endIndexExclusive: end,
    laneIds: const ['anchor-point', 'position', 'scale', 'rotation'],
  );

  /// A selection of [picks] for a painter to read, or of nothing.
  ValueNotifier<TimelineLaneSelection?> picking(TimelineLaneSelection? picks) {
    final selection = ValueNotifier<TimelineLaneSelection?>(picks);
    addTearDown(selection.dispose);
    return selection;
  }

  setUp(() {
    geometry = ValueNotifier(
      const TimelineFrameGeometry(
        viewExtentPx: 48 * cell,
        frameCellExtent: cell,
        frameStartIndex: 0,
        frameEndIndexExclusive: 48,
      ),
    );
    bucket = ValueNotifier(0);
  });
  tearDown(() {
    geometry.dispose();
    bucket.dispose();
  });

  TimelineLaneGraphPainter painterOf(
    List<LaneGraphLine> own, {
    List<LaneGraphLine> guests = const [],
    LaneGraphMode mode = LaneGraphMode.value,
    Axis axis = Axis.horizontal,
    Map<String, LaneGraphFit> held = const {},
    ValueNotifier<TimelineLaneSelection?>? selection,
  }) => TimelineLaneGraphPainter(
    own: own,
    guests: guests,
    mode: mode,
    held: held,
    // Every key picked, where a test says nothing of it.
    selection: selection ?? picking(picked(0, 48)),
    frameAxis: (
      geometry: geometry,
      windowBucket: bucket,
      axis: axis,
      laneExtent: timelineLayerRowHeight,
      playhead: null,
      frameCount: 0,
    ),
  );

  Size sizeFor(Axis axis) => sizeAlong(axis, along: 48 * cell, across: 196);

  /// [at] read back along and across the graph.
  ({double time, double across}) readOf(Offset at, Axis axis) => (
    time: laneGraphTimeAt(partAlong(axis, at), geometry.value),
    across: partAcross(axis, at),
  );

  EaseSide sideOf(LaneGraphHandle handle) {
    final key = track.rotation.keyAt(handle.frame)!;
    return (handle.leaving ? key.outgoing : key.incoming) as EaseSide;
  }

  /// The sides of Rotation's keys that ease toward the key beside them — a
  /// hold's arriving one too — and every side a handle stands for with all
  /// its keys picked: a straight one's and a smooth one's as well, none
  /// toward nowhere and none for a hold.
  const eased = [(0, true), (6, false), (18, false)];
  const everySide = [
    (0, true),
    (6, false),
    (6, true),
    (12, false),
    (18, false),
  ];

  /// Of [handles], the one of the key on [frame] that says [leaving].
  LaneGraphHandle handleOf(
    List<LaneGraphHandle> handles,
    int frame, {
    required bool leaving,
  }) => handles.singleWhere(
    (handle) => handle.frame == frame && handle.leaving == leaving,
  );

  // 🔬After Effects 2027, by eye (12-22): nothing picked, a graph has no
  // handle; a key picked has its own two and each neighbour's that leans
  // toward it.
  for (final mode in LaneGraphMode.values) {
    test('a graph shows the handles of the segments beside the keys picked — '
        'read as they are picked, on the picture that stands — '
        '${mode.name}', () {
      final picks = picking(null);
      final painter = painterOf(
        [lineOf('rotation')],
        mode: mode,
        selection: picks,
      );
      List<(int, bool)> sidesWith(TimelineLaneSelection? selection) {
        picks.value = selection;
        return [
          for (final handle in painter.handlesIn(sizeFor(Axis.horizontal)))
            (handle.frame, handle.leaving),
        ];
      }

      expect(sidesWith(null), isEmpty);
      expect(sidesWith(picked(0, 1)), [(0, true), (6, false)]);
      expect(
        sidesWith(picked(6, 7)),
        [(0, true), (6, false), (6, true), (12, false)],
        reason: 'its own two, a straight one\'s too, and its neighbours\' '
            'that lean toward it — the smooth one\'s',
      );
      expect(
        sidesWith(picked(12, 13)),
        [(12, false), (18, false)],
        reason: 'no handle on a straight side of a key not picked, and none '
            'on its hold',
      );
      expect(sidesWith(picked(18, 19)), [(18, false)]);
      expect(sidesWith(picked(0, 48)), everySide);
      expect(sidesWith(picked(1, 6)), isEmpty, reason: 'no key among them');
    });
  }

  test('a handle stands where its side bends the segment, its stem from the '
      'key\'s mark', () {
    final handles = painterOf([
      lineOf('rotation'),
    ]).handlesIn(sizeFor(Axis.horizontal));
    final (leaving, arriving, afterTheHold) = (
      handleOf(handles, 0, leaving: true),
      handleOf(handles, 6, leaving: false),
      handleOf(handles, 18, leaving: false),
    );

    final easy = readOf(leaving.at, Axis.horizontal);
    expect(easy.time, closeTo(2, 1e-9), reason: 'a third of 0 to 6');
    expect(easy.across, closeTo(leaving.across.from, 1e-9), reason: 'still');
    expect(readOf(leaving.key, Axis.horizontal).time, closeTo(0, 1e-9));
    expect(leaving.key.dy, closeTo(leaving.across.from, 1e-9));

    final half = readOf(arriving.at, Axis.horizontal);
    expect(half.time, closeTo(3, 1e-9), reason: 'half of 0 to 6, from 6');
    expect(
      half.across,
      closeTo(
        arriving.across.to - 0.5 * (arriving.across.to - arriving.across.from),
        1e-9,
      ),
      reason: 'arriving at the average speed',
    );
    expect(readOf(arriving.key, Axis.horizontal).time, closeTo(6, 1e-9));
    expect(arriving.key.dy, closeTo(arriving.across.to, 1e-9));

    final quick = readOf(afterTheHold.at, Axis.horizontal);
    expect(quick.time, closeTo(18 - 0.25 * 6, 1e-9));
    expect(
      quick.across,
      closeTo(
        afterTheHold.across.to -
            0.25 * 2 * (afterTheHold.across.to - afterTheHold.across.from),
        1e-9,
      ),
      reason: 'at twice the average',
    );
  });

  List<(int, bool)> drawnSides({double cellExtent = cell}) => [
    for (final handle in painterOf([lineOf('rotation')]).handlesIn(
      sizeAlong(Axis.horizontal, along: 48 * cellExtent, across: 196),
    ))
      (handle.frame, handle.leaving),
  ];

  test('a segment the window shows some of keeps its handles, though a key '
      'of it stands outside the window', () {
    // Cells wide enough for eight frames to a window's step, two cells
    // overscan ([timelineFrameWindowSpanFor]).
    const wide = 64.7;
    expect(timelineFrameWindowSpanFor(wide), 8, reason: '⛔전제');
    geometry.value = const TimelineFrameGeometry(
      viewExtentPx: 48 * wide,
      frameCellExtent: wide,
      frameStartIndex: 0,
      frameEndIndexExclusive: 48,
    );
    bucket.value = 2;
    expect(
      painterOf([lineOf('rotation')]).visibleFrameWindow().startIndex,
      14,
      reason: '⛔전제',
    );
    expect(
      drawnSides(cellExtent: wide),
      [(18, false)],
      reason: '12 to 18 shows; 0 to 6 and 6 to 12 do not',
    );

    bucket.value = 0;
    geometry.value = const TimelineFrameGeometry(
      viewExtentPx: 48 * cell,
      frameCellExtent: cell,
      frameStartIndex: 0,
      frameEndIndexExclusive: 15,
    );
    expect(
      drawnSides(),
      everySide,
      reason: 'the window ends at 15, inside 12 to 18',
    );
  });

  test('a zoom, a scroll or a taller graph reads its handles again — each '
      'of them alone', () {
    final size = sizeFor(Axis.horizontal);
    final painter = painterOf([lineOf('rotation')]);
    List<Offset> drawn(TimelineLaneGraphPainter painter, Size size) => [
      for (final handle in painter.handlesIn(size)) handle.at,
    ];
    const all = (startIndex: 0, endIndexExclusive: 48);
    final before = drawn(painter, size);
    expect(painter.visibleFrameWindow(), all, reason: '⛔전제');

    // A zoom the window does not see: the cut's 48 frames bound it at
    // either zoom.
    geometry.value = const TimelineFrameGeometry(
      viewExtentPx: 48 * cell,
      frameCellExtent: 14,
      frameStartIndex: 0,
      frameEndIndexExclusive: 48,
    );
    expect(painter.visibleFrameWindow(), all, reason: '⛔전제');
    expect(drawn(painterOf([lineOf('rotation')]), size), isNot(before));
    expect(drawn(painter, size), drawn(painterOf([lineOf('rotation')]), size));

    final taller = Size(size.width, size.height + 40);
    expect(
      drawn(painter, taller),
      drawn(painterOf([lineOf('rotation')]), taller),
    );

    expect(drawn(painter, size), isNotEmpty, reason: '⛔전제');
    // Seven frames to a step at this zoom: the window from 33 on.
    bucket.value = 5;
    expect(painter.handlesIn(size), isEmpty, reason: 'past every segment');
  });

  test('no handle in a value graph on a line that walks a path: its ease '
      'paces it along the way, and bends no number by itself', () {
    expect(
      painterOf([lineOf('position')]).handlesIn(sizeFor(Axis.horizontal)),
      isEmpty,
    );
  });

  group('a side that is no ease offers its handle while its key is picked —', () {
    for (final mode in LaneGraphMode.values) {
      test('it stands where it bends the line as it is, and let go of there '
          'it makes an ease that bends it the same — ${mode.name}', () {
        final size = sizeFor(Axis.horizontal);
        final painter = painterOf([lineOf('rotation')], mode: mode);
        final made = [
          for (final handle in painter.handlesIn(size))
            if (!eased.contains((handle.frame, handle.leaving))) handle,
        ];
        // Each a sixth of the way: the straight side at the average speed,
        // the smooth one at its neighbours' — from 30 to 40 across both its
        // ways, up through a value that came down to it. A speed graph lays
        // the reach on half its segment.
        expect(
          [
            for (final handle in made)
              readOf(handle.at, Axis.horizontal).time,
          ],
          switch (mode) {
            LaneGraphMode.value => [closeTo(7, 1e-9), closeTo(11, 1e-9)],
            LaneGraphMode.speed => [closeTo(6.5, 1e-9), closeTo(11.5, 1e-9)],
          },
        );
        final range = painter.fits.values.single.ranges.single;
        double acrossAt(double value) => laneGraphAcross(
          value,
          range,
          painter.depthIn(size),
          Axis.horizontal,
        );
        final (from, to) = switch (mode) {
          LaneGraphMode.value => (30 - 20 / 6, 10 - 10 / 12),
          LaneGraphMode.speed => (-20 / 6, 10 / 12),
        };
        expect(made.first.at.dy, closeTo(acrossAt(from), 1e-9));
        expect(made.last.at.dy, closeTo(acrossAt(to), 1e-9));

        var written = track.rotation;
        for (final handle in made) {
          final edit = laneGraphPull(
            handle,
            handle.at,
            along: (frames: geometry.value, axis: Axis.horizontal),
          );
          final key = written.keyAt(handle.frame)!;
          final sides = edit.applyTo(
            incoming: key.incoming,
            outgoing: key.outgoing,
          );
          expect(
            handle.leaving ? sides.outgoing : sides.incoming,
            isA<EaseSide>(),
          );
          written = written.withKey(
            handle.frame,
            key.value,
            incoming: sides.incoming,
            outgoing: sides.outgoing,
          );
        }
        double valueOf(PropertyTrack<double> keys, double time) =>
            keys.resolveAtTime(
              time: time,
              orElse: () => 0,
              space: doubleKeySpace,
            );
        for (var time = 0.0; time <= 18; time += 0.5) {
          expect(
            valueOf(written, time),
            closeTo(valueOf(track.rotation, time), 1e-9),
            reason: '$time',
          );
        }
        expect(
          written.keyAt(12)!.outgoing,
          KeyExit.hold,
          reason: 'the other side is not this handle\'s',
        );
      });
    }

    test('level, it reads no speed off the hand and leaves the line level: '
        'its pull takes the influence alone', () {
      final handle = painterOf([
        lineOf(
          'rotation',
          on: layer.copyWith(
            transformTrack: TransformTrack.empty().copyWith(
              rotation: PropertyTrack<double>().withKey(0, 10).withKey(6, 10),
            ),
          ),
        ),
      ], selection: picking(picked(0, 1))).handlesIn(
        sizeFor(Axis.horizontal),
      ).single;
      final edit = laneGraphPull(
        handle,
        Offset(laneGraphAlong(3, geometry.value), handle.at.dy - 40),
        along: (frames: geometry.value, axis: Axis.horizontal),
      );
      expect(edit.outgoing!.speed, isNull);
      final side = edit.applyTo(
        incoming: KeySide.linear,
        outgoing: KeySide.linear,
      ).outgoing as EaseSide;
      expect(side.influence, closeTo(0.5, 1e-9));
      expect(side.speed, 1, reason: 'as it was: the average');
    });

    test('none toward a key on the very next frame: nothing between the two '
        'to bend — one frame on, there is', () {
      TimelineLaneGraphPainter upTo(int next) => painterOf([
        lineOf(
          'rotation',
          on: layer.copyWith(
            transformTrack: TransformTrack.empty().copyWith(
              rotation: PropertyTrack<double>()
                  .withKey(6, 30)
                  .withKey(next, 10),
            ),
          ),
        ),
      ]);
      expect(upTo(7).handlesIn(sizeFor(Axis.horizontal)), isEmpty);
      expect(upTo(8).handlesIn(sizeFor(Axis.horizontal)), hasLength(2));
    });
  });

  group('a scale\'s two numbers each take the handles of its one side —', () {
    const ease = EaseSide(influence: 0.5, speed: 0.5);
    final scaled = layer.copyWith(
      transformTrack: TransformTrack.empty().copyWith(
        scale: PropertyTrack<CanvasPoint>()
            .withKey(0, CanvasPoint(x: 1, y: 2), outgoing: ease)
            .withKey(10, CanvasPoint(x: 2, y: 1.2)),
      ),
    );

    for (final axis in Axis.values) {
      test('each where it bends that number, on that number\'s own range — '
          'on the ${axis.name} graph', () {
        final size = sizeFor(axis);
        final painter = painterOf(
          [lineOf('scale', on: scaled)],
          axis: axis,
          selection: picking(picked(0, 1)),
        );
        final handles = painter.handlesIn(size);
        expect(
          [for (final handle in handles) (handle.part, handle.frame)],
          [(0, 0), (1, 0)],
        );
        // Half as fast as the way on average, half the way along: a quarter
        // of it up.
        for (final (part, from, to) in [(0, 100.0, 200.0), (1, 200.0, 120.0)]) {
          final range = painter.fits.values.single.ranges[part];
          double acrossAt(double value) =>
              laneGraphAcross(value, range, painter.depthIn(size), axis);
          final at = readOf(handles[part].at, axis);
          expect(at.time, closeTo(5, 1e-9), reason: '$part');
          expect(
            at.across,
            closeTo(acrossAt(from + (to - from) / 4), 1e-9),
            reason: '$part',
          );
          expect(
            partAcross(axis, handles[part].key),
            closeTo(acrossAt(from), 1e-9),
            reason: '$part: its stem from its own number\'s mark',
          );
        }
      });
    }

    test('and either pulled writes that one side — read off its own number, '
        'the one that falls as the one that rises', () {
      final size = sizeFor(Axis.horizontal);
      final handles = painterOf([
        lineOf('scale', on: scaled),
      ], selection: picking(picked(0, 1))).handlesIn(size);
      expect(handles, hasLength(2), reason: '⛔전제');
      for (final handle in handles) {
        final edit = laneGraphPull(
          handle,
          handle.at,
          along: (frames: geometry.value, axis: Axis.horizontal),
        );
        expect(edit.outgoing!.influence, closeTo(ease.influence, 1e-9));
        expect(edit.outgoing!.speed, closeTo(ease.speed, 1e-9));
        expect(edit.incoming, isNull);
      }
    });

    test('two handles of one side are told apart by their number: the hand '
        'on one draws that one big', () {
      final handles = painterOf([
        lineOf('scale', on: scaled),
      ], selection: picking(picked(0, 1))).handlesIn(sizeFor(Axis.horizontal));
      expect({for (final handle in handles) laneGraphHandleName(handle)}, [
        for (final handle in handles) laneGraphHandleName(handle),
      ]);
      expect(handles, hasLength(2));
    });

    test('its speed graph draws one line, and one handle', () {
      expect(
        painterOf(
          [lineOf('scale', on: scaled)],
          mode: LaneGraphMode.speed,
          selection: picking(picked(0, 1)),
        ).handlesIn(sizeFor(Axis.horizontal)).map((handle) => handle.part),
        [0],
      );
    });
  });

  test('a press takes a handle in its 16px disc and nowhere round it — '
      'and where two stand as one, the one drawn last', () {
    final size = sizeFor(Axis.horizontal);
    final own = lineOf('rotation');
    // Its keys picked as the own line's are: a lane selection is a layer's.
    final guest = lineOf('rotation');
    expect(guest, isNot(own), reason: '⛔전제');
    final painter = painterOf([own], guests: [guest]);
    final handle = painter.handlesIn(size).first;
    // 🗣️H79-Q2 「16px」. ↩️The mock's circle, 4.5 round, and half its 1.6
    // ink outside it (F-262).
    const reach = 8.0;

    expect(painter.handleAt(handle.at, size)?.line, guest);
    expect(
      painter.handleAt(handle.at + const Offset(0, reach - 0.05), size),
      isNotNull,
    );
    expect(
      painter.handleAt(handle.at + const Offset(0, reach + 0.05), size),
      isNull,
      reason: 'H79: the disc it is drawn as big as under the hand',
    );
    expect(
      painterOf([own]).handleAt(handle.at, size)?.line,
      own,
      reason: '⛔전제: the own line takes it alone',
    );
  });

  test('handles are drawn over the marks as the mock draws them — a stem '
      'from the key, a circle of the surface ringed in the accent — inside '
      'the graph\'s own box', () {
    final size = sizeFor(Axis.horizontal);
    // One key picked: a box round several has a circle of its own.
    final painter = painterOf([
      lineOf('rotation'),
    ], selection: picking(picked(0, 1)));
    final handle = painter.handlesIn(size).first;

    expect(
      (Canvas canvas) => painter.paint(canvas, size),
      paints
        ..clipRect(rect: Offset.zero & size)
        ..line(
          p1: handle.key,
          p2: handle.at,
          strokeWidth: 1,
          color: AppColors.textDim,
        )
        ..circle(
          x: handle.at.dx,
          y: handle.at.dy,
          radius: 4.5,
          color: AppColors.surface,
        )
        ..circle(
          x: handle.at.dx,
          y: handle.at.dy,
          radius: 4.5,
          // 1.6, as a paint holds it.
          strokeWidth: (Paint()..strokeWidth = 1.6).strokeWidth,
          style: PaintingStyle.stroke,
          color: AppColors.accent,
        ),
    );
  });

  // 🗣️유저 2026-11-24 (H79): 「평소엔 작다가(인식박스크기는 동일)
  // 호버되있거나 조작중에 인식박스크기만큼 커지도록」 · H79-Q1 「동그란 점도
  // 같이」.
  test('🎯the handle the hand is on is drawn as big as it is taken — the '
      'others at rest', () {
    final size = sizeFor(Axis.horizontal);
    final handles = painterOf([lineOf('rotation')]).handlesIn(size);
    final hand = ValueNotifier<Object?>(laneGraphHandleName(handles.first));
    addTearDown(hand.dispose);
    final painter = TimelineLaneGraphPainter(
      own: [lineOf('rotation')],
      guests: const [],
      selection: picking(picked(0, 48)),
      underHand: hand,
      frameAxis: (
        geometry: geometry,
        windowBucket: bucket,
        axis: Axis.horizontal,
        laneExtent: timelineLayerRowHeight,
        playhead: null,
        frameCount: 0,
      ),
    );
    // Its disc across 16, its 1.6 ink inside.
    const grown = (16 - 1.6) / 2;
    expect(
      (Canvas canvas) => painter.paint(canvas, size),
      _drawsCircle(handles.first.at, grown),
    );
    expect(
      (Canvas canvas) => painter.paint(canvas, size),
      isNot(_drawsCircle(handles.last.at, grown)),
    );
  });

  // 🗣️H79 「조작중에 인식박스크기만큼」 — 검증 2026-11-26: the speed graph's
  // key knob was 16px pressed and 10px once the drag moved it.
  for (final mode in LaneGraphMode.values) {
    test('🎯the handle in hand is still the one drawn big once its pull has '
        'written its side — on the ${mode.name} graph', () {
      final size = sizeFor(Axis.horizontal);
      final before = painterOf([
        lineOf('rotation'),
      ], mode: mode).handlesIn(size).first;
      final pulled = Layer(
        id: layer.id,
        name: layer.name,
        frames: const [],
        transformTrack: track.copyWith(
          rotation: track.rotation.withKey(
            before.frame,
            0,
            incoming: const EaseSide(),
            outgoing: const EaseSide(influence: 0.6, speed: 0.5),
          ),
        ),
      );
      final hand = ValueNotifier<Object?>(laneGraphHandleName(before));
      addTearDown(hand.dispose);
      final painter = TimelineLaneGraphPainter(
        own: [lineOf('rotation', on: pulled)],
        guests: const [],
        mode: mode,
        selection: picking(picked(0, 48)),
        underHand: hand,
        frameAxis: (
          geometry: geometry,
          windowBucket: bucket,
          axis: Axis.horizontal,
          laneExtent: timelineLayerRowHeight,
          playhead: null,
          frameCount: 0,
        ),
      );
      final after = painter.handlesIn(size).first;
      expect(
        (after.frame, after.leaving, after.at == before.at),
        (before.frame, before.leaving, false),
        reason: '⛔전제: the pull moved the very handle',
      );
      expect(
        (Canvas canvas) => painter.paint(canvas, size),
        _drawsCircle(after.at, (16 - 1.6) / 2),
      );
    });
  }

  for (final axis in Axis.values) {
    test('pulled to where it stands, a handle writes what it is — on the '
        '${axis.name} graph, at a zoom whose cells are no whole pixels', () {
      final size = sizeFor(axis);
      final handles = [
        for (final handle in painterOf([
          lineOf('rotation'),
        ], axis: axis).handlesIn(size))
          if (eased.contains((handle.frame, handle.leaving))) handle,
      ];
      expect(handles, hasLength(3), reason: '⛔전제');
      for (final handle in handles) {
        final edit = laneGraphPull(
          handle,
          handle.at,
          along: (frames: geometry.value, axis: axis),
        );
        final written = handle.leaving ? edit.outgoing : edit.incoming;
        final side = sideOf(handle);
        final reason = '${handle.frame} ${handle.leaving ? 'out' : 'in'}';
        expect(
          written!.influence,
          closeTo(side.influence, 1e-9),
          reason: reason,
        );
        expect(written.speed, closeTo(side.speed, 1e-9), reason: reason);
        expect(
          handle.leaving ? edit.incoming : edit.outgoing,
          isNull,
          reason: 'the other side is not this handle\'s',
        );
        expect(written.side, isNull, reason: 'it picks no kind');
      }
    });
  }

  test('the time read off a point of the picture is the time the picture '
      'draws there — though its cells, no whole pixels, are each a pixel '
      'off their zoom\'s width here and there', () {
    final frames = geometry.value;
    final end = laneGraphAlong(48, frames);
    final off = [
      for (var along = -10.0; along < end; along += 0.05)
        if ((laneGraphAlong(laneGraphTimeAt(along, frames), frames) - along)
                .abs() >
            1e-9)
          along,
    ];
    expect(off, isEmpty);
  });

  test('a pull reads the time along and the height across off the picture '
      '— held to the segment\'s own reach', () {
    final size = sizeFor(Axis.horizontal);
    final handle = painterOf([lineOf('rotation')]).handlesIn(size).first;
    final rise = handle.across.to - handle.across.from;
    final edit = laneGraphPull(
      handle,
      Offset(
        laneGraphAlong(3, geometry.value),
        handle.across.from + 0.25 * rise,
      ),
      along: (frames: geometry.value, axis: Axis.horizontal),
    );
    expect(edit.outgoing!.influence, closeTo(0.5, 1e-9));
    expect(edit.outgoing!.speed, closeTo(0.5, 1e-9));

    final past = laneGraphPull(
      handle,
      Offset(laneGraphAlong(9, geometry.value), handle.across.from),
      along: (frames: geometry.value, axis: Axis.horizontal),
    );
    expect(past.outgoing!.influence, 1, reason: 'never past the next key');
    final back = laneGraphPull(
      handle,
      Offset(laneGraphAlong(-2, geometry.value), handle.across.from),
      along: (frames: geometry.value, axis: Axis.horizontal),
    );
    expect(back.outgoing!.influence, EaseSide.leastInfluence);
  });

  test('a segment between two keys of one value has no height to read a '
      'speed off: its pull takes the influence alone', () {
    final level = layer.copyWith(
      transformTrack: TransformTrack.empty().copyWith(
        rotation: PropertyTrack<double>()
            .withKey(
              0,
              10,
              outgoing: const EaseSide(influence: 0.4, speed: 2),
            )
            .withKey(6, 10),
      ),
    );
    final size = sizeFor(Axis.horizontal);
    final handle = painterOf([
      lineOf('rotation', on: level),
    ], selection: picking(picked(0, 1))).handlesIn(size).single;
    final edit = laneGraphPull(
      handle,
      handle.at + const Offset(0, -40),
      along: (frames: geometry.value, axis: Axis.horizontal),
    );
    expect(edit.outgoing!.influence, closeTo(0.4, 1e-9));
    expect(edit.outgoing!.speed, isNull);
  });

  test('a leaving handle\'s pull is a write a held side takes, and leaves '
      'held — the range it covers may hold one', () {
    final size = sizeFor(Axis.horizontal);
    final handle = painterOf([lineOf('rotation')]).handlesIn(size).first;
    final edit = laneGraphPull(
      handle,
      handle.at,
      along: (frames: geometry.value, axis: Axis.horizontal),
    );
    expect(
      edit.applyTo(incoming: KeySide.linear, outgoing: KeyExit.hold),
      (incoming: KeySide.linear, outgoing: KeyExit.hold),
    );
  });

  test('held, a picture draws its lines to what they were fitted to when the '
      'handle was taken — refitted to the bend, a line would slide from '
      'under the hand', () {
    LaneGraphRange rangeOf(TimelineLaneGraphPainter painter) =>
        painter.fits.values.single.ranges.single;
    final before = painterOf([lineOf('rotation')]);
    final bent = layer.copyWith(
      transformTrack: track.copyWith(
        rotation: track.rotation.withKey(
          0,
          0,
          outgoing: const EaseSide(influence: 1, speed: 3),
        ),
      ),
    );
    expect(
      rangeOf(painterOf([lineOf('rotation', on: bent)])).high,
      greaterThan(rangeOf(before).high),
      reason: '⛔전제: the bend reaches past the range the line had',
    );
    expect(
      rangeOf(
        painterOf([lineOf('rotation', on: bent)], held: before.fits),
      ),
      rangeOf(before),
    );
  });

  /// **I-89-Q5 B — a speed graph's handles (유저 2026-10-12: 「속도 보기에도
  /// 핸들(AE 식)」):** AE's speed graph — a side's handle half as far along as
  /// it reaches and as high as the speed it moves at by its key, on a line of
  /// any numbers, a point's along its path.
  group('a speed graph', () {
    final size = sizeFor(Axis.horizontal);
    TimelineLaneGraphPainter speedOf(
      LaneGraphLine line, {
      Axis axis = Axis.horizontal,
      TimelineLaneSelection? picks,
    }) => painterOf(
      [line],
      mode: LaneGraphMode.speed,
      axis: axis,
      selection: picks == null ? null : picking(picks),
    );

    /// Where [speed] stands across [painter]'s one line, on the timeline.
    double acrossAt(TimelineLaneGraphPainter painter, double speed) =>
        laneGraphAcross(
          speed,
          painter.fits.values.single.ranges.single,
          painter.depthIn(size),
          Axis.horizontal,
        );

    Layer withTrack(TransformTrack track) =>
        layer.copyWith(transformTrack: track);

    test('draws the handles of a line of any numbers, a point\'s too', () {
      expect(
        [
          for (final handle in speedOf(lineOf('position')).handlesIn(size))
            (handle.frame, handle.leaving),
        ],
        [(0, true), (8, false)],
      );
    });

    // 🔬After Effects 2027, by eye (12-22): both of a segment's handles at
    // all their reach meet in its middle.
    test('a handle stands half as far along as its side reaches and as high '
        'as the speed it moves at by its key — its segment\'s average times '
        'its speed — its stem level from the key', () {
      final painter = speedOf(lineOf('rotation'));
      final handles = painter.handlesIn(size);
      // 30 over 0 to 6, and 30 over 12 to 18 — the hold's as if it did not
      // hold, as a run is placed: 5 a frame each.
      for (final ((frame, leaving), time, speed) in [
        (eased[0], 1.0, 0.0),
        (eased[1], 4.5, 5.0),
        (eased[2], 17.25, 10.0),
      ]) {
        final handle = handleOf(handles, frame, leaving: leaving);
        final reason = '${handle.frame} ${handle.leaving ? 'out' : 'in'}';
        final at = readOf(handle.at, Axis.horizontal);
        expect(at.time, closeTo(time, 1e-9), reason: reason);
        expect(
          at.across,
          closeTo(acrossAt(painter, speed), 1e-9),
          reason: reason,
        );
        final key = readOf(handle.key, Axis.horizontal);
        expect(key.time, closeTo(handle.frame, 1e-9), reason: reason);
        expect(key.across, closeTo(at.across, 1e-9), reason: '$reason level');
        expect(handle.across.from, closeTo(acrossAt(painter, 0), 1e-9));
        expect(handle.across.to, closeTo(acrossAt(painter, 5), 1e-9));
      }
    });

    test('a handle stands on the line it pulls: by its key the line moves '
        'at the handle\'s speed', () {
      final line = lineOf('rotation');
      final curve = line.lane.curve!;
      final painter = speedOf(line);
      // 18's side comes after a hold, whose line lies still to the jump.
      for (final handle in painter.handlesIn(size).take(2)) {
        final (:from, :to) = handle.frames;
        double drawnAt(double time) =>
            laneGraphSpeedAt(curve, time, from: from, to: to);
        final key = readOf(handle.key, Axis.horizontal).across;
        // Read off the line a step inside its stretch, and on the key.
        for (final (time, near) in [
          (handle.frame + (handle.leaving ? 0.01 : -0.01), 1.0),
          (handle.frame.toDouble(), 1e-6),
        ]) {
          expect(
            key,
            closeTo(acrossAt(painter, drawnAt(time)), near),
            reason: '$time',
          );
        }
      }
    });

    // Card `a-smooth-key-at-a-peak-is-bent` (검증/서피스 12-23).
    test('🚨a smooth key at a peak is marked once: it is come to and left at '
        'one speed, as high as both its handles', () {
      final peak = withTrack(
        TransformTrack.empty().copyWith(
          rotation: PropertyTrack<double>()
              .withKey(0, 0)
              .withKey(
                6,
                90,
                incoming: KeySide.auto,
                outgoing: KeySide.auto,
              )
              .withKey(11, 40),
        ),
      );
      final painter = speedOf(
        lineOf('rotation', on: peak),
        picks: picked(6, 7),
      );
      final marks = [
        for (final key in painter.keysIn(size))
          if (key.frame == 6) readOf(key.at, Axis.horizontal).across,
      ];
      expect(marks, [closeTo(acrossAt(painter, 40 / 11), 1e-6)]);
      final handles = [
        for (final handle in painter.handlesIn(size))
          if (handle.frame == 6) readOf(handle.at, Axis.horizontal).across,
      ];
      expect(handles, [
        closeTo(marks.single, 1e-6),
        closeTo(marks.single, 1e-6),
      ]);
    });

    test('a point\'s average is how far it walks its path over the frames '
        'it takes — a bent path\'s farther than the line between its '
        'keys — each segment its own', () {
      const ease = EaseSide(influence: 0.5, speed: 1);
      final bent = withTrack(
        TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>()
              .withKey(0, CanvasPoint(x: 0, y: 0), outgoing: ease)
              .withKey(8, CanvasPoint(x: 80, y: 0), path: KeyPath.auto)
              .withKey(16, CanvasPoint(x: 80, y: 60), incoming: ease),
        ),
      );
      final position = bent.transformTrack.position;
      final lengths = [
        for (final from in [0, 8]) position.wayFrom(from, pathKeySpace)!,
      ];
      expect(lengths.first.length, greaterThan(80), reason: '⛔전제: bent');
      expect(lengths.last.length, greaterThan(60), reason: '⛔전제: bent');
      final painter = speedOf(lineOf('position', on: bent));
      final handles = painter.handlesIn(size);
      for (final (handle, way, time) in [
        (handleOf(handles, 0, leaving: true), lengths.first, 2.0),
        (handleOf(handles, 16, leaving: false), lengths.last, 14.0),
      ]) {
        final at = readOf(handle.at, Axis.horizontal);
        expect(at.time, closeTo(time, 1e-9));
        expect(at.across, closeTo(acrossAt(painter, way.length / 8), 1e-9));
      }
    });

    // An anchor point's keys walk a path too (anchor-walks-a-path).
    for (final laneId in ['position', 'anchor-point']) {
      test('a run through roving keys is one segment: its handles are its '
          'timed ends\', paced by the whole way — $laneId', () {
        const ease = EaseSide(influence: 0.5, speed: 1);
        final keys = PropertyTrack<CanvasPoint>()
            .withKey(0, CanvasPoint(x: 0, y: 0), outgoing: ease)
            .withKey(
              8,
              CanvasPoint(x: 80, y: 0),
              incoming: ease,
              outgoing: ease,
            )
            .withKey(16, CanvasPoint(x: 80, y: 60), incoming: ease)
            .withKeysRoving(frames: {8}, roving: true);
        final roving = withTrack(
          laneId == 'position'
              ? TransformTrack.empty().copyWith(position: keys)
              : TransformTrack.empty().copyWith(anchorPoint: keys),
        );
        final painter = speedOf(lineOf(laneId, on: roving));
        final handles = painter.handlesIn(size);
        expect(
          [
            for (final handle in handles)
              (handle.frame, handle.leaving, handle.frames),
          ],
          [(0, true, (from: 0, to: 16)), (16, false, (from: 0, to: 16))],
          reason: 'none on the roving key',
        );
        expect(
          readOf(handles.first.at, Axis.horizontal).across,
          closeTo(acrossAt(painter, (80 + 60) / 16), 1e-9),
        );
        final marks = [
          for (final key in painter.keysIn(size))
            (key.frame, readOf(key.at, Axis.horizontal).across),
        ];
        // Four sevenths of the way in: past frame 9, the nearest it stands.
        expect([for (final (frame, _) in marks) frame], [0, 9, 16]);
        for (final (frame, across) in marks) {
          expect(
            across,
            closeTo(acrossAt(painter, (80 + 60) / 16), 1),
            reason: 'as fast by $frame as all along the run',
          );
        }
      });
    }

    test('a pair of numbers that walks no path averages the line between '
        'its keys — a scale\'s, as it reads them', () {
      final scaled = withTrack(
        TransformTrack.empty().copyWith(
          scale: PropertyTrack<CanvasPoint>()
              .withKey(
                0,
                CanvasPoint(x: 1, y: 1),
                outgoing: const EaseSide(influence: 0.5, speed: 1),
              )
              .withKey(10, CanvasPoint(x: 1.3, y: 1.4)),
        ),
      );
      final painter = speedOf(
        lineOf('scale', on: scaled),
        picks: picked(0, 1),
      );
      expect(
        readOf(painter.handlesIn(size).single.at, Axis.horizontal).across,
        closeTo(acrossAt(painter, 50 / 10), 1e-9),
      );
    });

    for (final axis in Axis.values) {
      test('pulled to where it stands, a handle writes what it is — on the '
          '${axis.name} graph', () {
        final handles = [
          for (final handle in speedOf(
            lineOf('rotation'),
            axis: axis,
          ).handlesIn(sizeFor(axis)))
            if (eased.contains((handle.frame, handle.leaving))) handle,
        ];
        expect(handles, hasLength(3), reason: '⛔전제');
        for (final handle in handles) {
          final edit = laneGraphPull(
            handle,
            handle.at,
            along: (frames: geometry.value, axis: axis),
          );
          final written = handle.leaving ? edit.outgoing : edit.incoming;
          final side = sideOf(handle);
          final reason = '${handle.frame} ${handle.leaving ? 'out' : 'in'}';
          expect(
            written!.influence,
            closeTo(side.influence, 1e-9),
            reason: reason,
          );
          expect(written.speed, closeTo(side.speed, 1e-9), reason: reason);
          expect(handle.leaving ? edit.incoming : edit.outgoing, isNull);
        }
      });
    }

    test('a pull is as fast as the hand is high, and below still the other '
        'way — its reach held as a value graph holds it', () {
      final painter = speedOf(lineOf('rotation'));
      final handle = painter.handlesIn(size).first;
      KeySideEdit pulledTo(double time, double speed) => laneGraphPull(
        handle,
        Offset(laneGraphAlong(time, geometry.value), acrossAt(painter, speed)),
        along: (frames: geometry.value, axis: Axis.horizontal),
      ).outgoing!;

      final half = pulledTo(1.5, 7.5);
      expect(half.influence, closeTo(0.5, 1e-9));
      expect(half.speed, closeTo(1.5, 1e-9), reason: '7.5 against 5 a frame');
      expect(
        pulledTo(3, -2).speed,
        closeTo(-0.4, 1e-9),
        reason: '2 a frame back, against 5 a frame on',
      );
      expect(pulledTo(3, 5).influence, 1, reason: 'all of it, half way');
      expect(pulledTo(3.5, 5).influence, 1, reason: 'and no further');
      expect(pulledTo(-2, 5).influence, EaseSide.leastInfluence);
    });

    test('a side that sets off backward stands below still, on the line '
        '— and goes on as the hand has it', () {
      final back = withTrack(
        TransformTrack.empty().copyWith(
          rotation: PropertyTrack<double>()
              .withKey(
                0,
                0,
                outgoing: const EaseSide(influence: 0.5, speed: -1),
              )
              .withKey(6, 30),
        ),
      );
      final painter = speedOf(
        lineOf('rotation', on: back),
        picks: picked(0, 1),
      );
      final handle = painter.handlesIn(size).single;
      expect(
        readOf(handle.at, Axis.horizontal).across,
        closeTo(acrossAt(painter, -5), 1e-9),
        reason: '5 a frame, the other way',
      );
      double? pulledTo(double speed) => laneGraphPull(
        handle,
        Offset(handle.at.dx, acrossAt(painter, speed)),
        along: (frames: geometry.value, axis: Axis.horizontal),
      ).outgoing!.speed;
      expect(pulledTo(-10), closeTo(-2, 1e-9));
      expect(pulledTo(10), closeTo(2, 1e-9));
    });

    test('a number that falls stands below still, and its handles on its '
        'line — pulled back up over still, they climb', () {
      const ease = EaseSide(influence: 0.5, speed: 1);
      final falls = withTrack(
        TransformTrack.empty().copyWith(
          rotation: PropertyTrack<double>()
              .withKey(0, 30, outgoing: ease)
              .withKey(6, 0),
        ),
      );
      final painter = speedOf(
        lineOf('rotation', on: falls),
        picks: picked(0, 1),
      );
      final range = painter.fits.values.single.ranges.single;
      expect(range.low, closeTo(-5, 1e-9), reason: 'as fast as it falls');
      expect(range.high, 0, reason: 'it never rises: still is at the top');
      final handle = painter.handlesIn(size).single;
      expect(
        readOf(handle.at, Axis.horizontal).across,
        closeTo(acrossAt(painter, -5), 1e-9),
      );
      final up = laneGraphPull(
        handle,
        Offset(handle.at.dx, acrossAt(painter, 2.5)),
        along: (frames: geometry.value, axis: Axis.horizontal),
      );
      expect(up.outgoing!.speed, closeTo(-0.5, 1e-9));
    });

    test('a point shows how fast alone: a side of it set off backward stands '
        'at its speed\'s size and goes on backward, never slower than '
        'still', () {
      final back = withTrack(
        TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>()
              .withKey(
                0,
                CanvasPoint(x: 0, y: 0),
                outgoing: const EaseSide(influence: 0.5, speed: -1),
              )
              .withKey(6, CanvasPoint(x: 30, y: 0)),
        ),
      );
      final painter = speedOf(
        lineOf('position', on: back),
        picks: picked(0, 1),
      );
      final handle = painter.handlesIn(size).single;
      expect(
        readOf(handle.at, Axis.horizontal).across,
        closeTo(acrossAt(painter, 5), 1e-9),
      );
      double? pulledTo(double speed) => laneGraphPull(
        handle,
        Offset(handle.at.dx, acrossAt(painter, speed)),
        along: (frames: geometry.value, axis: Axis.horizontal),
      ).outgoing!.speed;
      expect(pulledTo(10), closeTo(-2, 1e-9));
      expect(pulledTo(-2), closeTo(0, 1e-9));
    });

    test('a way of no length has no height to read a speed off: its pull '
        'takes the influence alone', () {
      final level = withTrack(
        TransformTrack.empty().copyWith(
          rotation: PropertyTrack<double>()
              .withKey(
                0,
                10,
                outgoing: const EaseSide(influence: 0.4, speed: 2),
              )
              .withKey(6, 10),
        ),
      );
      final handle = speedOf(
        lineOf('rotation', on: level),
        picks: picked(0, 1),
      ).handlesIn(size).single;
      final edit = laneGraphPull(
        handle,
        handle.at + const Offset(0, -40),
        along: (frames: geometry.value, axis: Axis.horizontal),
      );
      expect(edit.outgoing!.influence, closeTo(0.4, 1e-9));
      expect(edit.outgoing!.speed, isNull);
    });

    test('a point\'s speed is one line, in its first number\'s colour', () {
      final canvas = TestRecordingCanvas();
      painterOf(
        [lineOf('position')],
        mode: LaneGraphMode.speed,
        selection: picking(null),
      ).paint(canvas, size);
      expect(
        [
          for (final call in canvas.invocations)
            if (call.invocation.memberName == #drawPath &&
                (call.invocation.positionalArguments[1] as Paint).style ==
                    PaintingStyle.stroke)
              (call.invocation.positionalArguments[1] as Paint).color
                  .toARGB32(),
        ],
        [LaneCurvePalette.across.toARGB32()],
      );
    });

    // 🔬After Effects 2027, by eye (12-22): a key stands in its speed graph
    // too — twice, one over the other, where it is left at another speed
    // than it is come to at. ↩️It marked none (the mock's, 5판), and nothing
    // there could be picked to show a handle by.
    test('marks each key at the speed it is come to and the one it is left '
        'at, once where the two are one', () {
      final painter = speedOf(lineOf('rotation'));
      final marks = [
        for (final key in painter.keysIn(size))
          (key.frame, readOf(key.at, Axis.horizontal)),
      ];
      expect([for (final (frame, _) in marks) frame], [0, 6, 6, 12, 12, 18]);
      for (final (index, speed) in [
        (0, 0.0),
        (1, 5.0),
        (2, -20 / 6),
        // Smooth: at the pace from 30 to 40 across its two ways; and held
        // after, still.
        (3, 10 / 12),
        (4, 0.0),
        // Come to at the end of a hold, which goes nowhere.
        (5, 0.0),
      ]) {
        final (frame, at) = marks[index];
        expect(at.time, closeTo(frame, 1e-9), reason: '$index');
        expect(
          at.across,
          closeTo(acrossAt(painter, speed), 1e-6),
          reason: '$index',
        );
      }
    });

    test('boxes no keys round: a box stretches values, and it has none', () {
      expect(speedOf(lineOf('rotation')).pickedIn(size).box, isNull);
      expect(
        painterOf([lineOf('rotation')]).pickedIn(size).box,
        isNotNull,
        reason: '⛔전제: a value graph does',
      );
    });
  });

  /// 🔬After Effects 2027, by hand (12-22): a smooth key's handle pulled
  /// takes the other side's along — across a value graph turned to the same
  /// line at the length it had, across a speed graph as high, as far along as
  /// it was. A key split goes a side at a time.
  group('a key whose two sides are one —', () {
    const smooth = EaseSide(influence: 0.4, speed: 0.5);
    const far = EaseSide(influence: 0.8, speed: 0.5);

    /// Rotation 0 · 30 · [last] on 0 · 6 · 18: 5 a frame each way at 90, so
    /// one speed is one share of either's average.
    Layer rowOf(KeySide arriving, KeyExit leaving, {double last = 90}) =>
        layer.copyWith(
          transformTrack: TransformTrack.empty().copyWith(
            rotation: PropertyTrack<double>()
                .withKey(0, 0)
                .withKey(6, 30, incoming: arriving, outgoing: leaving)
                .withKey(18, last),
          ),
        );

    ({LaneGraphHandle own, LaneGraphHandle twin}) sidesOf(
      Layer row, {
      LaneGraphMode mode = LaneGraphMode.value,
      Axis axis = Axis.horizontal,
      bool leaving = true,
    }) {
      final painter = painterOf(
        [lineOf('rotation', on: row)],
        mode: mode,
        axis: axis,
        selection: picking(picked(6, 7)),
      );
      final size = sizeFor(axis);
      final own = handleOf(painter.handlesIn(size), 6, leaving: leaving);
      return (own: own, twin: painter.twinOf(own, size)!);
    }

    for (final mode in LaneGraphMode.values) {
      test('is said by how it stands: at one speed either way, or smooth; '
          'not a straight side\'s corner — ${mode.name}', () {
        bool one(Layer row) {
          final (:own, :twin) = sidesOf(row, mode: mode);
          final said = laneGraphSidesAreOne(own, twin);
          expect(
            laneGraphSidesAreOne(twin, own),
            said,
            reason: 'asked from either side',
          );
          return said;
        }

        expect(one(rowOf(smooth, smooth)), isTrue);
        expect(one(rowOf(smooth, far)), isTrue, reason: 'however far each');
        expect(
          one(rowOf(smooth, const EaseSide(influence: 0.4, speed: 0.6))),
          isFalse,
        );
        expect(one(rowOf(const EaseSide(), const EaseSide())), isTrue);
        expect(one(rowOf(KeySide.auto, KeySide.auto)), isTrue);
        for (final last in [4000.0, 10.0]) {
          expect(
            one(rowOf(KeySide.auto, KeySide.auto, last: last)),
            isTrue,
            reason: 'however steep its other way, or turned back: $last',
          );
        }
        expect(
          one(rowOf(KeySide.auto, KeySide.auto, last: 30)),
          isTrue,
          reason: 'though a way that goes nowhere shows no speed',
        );
        expect(
          one(rowOf(KeySide.linear, KeySide.linear)),
          isFalse,
          reason: 'one line by the numbers alone, and two corners',
        );
        expect(
          one(rowOf(smooth, smooth, last: 60)),
          isFalse,
          reason: 'half of another average is another speed',
        );
      });
    }

    for (final (axis, leaving) in [
      for (final axis in Axis.values)
        for (final leaving in [true, false]) (axis, leaving),
    ]) {
      final name = '${axis.name}, ${leaving ? 'leaving' : 'arriving'}';

      test('a value graph turns the other handle to the same line, as long '
          'as it was on the screen — $name', () {
        final row = rowOf(smooth, const EaseSide(influence: 0.3, speed: 0.5));
        final (:own, :twin) = sidesOf(row, axis: axis, leaving: leaving);
        final edit = laneGraphPull(
          own,
          own.at + const Offset(3, -11),
          twin: twin,
          along: (frames: geometry.value, axis: axis),
        );
        // 5 a frame on average each way: one share is one speed.
        final speed = edit.incoming!.speed!;
        expect(speed, isNot(closeTo(0.5, 0.05)), reason: '⛔전제: turned');
        expect(edit.outgoing!.speed, closeTo(speed, 1e-9));
        final wrote = (leaving ? edit.incoming : edit.outgoing)!;
        final reach = wrote.influence! * (leaving ? 6 : 12);
        final rise =
            speed * (twin.across.to - twin.across.from) / (leaving ? 6 : 12);
        expect(
          Offset(cell, rise).distance * reach,
          closeTo((twin.at - twin.key).distance, 1e-9),
        );
      });

      test('a speed graph takes the other handle as high, as far along as it '
          'was — $name', () {
        final row = rowOf(
          smooth,
          const EaseSide(influence: 0.8, speed: 1),
          last: 60,
        );
        final (:own, :twin) = sidesOf(
          row,
          mode: LaneGraphMode.speed,
          axis: axis,
          leaving: leaving,
        );
        expect(laneGraphSidesAreOne(own, twin), isTrue, reason: '⛔전제');
        final edit = laneGraphPull(
          own,
          own.at +
              offsetAlong(
                axis,
                along: 0,
                across: own.across.to - own.across.from,
              ),
          twin: twin,
          along: (frames: geometry.value, axis: axis),
        );
        // Up by its own segment's average: 5 a frame before it, 2.5 after.
        final to = 2.5 + (leaving ? 2.5 : 5.0);
        expect(edit.incoming!.influence, closeTo(0.4, 1e-9));
        expect(edit.incoming!.speed, closeTo(to / 5, 1e-9));
        expect(edit.outgoing!.influence, closeTo(0.8, 1e-9));
        expect(edit.outgoing!.speed, closeTo(to / 2.5, 1e-9));
      });
    }

    test('turned steep or flat, the other side keeps to its own segment: '
        'never past the next key', () {
      final (:own, :twin) = sidesOf(
        rowOf(const EaseSide(influence: 1, speed: 3), smooth),
      );
      final edit = laneGraphPull(
        own,
        Offset(own.at.dx, own.key.dy),
        twin: twin,
        along: (frames: geometry.value, axis: Axis.horizontal),
      );
      expect(edit.incoming!.influence, 1);
      expect(edit.incoming!.speed, closeTo(0, 1e-9));
    });

    test('with no twin a pull is its own side\'s alone', () {
      final (:own, twin: _) = sidesOf(rowOf(smooth, smooth));
      expect(
        laneGraphPull(
          own,
          own.at + const Offset(0, -9),
          along: (frames: geometry.value, axis: Axis.horizontal),
        ).incoming,
        isNull,
      );
    });

    for (final (mode, leaving) in [
      for (final mode in LaneGraphMode.values)
        for (final leaving in [true, false]) (mode, leaving),
    ]) {
      test('beside a segment with no height, a side goes alone: there is no '
          'speed for both to go by — ${mode.name}, '
          '${leaving ? 'leaving' : 'arriving'}', () {
        final (:own, :twin) = sidesOf(
          rowOf(smooth, const EaseSide(), last: 30),
          mode: mode,
          leaving: leaving,
        );
        final edit = laneGraphPull(
          own,
          own.at + const Offset(2, -9),
          twin: twin,
          along: (frames: geometry.value, axis: Axis.horizontal),
        );
        expect(leaving ? edit.incoming : edit.outgoing, isNull);
        expect(leaving ? edit.outgoing : edit.incoming, isNotNull);
      });
    }

    test('the other side is found though no handle shows it, and there is '
        'none where it holds or stands toward nowhere', () {
      final size = sizeFor(Axis.horizontal);
      LaneGraphHandle? twinOf(int pick, int frame, {required bool leaving}) {
        final painter = painterOf([
          lineOf('rotation'),
        ], selection: picking(picked(pick, pick + 1)));
        return painter.twinOf(
          handleOf(painter.handlesIn(size), frame, leaving: leaving),
          size,
        );
      }

      final hidden = twinOf(0, 6, leaving: false)!;
      expect((hidden.frame, hidden.leaving), (6, true));
      expect(twinOf(0, 0, leaving: true), isNull, reason: 'toward nowhere');
      expect(twinOf(12, 12, leaving: false), isNull, reason: 'a hold');
    });

    test('of two numbers, the other side is the same number\'s', () {
      const ease = EaseSide(influence: 0.5, speed: 0.5);
      final scaled = layer.copyWith(
        transformTrack: TransformTrack.empty().copyWith(
          scale: PropertyTrack<CanvasPoint>()
              .withKey(0, CanvasPoint(x: 1, y: 2))
              .withKey(
                6,
                CanvasPoint(x: 2, y: 1),
                incoming: ease,
                outgoing: ease,
              )
              .withKey(12, CanvasPoint(x: 3, y: 0.5)),
        ),
      );
      final size = sizeFor(Axis.horizontal);
      final painter = painterOf([
        lineOf('scale', on: scaled),
      ], selection: picking(picked(6, 7)));
      final leaving = [
        for (final handle in painter.handlesIn(size))
          if (handle.leaving) handle,
      ];
      expect(
        [for (final handle in leaving) painter.twinOf(handle, size)!.part],
        [0, 1],
      );
    });
  });

  test('a speed graph\'s pull may snap to still and to the other keys\' '
      'speeds; a value graph\'s to none', () {
    final size = sizeFor(Axis.horizontal);
    for (final mode in LaneGraphMode.values) {
      final painter = painterOf([lineOf('rotation')], mode: mode);
      final handle = handleOf(painter.handlesIn(size), 6, leaving: true);
      expect(
        painter.speedLevelsAbout(handle, size),
        switch (mode) {
          LaneGraphMode.value => isEmpty,
          LaneGraphMode.speed => [
            handle.across.from,
            for (final key in painter.keysIn(size))
              if (key.frame != 6) key.at.dy,
          ],
        },
        reason: mode.name,
      );
    }
  });
}

/// What paints a circle of [radius] at [at] among the rest —
/// `paints..circle` reads only the next circle drawn, and the mark the hand
/// is on is not the first.
PaintPattern _drawsCircle(Offset at, double radius) => paints
  ..something(
    (method, arguments) =>
        method == #drawCircle &&
        ((arguments[0] as Offset) - at).distance < 0.01 &&
        ((arguments[1] as double) - radius).abs() < 1e-6,
  );
