import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../core/cubic_curve.dart';
import 'canvas_point.dart';
import 'key_path_walk.dart' show keyPathHandle;
import 'mask_outline.dart' show MaskPath, maskPathKeySpace;
import 'property_track.dart';
import 'rows_of_numbers.dart' show RowOfNumbersEdit;
import 'transform_track.dart'
    show
        argbKeySpace,
        boolHoldKeySpace,
        doubleKeySpace,
        pathKeySpace,
        pointKeySpace;

/// [track] cleared over the frames from [range]'s start to its end
/// (exclusive) of the ones its [lane] is drawn over — a bake's (I-120):
/// [rest] at each of them, and every other frame showing what it showed.
///
/// 🗣️I-120-Q3 (유저 2026-11-04) 「범위 안만 굽고, 범위 밖은 보이던 그대로」 —
/// a key on the frame before the range and on the frame after it, at the
/// value it showed there; a way the range cuts keeps its half outside as
/// it was, its curve cut in two ([cubicCut]) and the half's handles set to
/// the curve's — the time's and, on a lane that walks a path, the path's.
/// A side whose frames a cut cannot keep so — a value rounded on its way
/// (a colour's channels), a run of roving keys (I-89 ④), a curve that
/// comes back to where it was cut — takes a key on each of its frames from
/// the last key before the cut, the value it showed. A range over every
/// frame clears every key.
///
/// A named key whose sides it paces anew keeps its name, and its namesakes
/// as they were: what it moved is the write's to hand the link
/// ([movedNamedKeys] — 🗣️I-120-Q15 「같은 이름 키 전부에 새 손잡이」).
/// ↩️It left the name until the answer (11-05), the card's recommendation.
///
/// A row that goes by an expression is keyed on every frame it is drawn
/// over first, as it showed there ([_byItsFrames]): what it says cannot be
/// asked of some frames and not of others.
PropertyTrack<T> trackClearedOver<T>(
  PropertyTrack<T> track, {
  required ({int start, int end}) range,
  required T rest,
  required DrawnLane<T> lane,
}) {
  final (:start, :end) = range;
  final frames = lane.frames;
  assert(0 <= start && start < end && end <= frames, 'a range of frames');
  final sides = [
    if (start > 0) (before: true, at: start - 1),
    if (end < frames) (before: false, at: end),
  ];
  if (sides.isEmpty ||
      (!track.goesInTime && lane.same(lane.unkeyed(), rest))) {
    return PropertyTrack.empty();
  }
  final keyed = track.expression == null
      ? track
      : _byItsFrames(track, (start: 0, end: frames), lane);
  return _Cut(keyed, lane).cleared(sides, {
    if (start > 0) start: PropertyKey(rest),
    if (end < frames) end - 1: PropertyKey(rest),
  });
}

/// The edit ([RowOfNumbersEdit]) that has a row say with keys what its
/// expression says of it, over [frames] from the first — for a hand that
/// makes the row's keys other ones and cannot say them in its words. A row
/// with none is left as it is.
RowOfNumbersEdit rowsSaidByKeys({required int frames}) =>
    <T extends Object>(
      lane,
      row, {
      required rest,
      required numbers,
      firstPart = 0,
    }) => row.expression == null
        ? row
        : _byItsFrames(row, (start: 0, end: frames), (
            frames: frames,
            space: numbers.space,
            unkeyed: () => rest ?? row.keys.values.first.value,
            same: (a, b) => a == b,
          ));

/// [track] keyed on each of [range]'s frames at the value it shows there,
/// and by its expression no more.
PropertyTrack<T> _byItsFrames<T>(
  PropertyTrack<T> track,
  ({int start, int end}) range,
  DrawnLane<T> lane,
) => PropertyTrack(
  keys: {
    for (var frame = range.start; frame < range.end; frame += 1)
      frame: PropertyKey(
        track.resolveAt(
          frameIndex: frame,
          orElse: lane.unkeyed,
          space: lane.space,
        ),
      ),
  },
);

/// A lane as a cut draws it ([trackClearedOver]): the [frames] it is drawn
/// over, how its values walk between keys ([space]), its value with no key
/// ([unkeyed]), and whether two of its values show as one ([same]).
typedef DrawnLane<T> = ({
  int frames,
  KeyValueSpace<T> space,
  T Function() unkeyed,
  bool Function(T a, T b) same,
});

/// One side of a cut: the frames [before] the cleared range, up to [at] —
/// the frame before it — or the frames after it, from [at] on.
typedef _Side = ({bool before, int at});

/// [track] kept over the frames from [window]'s start to its end
/// (exclusive) and over no other — a track's rows cut out to a project of
/// their own (I-227): every frame of the window showing what it showed,
/// and every key outside it gone. An edge a way crosses takes a key at the
/// value it showed there, the way's half inside cut as [trackClearedOver]
/// cuts the side it keeps — its curve's, its path's, else a key on each
/// frame from the last key before the edge.
///
/// 🗣️I-227-Q5 (유저 2026-12-16 → b): 「창 끝에서 자름 — 창 양 끝에 키,
/// 창 밖 키는 버림」, an eased way the edge cuts measured for the value it
/// moves (`track_se_window_cut_out_test`). The head is cut first and the
/// tail then, so a way both edges cut is cut to its middle; each cut drops
/// the keys it leaves outside with every handle and path they set read as
/// it was ([_Cut._frozen]).
PropertyTrack<T> trackKeptWithin<T>(
  PropertyTrack<T> track, {
  required ({int start, int end}) window,
  required LaneValues<T> values,
}) {
  final (:start, :end) = window;
  assert(0 <= start && start < end, 'a window of frames');
  if (track.expression case final expression?) {
    return _saidWithin(track, expression, window: window, values: values);
  }
  var kept = track;
  if (kept.keys.isNotEmpty && kept.keys.firstKey()! < start) {
    kept = _keptOn(kept, (before: false, at: start), values);
  }
  if (kept.keys.isNotEmpty && kept.keys.lastKey()! >= end) {
    kept = _keptOn(kept, (before: true, at: end - 1), values);
  }
  return kept;
}

/// [track], which goes by [expression], kept within [window]: its keys and
/// its numbers' cut there, and it by the expression still — or, where that
/// says something else with the keys outside gone (a loop goes round by all
/// of them), each frame keyed at what it showed.
PropertyTrack<T> _saidWithin<T>(
  PropertyTrack<T> track,
  ValueExpression expression, {
  required ({int start, int end}) window,
  required LaneValues<T> values,
}) {
  final kept = trackKeptWithin(
    track.withExpression(null),
    window: window,
    values: values,
  ).withExpression(
    expression.withEachNumber(
      (number) => trackKeptWithin(number, window: window, values: numberValues),
    ),
  );
  if (track.isEmpty) {
    return kept;
  }
  final lane = (
    frames: window.end,
    space: values.space,
    // Never read: a lane with a key shows no value it has without one.
    unkeyed: () => track.keys.values.first.value,
    same: values.same,
  );
  final shown = _byItsFrames(track, window, lane);
  final now = _byItsFrames(kept, window, lane);
  return shown.keys.keys.every(
        (frame) =>
            values.same(shown.keys[frame]!.value, now.keys[frame]!.value),
      )
      ? kept
      : shown;
}

/// [track] kept on [side]'s frames alone ([trackKeptWithin]): the others
/// cleared ([trackClearedOver]) to what the edge showed, then dropped.
PropertyTrack<T> _keptOn<T>(
  PropertyTrack<T> track,
  _Side side,
  LaneValues<T> values,
) {
  final (:before, :at) = side;
  final lane = (
    // Every key of it drawn: past its last one each frame shows the same.
    frames: math.max(at + 1, track.keys.lastKey()! + 1),
    space: values.space,
    // Never read: a lane with a key shows no value it has without one.
    unkeyed: () => track.keys.values.first.value,
    same: values.same,
  );
  final cleared = trackClearedOver(
    track,
    range: before ? (start: at + 1, end: lane.frames) : (start: 0, end: at),
    rest: _Cut(track, lane).was(at),
    lane: lane,
  );
  final cut = _Cut(cleared, lane);
  final kept = cut._frozen(
    PropertyTrack(
      keys: {
        for (final MapEntry(key: frame, :value) in cleared.keys.entries)
          if (before ? frame <= at : frame >= at) frame: value,
      },
    ),
  );
  assert(
    cut._showsAsItWas(side, kept),
    'every frame kept shows what it showed',
  );
  return kept;
}

/// What a lane's values are to a cut ([trackClearedOver] ·
/// [trackKeptWithin]): how they walk between keys, and whether two of them
/// show as one.
typedef LaneValues<T> = ({
  KeyValueSpace<T> space,
  bool Function(T a, T b) same,
});

/// A number's: a cut's half paced anew reads its curve within a millionth
/// of the value.
const LaneValues<double> numberValues = (
  space: doubleKeySpace,
  same: sameNumber,
);

bool sameNumber(double a, double b) =>
    (a - b).abs() <= 1e-6 * (a.abs() > 1 ? a.abs() : 1);

/// A scale's: its two numbers, each a number's.
const LaneValues<CanvasPoint> scaleValues = (
  space: pointKeySpace,
  same: _sameScale,
);

bool _sameScale(CanvasPoint a, CanvasPoint b) =>
    sameNumber(a.x, b.x) && sameNumber(a.y, b.y);

/// A place on a path's: a half of a path cut is measured anew in its own
/// 256 steps ([CubicWalk]), within a hundredth of a pixel of where the
/// whole put it.
const LaneValues<CanvasPoint> placeValues = (
  space: pathKeySpace,
  same: _samePlace,
);

bool _samePlace(CanvasPoint a, CanvasPoint b) =>
    (a.x - b.x).abs() <= 1e-2 && (a.y - b.y).abs() <= 1e-2;

/// A colour's: its channels are rounded on its way, so only the very
/// colour is the same.
const LaneValues<int> colourValues = (space: argbKeySpace, same: _sameColour);

bool _sameColour(int a, int b) => a == b;

/// A mask path's: corner by corner, each in its box's measure.
const LaneValues<MaskPath> maskPathValues = (
  space: maskPathKeySpace,
  same: _sameMaskPath,
);

bool _sameMaskPath(MaskPath a, MaskPath b) =>
    a.points.length == b.points.length &&
    Iterable.generate(
      a.points.length,
    ).every((at) => _sameScale(a.points[at], b.points[at]));

/// A switch's: it never walks between keys, so only the very value is the
/// same.
const LaneValues<bool> flagValues = (space: boolHoldKeySpace, same: _sameFlag);

bool _sameFlag(bool a, bool b) => a == b;

/// The cut of one track ([trackClearedOver]).
final class _Cut<T> {
  _Cut(this.track, this.lane);

  final PropertyTrack<T> track;
  final DrawnLane<T> lane;

  int get frames => lane.frames;

  KeyValueSpace<T> get space => lane.space;

  /// The roving keys of [track] (I-89 ④), whose frame is not their time.
  late final Set<int> _roving = track.rovingTimes(space).keys.toSet();

  /// What [track] shows at [frame].
  T was(int frame) => _shownBy(track, frame);

  T _shownBy(PropertyTrack<T> keys, int frame) =>
      keys.resolveAt(frameIndex: frame, orElse: lane.unkeyed, space: space);

  /// [track] with [range]'s keys and each of [sides] keeping its frames
  /// as they showed: the way across its edge cut where that keeps them,
  /// else a key on each of its frames from the last key before the edge.
  PropertyTrack<T> cleared(List<_Side> sides, Map<int, PropertyKey<T>> range) {
    final ways = {
      for (final side in sides) side: _cutAcross(side) ?? _framewise(side),
    };
    PropertyTrack<T> laid() => _frozen(
      PropertyTrack(keys: {...range, for (final way in ways.values) ...way}),
    );
    var cleared = laid();
    final missed = [
      for (final side in sides)
        if (!_showsAsItWas(side, cleared)) side,
    ];
    if (missed.isNotEmpty) {
      for (final side in missed) {
        ways[side] = _framewise(side);
      }
      cleared = laid();
      assert(
        sides.every((side) => _showsAsItWas(side, cleared)),
        'a key on every frame of a side shows what it showed',
      );
    }
    return cleared;
  }

  /// Whether [cleared] shows each frame of [side] as [track] did.
  bool _showsAsItWas(_Side side, PropertyTrack<T> cleared) {
    final (:before, :at) = side;
    for (var frame = before ? 0 : at;
        frame <= (before ? at : frames - 1);
        frame += 1) {
      if (!lane.same(was(frame), _shownBy(cleared, frame))) {
        return false;
      }
    }
    return true;
  }

  /// [side]'s keys, and a key on its edge showing what [track] showed there
  /// — the way across the edge cut where one crosses it. Null where it
  /// crosses a run of roving keys, or where a half cannot be paced
  /// ([_halfPace]).
  Map<int, PropertyKey<T>>? _cutAcross(_Side side) {
    final (:before, :at) = side;
    final kept = _keysOf(side);
    if (track.keys.containsKey(at)) {
      return kept;
    }
    final from = track.keys.lastKeyBefore(at);
    final to = track.keys.firstKeyAfter(at);
    final stand = PropertyKey(was(at));
    if (from == null || to == null) {
      return {...kept, at: stand};
    }
    if (_roving.contains(from) || _roving.contains(to)) {
      return null;
    }
    final leaving = track.keys[from]!.outgoing;
    if (leaving is! KeySide) {
      // A hold: the value stands still across the edge.
      return {
        ...kept,
        at: before ? stand : stand.copyWith(outgoing: KeyExit.hold),
      };
    }
    final half = _halfOf((from: from, to: to), side);
    if (half == null) {
      return null;
    }
    final cut = {
      ...kept,
      if (before)
        from: kept[from]!.copyWith(
          outgoing: _sideOf(leaving, half.pace.leaving),
        )
      else
        to: kept[to]!.copyWith(
          incoming: _sideOf(kept[to]!.incoming, half.pace.arriving),
        ),
      at: before
          ? stand.copyWith(
              incoming: _sideOf(KeySide.linear, half.pace.arriving),
            )
          : stand.copyWith(
              outgoing: _sideOf(KeySide.linear, half.pace.leaving),
            ),
    };
    if (space.walk == null) {
      return cut;
    }
    return _pathCut(
          track.keys as SplayTreeMap<int, PropertyKey<CanvasPoint>>,
          cut as Map<int, PropertyKey<CanvasPoint>>,
          (way: (from: from, to: to), side: side, progress: half.progress),
        )
        as Map<int, PropertyKey<T>>;
  }

  /// The half of [way]'s curve on [side] of its edge, paced as a way of its
  /// own ([_halfPace]), and how far the value had come along the way at the
  /// edge — null where the half cannot be paced.
  ({KeyPace pace, double progress})? _halfOf(_Way way, _Side side) {
    final (:from, :to) = way;
    final pace = track.paceFrom(from, space)!.pace;
    final gone = (side.at - from) / (to - from);
    if (segmentIsEven(pace)) {
      // Either half goes as the whole does, whatever its sides reach.
      return (pace: pace, progress: gone);
    }
    final time = segmentCurveParameter(
      gone,
      leaving: pace.leaving,
      arriving: pace.arriving,
    );
    final curve = cubicCut((
      Offset.zero,
      _pointOf(keyHandlePoint(pace.leaving, leaving: true)),
      _pointOf(keyHandlePoint(pace.arriving, leaving: false)),
      const Offset(1, 1),
    ), time);
    final half = side.before
        ? _halfPace(Offset.zero, curve.before.$1, curve.before.$2, curve.at)
        : _halfPace(
            curve.at,
            curve.after.$1,
            curve.after.$2,
            const Offset(1, 1),
          );
    return half == null ? null : (pace: half, progress: curve.at.dy);
  }

  /// [track]'s keys on [side]'s frames.
  Map<int, PropertyKey<T>> _keysOf(_Side side) => {
    for (final MapEntry(key: frame, :value) in track.keys.entries)
      if (side.before ? frame <= side.at : frame >= side.at) frame: value,
  };

  /// [side]'s keys as far as the last of its own that keeps its time
  /// before its edge, and a key on each frame from there to the edge
  /// showing what [track] showed.
  Map<int, PropertyKey<T>> _framewise(_Side side) {
    final (:before, :at) = side;
    int? inward(int frame) => before
        ? track.keys.lastKeyBefore(frame)
        : track.keys.firstKeyAfter(frame);
    var edge = before ? inward(at + 1) : inward(at - 1);
    while (edge != null && _roving.contains(edge)) {
      edge = inward(edge);
    }
    final kept = {
      for (final MapEntry(key: frame, :value) in track.keys.entries)
        if (edge != null && (before ? frame <= edge : frame >= edge))
          frame: value,
    };
    for (var frame = at;
        before ? frame > (edge ?? -1) : frame < (edge ?? at + 1);
        frame += before ? -1 : 1) {
      kept[frame] = PropertyKey(was(frame));
    }
    return kept;
  }

  /// [cleared] with each side of a key of [track]'s an auto handle reads
  /// across the cut — whose neighbour the cut moved — set to the handle it
  /// was read as, and each path bending through a key by the keys either
  /// side of it set to the way it bent: so the ways [track] kept stay as
  /// they were.
  PropertyTrack<T> _frozen(PropertyTrack<T> cleared) {
    final next = SplayTreeMap<int, PropertyKey<T>>.from(cleared.keys);
    for (final from in cleared.keys.keys) {
      if (track.keys[from] == null) {
        continue;
      }
      final was = track.paceFrom(from, space);
      final now = cleared.paceFrom(from, space);
      if (was == null ||
          now == null ||
          was.to != now.to ||
          track.keys[was.to] == null) {
        continue;
      }
      final leaving = next[from]!;
      if (leaving.outgoing case final KeySide side
          when !_sameHandle(was.pace.leaving, now.pace.leaving)) {
        next[from] = leaving.copyWith(
          outgoing: _sideOf(side, was.pace.leaving),
        );
      }
      final arriving = next[was.to]!;
      if (!_sameHandle(was.pace.arriving, now.pace.arriving)) {
        next[was.to] = arriving.copyWith(
          incoming: _sideOf(arriving.incoming, was.pace.arriving),
        );
      }
    }
    if (space.walk == null) {
      return PropertyTrack(keys: next);
    }
    return PropertyTrack(
      keys:
          _pathsFrozen(
                track.keys as SplayTreeMap<int, PropertyKey<CanvasPoint>>,
                next as SplayTreeMap<int, PropertyKey<CanvasPoint>>,
              )
              as Map<int, PropertyKey<T>>,
    );
  }
}

/// A way across an edge: the keys either side of it.
typedef _Way = ({int from, int to});

/// The half of a way's curve from [from] to [to] through [leaving] and
/// [arriving], each a point of the way's unit square, paced as a way of
/// its own — null where it cannot be: where the value does not move along
/// it, or a handle would reach out of it.
KeyPace? _halfPace(Offset from, Offset leaving, Offset arriving, Offset to) {
  final span = to - from;
  if (span.dx.abs() < 1e-12 || span.dy.abs() < 1e-12) {
    return null;
  }
  Offset unit(Offset point) =>
      Offset((point.dx - from.dx) / span.dx, (point.dy - from.dy) / span.dy);
  final lead = unit(leaving);
  final into = 1 - unit(arriving).dx;
  if (lead.dx <= 0 || lead.dx > 1 + 1e-9 || into <= 0 || into > 1 + 1e-9) {
    return null;
  }
  return (
    leaving: (
      influence: lead.dx.clamp(0.0, 1.0).toDouble(),
      speed: lead.dy / lead.dx,
    ),
    arriving: (
      influence: into.clamp(0.0, 1.0).toDouble(),
      speed: (1 - unit(arriving).dy) / into,
    ),
  );
}

/// The side that puts [handle] in its way: [side] where it already does —
/// a straight ramp, or an ease of that very handle — an ease of it
/// otherwise.
KeySide _sideOf(KeySide side, KeyHandle handle) => switch (side) {
  LinearSide() when _sameHandle(handle, linearKeyHandle) => side,
  EaseSide(:final influence, :final speed)
      when _sameHandle(handle, (influence: influence, speed: speed)) =>
    side,
  _ => EaseSide(influence: handle.influence, speed: handle.speed),
};

bool _sameHandle(KeyHandle a, KeyHandle b) =>
    (a.influence - b.influence).abs() < 1e-9 &&
    (a.speed - b.speed).abs() < 1e-9;

Offset _pointOf(({double x, double y}) point) => Offset(point.x, point.y);

Offset _offsetOf(CanvasPoint point) => Offset(point.x, point.y);

/// A cut of a lane that walks a path: [cut] with the path through the key
/// its [way] has outside the edge — its handle into the way shortened to
/// the half's — and the key on the edge bending as the path did there,
/// both read off the path's two halves at the [progress] its walk had come
/// ([cubicCut]).
Map<int, PropertyKey<CanvasPoint>> _pathCut(
  SplayTreeMap<int, PropertyKey<CanvasPoint>> keys,
  Map<int, PropertyKey<CanvasPoint>> cut,
  ({_Way way, _Side side, double progress}) at,
) {
  final (way: (:from, :to), side: (:before, at: edge), :progress) = at;
  final start = _offsetOf(keys[from]!.value);
  final end = _offsetOf(keys[to]!.value);
  final ahead = keyPathHandle(keys, from, ahead: true);
  final behind = keyPathHandle(keys, to, ahead: false);
  if (ahead == Offset.zero && behind == Offset.zero) {
    return cut; // A straight way: the key on the edge a corner on it.
  }
  final controls = (start, start + ahead, end + behind, end);
  final u = CubicWalk(
    controls.$1,
    controls.$2,
    controls.$3,
    controls.$4,
  ).parameterAt(progress);
  final halves = cubicCut(controls, u);
  final outside = before ? from : to;
  final handle = before
      ? halves.before.$2 - halves.at
      : halves.after.$1 - halves.at;
  return {
    ...cut,
    outside: cut[outside]!.copyWith(
      path: _reaching(
        _bentAsItWas(keys, outside),
        ahead: before,
        by: before ? u : 1 - u,
      ),
    ),
    edge: cut[edge]!.copyWith(
      path: handle == Offset.zero
          ? KeyPath.straight
          : JoinedPath(
              degrees: handleDegrees(before ? -handle : handle),
              ahead: before ? 0 : handle.distance,
              behind: before ? handle.distance : 0,
            ),
    ),
  };
}

/// [path] with its handle [ahead] of its key — or the one behind it —
/// reaching [by] of how far it reached.
KeyPath _reaching(KeyPath path, {required bool ahead, required double by}) =>
    switch (path) {
      JoinedPath(:final degrees, ahead: final front, :final behind) =>
        JoinedPath(
          degrees: degrees,
          ahead: ahead ? front * by : front,
          behind: ahead ? behind : behind * by,
        ),
      SplitPath(ahead: final front, :final behind) => SplitPath(
        ahead: ahead ? CanvasPoint(x: front.x * by, y: front.y * by) : front,
        behind: ahead
            ? behind
            : CanvasPoint(x: behind.x * by, y: behind.y * by),
      ),
      _ => path,
    };

/// The path through the key at [frame] of [keys] as it bends there: one
/// the keys either side of it lay ([KeyPath.auto]) set to the way they lay
/// it ([KeyPath.turned]) — AE's continuous bezier, which an auto key
/// becomes once its handle is set — where it reaches out at all; any other
/// as it is.
KeyPath _bentAsItWas(
  SplayTreeMap<int, PropertyKey<CanvasPoint>> keys,
  int frame,
) {
  final path = keys[frame]!.path;
  if (path is! AutoPath ||
      (keyPathHandle(keys, frame, ahead: true) == Offset.zero &&
          keyPathHandle(keys, frame, ahead: false) == Offset.zero)) {
    return path;
  }
  final (:at, :before, :after) = keyStanding(keys, frame);
  return path.turned(
    KeyPathKind.continuousBezier,
    at: at,
    before: before,
    after: after,
  );
}

/// [cleared] with each auto key ([KeyPath.auto]) of [keys]'s whose
/// neighbours the cut moved set to the way it bent through [keys]
/// ([_bentAsItWas]), so the path either side of it stays as it was.
SplayTreeMap<int, PropertyKey<CanvasPoint>> _pathsFrozen(
  SplayTreeMap<int, PropertyKey<CanvasPoint>> keys,
  SplayTreeMap<int, PropertyKey<CanvasPoint>> cleared,
) {
  final next = SplayTreeMap<int, PropertyKey<CanvasPoint>>.from(cleared);
  for (final MapEntry(key: frame, value: key) in cleared.entries) {
    if (key.path is! AutoPath || keys[frame] == null) {
      continue;
    }
    final was = keyStanding(keys, frame);
    final now = keyStanding(cleared, frame);
    if (was.before != now.before || was.after != now.after) {
      next[frame] = key.copyWith(path: _bentAsItWas(keys, frame));
    }
  }
  return next;
}
