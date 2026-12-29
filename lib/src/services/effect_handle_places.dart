import 'dart:math' as math;
import 'dart:ui' show Rect;

import '../core/alike_maths.dart';
import '../core/wrap_degrees.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/effect_handle.dart';
import '../models/effect_layout.dart';
import '../models/effect_layouts.dart';
import '../models/layer_effect.dart';
import 'transform_box_law.dart';

/// Where one of an effect's marks stands on its row's paper: [from] is what
/// it stands about, [at] where it is, and [past] a pixel further the same
/// way — where it gives way to a mark that stands there too. Null places
/// are a bar's, a swatch's and a colour's to take that stand about nothing:
/// whoever draws them puts them at the picture's foot.
typedef EffectHandlePlace = ({
  EffectHandle handle,
  CanvasPoint? from,
  CanvasPoint? at,
  CanvasPoint? past,
});

/// A line drawn beside a mark ([EffectOutline]), point by point.
typedef EffectGuide = ({
  EffectHandle handle,
  List<CanvasPoint> line,
  bool closed,
  bool dashed,
});

/// WHERE AN EFFECT'S MARKS STAND at one frame, and what a drag of one makes
/// of the values it carries — the one reading of [EffectHandle], for the
/// app's effects and a plugin's alike.
class EffectHandlePlaces {
  const EffectHandlePlaces(
    this.handles, {
    this.layout = EffectLayout.plain,
    required double Function(String id) number,
    required CanvasPoint? Function(String id) point,
    required CanvasSize paper,
  }) : _number = number,
       _point = point,
       _paper = paper;

  /// [effect]'s, on [paper].
  factory EffectHandlePlaces.of(
    ResolvedLayerEffect effect,
    List<EffectHandle> handles,
    CanvasSize paper,
  ) => EffectHandlePlaces(
    handles,
    layout: layoutOf(effect.kind, effect.plugin),
    number: effect.parameter,
    point: (id) => effect.points.containsKey(id)
        ? effect.pointOnPaper(id, paper)
        : null,
    paper: paper,
  );

  final List<EffectHandle> handles;

  /// What says whether a value is read at all ([EffectLayout.readsNow]).
  final EffectLayout layout;
  final double Function(String id) _number;
  final CanvasPoint? Function(String id) _point;
  final CanvasSize _paper;

  CanvasPoint get _middle => restPoseOn(_paper).center;

  /// The marks whose values are read at all now — a mark of one that is not
  /// would be carried and change nothing — of value [lane] alone, or of the
  /// part it is the row of, where one is stood on.
  List<EffectHandlePlace> shown({String? lane}) => [
    for (final handle in _read(lane)) _placeOf(handle),
  ];

  /// The lines beside them.
  List<EffectGuide> guides({String? lane}) => [
    for (final handle in _read(lane)) ?_guideOf(handle),
  ];

  /// What the values of [handle] are with its mark carried to [to] — its
  /// angle the short way round from [turned], where it was last carried to:
  /// whole turns stay, and a hand that goes round goes on. Not kept to their
  /// ranges: a value's own spec does that where it is written.
  Map<String, double> carried(
    EffectHandle handle,
    CanvasPoint to, {
    double? turned,
  }) {
    final from = _about(handle);
    final reach = from.distanceTo(to);
    final way = TransformBoxLaw.angleAbout(from, to) + 90;
    double valueAt(double distance) =>
        (distance - _beyond(handle)) / _perOf(handle);
    switch (handle.mark) {
      case EffectMark.arm when handle.turn != null:
        return {
          if (handle.turn case final turn? when reach > 0)
            turn: _shortWayRound(
              turned ?? _number(turn),
              way - _firstCorner(handle),
            ),
          ?handle.value: valueAt(reach),
        };
      case EffectMark.arm ||
          EffectMark.size ||
          EffectMark.ring ||
          EffectMark.lift:
        // Along the one way it lies, so a length may be less than nothing.
        final lies = _toward(_wayOf(handle));
        return {
          handle.value!: valueAt(
            (to.x - from.x) * lies.x + (to.y - from.y) * lies.y,
          ),
        };
      case EffectMark.corner:
        final step = (way - _firstCorner(handle)) % 360;
        return {handle.value!: (360 / math.max(step, 1)).roundToDouble()};
      case EffectMark.point ||
          EffectMark.bar ||
          EffectMark.swatch ||
          EffectMark.pick:
        return const {};
    }
  }

  /// [to] by the short way round from [from]: whole turns stay.
  static double _shortWayRound(double from, double to) =>
      from + wrapDegrees(to - from);

  Iterable<EffectHandle> _read(String? lane) {
    final stoodOn = switch (lane) {
      null => null,
      final lane => layout.partAt(lane)?.holds ?? [lane],
    };
    return handles.where(
      (handle) =>
          (stoodOn == null || handle.carries.any(stoodOn.contains)) &&
          handle.carries.every((id) => layout.readsNow(id, _number)),
    );
  }

  EffectHandlePlace _placeOf(EffectHandle handle) {
    final way = _wayOf(handle);
    final (from, at) = switch (handle.mark) {
      EffectMark.point => switch (_point(handle.value!) ?? _middle) {
        final at => (at, at),
      },
      final mark when mark.reaches => switch (_about(handle)) {
        final from => (from, _along(from, way, _distance(handle))),
      },
      _ => switch (handle.about == null ? null : _about(handle)) {
        final at => (at, at),
      },
    };
    return (
      handle: handle,
      from: from,
      at: at,
      past: at == null ? null : _along(at, way, 1),
    );
  }

  /// What [handle] stands about: a point, the end of what another mark
  /// carries, or the middle of the paper.
  CanvasPoint _about(EffectHandle handle) => switch (handle.about) {
    null => _middle,
    final id => _point(id) ?? _endOf(id) ?? _middle,
  };

  CanvasPoint? _endOf(String id) => switch (_carrier(id)) {
    null => null,
    final carrier => _along(
      _about(carrier),
      _wayOf(carrier),
      _distance(carrier),
    ),
  };

  EffectHandle? _carrier(String id) {
    for (final handle in handles) {
      if (handle.mark.reaches && handle.carries.contains(id)) {
        return handle;
      }
    }
    return null;
  }

  double _wayOf(EffectHandle handle) {
    if (handle.mark == EffectMark.corner) {
      return _firstCorner(handle) + _stepOf(handle.value!);
    }
    final back = switch (handle.between) {
      null => 0,
      final corners => _stepOf(corners) / 2,
    };
    return _firstCorner(handle) - back + _numberOr0(handle.turn);
  }

  double _firstCorner(EffectHandle handle) =>
      handle.way + _numberOr0(handle.follows);

  double _stepOf(String corners) => 360 / math.max(1, _number(corners));

  double _numberOr0(String? id) => id == null ? 0 : _number(id);

  double _beyond(EffectHandle handle) =>
      handle.past.fold(handle.rest, (sum, id) => sum + _lengthOf(id));

  /// What the value [id] comes to in the paper's pixels.
  double _lengthOf(String id) => switch (_carrier(id)) {
    null => _number(id),
    final carrier => _number(id) * _perOf(carrier),
  };

  /// How many of the paper's pixels one of [handle]'s value comes to.
  double _perOf(EffectHandle handle) =>
      handle.per *
      switch (handle.of) {
        EffectScale.pixel => 1,
        EffectScale.across => _paper.width,
        EffectScale.down => _paper.height,
        EffectScale.longer => math.max(_paper.width, _paper.height),
        EffectScale.shorter => math.min(_paper.width, _paper.height),
      };

  double _distance(EffectHandle handle) =>
      _beyond(handle) +
      (handle.mark == EffectMark.corner || handle.value == null
          ? 0
          : _number(handle.value!) * _perOf(handle));

  EffectGuide? _guideOf(EffectHandle handle) {
    final (:at, :from, past: _, handle: _) = _placeOf(handle);
    EffectGuide closed(List<CanvasPoint> line) => (
      handle: handle,
      line: line,
      closed: true,
      dashed: handle.mark == EffectMark.ring,
    );
    switch (handle.outline) {
      case EffectOutline.none:
        return null;
      case EffectOutline.line:
        final end = handle.mark == EffectMark.point ? _about(handle) : from!;
        return (handle: handle, line: [end, at!], closed: false, dashed: false);
      case EffectOutline.ellipse:
        final (:across, :down) = _extentOf(handle);
        return closed([
          for (var i = 0; i < _round; i += 1)
            _aside(from!, _toward(i * 360 / _round), across, down),
        ]);
      case EffectOutline.box:
        final (:across, :down) = _extentOf(handle);
        return closed(
          _boxOf(from!, Rect.fromLTRB(-across, -down, across, down)),
        );
      case EffectOutline.cell:
        final (:across, :down) = _extentOf(handle);
        return closed(_boxOf(from!, Rect.fromLTRB(0, 0, across, down)));
      case EffectOutline.star:
        return closed(_starOf(handle, from!));
    }
  }

  /// The corners of [box], which lies so about [from].
  static List<CanvasPoint> _boxOf(CanvasPoint from, Rect box) => [
    for (final corner in [
      box.topLeft,
      box.topRight,
      box.bottomRight,
      box.bottomLeft,
    ])
      CanvasPoint(x: from.x + corner.dx, y: from.y + corner.dy),
  ];

  /// How far the shape [handle] is a length of goes across and down: the
  /// lengths about the same place that are drawn as the same shape, one
  /// alone both ways — and by a ring, that far past them.
  ({double across, double down}) _extentOf(EffectHandle handle) {
    double? across;
    double? down;
    for (final other in handles) {
      final along = handle.mark == EffectMark.ring
          ? handle.past.contains(other.value)
          : other.mark == EffectMark.size &&
                other.about == handle.about &&
                other.outline == handle.outline;
      if (!along) {
        continue;
      }
      if (_toward(_wayOf(other)).x.abs() > 0.5) {
        across ??= _distance(other);
      } else {
        down ??= _distance(other);
      }
    }
    final more = handle.mark == EffectMark.ring
        ? handle.rest + _number(handle.value!) * _perOf(handle)
        : 0;
    final wide = across ?? down ?? 0;
    return (across: wide + more, down: (down ?? wide) + more);
  }

  /// The corners of the star [handle] is of: its own [EffectMark.corner]'s,
  /// or the one its lengths stand past.
  List<CanvasPoint> _starOf(EffectHandle handle, CanvasPoint from) {
    final corner = handles.firstWhere((h) => h.mark == EffectMark.corner);
    final inner = _read(null).where((h) => h.between == corner.value);
    final count = math.max(1, _number(corner.value!).round());
    final more = handle.mark == EffectMark.ring
        ? _number(handle.value!) * _perOf(handle)
        : 0;
    final out = _distance(corner) + more;
    return [
      for (var i = 0; i < count; i += 1) ...[
        _along(from, _firstCorner(corner) + i * 360 / count, out),
        for (final h in inner.take(1))
          _along(
            from,
            _firstCorner(corner) + (i + 0.5) * 360 / count,
            _distance(h) + more,
          ),
      ],
    ];
  }

  /// How many points an ellipse is drawn by.
  static const int _round = 72;

  static ({double x, double y}) _toward(double way) {
    final turn = way * math.pi / 180;
    return (x: alikeSin(turn), y: -alikeCos(turn));
  }

  static CanvasPoint _along(CanvasPoint from, double way, double far) =>
      _aside(from, _toward(way), far, far);

  static CanvasPoint _aside(
    CanvasPoint from,
    ({double x, double y}) way,
    double across,
    double down,
  ) => CanvasPoint(x: from.x + way.x * across, y: from.y + way.y * down);
}
