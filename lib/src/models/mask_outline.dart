import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'canvas_point.dart';
import 'canvas_shape_kind.dart';
import 'property_track.dart' show KeyValueSpace;

/// What a mask is drawn as ([EffectKind.mask]) — the words of its Shape
/// menu, in order, each by the canvas's own shape gesture ([drawnBy]).
///
/// 🗣️fx-masks-and-mattes (유저 2026-12-17): 「작성 타입(폴리곤,사각형,원형
/// 등?)이랑 작성버튼 누르면 해당 타입대로 마스크 작성 … 사각/원형은 ae처럼
/// 바꿀수있고, 폴리곤으로는 못바꾸고」.
enum MaskShape {
  rect(CanvasShapeKind.rect),
  ellipse(CanvasShapeKind.ellipse),
  regularPolygon(CanvasShapeKind.regularPolygon),
  polygon(CanvasShapeKind.polygon),
  lasso(CanvasShapeKind.lasso);

  const MaskShape(this.drawnBy);

  final CanvasShapeKind drawnBy;

  /// Whether the box it is drawn in says all of it — a rectangle and an
  /// ellipse, which one box makes the other of. Every other shape is its
  /// corners, kept as a [MaskPath].
  bool get isItsBox => this == rect || this == ellipse;

  String toJson() => name;

  /// The shape [json] names — null for none, and for a word this build has
  /// not.
  static MaskShape? fromJson(Object? json) {
    for (final shape in values) {
      if (shape.name == json) {
        return shape;
      }
    }
    return null;
  }
}

/// A mask's corners in order, the last joined to the first — AE's Mask
/// Path, of straight sides: what the Path lane of a mask drawn as a polygon
/// keys.
///
/// 🚨IN ITS BOX'S OWN MEASURE: (−0.5, −0.5) the box's top left and
/// (0.5, 0.5) its bottom right, before the box is turned — so the mask's
/// centre, width, height and rotation carry every shape alike, whatever it
/// is drawn as, and a key of the one moves none of the other.
final class MaskPath {
  MaskPath(Iterable<CanvasPoint> points) : points = frozenList([...points]);

  /// No corner: a mask that covers nothing.
  static final MaskPath none = MaskPath(const []);

  final List<CanvasPoint> points;

  /// This one with corner [index] at [point].
  MaskPath withPoint(int index, CanvasPoint point) =>
      MaskPath([...points]..[index] = point);

  /// Every corner [t] of its way from [a] to [b] — between two of one count.
  /// Two of different counts have no corner to walk to: [a] holds till the
  /// next key, as a menu's word does.
  static MaskPath lerp(MaskPath a, MaskPath b, double t) {
    if (a.points.length != b.points.length) {
      return a;
    }
    return MaskPath([
      for (final (at, point) in a.points.indexed)
        CanvasPoint.lerp(point, b.points[at], t),
    ]);
  }

  List<double> toJson() => [
    for (final point in points) ...[point.x, point.y],
  ];

  factory MaskPath.fromJson(Object? json) {
    final numbers = [
      for (final number in json as List? ?? const []) (number as num).toDouble(),
    ];
    return MaskPath([
      for (var at = 0; at + 1 < numbers.length; at += 2)
        CanvasPoint(x: numbers[at], y: numbers[at + 1]),
    ]);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MaskPath && listEquals(other.points, points);

  @override
  int get hashCode => Object.hashAll(points);

  @override
  String toString() => 'MaskPath(${points.length} corners)';
}

/// A mask path's [KeyValueSpace]: corner by corner ([MaskPath.lerp]). An
/// auto side reads no share of a way between two outlines — there is no one
/// line a third falls on.
const KeyValueSpace<MaskPath> maskPathKeySpace = KeyValueSpace(
  lerp: MaskPath.lerp,
  inverseLerp: _noShare,
);

double _noShare(MaskPath a, MaskPath b, MaskPath value) => 0;

/// How a mask joins what the masks before it leave of the picture — the
/// words of its Mode menu, in order, After Effects' own.
enum MaskMode {
  /// Shown beside it.
  add,

  /// Taken out of it.
  subtract,

  /// What lies in both.
  intersect,
}

/// What a mask is drawn as at one frame: its [shape], and the corners of
/// one that is no box ([MaskShape.isItsBox]) — and where the space it is
/// drawn in lies on the picture it cuts, where the two are not one
/// ([ResolvedLayerEffect.maskLaid]): a folder's, whose picture is the
/// canvas's while its masks move with the folder.
typedef MaskDrawn = ({MaskShape shape, MaskPath path, MaskLaid? laid});

/// A space on another, as an affine: x′ = a·x + c·y + tx, y′ = b·x + d·y +
/// ty.
typedef MaskLaid = ({
  double a,
  double b,
  double c,
  double d,
  double tx,
  double ty,
});
