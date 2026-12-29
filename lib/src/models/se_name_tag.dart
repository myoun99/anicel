
import 'canvas_size.dart';
import 'property_track.dart';
import 'text_cel_style.dart';
import 'transform_track.dart'
    show argbKeySpace, boolHoldKeySpace, doubleKeySpace;

/// An SE row's ON-CANVAS NAME TAG (R5b, §6-z15): the アフレコ label —
/// white text in a red box — that names who is speaking over the picture,
/// positioned per SE row so one character's tag keeps its place across
/// every cut ("캐릭터마다 이름표 위치 일정").
///
/// It is a DISPLAY-TIME annotation, never baked into the composite: the
/// camera's precedent (the frame is not part of the picture) and the same
/// reason — the text comes from the SE frame's own data, so a rename must
/// show instantly without invalidating a single cached composite.
///
/// The row's EYE decides whether it shows and [Layer.muted] decides
/// whether the sound plays, so a main-line export can drop the tags and
/// keep the audio with one toggle.
///
/// (The class itself is [SeNameTag], below its keyable members.)

/// The name tag's KEYABLE members (R5 #7) — the AE-grade half.
///
/// Static slot plus track, exactly as `EffectParameter` does it: the styles
/// on [SeNameTag] carry the value while a member is unkeyed, and a track
/// here overrides it once one exists. Keying is additive — nothing about an
/// untouched tag changes, and its JSON does not grow a field.
///
/// Ten members, in the user's own grouping: size, tracking and the letter
/// switches — bold, the lean, the lines under and through — are SHARED by
/// both runs (one lane drives the name and the line together); the three
/// inks and the dialogue switch are per-run.
///
/// 🗣️The lean and the two lines came with the text tool's
/// (text-letters-lean-and-underline-Q1, 유저 2026-10-17: 「일곱 전부」, on
/// the cost the question named: 「SE 이름표도 같은 글자 모양을 쓰므로 거기도
/// 생깁니다」) — and shared as bold is, being switches of the same letters.
class SeNameTagTrack {
  SeNameTagTrack({
    PropertyTrack<double>? fontSize,
    PropertyTrack<double>? letterSpacing,
    PropertyTrack<bool>? bold,
    PropertyTrack<bool>? italic,
    PropertyTrack<bool>? underline,
    PropertyTrack<bool>? strikethrough,
    PropertyTrack<int>? nameInk,
    PropertyTrack<int>? boxColor,
    PropertyTrack<int>? lineInk,
    PropertyTrack<bool>? showLine,
  }) : fontSize = fontSize ?? PropertyTrack<double>.empty(),
       letterSpacing = letterSpacing ?? PropertyTrack<double>.empty(),
       bold = bold ?? PropertyTrack<bool>.empty(),
       italic = italic ?? PropertyTrack<bool>.empty(),
       underline = underline ?? PropertyTrack<bool>.empty(),
       strikethrough = strikethrough ?? PropertyTrack<bool>.empty(),
       nameInk = nameInk ?? PropertyTrack<int>.empty(),
       boxColor = boxColor ?? PropertyTrack<int>.empty(),
       lineInk = lineInk ?? PropertyTrack<int>.empty(),
       showLine = showLine ?? PropertyTrack<bool>.empty();

  factory SeNameTagTrack.empty() => SeNameTagTrack();

  final PropertyTrack<double> fontSize;
  final PropertyTrack<double> letterSpacing;
  final PropertyTrack<bool> bold;
  final PropertyTrack<bool> italic;
  final PropertyTrack<bool> underline;
  final PropertyTrack<bool> strikethrough;
  final PropertyTrack<int> nameInk;
  final PropertyTrack<int> boxColor;
  final PropertyTrack<int> lineInk;
  final PropertyTrack<bool> showLine;

  bool get isEmpty =>
      !fontSize.goesInTime &&
      !letterSpacing.goesInTime &&
      bold.isEmpty &&
      italic.isEmpty &&
      underline.isEmpty &&
      strikethrough.isEmpty &&
      nameInk.isEmpty &&
      boxColor.isEmpty &&
      lineInk.isEmpty &&
      showLine.isEmpty;

  // ↩️`keyedFrames` — every frame any member keys — summed the group
  // header's keys until the header read its members' marks through the
  // lane table (`seNameTagPropertyLanes`); nobody read it after.

  SeNameTagTrack copyWith({
    PropertyTrack<double>? fontSize,
    PropertyTrack<double>? letterSpacing,
    PropertyTrack<bool>? bold,
    PropertyTrack<bool>? italic,
    PropertyTrack<bool>? underline,
    PropertyTrack<bool>? strikethrough,
    PropertyTrack<int>? nameInk,
    PropertyTrack<int>? boxColor,
    PropertyTrack<int>? lineInk,
    PropertyTrack<bool>? showLine,
  }) => SeNameTagTrack(
    fontSize: fontSize ?? this.fontSize,
    letterSpacing: letterSpacing ?? this.letterSpacing,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    strikethrough: strikethrough ?? this.strikethrough,
    nameInk: nameInk ?? this.nameInk,
    boxColor: boxColor ?? this.boxColor,
    lineInk: lineInk ?? this.lineInk,
    showLine: showLine ?? this.showLine,
  );

  Map<String, dynamic> toJson() => {
    if (fontSize.isNotEmpty) 'fontSize': fontSize.toJson((v) => v),
    if (letterSpacing.isNotEmpty)
      'letterSpacing': letterSpacing.toJson((v) => v),
    if (bold.isNotEmpty) 'bold': bold.toJson((v) => v),
    if (italic.isNotEmpty) 'italic': italic.toJson((v) => v),
    if (underline.isNotEmpty) 'underline': underline.toJson((v) => v),
    if (strikethrough.isNotEmpty)
      'strikethrough': strikethrough.toJson((v) => v),
    if (nameInk.isNotEmpty) 'nameInk': nameInk.toJson((v) => v),
    if (boxColor.isNotEmpty) 'boxColor': boxColor.toJson((v) => v),
    if (lineInk.isNotEmpty) 'lineInk': lineInk.toJson((v) => v),
    if (showLine.isNotEmpty) 'showLine': showLine.toJson((v) => v),
    if (expressionsToJson({
          'fontSize': fontSize,
          'letterSpacing': letterSpacing,
        })
        case final said when said.isNotEmpty)
      'expressions': said,
  };

  factory SeNameTagTrack.fromJson(Map<String, dynamic> json) {
    PropertyTrack<double> number(String key) => PropertyTrack.fromJson(
      json[key] as List?,
      (v) => (v! as num).toDouble(),
      expression: (json['expressions'] as Map<String, dynamic>?)?[key],
    );
    PropertyTrack<int> argb(String key) =>
        PropertyTrack.fromJson(json[key] as List?, (v) => (v! as num).toInt());
    PropertyTrack<bool> flag(String key) =>
        PropertyTrack.fromJson(json[key] as List?, (v) => v! as bool);
    return SeNameTagTrack(
      fontSize: number('fontSize'),
      letterSpacing: number('letterSpacing'),
      bold: flag('bold'),
      italic: flag('italic'),
      underline: flag('underline'),
      strikethrough: flag('strikethrough'),
      nameInk: argb('nameInk'),
      boxColor: argb('boxColor'),
      lineInk: argb('lineInk'),
      showLine: flag('showLine'),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeNameTagTrack &&
          other.fontSize == fontSize &&
          other.letterSpacing == letterSpacing &&
          other.bold == bold &&
          other.italic == italic &&
          other.underline == underline &&
          other.strikethrough == strikethrough &&
          other.nameInk == nameInk &&
          other.boxColor == boxColor &&
          other.lineInk == lineInk &&
          other.showLine == showLine;

  @override
  int get hashCode => Object.hash(
    fontSize,
    letterSpacing,
    bold,
    italic,
    underline,
    strikethrough,
    nameInk,
    boxColor,
    lineInk,
    showLine,
  );
}

/// What a tag over the picture says — and so the look a new one has and
/// what of it a hand sets.
enum SeNameTagKind {
  /// An SE row's: who speaks, and the line beside it.
  speaker,

  /// The V row's BURN-IN: the cut, and the time there (`TrackBurnIn`). It
  /// says no line, so it has no ink for one and no switch.
  burnIn,
}

class SeNameTag {
  const SeNameTag({
    this.style = defaultStyle,
    this.lineStyle = defaultLineStyle,
    this.showLine = true,
    this.track,
  }) : kind = SeNameTagKind.speaker;

  const SeNameTag._({
    required this.kind,
    required this.style,
    required this.lineStyle,
    required this.showLine,
    this.track,
  });

  /// A new burn-in's tag.
  static const SeNameTag burnIn = SeNameTag._(
    kind: SeNameTagKind.burnIn,
    style: burnInStyle,
    lineStyle: defaultLineStyle,
    showLine: false,
  );

  final SeNameTagKind kind;

  /// What a new tag of this [kind] is — what a reset puts back.
  SeNameTag get fresh => newOf(kind);

  static SeNameTag newOf(SeNameTagKind kind) => switch (kind) {
    SeNameTagKind.speaker => const SeNameTag(),
    SeNameTagKind.burnIn => burnIn,
  };

  /// The keyable members (R5 #7). Null while the tag has never been keyed,
  /// which is every tag until someone does — so the common one stays as
  /// cheap as it was.
  final SeNameTagTrack? track;

  /// This tag as it stands at [frameIndex]: the styles with every KEYED
  /// member substituted in.
  ///
  /// ONE function, so the plan, the painter and the lane value column
  /// cannot disagree about what a frame looks like — the trap the pose
  /// resolver exists to avoid on the transform side.
  SeNameTag resolveAt(int frameIndex) {
    final keys = track;
    if (keys == null || keys.isEmpty) {
      return this;
    }
    double size(double fallback) => keys.fontSize.resolveAt(
      frameIndex: frameIndex,
      orElse: () => fallback,
      space: doubleKeySpace,
    );
    double tracking(double fallback) => keys.letterSpacing.resolveAt(
      frameIndex: frameIndex,
      orElse: () => fallback,
      space: doubleKeySpace,
    );
    bool flag(PropertyTrack<bool> lane, bool fallback) => lane.resolveAt(
      frameIndex: frameIndex,
      orElse: () => fallback,
      space: boolHoldKeySpace,
    );
    int ink(PropertyTrack<int> lane, int fallback) => lane.resolveAt(
      frameIndex: frameIndex,
      orElse: () => fallback,
      space: argbKeySpace,
    );
    // Size, tracking and the letter switches are ONE lane driving both runs
    // (the user's grouping), so the line follows the name rather than
    // carrying a second set nobody asked to key.
    TextCelStyle shared(TextCelStyle run) => run.copyWith(
      fontSize: size(run.fontSize),
      letterSpacing: tracking(run.letterSpacing),
      bold: flag(keys.bold, run.bold),
      italic: flag(keys.italic, run.italic),
      underline: flag(keys.underline, run.underline),
      strikethrough: flag(keys.strikethrough, run.strikethrough),
    );
    return SeNameTag._(
      kind: kind,
      style: shared(style).copyWith(
        color: ink(keys.nameInk, style.color),
        backgroundColor: keys.boxColor.isEmpty
            ? style.backgroundColor
            : ink(keys.boxColor, style.backgroundColor ?? 0),
      ),
      lineStyle: shared(
        lineStyle,
      ).copyWith(color: ink(keys.lineInk, lineStyle.color)),
      showLine: flag(keys.showLine, showLine),
      track: keys,
    );
  }

  // The tag carried its own `position`, and rows carried a stacked default
  // so S1/S2/S3 would not pile up. Both are gone (user, 2026-08-09: "모든
  // 이름표가 캔버스 중앙에 있어도되. 그걸 트랜스폼으로 바꾸게하는거야.
  // 차이두지마").
  //
  // Every tag starts at the canvas centre and the SE row's TRANSFORM moves
  // it — the same rule a layer follows, and the reason there is nothing to
  // store here: a position field would be a second place to keep one
  // position, and a per-row default would be a third.
  //
  // ↩️I-67-Q1 (user, 2026-10-10: 「이름표를 카메라 화면 기준으로 읽는다」):
  // that transform is read in the SHOT — the frame the camera shows — so
  // the centre is the shot's, and a camera move leaves the tag where it
  // stands on screen (`ResolvedSeNameTag.shot`).

  /// The NAME run: the white-on-red box.
  final TextCelStyle style;

  /// The DIALOGUE run, hanging to the box's right — its own ink, so the
  /// line can be read against the picture while the name stays in its box.
  final TextCelStyle lineStyle;

  /// Whether the dialogue shows at all (R5 #7: a keyable member, because a
  /// name tag with no line is the ordinary アフレコ case).
  final bool showLine;

  /// The アフレコ look: white bold text in the danger-red box, the same
  /// red the SE bars and cut strikethroughs already speak.
  static const TextCelStyle defaultStyle = TextCelStyle(
    fontSize: 34,
    bold: true,
    align: TextCelAlign.left,
    color: 0xFFFFFFFF,
    backgroundColor: 0xFFC95C5C,
  );

  /// The burn-in's look: white letters in a black box — read over any
  /// picture, and told from a speaker's red one. Set to the right, being
  /// held by its top right corner (I-234-Q1). ⚠️Mine.
  static const TextCelStyle burnInStyle = TextCelStyle(
    fontSize: 34,
    bold: true,
    align: TextCelAlign.right,
    color: 0xFFFFFFFF,
    backgroundColor: 0xFF000000,
  );

  /// The line reads on the picture, so it takes an outline instead of a
  /// box — a second filled box beside the first would read as two names.
  static const TextCelStyle defaultLineStyle = TextCelStyle(
    fontSize: 34,
    bold: true,
    align: TextCelAlign.left,
    color: 0xFFFFFFFF,
    outlineColor: 0xFF202020,
    outlineWidth: 3,
  );

  SeNameTag copyWith({
    TextCelStyle? style,
    TextCelStyle? lineStyle,
    bool? showLine,
    SeNameTagTrack? track,
  }) => SeNameTag._(
    kind: kind,
    style: style ?? this.style,
    lineStyle: lineStyle ?? this.lineStyle,
    showLine: showLine ?? this.showLine,
    track: track ?? this.track,
  );

  Map<String, dynamic> toJson() => {
    'style': style.toJson(),
    if (kind == SeNameTagKind.speaker) ...{
      'lineStyle': lineStyle.toJson(),
      if (!showLine) 'showLine': false,
    },
    // Written only once a member is keyed, so an untouched tag's JSON is
    // byte-identical to what it was before keying existed.
    if (track != null && !track!.isEmpty) 'keys': track!.toJson(),
  };

  /// Read back as the [kind] of tag it was written as — which is said by
  /// where it is kept, not by the tag.
  factory SeNameTag.fromJson(
    Map<String, dynamic> json, {
    SeNameTagKind kind = SeNameTagKind.speaker,
  }) {
    final fresh = newOf(kind);
    // A stored `position` from before R5 #7 is simply dropped: the SE row's
    // transform is where a tag's place lives now, and there is no
    // production data to migrate ([[no-production-data-yet]]).
    return SeNameTag._(
      kind: kind,
      style: json['style'] is Map<String, dynamic>
          ? TextCelStyle.fromJson(json['style'] as Map<String, dynamic>)
          : fresh.style,
      lineStyle: json['lineStyle'] is Map<String, dynamic>
          ? TextCelStyle.fromJson(json['lineStyle'] as Map<String, dynamic>)
          : fresh.lineStyle,
      showLine: json['showLine'] as bool? ?? fresh.showLine,
      track: json['keys'] is Map<String, dynamic>
          ? SeNameTagTrack.fromJson(json['keys'] as Map<String, dynamic>)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeNameTag &&
          other.kind == kind &&
          other.style == style &&
          other.lineStyle == lineStyle &&
          other.showLine == showLine &&
          other.track == track;

  @override
  int get hashCode => Object.hash(kind, style, lineStyle, showLine, track);
}

// ↩️`shotRectIn` — the camera's rect on the canvas at the resting pose —
// went with I-67-Q1: a tag stands in the shot itself now, so nothing has to
// find where the shot lies on the canvas to keep a tag inside it (the
// canvas is bigger than the frame by default, 2340×1654 paper against a
// 1920×1080 camera, which is why that was ever asked).

// `defaultSeNameTagPosition` stacked unconfigured rows up from the shot's
// bottom-left so S1·S2·S3 would not pile on one spot. It is gone with the
// position field (user, 2026-08-09: "모든 이름표가 캔버스 중앙에 있어도되.
// 그걸 트랜스폼으로 바꾸게하는거야. 차이두지마").
//
// Every tag now starts at the canvas centre — the SE row's transform
// identity — and moving one is moving that row's Position. Rows DO pile up
// until you move them, and that is the point: one rule, no per-row
// exception, and the pile is visible so nobody wonders where a tag went.
// (I-67-Q1: the shot's centre — the transform is read in the shot.)

/// The width a tag may occupy before it shrinks to fit: the shot's width
/// minus the same 6% margin on both sides. Without a budget a long line
/// runs off the picture and is silently cropped.
double seNameTagWidthBudget(CanvasSize cameraFrame) =>
    cameraFrame.width * 0.88;
