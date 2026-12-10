import 'dart:math' as math;

import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import '../core/read_each_once.dart';
import '../core/unit_direction.dart';
import 'canvas_point.dart';
import 'string_id.dart';
import 'unread_json.dart';

/// Stable identity of one guide instance on a cut. The active-symmetry
/// pointer and the undo commands both name guides by this, so reordering
/// the list never re-points an edit at the wrong guide.
final class GuideId extends StringId {
  const GuideId(super.value);

  factory GuideId.fromJson(Map<String, dynamic> json) =>
      theOne(GuideId(json['value'] as String));
}

/// The guide families. The library panel groups by this, and the two act
/// DIFFERENTLY on input: symmetry REPLICATES a stroke, perspective
/// CONSTRAINS one. Everything else about them is shared.
enum GuideKind {
  symmetry('symmetry'),
  perspective('perspective'),

  /// A guide of a family this build has no word for — one a newer Anicel
  /// wrote ([UnreadGuideShape]): it acts on no stroke and draws nothing,
  /// its row in the library greyed with its warning lit (🗣️유저 12-10, card
  /// files-open-across-versions-from-the-public-release -Q3). ⛔Never read
  /// from a file nor written to one by this word ([fromJson]).
  unread('');

  const GuideKind(this.jsonValue);

  final String jsonValue;

  /// [jsonValue] read back — null for a word this build has none for, a
  /// guide [GuideShape.fromJson] keeps as [unread]. ↩️🗣️It was refused,
  /// and with it the whole file (-Q3 12-10).
  static GuideKind? fromJson(Object? json) {
    for (final kind in GuideKind.values) {
      if (kind != unread && json == kind.jsonValue) {
        return kind;
      }
    }
    return null;
  }
}

/// A point in the projective plane: `(x, y, w)`.
///
/// `w != 0` is the ordinary canvas point `(x/w, y/w)`; **`w == 0` is a point
/// at INFINITY** — a pure direction. Vanishing points need both cases (a
/// one-point perspective's horizontal family converges nowhere), and
/// [CanvasPoint] cannot express the second: it rejects non-finite
/// coordinates by construction. Carrying `w` instead of a nullable point
/// keeps every consumer on ONE formula — see [directionFrom].
class HomogeneousPoint {
  const HomogeneousPoint(this.x, this.y, this.w);

  /// The finite point `(x, y)`.
  const HomogeneousPoint.at(this.x, this.y) : w = 1;

  /// The point at infinity in direction `(dx, dy)` — parallel lines.
  const HomogeneousPoint.towards(this.x, this.y) : w = 0;

  final double x;
  final double y;
  final double w;

  bool get isInfinite => w == 0;

  /// The finite position, or null at infinity.
  CanvasPoint? get position {
    if (w == 0) return null;
    final px = x / w;
    final py = y / w;
    if (!px.isFinite || !py.isFinite) return null;
    return CanvasPoint(x: px, y: py);
  }

  /// The unit direction from [from] towards this point — the ONE formula
  /// both cases share.
  ///
  /// `(x - from.x·w, y - from.y·w)` is `(x, y) - from` when `w == 1` and the
  /// bare direction `(x, y)` when `w == 0`, so a vanishing point that ran off
  /// to infinity needs no branch here. Null when the two coincide (there is
  /// no ray through a point and itself).
  ({double dx, double dy})? directionFrom(CanvasPoint from) =>
      unitDirection(x - from.x * w, y - from.y * w);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomogeneousPoint && other.x == x && other.y == y && other.w == w;

  @override
  int get hashCode => Object.hash(x, y, w);

  @override
  String toString() => 'HomogeneousPoint($x, $y, $w)';
}

/// An oriented line through [origin] at [angleDegrees] (clockwise-positive,
/// matching the transform lanes' rotation sign). The symmetry axis and the
/// perspective eye level are the same shape, so they get the same handles
/// and the same math.
class GuideAxis {
  GuideAxis({required this.origin, required this.angleDegrees});

  final CanvasPoint origin;
  final double angleDegrees;

  GuideAxis copyWith({CanvasPoint? origin, double? angleDegrees}) => GuideAxis(
    origin: origin ?? this.origin,
    angleDegrees: angleDegrees ?? this.angleDegrees,
  );

  Map<String, dynamic> toJson() => {
    'origin': origin.toJson(),
    'angle': angleDegrees,
  };

  factory GuideAxis.fromJson(Map<String, dynamic> json) => GuideAxis(
    origin: CanvasPoint.fromJson(json['origin'] as Map<String, dynamic>),
    angleDegrees: (json['angle'] as num).toDouble(),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GuideAxis &&
          other.origin == origin &&
          other.angleDegrees == angleDegrees;

  @override
  int get hashCode => Object.hash(origin, angleDegrees);

  @override
  String toString() => 'GuideAxis($origin, $angleDegrees°)';
}

/// A finite segment the user dragged, read as the INFINITE line through its
/// two ends. Two of these define a vanishing point by intersection.
class GuideLine {
  GuideLine({required this.a, required this.b});

  final CanvasPoint a;
  final CanvasPoint b;

  /// The line in homogeneous coordinates: `ã × b̃`, the triple `(A, B, C)`
  /// of `Ax + By + C = 0`.
  ({double a, double b, double c}) get coefficients {
    final start = a;
    final end = b;
    return (
      a: start.y - end.y,
      b: end.x - start.x,
      c: start.x * end.y - end.x * start.y,
    );
  }

  GuideLine copyWith({CanvasPoint? a, CanvasPoint? b}) =>
      GuideLine(a: a ?? this.a, b: b ?? this.b);

  Map<String, dynamic> toJson() => {'a': a.toJson(), 'b': b.toJson()};

  factory GuideLine.fromJson(Map<String, dynamic> json) => GuideLine(
    a: CanvasPoint.fromJson(json['a'] as Map<String, dynamic>),
    b: CanvasPoint.fromJson(json['b'] as Map<String, dynamic>),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GuideLine && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);

  @override
  String toString() => 'GuideLine($a → $b)';
}

/// Where a family of parallel lines converges.
///
/// Three variants, and a guide's point is in exactly ONE of them at a time —
/// this is a sum, not two fields to keep in sync. [resolve] is the single
/// derivation every consumer calls; nothing else reads the variants.
///
/// * [VanishingPointAt] — the user dropped a point.
/// * [VanishingPointTowards] — a pure direction, the point at infinity. This
///   is what "the vertical perspective is always vertical" means, and it has
///   to be first-class: expressing it as "two exactly parallel lines" would
///   put a hard requirement on floating-point equality.
/// * [VanishingPointFromLines] — the intersection of two lines the user drew
///   (Clip Studio's affordance). Parallel lines simply resolve to `w == 0`,
///   so the infinite case falls out with no tolerance to tune.
sealed class VanishingPoint {
  const VanishingPoint({this.lineDensity = defaultGuideLineDensity});

  /// How many lines this point draws: the rays round a point on the plane,
  /// and for a family at infinity the lanes on either side of the one
  /// through the middle of the view, a 1/[lineDensity] of the view apart.
  ///
  /// 🗣️유저 07-19: 「포인트에서 뻗어나오는 가이드 선의 밀도 조절 가능」.
  /// 🗣️F-544 (유저 2026-11-02): 「선 밀도는 소실점별로 정하게. 그래서
  /// 소실점의 해당 레인에 막대 두도록」. ↩️vanishing-point-types-Q4
  /// (2026-10-16) had one bar for the guide, every point of it drawing the
  /// same count.
  ///
  /// ⛔Here and not in a list beside the points: two lists kept the same
  /// length is one more thing to keep. [PerspectiveShape] checks the range.
  final int lineDensity;

  /// This point drawing [lineDensity] lines, standing where it stands.
  VanishingPoint drawing(int lineDensity);

  /// Written only where it is not the default — a point that does not say
  /// draws twelve (`anicelFormatVersion`, v30).
  Map<String, int> get _densityWord => {
    if (lineDensity != defaultGuideLineDensity) 'lineDensity': lineDensity,
  };

  HomogeneousPoint resolve();

  Map<String, dynamic> toJson();

  static VanishingPoint fromJson(Map<String, dynamic> json) {
    final type = json['type'];
    final lineDensity = json['lineDensity'] as int? ?? defaultGuideLineDensity;
    return switch (type) {
      'at' => VanishingPointAt(
        CanvasPoint.fromJson(json['point'] as Map<String, dynamic>),
        lineDensity: lineDensity,
      ),
      'towards' => VanishingPointTowards(
        dx: (json['dx'] as num).toDouble(),
        dy: (json['dy'] as num).toDouble(),
        lineDensity: lineDensity,
      ),
      'lines' => VanishingPointFromLines(
        GuideLine.fromJson(json['first'] as Map<String, dynamic>),
        GuideLine.fromJson(json['second'] as Map<String, dynamic>),
        lineDensity: lineDensity,
      ),
      _ => throw ArgumentError.value(
        type,
        'type',
        'Vanishing point type must be "at", "towards" or "lines".',
      ),
    };
  }
}

/// A vanishing point the user placed directly.
final class VanishingPointAt extends VanishingPoint {
  const VanishingPointAt(this.point, {super.lineDensity});

  final CanvasPoint point;

  @override
  VanishingPointAt drawing(int lineDensity) =>
      VanishingPointAt(point, lineDensity: lineDensity);

  @override
  HomogeneousPoint resolve() => HomogeneousPoint.at(point.x, point.y);

  @override
  Map<String, dynamic> toJson() => {
    'type': 'at',
    'point': point.toJson(),
    ..._densityWord,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VanishingPointAt &&
          other.point == point &&
          other.lineDensity == lineDensity;

  @override
  int get hashCode => Object.hash(point, lineDensity);

  @override
  String toString() => 'VanishingPointAt($point)';
}

/// A vanishing point at infinity: the family stays parallel, running along
/// `(dx, dy)`. A vertical family is `(0, 1)` exactly.
final class VanishingPointTowards extends VanishingPoint {
  VanishingPointTowards({
    required this.dx,
    required this.dy,
    super.lineDensity,
  }) {
    if (!dx.isFinite || !dy.isFinite) {
      throw ArgumentError('A vanishing direction must be finite.');
    }
    if (dx == 0 && dy == 0) {
      throw ArgumentError('A vanishing direction must not be zero-length.');
    }
  }

  /// The family running at [degrees] — clockwise-positive from the canvas's
  /// +x, as [GuideAxis.angleDegrees] reads, so 90 is straight down the
  /// paper.
  ///
  /// 🗣️vanishing-point-types-Q3 (유저 2026-10-16): the row's angle cell is
  /// where 「세로 퍼스는 항상 수직」 is typed — 90. ⚠️A whole quarter turn
  /// is stated EXACTLY: `cos(90°)` is 6e-17, not 0, and a vertical family
  /// is `(0, 1)` exactly (the class doc).
  factory VanishingPointTowards.atDegrees(double degrees) {
    final quarter = degrees / 90;
    if (quarter == quarter.roundToDouble()) {
      return switch (quarter.round() % 4) {
        0 => VanishingPointTowards(dx: 1, dy: 0),
        1 => VanishingPointTowards(dx: 0, dy: 1),
        2 => VanishingPointTowards(dx: -1, dy: 0),
        _ => VanishingPointTowards(dx: 0, dy: -1),
      };
    }
    final radians = degrees * math.pi / 180;
    return VanishingPointTowards(dx: math.cos(radians), dy: math.sin(radians));
  }

  final double dx;
  final double dy;

  /// Which way the family runs, in [atDegrees]'s terms: −180…180.
  double get degrees => math.atan2(dy, dx) * 180 / math.pi;

  @override
  VanishingPointTowards drawing(int lineDensity) =>
      VanishingPointTowards(dx: dx, dy: dy, lineDensity: lineDensity);

  @override
  HomogeneousPoint resolve() => HomogeneousPoint.towards(dx, dy);

  @override
  Map<String, dynamic> toJson() => {
    'type': 'towards',
    'dx': dx,
    'dy': dy,
    ..._densityWord,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VanishingPointTowards &&
          other.dx == dx &&
          other.dy == dy &&
          other.lineDensity == lineDensity;

  @override
  int get hashCode => Object.hash(dx, dy, lineDensity);

  @override
  String toString() => 'VanishingPointTowards($dx, $dy)';
}

/// A vanishing point defined as where two drawn lines meet. Keeping the
/// lines (rather than baking the crossing into a point) is what lets the
/// user grab a line later and slide the convergence.
final class VanishingPointFromLines extends VanishingPoint {
  const VanishingPointFromLines(this.first, this.second, {super.lineDensity});

  final GuideLine first;
  final GuideLine second;

  @override
  VanishingPointFromLines drawing(int lineDensity) =>
      VanishingPointFromLines(first, second, lineDensity: lineDensity);

  @override
  HomogeneousPoint resolve() {
    final l1 = first.coefficients;
    final l2 = second.coefficients;
    // The cross product of two homogeneous lines is their meeting point;
    // parallel lines yield w == 0, which is exactly the right answer.
    return HomogeneousPoint(
      l1.b * l2.c - l1.c * l2.b,
      l1.c * l2.a - l1.a * l2.c,
      l1.a * l2.b - l1.b * l2.a,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'type': 'lines',
    'first': first.toJson(),
    'second': second.toJson(),
    ..._densityWord,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VanishingPointFromLines &&
          other.first == first &&
          other.second == second &&
          other.lineDensity == lineDensity;

  @override
  int get hashCode => Object.hash(first, second, lineDensity);

  @override
  String toString() => 'VanishingPointFromLines($first, $second)';
}

/// The largest symmetry count. A stroke costs one commit per copy, so the
/// ceiling is a performance contract as much as a UI range — kaleidoscope
/// work never wants more, and the preview has to stay live at the top of
/// the range on a debug build.
const int maxSymmetryLineCount = 16;

/// The shape of one guide. Two families, one list, one overlay.
sealed class GuideShape {
  const GuideShape();

  GuideKind get kind;

  Map<String, dynamic> toJson();

  static GuideShape fromJson(Map<String, dynamic> json) {
    return switch (GuideKind.fromJson(json['kind'])) {
      GuideKind.symmetry => SymmetryShape.fromJson(json),
      GuideKind.perspective => PerspectiveShape.fromJson(json),
      GuideKind.unread || null => UnreadGuideShape(
        UnreadJson(json, kind: json['kind']),
      ),
    };
  }
}

/// The shape of a guide of a family this build has no word for
/// ([GuideKind.unread]) — what the file wrote of it, written back as it
/// came. It acts on no stroke and draws nothing.
final class UnreadGuideShape extends GuideShape {
  const UnreadGuideShape(this.unread);

  final UnreadJson unread;

  @override
  GuideKind get kind => GuideKind.unread;

  @override
  Map<String, dynamic> toJson() => unread.json;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UnreadGuideShape && other.unread == unread;

  @override
  int get hashCode => unread.hashCode;

  @override
  String toString() => 'UnreadGuideShape(${unread.kindWord})';
}

/// Symmetry: the stroke is COPIED [lineCount] times around [axis].
///
/// [lineCount] counts the copies the canvas ends up with, the original
/// included — Clip Studio's "선 수", so 2 with [lineSymmetry] on is the plain
/// left/right mirror everybody reaches for first.
///
/// * [lineSymmetry] on — the copies alternate handedness (a true kaleidoscope:
///   the dihedral group generated by [axis] and a rotation). Reflections come
///   in pairs, so the count is kept EVEN.
/// * [lineSymmetry] off — the copies are pure rotations by `360/lineCount`.
///   Nothing is mirrored here, which is exactly why this feature is not
///   called "mirror".
final class SymmetryShape extends GuideShape {
  SymmetryShape({
    required this.axis,
    this.lineCount = 2,
    this.lineSymmetry = true,
  }) {
    if (lineCount < 2 || lineCount > maxSymmetryLineCount) {
      throw ArgumentError.value(
        lineCount,
        'lineCount',
        'Symmetry line count must be 2…$maxSymmetryLineCount.',
      );
    }
    if (lineSymmetry && lineCount.isOdd) {
      throw ArgumentError.value(
        lineCount,
        'lineCount',
        'Line symmetry mirrors in pairs, so the count must be even.',
      );
    }
  }

  final GuideAxis axis;
  final int lineCount;
  final bool lineSymmetry;

  @override
  GuideKind get kind => GuideKind.symmetry;

  SymmetryShape copyWith({
    GuideAxis? axis,
    int? lineCount,
    bool? lineSymmetry,
  }) {
    final mirrors = lineSymmetry ?? this.lineSymmetry;
    var count = lineCount ?? this.lineCount;
    // Turning line symmetry ON from an odd count has to land somewhere; the
    // nearest even count below keeps the change from ever exceeding the max.
    if (mirrors && count.isOdd) {
      count = count > 2 ? count - 1 : 2;
    }
    return SymmetryShape(
      axis: axis ?? this.axis,
      lineCount: count,
      lineSymmetry: mirrors,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'kind': kind.jsonValue,
    'axis': axis.toJson(),
    'lineCount': lineCount,
    'lineSymmetry': lineSymmetry,
  };

  factory SymmetryShape.fromJson(Map<String, dynamic> json) => SymmetryShape(
    axis: GuideAxis.fromJson(json['axis'] as Map<String, dynamic>),
    lineCount: json['lineCount'] as int? ?? 2,
    lineSymmetry: json['lineSymmetry'] as bool? ?? true,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SymmetryShape &&
          other.axis == axis &&
          other.lineCount == lineCount &&
          other.lineSymmetry == lineSymmetry;

  @override
  int get hashCode => Object.hash(axis, lineCount, lineSymmetry);

  @override
  String toString() =>
      'SymmetryShape($axis, ×$lineCount, mirrored: $lineSymmetry)';
}

/// Perspective: strokes are CONSTRAINED to a ray towards one of the
/// [vanishingPoints].
///
/// [snapEnabled] is per guide on purpose — several perspective guides may
/// snap at once (two buildings in one background each want their own pair of
/// vanishing points), and the way to keep the candidate rays from getting
/// too crowded to predict is to switch off the guides you are not drawing.
///
/// [constrainToEyeLevel] holds the vanishing points ON [eyeLevel], which is
/// what a shared horizon means physically. It is a default, not a law —
/// deliberately-broken horizons are a real drawing.
final class PerspectiveShape extends GuideShape {
  PerspectiveShape({
    required List<VanishingPoint> vanishingPoints,
    required this.eyeLevel,
    this.snapEnabled = true,
    this.eyeLevelVisible = true,
    this.constrainToEyeLevel = true,
    this.eyeLevelColor,
  }) : vanishingPoints = frozenList(vanishingPoints) {
    // 🗣️유저 2026-09-17 (vanishing-point-types): 「소실점 몇개든
    // 추가할수있게」. ↩️A guide held one to three until 2026-10-16.
    if (vanishingPoints.isEmpty) {
      throw ArgumentError.value(
        vanishingPoints.length,
        'vanishingPoints',
        'A perspective guide carries at least one vanishing point.',
      );
    }
    for (final VanishingPoint(:lineDensity) in vanishingPoints) {
      if (lineDensity < minGuideLineDensity ||
          lineDensity > maxGuideLineDensity) {
        throw ArgumentError.value(
          lineDensity,
          'lineDensity',
          'Line density must be $minGuideLineDensity…$maxGuideLineDensity.',
        );
      }
    }
  }

  final List<VanishingPoint> vanishingPoints;
  final GuideAxis eyeLevel;
  final bool snapEnabled;
  final bool eyeLevelVisible;
  final bool constrainToEyeLevel;

  /// The eye level's own colour (0xAARRGGBB) — null while it wears
  /// [DrawingGuide.color].
  ///
  /// 🗣️F-544 (유저 2026-11-02): 「아이레벨도 아이레벨표시쪽에 만드는데」.
  final int? eyeLevelColor;

  @override
  GuideKind get kind => GuideKind.perspective;

  PerspectiveShape copyWith({
    List<VanishingPoint>? vanishingPoints,
    GuideAxis? eyeLevel,
    bool? snapEnabled,
    bool? eyeLevelVisible,
    bool? constrainToEyeLevel,
    int? eyeLevelColor,
  }) => PerspectiveShape(
    vanishingPoints: vanishingPoints ?? this.vanishingPoints,
    eyeLevel: eyeLevel ?? this.eyeLevel,
    snapEnabled: snapEnabled ?? this.snapEnabled,
    eyeLevelVisible: eyeLevelVisible ?? this.eyeLevelVisible,
    constrainToEyeLevel: constrainToEyeLevel ?? this.constrainToEyeLevel,
    eyeLevelColor: eyeLevelColor ?? this.eyeLevelColor,
  );

  /// This guide with its point at [index] standing as [point] — what the
  /// canvas's handles and the panel's row both write. Where a point stands
  /// is all it writes: the lines it draws stay its own, whatever it turned
  /// into ([withLineDensity]).
  PerspectiveShape withVanishingPoint(int index, VanishingPoint point) =>
      copyWith(
        vanishingPoints: [...vanishingPoints]
          ..[index] = point.drawing(vanishingPoints[index].lineDensity),
      );

  /// This guide with its point at [index] drawing [lineDensity] lines.
  PerspectiveShape withLineDensity(int index, int lineDensity) => copyWith(
    vanishingPoints: [...vanishingPoints]
      ..[index] = vanishingPoints[index].drawing(lineDensity),
  );

  @override
  Map<String, dynamic> toJson() => {
    'kind': kind.jsonValue,
    'vanishingPoints': [
      for (final point in vanishingPoints) point.toJson(),
    ],
    'eyeLevel': eyeLevel.toJson(),
    'snapEnabled': snapEnabled,
    'eyeLevelVisible': eyeLevelVisible,
    'constrainToEyeLevel': constrainToEyeLevel,
    if (eyeLevelColor != null) 'eyeLevelColor': eyeLevelColor,
  };

  factory PerspectiveShape.fromJson(Map<String, dynamic> json) =>
      PerspectiveShape(
        vanishingPoints: [
          for (final point in json['vanishingPoints'] as List<dynamic>)
            VanishingPoint.fromJson(point as Map<String, dynamic>),
        ],
        eyeLevel: GuideAxis.fromJson(json['eyeLevel'] as Map<String, dynamic>),
        snapEnabled: json['snapEnabled'] as bool? ?? true,
        eyeLevelVisible: json['eyeLevelVisible'] as bool? ?? true,
        constrainToEyeLevel: json['constrainToEyeLevel'] as bool? ?? true,
        eyeLevelColor: json['eyeLevelColor'] as int?,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PerspectiveShape &&
          listEquals(other.vanishingPoints, vanishingPoints) &&
          other.eyeLevel == eyeLevel &&
          other.snapEnabled == snapEnabled &&
          other.eyeLevelVisible == eyeLevelVisible &&
          other.constrainToEyeLevel == constrainToEyeLevel &&
          other.eyeLevelColor == eyeLevelColor;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(vanishingPoints),
    eyeLevel,
    snapEnabled,
    eyeLevelVisible,
    constrainToEyeLevel,
    eyeLevelColor,
  );

  @override
  String toString() =>
      'PerspectiveShape(${vanishingPoints.length} VP, snap: $snapEnabled)';
}

/// The fewest lines a vanishing point draws ([VanishingPoint.lineDensity])
/// — vanishing-point-types-Q4's bar.
const int minGuideLineDensity = 4;

/// The most lines a vanishing point draws ([VanishingPoint.lineDensity]).
/// 🗣️F-544 (유저 2026-11-02): 「192까지 늘려도될듯」. ↩️48 from Q4.
const int maxGuideLineDensity = 192;

/// What a perspective draws until its bar is moved: twelve rays, one every
/// 30° — the count the guide drew from 08-12, when it was a constant.
const int defaultGuideLineDensity = 12;

/// One guide a cut owns.
///
/// Guides belong to the CUT, not to a layer or the viewport: an axis pinned
/// to the viewport would slide off the drawing the moment you zoom, and one
/// pinned to a layer would have to be redrawn on every new cel. Cut-owned
/// means it survives frame changes and follows the background it was set up
/// for — and it is why 겸용 cuts, which show ONE physical cel in two places,
/// must carry the same guides.
///
/// [visible] and the shape's own act-on-input switch are separate on
/// purpose: a guide can be drawn without steering the brush.
class DrawingGuide {
  DrawingGuide({
    required this.id,
    required this.name,
    required this.shape,
    this.visible = true,
    this.opacity = 1,
    this.color,
  });

  final GuideId id;
  final String name;
  final GuideShape shape;
  final bool visible;

  /// How opaque this guide's lines stand, 0…1 — everywhere they are drawn.
  ///
  /// 🗣️F-544 (유저 2026-11-02): 「앞으로 가이드도구떠나면 선 연해진다던가
  /// 이런거 안하도록. 그런거는 사용자가 불투명도 막대로 조절. 대칭쪽에도
  /// 똑같이 적용」. ⚠️Like a layer's: a perspective's rays stand fainter
  /// than its eye level within it (`GuideOverlayPainter`), and the bar
  /// scales the two together.
  final double opacity;

  /// This guide's colour (0xAARRGGBB) — null while it wears the app's
  /// (`guideColorOf`), the one guide colour there was until 2026-11-02.
  ///
  /// 🗣️F-544 (유저 2026-11-02): 「도구 라이브러리쪽에 공용 색 동그란
  /// 아이콘만들어서 가이드별로 색 바꿀수있게」.
  final int? color;

  GuideKind get kind => shape.kind;

  DrawingGuide copyWith({
    String? name,
    GuideShape? shape,
    bool? visible,
    double? opacity,
    int? color,
  }) => DrawingGuide(
    id: id,
    name: name ?? this.name,
    shape: shape ?? this.shape,
    visible: visible ?? this.visible,
    opacity: opacity ?? this.opacity,
    color: color ?? this.color,
  );

  Map<String, dynamic> toJson() => {
    'id': id.toJson(),
    'name': name,
    'shape': shape.toJson(),
    'visible': visible,
    if (opacity != 1) 'opacity': opacity,
    if (color != null) 'color': color,
  };

  factory DrawingGuide.fromJson(Map<String, dynamic> json) => DrawingGuide(
    id: GuideId.fromJson(json['id'] as Map<String, dynamic>),
    name: json['name'] as String,
    shape: GuideShape.fromJson(json['shape'] as Map<String, dynamic>),
    visible: json['visible'] as bool? ?? true,
    opacity: (json['opacity'] as num?)?.toDouble() ?? 1,
    color: json['color'] as int?,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DrawingGuide &&
          other.id == id &&
          other.name == name &&
          other.shape == shape &&
          other.visible == visible &&
          other.opacity == opacity &&
          other.color == color;

  @override
  int get hashCode => Object.hash(id, name, shape, visible, opacity, color);

  @override
  String toString() => 'DrawingGuide($id, $name, $shape)';
}

/// A cut's guides plus WHICH symmetry guide is doing the replicating.
///
/// Several symmetry guides can be kept around, but only one may act. That is
/// not a UI simplification: two mirror axes generate rotations by twice the
/// angle between them, and unless that angle divides π the group never
/// closes — the copies would multiply without end. Perspective has no such
/// trouble (it picks among candidate rays rather than multiplying output), so
/// its guides switch on and off independently, inside each shape.
class CutGuides {
  CutGuides({List<DrawingGuide> guides = const [], this.activeSymmetryId})
    : guides = frozenList(guides) {
    if (activeSymmetryId != null) {
      final active = guides.where((guide) => guide.id == activeSymmetryId);
      if (active.isEmpty) {
        throw ArgumentError.value(
          activeSymmetryId,
          'activeSymmetryId',
          'The active symmetry guide must be in the list.',
        );
      }
      if (active.first.kind != GuideKind.symmetry) {
        throw ArgumentError.value(
          activeSymmetryId,
          'activeSymmetryId',
          'The active symmetry guide must be a symmetry guide.',
        );
      }
    }
  }

  static final CutGuides empty = CutGuides();

  final List<DrawingGuide> guides;
  final GuideId? activeSymmetryId;

  bool get isEmpty => guides.isEmpty;
  bool get isNotEmpty => guides.isNotEmpty;

  Iterable<DrawingGuide> get symmetryGuides =>
      guides.where((guide) => guide.kind == GuideKind.symmetry);

  Iterable<DrawingGuide> get perspectiveGuides =>
      guides.where((guide) => guide.kind == GuideKind.perspective);

  /// The guides of a family this build has no word for
  /// ([GuideKind.unread]).
  Iterable<DrawingGuide> get unreadGuides =>
      guides.where((guide) => guide.kind == GuideKind.unread);

  DrawingGuide? guideFor(GuideId id) {
    for (final guide in guides) {
      if (guide.id == id) return guide;
    }
    return null;
  }

  /// The symmetry that replicates strokes right now, or null when none is
  /// chosen. Visibility does not gate it — a guide can steer the brush while
  /// its drawing is hidden, the same way perspective snapping does.
  SymmetryShape? get actingSymmetry {
    final id = activeSymmetryId;
    if (id == null) return null;
    final guide = guideFor(id);
    final shape = guide?.shape;
    return shape is SymmetryShape ? shape : null;
  }

  /// The perspective guides whose snapping is switched on, in list order —
  /// the order that breaks ties between equally-close candidate rays, so
  /// the same gesture always picks the same one.
  Iterable<PerspectiveShape> get snappingPerspectives sync* {
    for (final guide in guides) {
      final shape = guide.shape;
      if (shape is PerspectiveShape && shape.snapEnabled) {
        yield shape;
      }
    }
  }

  /// These guides with the one whose id is [guide]'s swapped for [guide],
  /// in place. An id that is not here changes nothing.
  CutGuides replacing(DrawingGuide guide) => copyWith(
    guides: [
      for (final entry in guides)
        if (entry.id == guide.id) guide else entry,
    ],
  );

  /// These guides without the one whose id is [id].
  CutGuides without(GuideId id) => copyWith(
    guides: [
      for (final entry in guides)
        if (entry.id != id) entry,
    ],
  );

  CutGuides copyWith({
    List<DrawingGuide>? guides,
    GuideId? activeSymmetryId,
    bool clearActiveSymmetry = false,
  }) {
    final nextGuides = guides ?? this.guides;
    final nextActive = clearActiveSymmetry
        ? null
        : (activeSymmetryId ?? this.activeSymmetryId);
    // A list edit that drops the acting guide clears the pointer instead of
    // dangling — the constructor's invariant would otherwise throw on an
    // ordinary delete.
    final stillThere =
        nextActive != null &&
        nextGuides.any(
          (guide) =>
              guide.id == nextActive && guide.kind == GuideKind.symmetry,
        );
    return CutGuides(
      guides: nextGuides,
      activeSymmetryId: stillThere ? nextActive : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'guides': [for (final guide in guides) guide.toJson()],
    if (activeSymmetryId != null) 'activeSymmetry': activeSymmetryId!.toJson(),
  };

  factory CutGuides.fromJson(Map<String, dynamic> json) {
    final guides = [
      for (final guide in json['guides'] as List<dynamic>? ?? const [])
        DrawingGuide.fromJson(guide as Map<String, dynamic>),
    ];
    final activeJson = json['activeSymmetry'];
    final active = activeJson == null
        ? null
        : GuideId.fromJson(activeJson as Map<String, dynamic>);
    // Tolerate a stale pointer rather than refusing to open the file: a
    // guide deleted by an older build is a dangling id, not a corrupt cut.
    final valid =
        active != null &&
        guides.any(
          (guide) => guide.id == active && guide.kind == GuideKind.symmetry,
        );
    return CutGuides(guides: guides, activeSymmetryId: valid ? active : null);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CutGuides &&
          listEquals(other.guides, guides) &&
          other.activeSymmetryId == activeSymmetryId;

  @override
  int get hashCode => Object.hash(Object.hashAll(guides), activeSymmetryId);

  @override
  String toString() =>
      'CutGuides(${guides.length} guides, active: $activeSymmetryId)';
}
