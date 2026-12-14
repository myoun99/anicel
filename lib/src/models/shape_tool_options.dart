import 'corner_roundness.dart';
import 'fill_gradient_options.dart';
import 'line_arrowheads.dart';

/// What of the shape the shape tool lays (유저 답 I-69-Q7 메모, 2026-10-08:
/// 「새 도형도구에서도 선/채움을 고르는 줄을 넣음」).
enum ShapePart {
  /// 「선」 — the shape's line: its outline, or the segment a line is.
  line,

  /// 「채움」 — the shape's inside, as one area. 🚨It has nothing to do with
  /// the line's type (유저 답 I-69-Q9: 「채움은 타입과 무관하다」): no brush
  /// is read, and the result is the fill tool's shape fill, by its code.
  fill,

  /// 「선과 채움」 — the inside in the colour behind, and the line over it in
  /// the colour in hand, as one step (🗣️I-190-Q4, 유저 2026-12-04: 「선 +
  /// 채움 — 선은 주색, 채움은 보조색」; the answer chosen: 「채움 먼저, 선을
  /// 그 위에 — 한 번의 실행 취소」). Each is laid as its own answer lays it.
  lineAndFill;

  /// Whether it lays the shape's line.
  bool get laysLine => this != fill;

  /// Whether it lays the shape's inside.
  bool get laysFill => this != line;
}

/// What lays the shape tool's line.
///
/// 🗣️I-69 (유저 2026-10-04): 「설정쪽에서 애초에 큰 타입으로서 브러시/자체?
/// 자체는 이름 뭘로할지 고민. 일반으로할까?」 → 답 I-69-Q1 (2026-10-08):
/// 「일반」.
enum ShapeLineType {
  /// The brush in hand, as it is: its size, its opacity, its texture.
  brush,

  /// 「일반」 — a plain line of the tool's own. 🚨It has NOTHING to do with
  /// the brush (유저 답 I-69-Q8: 「일반은 브러시랑 전혀 관계없는 독립적인것임」):
  /// every value it draws by is one of [ShapeToolOptions]' own.
  plain,
}

/// How a plain line turns a corner and ends (유저 답 I-69-Q8: 「둘 다 (설정에
/// 「모서리: 각지게 | 둥글게」)」). ↩️Its row is named 「선 이음」 since I-190-Q1
/// (유저 2026-12-04, in the answer chosen: 「기존 「모서리」 행은 「선 이음」
/// 같은 이름으로 바꿔 둘을 가릅니다」), apart from the rectangle's corners,
/// which round by [CornerRoundness].
enum ShapeCorners {
  /// A square's corners are corners, and a line's ends are cut square.
  sharp,

  /// Corners and ends are rounded by half the line's width.
  round,
}

/// The shape tool's own settings — one value, so the tool state keeps one
/// for each of the tool's tiles (🗣️I-190-Q8 「타일마다 전부 따로」).
///
/// ⛔Not the composite mode: that is the tool state's, beside the fill's and
/// the stamp's (「블렌드모드 선택은 툴에 산다」), and whatever the tool lays
/// shares it (유저 답 I-69-Q2).
class ShapeToolOptions {
  const ShapeToolOptions({
    this.part = ShapePart.line,
    this.type = ShapeLineType.brush,
    this.size = defaultSize,
    this.opacity = 1,
    this.antiAlias = true,
    this.corners = ShapeCorners.sharp,
    this.ratioLock = false,
    this.fromCenter = false,
    this.turnsAfter = false,
    this.snapAngle = defaultSnapAngle,
    this.roundness = CornerRoundness.sharp,
    this.arrowheads = LineArrowheads.none,
    this.gradient = const FillGradientOptions(),
  });

  /// The tool's own line width before anyone has set one, in canvas pixels.
  static const double defaultSize = 4;

  /// The angle a kept line steps by before anyone has set one, and where
  /// nothing sets one (the line from the last stroke): an eighth of a turn,
  /// the eight ways.
  static const int defaultSnapAngle = 45;

  /// The angles [snapAngle] takes, in whole degrees — 유저 답 H118-Q1:
  /// 「숫자 칸: 1°~90° 를 직접 적는다」.
  static const int fewestSnapDegrees = 1;
  static const int mostSnapDegrees = 90;

  final ShapePart part;

  /// What lays the line — read only where [part] lays one
  /// ([ShapePart.laysLine]).
  final ShapeLineType type;

  /// 🚨THE TOOL'S OWN, each of them: what it draws by wherever it does not
  /// draw with the brush (the tool state's `shapeDrawsWithTheBrush`). The
  /// line of the brush type reads the brush's size, opacity and edge
  /// instead, and none of these.
  ///
  /// [size] is the plain line's width in canvas pixels and [corners] how it
  /// turns; [opacity] (0 to 1) and [antiAlias] are the plain line's and the
  /// fill's alike.
  final double size;
  final double opacity;
  final bool antiAlias;
  final ShapeCorners corners;

  /// 「비율 고정」: a rectangle is a square, an ellipse a circle, and a line
  /// keeps to steps of [snapAngle] (유저 답 I-69-Q5: 「설정 스위치 + Shift」
  /// — the modifier held turns this the other way round for as long as it
  /// is).
  final bool ratioLock;

  /// 「중심에서」: a rectangle or an ellipse is drawn about where the drag
  /// went down, the hand at one corner and its mirror at the other
  /// (`MarqueeDrag.update`). 🗣️I-190-Q2 (유저 2026-12-04): 「설정 스위치 +
  /// Alt(누르는 동안 반대로)」 — the ratio lock's law and its code: Alt held
  /// turns this the other way round for as long as it is, so on the shape
  /// tool Alt is no longer the eyedropper (the answer's own cost).
  final bool fromCenter;

  /// 「확정 후 각도 조정」: a shape dragged out as a box is not laid when the
  /// hand lets go. It turns about its middle as the hand goes round it, and
  /// the next press lays it at the angle it stands at (`TurningShape`).
  /// 🗣️I-190-Q5 (유저 2026-12-04): 「뗀 뒤 회전 한 번(클립 스튜디오식) —
  /// 스위치로 켬」.
  final bool turnsAfter;

  /// The step a kept line's angle takes, in whole degrees from the level:
  /// it ends on the nearest multiple of it (`ratioKeptEnd`). 🗣️H118 (유저
  /// 2026-11-30): 「스냅 체크하면 각도 등장해서 각도 따로 설정할수있게」 —
  /// Q1 「숫자 칸: 1°~90°」 · Q2 「직선 도형만」: the shape tool's line, and
  /// no other Shift's.
  final int snapAngle;

  /// How round a rectangle draws its corners (I-190-Q1) — read on the
  /// rectangle tile alone, by its outline (`MarqueeDrag.shape`), so the
  /// line of either type and the fill all follow it.
  final CornerRoundness roundness;

  /// 「화살촉」: the heads the line is drawn with, and how long they are
  /// (🗣️I-190-Q7 「직선에 화살촉(시작 · 끝 · 양쪽)」) — the line's, whichever
  /// type lays it; an outline that closes has no end to carry one.
  final LineArrowheads arrowheads;

  /// The inside's gradient — read only where [part] lays one
  /// ([ShapePart.laysFill]). On, the inside the drag traced is a range held
  /// for it, as the fill tool's shape fill holds one (I-160), and the next
  /// drag lays the gradient across it, with the line over it.
  /// 🗣️I-190-Q6 (유저 2026-12-04): 「같은 코드를 쓰는건 이해하지만
  /// 설정자체를 같이쓰는건 별로 … 그부분 해결하면서 그라데이션 두도록」 —
  /// the fill tool's knobs and its code, and the shape tool's own values.
  final FillGradientOptions gradient;

  ShapeToolOptions copyWith({
    ShapePart? part,
    ShapeLineType? type,
    double? size,
    double? opacity,
    bool? antiAlias,
    ShapeCorners? corners,
    bool? ratioLock,
    bool? fromCenter,
    bool? turnsAfter,
    int? snapAngle,
    CornerRoundness? roundness,
    LineArrowheads? arrowheads,
    FillGradientOptions? gradient,
  }) => ShapeToolOptions(
    part: part ?? this.part,
    type: type ?? this.type,
    size: size ?? this.size,
    opacity: opacity ?? this.opacity,
    antiAlias: antiAlias ?? this.antiAlias,
    corners: corners ?? this.corners,
    ratioLock: ratioLock ?? this.ratioLock,
    fromCenter: fromCenter ?? this.fromCenter,
    turnsAfter: turnsAfter ?? this.turnsAfter,
    snapAngle: snapAngle ?? this.snapAngle,
    roundness: roundness ?? this.roundness,
    arrowheads: arrowheads ?? this.arrowheads,
    gradient: gradient ?? this.gradient,
  );

  Map<String, Object?> toJson() => {
    'part': part.name,
    'type': type.name,
    'size': size,
    'opacity': opacity,
    'antiAlias': antiAlias,
    'corners': corners.name,
    'ratioLock': ratioLock,
    'fromCenter': fromCenter,
    'turnsAfter': turnsAfter,
    'snapAngle': snapAngle,
    'roundness': roundness.toJson(),
    'arrowheads': arrowheads.toJson(),
    'gradient': gradient.toJson(),
  };

  /// The options [json] holds, or null when it holds none. 🚨Every part
  /// answers for itself (the tool choice's law, F-123): a name this build
  /// does not know, a width that is not one — that part keeps its default
  /// and the rest still lands.
  static ShapeToolOptions? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    const fresh = ShapeToolOptions();
    final size = json['size'];
    final opacity = json['opacity'];
    final antiAlias = json['antiAlias'];
    final ratioLock = json['ratioLock'];
    final fromCenter = json['fromCenter'];
    final turnsAfter = json['turnsAfter'];
    final snapAngle = json['snapAngle'];
    return ShapeToolOptions(
      part: ShapePart.values.asNameMap()[json['part']] ?? fresh.part,
      type: ShapeLineType.values.asNameMap()[json['type']] ?? fresh.type,
      size: size is num && size > 0 && size.isFinite
          ? size.toDouble()
          : fresh.size,
      opacity: opacity is num && opacity >= 0 && opacity <= 1
          ? opacity.toDouble()
          : fresh.opacity,
      antiAlias: antiAlias is bool ? antiAlias : fresh.antiAlias,
      corners:
          ShapeCorners.values.asNameMap()[json['corners']] ?? fresh.corners,
      ratioLock: ratioLock is bool ? ratioLock : fresh.ratioLock,
      fromCenter: fromCenter is bool ? fromCenter : fresh.fromCenter,
      turnsAfter: turnsAfter is bool ? turnsAfter : fresh.turnsAfter,
      snapAngle:
          snapAngle is int &&
              snapAngle >= fewestSnapDegrees &&
              snapAngle <= mostSnapDegrees
          ? snapAngle
          : fresh.snapAngle,
      roundness: CornerRoundness.fromJson(json['roundness']),
      arrowheads: LineArrowheads.fromJson(json['arrowheads']),
      gradient: FillGradientOptions.fromJson(json['gradient']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShapeToolOptions &&
          other.part == part &&
          other.type == type &&
          other.size == size &&
          other.opacity == opacity &&
          other.antiAlias == antiAlias &&
          other.corners == corners &&
          other.ratioLock == ratioLock &&
          other.fromCenter == fromCenter &&
          other.turnsAfter == turnsAfter &&
          other.snapAngle == snapAngle &&
          other.roundness == roundness &&
          other.arrowheads == arrowheads &&
          other.gradient == gradient;

  @override
  int get hashCode => Object.hash(
    part,
    type,
    size,
    opacity,
    antiAlias,
    corners,
    ratioLock,
    fromCenter,
    turnsAfter,
    snapAngle,
    roundness,
    arrowheads,
    gradient,
  );
}
