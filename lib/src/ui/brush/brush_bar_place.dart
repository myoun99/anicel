import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show EdgeInsets, Offset, Rect, Size;

import '../canvas/canvas_capsule.dart' show CanvasCapsule;
import 'canvas_floor_insets.dart';

/// Where the brush's bar stands: along an edge of the canvas, or in the top
/// strip.
///
/// 🗣️the-brush-values-pill-stands-anywhere-Q1 (유저 2026-12-24): 「정확히는
/// 캔버스 변 진짜 어디에나 자유롭게둠. 중앙쪽에 두려하면 스냅해서 제대로
/// 중앙이 될수있도록 … 그리고 상단띠에도 빈공간에 둘수있음. 상단띠는 젤 지금의
/// 젤 오른쪽이 스냅영역」. ↩️The left edge's middle or the strip's end, a
/// switch between the two (I-34).
@immutable
class BrushBarPlace {
  const BrushBarPlace.on(CanvasEdge this.edge, [this.along = middle]);
  const BrushBarPlace.strip([this.along = stripEnd]) : edge = null;

  /// The left edge's middle (유저 2026-10-18, I-34: 「캔버스 패널의 왼쪽 중앙」).
  static const BrushBarPlace home = BrushBarPlace.on(CanvasEdge.left);

  /// Where the bar snaps: an edge's middle, and the strip's right end.
  static const double middle = 0.5;
  static const double stripEnd = 1;

  /// How near the place it snaps to a bar let go stands there.
  static const double snapReach = 24;

  /// The canvas's edge it stands on — null in the top strip.
  final CanvasEdge? edge;

  /// How far along what it may travel there, from its start (0) to its end
  /// (1).
  final double along;

  bool get onStrip => edge == null;

  /// How far along [travel] a bar [start] down it is, snapped to [snap].
  static double alongAt(
    double start, {
    required double travel,
    required double snap,
  }) {
    if (travel <= 0 || (start - travel * snap).abs() <= snapReach) {
      return snap;
    }
    return (start / travel).clamp(0.0, 1.0);
  }

  static const String _strip = 'strip';

  Map<String, Object?> toJson() => {
    'edge': edge?.name ?? _strip,
    'along': along,
  };

  /// The place [json] names — null where it names none this build knows.
  static BrushBarPlace? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final along = json['along'];
    if (along is! num || !along.isFinite || along < 0 || along > 1) {
      return null;
    }
    if (json['edge'] == _strip) {
      return BrushBarPlace.strip(along.toDouble());
    }
    final edge = CanvasEdge.values.asNameMap()[json['edge']];
    return edge == null ? null : BrushBarPlace.on(edge, along.toDouble());
  }

  @override
  bool operator ==(Object other) =>
      other is BrushBarPlace && other.edge == edge && other.along == along;

  @override
  int get hashCode => Object.hash(edge, along);

  @override
  String toString() => 'BrushBarPlace(${edge?.name ?? _strip}, $along)';
}

/// The bar's size stood, on the left and the right edge, and lying, on the
/// top and the bottom one.
typedef BrushBarSizes = ({Size stood, Size lying});

/// The canvas's floor as the bar meets it: how large it is, what covers its
/// edges and what stands on them already ([nearer]), and so where on it a bar
/// stands ([rectOf]) and which place a hand over it means ([placeAt]).
///
/// The axis law of everything that floats there (유저, R4): ALONG the edge it
/// rides, a side panel opening moves nothing that it does not cover; ACROSS
/// it, the bar sits on the edge — past the rail where the rail is beside it.
@immutable
class BrushBarGround {
  const BrushBarGround({
    required this.size,
    this.cover = EdgeInsets.zero,
    this.overlay = EdgeInsets.zero,
    this.leftRailBand,
    this.rightRailBand,
    this.nearer = CanvasEdgePills.none,
  });

  final Size size;

  /// See [CanvasFloorInsets.insets].
  final EdgeInsets cover;

  /// See [CanvasFloorInsets.overlay].
  final EdgeInsets overlay;

  /// WHERE each side column actually is, vertically: a rail panel is as
  /// tall as it was left at, so a short one covers a band and not an edge
  /// ([CanvasFloorInsets.rightRailBand]).
  final CanvasFloorBand? leftRailBand;
  final CanvasFloorBand? rightRailBand;

  /// What stands nearer the edges than the bar, which steps in past it as
  /// the scrollbars step past the bar.
  final CanvasEdgePills nearer;

  /// This floor with [pills] standing on it.
  BrushBarGround past(CanvasEdgePills pills) => BrushBarGround(
    size: size,
    cover: cover,
    overlay: overlay,
    leftRailBand: leftRailBand,
    rightRailBand: rightRailBand,
    nearer: pills,
  );

  static const double _margin = CanvasCapsule.margin;

  double get _top => cover.top + overlay.top + _margin;
  double get _bottom => size.height - cover.bottom - overlay.bottom - _margin;

  /// How far a bar [length] long may start from the run's own start.
  double _travel(CanvasEdge edge, double length) => edge.upright
      ? _bottom - _top - length
      : size.width - 2 * _margin - length;

  /// Where a bar of [own] size stands at [along] of [edge] — smaller, whole,
  /// where the edge is shorter than it.
  Rect rectOf(CanvasEdge edge, double along, Size own) => _clear(
    edge,
    own,
    (length) => math.max(0.0, _travel(edge, length)) * along,
  );

  /// Where a bar of [own] size stands that starts [from] the floor's own
  /// start along [edge] — back from there where the edge ends sooner.
  Rect rectFrom(CanvasEdge edge, double from, Size own) =>
      _clear(edge, own, (_) => from - (edge.upright ? _top : _margin));

  /// Where a bar stands that would start [startOf] its length down its run:
  /// there, clear of what stands [nearer].
  Rect _clear(CanvasEdge edge, Size own, double Function(double) startOf) {
    Rect seat(EdgeInsets clear) => edge.upright
        ? _upright(edge, own, startOf, clear)
        : _lying(edge, own, startOf, clear);
    return seat(nearer.clearOf(seat));
  }

  Rect _upright(
    CanvasEdge edge,
    Size own,
    double Function(double length) startOf,
    EdgeInsets clear,
  ) {
    final head = math.max(_top, clear.top);
    final foot = math.min(_bottom, size.height - clear.bottom);
    final shown = own * _scale(foot - head, own.height);
    final top = math.max(
      head,
      math.min(_top + startOf(shown.height), foot - shown.height),
    );
    final onLeft = edge == CanvasEdge.left;
    final beside = canvasFloorBandIntrudes(
      onLeft ? leftRailBand : rightRailBand,
      top: top,
      bottom: top + shown.height,
    );
    final left = onLeft
        ? math.max((beside ? cover.left : 0) + _margin, clear.left)
        : size.width -
              math.max((beside ? cover.right : 0) + _margin, clear.right) -
              shown.width;
    return Offset(left, top) & shown;
  }

  Rect _lying(
    CanvasEdge edge,
    Size own,
    double Function(double length) startOf,
    EdgeInsets clear,
  ) {
    double topOf(double height) => edge == CanvasEdge.top
        ? math.max(_top, clear.top)
        : math.min(_bottom, size.height - clear.bottom) - height;
    double sideOf(CanvasFloorBand? rail, double cover) =>
        canvasFloorBandIntrudes(
          rail,
          top: topOf(own.height),
          bottom: topOf(own.height) + own.height,
        )
        ? cover + _margin
        : _margin;
    final from = math.max(sideOf(leftRailBand, cover.left), clear.left);
    final to =
        size.width -
        math.max(sideOf(rightRailBand, cover.right), clear.right);
    final shown = own * _scale(to - from, own.width);
    final left = _margin + startOf(shown.width);
    return Offset(
          math.max(from, math.min(left, to - shown.width)),
          topOf(shown.height),
        ) &
        shown;
  }

  static double _scale(double room, double length) =>
      length > room ? math.max(0.0, room) / length : 1;

  /// The place a hand at [at] means that holds the bar [held] in from its
  /// start: the edge nearest it, and as far along as the bar's start then
  /// lies.
  BrushBarPlace placeAt(
    Offset at, {
    required BrushBarSizes sizes,
    required double held,
  }) {
    final seen = cover.deflateRect(Offset.zero & size);
    final away = {
      CanvasEdge.left: at.dx - seen.left,
      CanvasEdge.right: seen.right - at.dx,
      CanvasEdge.top: at.dy - seen.top,
      CanvasEdge.bottom: seen.bottom - at.dy,
    };
    final edge = away.entries.reduce((a, b) => b.value < a.value ? b : a).key;
    final length = edge.upright ? sizes.stood.height : sizes.lying.width;
    final start = edge.upright ? at.dy - _top : at.dx - _margin;
    return BrushBarPlace.on(
      edge,
      BrushBarPlace.alongAt(
        start - held,
        travel: _travel(edge, length),
        snap: BrushBarPlace.middle,
      ),
    );
  }
}
