import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import '../../core/identity_memo.dart';
import '../../models/app_language.dart';
import '../text/app_strings.dart';

import '../../models/app_accents.dart';
import 'text_on_ground.dart'
    show groundIsLight, textOnDarkGroundColor, textOnLightGroundColor;

/// The app-wide dark palette (TVPaint/OpenToonz-style flat charcoal).
///
/// Every UI color that is not derived from [ColorScheme] at build time should
/// reference one of these constants so the palette stays adjustable in one
/// place. The accent is deliberately a single hue used sparingly: playhead,
/// selection, active states.
///
/// THE RULE: a neutral is a FILL, a LINE, an INK or a WASH — never two of
/// those. That is what the old palette broke, and why it read as six greys
/// that nobody could tell apart: #26282B was a toolbar AND the ink written on
/// timeline paper, #303336 was the top strip AND a pressed tool button,
/// #1A1C1E was "furthest back" AND a labelled cell in a data table.
///
/// So there are exactly THREE FILLS. [backdrop] is below every chrome
/// surface. [surface] is every opaque chrome surface — panel bodies, tab
/// strips, dock backgrounds and section bands are all one colour, because
/// they are all the same thing. [surfaceHigh] is never at rest: it is a
/// control the pointer is on or that is switched on, and the surfaces the
/// pointer summons (menus, tooltips).
///
/// And the window's STRIPS, which no other surface is: the ground they lie
/// on ([strip]) and the pills on it ([pill]), told apart from each other
/// (F-750). ↩️They were [surface] too.
///
/// The third level is spent UPWARD on state rather than downward on a floor,
/// because the floor is the artwork now.
abstract final class AppColors {
  /// The LIVE accent settings (UI-R22 #5): the app root rebuilds its
  /// theme off this notifier; the session restores/persists it.
  static final ValueNotifier<AppAccentSettings> accentSettings =
      ValueNotifier<AppAccentSettings>(const AppAccentSettings());

  /// Which palette the chrome wears now (I-143).
  static AppColorMode get mode => accentSettings.value.mode;

  static AppPalette get _palette => switch (mode) {
    AppColorMode.dark => AppPalette.dark,
    AppColorMode.light => AppPalette.light,
  };

  /// The accent — selection, playhead, active toggles (default teal;
  /// customizable, UI-R22 #5).
  ///
  /// 🗣️I-143-Q4 (유저 2026-10-30, 「라이트에서만 진하게」): on the light
  /// palette the picked hue is darkened until it stands 3:1 against
  /// [surface] — the eight presets fell to 1.7–3.4:1 on the light grey, and
  /// the playhead and a selection with them. The swatch the user picked
  /// stays the colour they picked.
  static Color get accent => _accent.resolve(
    identity: accentSettings.value,
    build: () => switch (mode) {
      AppColorMode.dark => accentSettings.value.accent,
      AppColorMode.light => _deepened(accentSettings.value.accent, surface),
    },
  );

  static final _accent = IdentityMemo<Color>();

  /// [colour]'s hue and saturation, darkened a step at a time until it
  /// stands 3:1 against [ground].
  static Color _deepened(Color colour, Color ground) {
    final groundLuminance = ground.computeLuminance();
    var hsl = HSLColor.fromColor(colour);
    while (hsl.lightness > 0.05 &&
        (groundLuminance + 0.05) / (hsl.toColor().computeLuminance() + 0.05) <
            3) {
      hsl = hsl.withLightness(hsl.lightness - 0.01);
    }
    return hsl.toColor();
  }

  /// What is written on the accent — a badge's count, a filled button's
  /// label: the dark floor where the chrome is dark and black where it is
  /// light (I-143-Q3, the mockup's), and white where the accent itself is
  /// dark, by the text-on-ground law's own crossover ([groundIsLight]).
  ///
  /// 🗣️I-198 (유저 2026-12-07, 「흰색, 검정색도 추가」): a black accent wore
  /// black on black. ↩️The ink went by the palette alone.
  static Color get onAccent => !groundIsLight(accent)
      ? textOnDarkGroundColor
      : switch (mode) {
          AppColorMode.dark => backdrop,
          AppColorMode.light => textOnLightGroundColor,
        };

  /// The colour of a `＋` glyph, wherever one appears.
  ///
  /// 유저 확정 (2026-08-10): *"＋의 강조색은 ＋라는 아이콘에만 있는건 좋다고
  /// 생각해. ＋가있는 모든곳. 공통적으로."* — so this is a law about the
  /// GLYPH, not about any one bar, and it lives in one place rather than
  /// being re-decided at each button. Never the border, never a caret, never
  /// the label beside it: the plus itself and nothing else.
  ///
  /// A disabled glyph is dim rather than coloured — an accent that still
  /// burns on a dead button would be advertising a door that is shut.
  ///
  /// 🚨T16 — this is NAMED rather than left as `null`, and that is the whole
  /// fix. Handing the icon back with no colour let the BUTTON's own ink
  /// answer instead, and a button has two of those: [text] while it is live
  /// and this one once it is not. Crossing from red to grey therefore went
  /// through near-white — 유저: 「빨강→하양→회색. 중간에 이상하게 하얀색이
  /// 존재하는 버그」 — and a bar that BAKES (the timeline's command groups are
  /// baked pictures) can be folded mid-crossing and keep the white forever.
  ///
  /// ★A colour that is always one of two named values cannot have a third
  /// state to freeze on. The value is the same grey the button theme dims to
  /// (`disabledForegroundColor`), so nothing looks different at rest — what
  /// changes is that the in-between has nowhere to live.
  static Color get glyphDisabled => textDim.withValues(alpha: 0.5);

  static Color addGlyph({required bool enabled}) =>
      enabled ? accent : glyphDisabled;

  /// The colour of a DELETE glyph, wherever one appears — [addGlyph]'s twin.
  ///
  /// 유저 확정 (2026-08-12): 「+버튼은 강조색이라는 공통규칙있는데, 딜리트는
  /// 지금처럼 빨간색 공통규칙두자」. Same shape as the plus rule and for the
  /// same reason: 「모든 곳」 has to be one decision rather than the same
  /// decision made again at each button. The GLYPH only — never the border,
  /// never the label beside it — and it goes dark with the button.
  ///
  /// Dims to [glyphDisabled] for the reason spelled out there: this is the
  /// twin the user actually caught turning white.
  static Color deleteGlyph({required bool enabled}) =>
      enabled ? danger : glyphDisabled;

  /// The colour of a SELECTION SESSION's chrome — everything the canvas
  /// draws around a lifted selection while it is still unconfirmed: the
  /// marching ants, the transform box and its handles, the confirm button.
  ///
  /// RED means the session holds changes that have not landed; GREEN means
  /// it is confirmed or untouched (R16-①, TVP grammar).
  ///
  /// 유저 2026-08-27 실기: 「변경사항이 있으면 변형툴 ui? 실루엣을 다른색으로.
  /// 예를들어 빨간색? 그러고 변형된 상황. 변경된게 없으면 초록색으로」 — the
  /// ants and the button already answered that way and the transform box did
  /// not, because each of the three carried its own copy of the pair. One
  /// question gets one answer, in one place.
  ///
  /// ⛔NOT [danger]. That red is chrome talking about chrome; these two are
  /// drawn ON THE ARTWORK and have to stay readable over whatever the user
  /// painted, which is why they are the saturated pair rather than the muted
  /// one.
  static Color selectionSession({required bool changed}) =>
      changed ? const Color(0xFFFF4444) : const Color(0xFF2ECC71);

  /// FILL 1 — below every chrome surface: the scaffold, a well cut into a
  /// panel.
  static Color get backdrop => _palette.backdrop;

  /// FILL 2 — every opaque chrome surface, no exceptions. The app talking
  /// about itself.
  static Color get surface => _palette.surface;

  /// FILL 3 — never at rest: a control the pointer is on or that is switched
  /// on, and the surfaces the pointer summons (menus, tooltips).
  static Color get surfaceHigh => _palette.surfaceHigh;

  /// THE STRIPS — the ground of the two side strips and of the top one.
  ///
  /// 🗣️유저 2026-12-25: 「띠있는게 다크가 배경이랑 너무 똑같아서 섬이랑
  /// 차이안보이니까 차이둬서 보여줘」 — the three tones a strip shows, its
  /// ground, its pills and what is shown in a pill, stand apart in either
  /// palette.
  static Color get strip => _palette.strip;

  /// THE STRIPS — a pill on one ([StripPill]).
  static Color get pill => _palette.pill;

  /// THE STRIPS — what is SHOWN, in a pill: the project on screen, and the
  /// colour's button while its panel is open. An icon button that is on is
  /// the accent instead ([AppShapes.iconButton]); a name and a colour are
  /// not written on it.
  static Color get pillShown => _palette.pillShown;

  /// The two SHADES of the chrome: a wash laid over a fill, or the resting
  /// plate of something that sits ON a fill (a storyboard cut block, a
  /// section band). What they may never be is a chrome surface themselves —
  /// there are three of those and these are not among them.
  ///
  /// They exist because a wash used to borrow whichever surface happened to
  /// sit one step away, and those surfaces are collapsing into ONE fill — a
  /// wash mixed with the very surface it washes composites to nothing at all.
  /// The readouts that ride on them ("past the cut end", "outside the
  /// playback range", "outside the sheet") are colour-only, with no line or
  /// glyph behind them, so they would not degrade, they would disappear.
  ///
  /// [washUp] lifts the fill beneath it; [washDown] sinks it.
  static Color get washUp => _palette.washUp;
  static Color get washDown => _palette.washDown;

  /// LINE — a seam between cells inside one surface.
  static Color get hairline => _palette.hairline;

  /// LINE — a grip you have not touched yet: block outlines, field borders,
  /// a scrollbar thumb at rest.
  static Color get hairlineStrong => _palette.hairlineStrong;

  /// LINE — your pointer is on the grip itself. The interaction half of what
  /// used to be [textDim]; it left the text family, because a colour cannot
  /// be both "this text is secondary" and "your hand is here".
  static Color get gripHover => _palette.gripHover;

  /// LINE — the one line that must read on chrome AND on near-white sheet
  /// paper in the same stroke: the 1-second beat, drawn straight across
  /// exposed blocks and empty rows alike.
  ///
  /// It used to borrow the secondary INK, and when that ink was raised for
  /// legibility on dark chrome the beat came along for the ride and lost the
  /// paper — 3.19:1 to 2.08:1. A colour cannot be both "this text is
  /// secondary" and "the strongest line on the sheet", so it is its own line
  /// now, held at the mid-tone that survives both substrates.
  static const Color beatLine = Color(0xFF7C8184);

  /// LINE — where a key carried across a header graph SNAPS
  /// (graph-key-drag-snaps): AE draws its snap line orange.
  ///
  /// ⚠️Mine: this orange. No colour of the app's said 「snapped」 before
  /// it, and it is drawn over a graph's lines of every colour, on either
  /// palette.
  static const Color snapLine = Color(0xFFFF9500);

  /// INK — primary text and icons.
  static Color get text => _palette.text;

  /// INK — secondary text and inactive icons. Raised from the old #7C8184,
  /// which sat at 4.15:1 on the panel surface: it was the app's most-read
  /// colour (116 sites) and it was the least legible one.
  static Color get textDim => _palette.textDim;

  /// 「OFF」 — the alpha a switched-off icon or plate wears: the onion, the
  /// fx glyph, the hidden row's label plate, and a boolean button whose
  /// group has another member on.
  ///
  /// ⚠️It was the literal 0.45, written at each of its wearers with a
  /// comment at one of them explaining that the others had to match by
  /// hand — and then the rail's `layerRailOffAlpha`. The shared boolean
  /// button wears it too, and a widget in `ui/widgets` has no business
  /// importing the rail: the 0.45 was never the rail's own.
  static const double offAlpha = 0.45;

  /// A shortcut key printed after a row's own name — 「저장 Ctrl+S」, a tool
  /// library tile's 「W」 (`ShortcutKeysText`).
  ///
  /// 🗣️유저 2026-09-13: 「단축키 색 지금보다 더 불투명도 낮춰서. 진짜
  /// 흐리게.」 It was [textDim] itself — the colour secondary TEXT reads in —
  /// and a key beside a name is quieter than that.
  static Color get shortcutKeys => textDim.withValues(alpha: 0.45);

  /// [shortcutKeys] on a row that cannot be pressed.
  static Color get shortcutKeysDisabled => textDim.withValues(alpha: 0.22);

  /// Muted red for destructive/warning marks (cut-end boundary).
  static Color get danger => _palette.danger;

  /// The のりしろ boundary — where a cut is DRAWN to, past the red line that
  /// says where it plays to.
  ///
  /// ⚠️This is the ACCENT (user 2026-08-11), reversing the muted `#5C8AC9`
  /// blue this used to be: I had argued a fixed hue kept the accent meaning
  /// "selection, playhead, active state", but the user wants the app's accent
  /// here. ⇒ non-const, since the accent is a live setting.
  static Color get noriShiro => accent;
}

/// The values of [AppColors]' neutrals, one set per [AppColorMode]. The
/// roles are the tokens' own (their docs say what each is for); a palette
/// only says what colour that role is.
///
/// 🗣️I-143-Q3 (유저 2026-10-30, 「이대로」): the light set is the mockup's
/// (artifact 879imeRC7AgiNXzKqdQRzb) — the dark one's structure kept, the
/// floor below the panels below the hovered and switched-on controls, and
/// the ink a dark grey rather than black (10.7:1 on the panel).
///
/// 🗣️F-750-Q2 (유저 2026-12-25, 「띠는 가로 만들고」): the dark set and both
/// palettes' strips are that drawing's.
/// ⛔Not its light panels (#FBFBFC): the timeline's blocks and its camera's
/// keys are white paper (`timelineDrawingHeldColor`, the user's own), and on
/// a panel as white they were gone — 🔬in the drawing itself, whose camera
/// row shows no key.
final class AppPalette {
  const AppPalette({
    required this.backdrop,
    required this.surface,
    required this.surfaceHigh,
    required this.strip,
    required this.pill,
    required this.pillShown,
    required this.washUp,
    required this.washDown,
    required this.hairline,
    required this.hairlineStrong,
    required this.gripHover,
    required this.text,
    required this.textDim,
    required this.danger,
  });

  final Color backdrop;
  final Color surface;
  final Color surfaceHigh;
  final Color strip;
  final Color pill;
  final Color pillShown;
  final Color washUp;
  final Color washDown;
  final Color hairline;
  final Color hairlineStrong;
  final Color gripHover;
  final Color text;
  final Color textDim;
  final Color danger;

  static const dark = AppPalette(
    backdrop: Color(0xFF0C0D0E),
    surface: Color(0xFF202226),
    surfaceHigh: Color(0xFF34373C),
    strip: Color(0xFF202226),
    pill: Color(0xFF32353A),
    pillShown: Color(0xFF4A4E55),
    washUp: Color(0xFF292C30),
    washDown: Color(0xFF191B1E),
    hairline: Color(0xFF2E3136),
    hairlineStrong: Color(0xFF484D54),
    gripHover: Color(0xFF858B92),
    text: Color(0xFFD8DBDF),
    textDim: Color(0xFF9CA2A9),
    danger: Color(0xFFD0615F),
  );

  static const light = AppPalette(
    backdrop: Color(0xFFD2D5D9),
    surface: Color(0xFFE4E7EA),
    surfaceHigh: Color(0xFFFAFBFC),
    strip: Color(0xFFDADDE1),
    pill: Color(0xFFFBFBFC),
    pillShown: Color(0xFFE6E9EC),
    washUp: Color(0xFFEEF0F2),
    washDown: Color(0xFFD9DCE0),
    hairline: Color(0xFFC6CBCF),
    hairlineStrong: Color(0xFFA7ACB1),
    gripHover: Color(0xFF6B7075),
    text: Color(0xFF2C3034),
    textDim: Color(0xFF565B60),
    danger: Color(0xFFB5403F),
  );
}

/// The app's one corner.
///
/// There is a single button in this app. Not a single button WIDGET — a
/// single button SHAPE, worn by the tool buttons, the panel buttons, the
/// project chips, the overflow, and the buttons inside the timeline alike.
/// They differ in size and in nothing else.
///
/// The corner is a SUPERELLIPSE, and only the corner is. Drawing the whole
/// rectangle as a superellipse bows the straight edges, which is wrong at
/// any size and ridiculous at panel size; [RoundedSuperellipseBorder]
/// rounds the four corners on a superellipse and leaves the sides flat, so
/// a 1800px edge with a 20px radius shows no bow at all.
///
/// Two families, because they are answering different questions:
///
///  * A CONTROL's radius is a fixed fraction of its own size
///    ([controlCornerRatio]), so the family reads as one shape at 42, 34
///    and 32. Scaling a control without scaling its corner is what makes a
///    small button look like a different button.
///  * A CONTAINER's radius is absolute. A panel is not a big button, and a
///    ratio would give a 350px-tall timeline a 98px corner.
abstract final class AppShapes {
  /// A control's corner as a fraction of its short axis.
  static const double controlCornerRatio = 0.28;

  /// The three control sizes: the rail/strip button, the dialog action and
  /// chip, the dense inline control.
  static const double controlLarge = 42;
  static const double controlMedium = 34;
  static const double controlSmall = 32;

  /// The corner a control of [size] wears.
  static double controlRadius(double size) => size * controlCornerRatio;

  /// A window that the pointer summoned: dialogs, menus, popovers.
  static const double windowRadius = 6;

  /// A well cut into a surface: text fields, swatches, inline plates. The
  /// smallest corner the app draws.
  static const double wellRadius = 4;

  /// A panel FLOATING over the artwork — the timeline, and whatever else
  /// comes to rest on the canvas rather than beside it. Deliberately larger
  /// than [windowRadius]: a floating panel has to read as a separate object
  /// lying on the drawing, not as a region of chrome that happens to end.
  static const double floatingPanelRadius = 18;

  /// The shape of a control whose short axis is [size].
  static RoundedSuperellipseBorder control(
    double size, {
    BorderSide side = BorderSide.none,
  }) => RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(controlRadius(size))),
    side: side,
  );

  /// AN ICON BUTTON IS A CIRCLE, as wide as its box is short.
  ///
  /// 🗣️유저 2026-12-25: 「지금 호버했을때는 모서리 슈퍼타원인 사각형에
  /// 가까운느낌인데 호버했을때나 활성화때든 동일하게 원으로 하고싶은데. 버튼
  /// 자체를 인식 자체를 원으로」 — the hover, the press and the ON state fill
  /// this one circle and differ in the colour alone
  /// (`a-lit-strip-button-is-told-at-a-glance`).
  /// ⛔Not a button that draws its EDGE (`AppIconButton.outlined`), nor one
  /// that wears a word: those are plates, [control]'s.
  static const CircleBorder iconButton = CircleBorder();

  /// A STRIP'S PILL (`StripPill`): its ends are half circles, round the
  /// circles that stand in them ([iconButton]).
  static const RoundedRectangleBorder pill = RoundedRectangleBorder(
    // Longer than any pill is thick: held to half of that.
    borderRadius: BorderRadius.all(Radius.circular(999)),
  );

  /// The shape of a container with an absolute [radius] — one of
  /// [windowRadius], [wellRadius] or [floatingPanelRadius].
  static RoundedSuperellipseBorder container(
    double radius, {
    BorderSide side = BorderSide.none,
  }) => RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(radius)),
    side: side,
  );

  /// A container whose corners are not all the same — a region that floats
  /// over the artwork on some edges and lies on the window's own edge on
  /// others, where a rounded corner would show the scaffold through the
  /// notch instead of the drawing.
  static RoundedSuperellipseBorder containerRadius(
    BorderRadius radius, {
    BorderSide side = BorderSide.none,
  }) => RoundedSuperellipseBorder(borderRadius: radius, side: side);

  /// ⛔There is no clipper here any more — clip with `SuperellipseClip`.
  ///
  /// It used to be `ShapeBorderClipper` inside a `ClipPath`, chosen over
  /// `ClipRSuperellipse` because that widget's `hitTest` asks only
  /// `outerRect.contains()`, so the four corners it visibly cuts away
  /// still swallow pointers — a floating panel drawn that way eats
  /// strokes in a square of empty canvas at each corner. That reasoning
  /// is intact and `SuperellipseClip` keeps it, by asking
  /// `RSuperellipse.contains`, which is exact.
  ///
  /// What it does NOT keep is the `Path`: `pushClipPath` shifts the path
  /// by the paint offset, allocating a fresh `Path` — and therefore a
  /// fresh generation id, and therefore a clip-mask cache miss — on every
  /// single paint, at every clip site, forever. The engine's superellipse
  /// op takes a value instead.
  ///
  /// (`ContinuousRectangleBorder` remains out for its own reason: it is
  /// not a superellipse at all, it is a squircle-ish approximation that
  /// reads as a lozenge.)
}

/// THE FACE OF A FILLED CORNER WITH AN EDGE — an [AppShapes] shape filled
/// with [color] and edged with its side, the edge drawn by FILLS: the
/// side's colour over the whole shape, [color] over the shape the side's
/// width in.
///
/// 🗣️a-live-dock-frame-costs-a-whole-draw-Q9 (유저 2026-11-08, 2: 「가장자리를
/// 정확한 식으로 칠하게 바꿔 그려 본다(먼저 탐침으로 잰다)」): a superellipse's
/// side as [RoundedSuperellipseBorder] draws it — a stroke — is multisampled,
/// and the image a still region takes of it parts from the screen by up to
/// 49/255 at its edges; the same side as two fills parts by 3~5 (🔬the
/// Surface's edge probe, 11-08 04:40: `control` 49, `control-fills` 3~5). A
/// region's image and the region live then look the same. The framework
/// already draws a rounded RECTANGLE's side so (`drawDRRect`, which is why
/// `rrect-line` agreed at 0); a superellipse has no such ring.
///
/// ⛔Only over an OPAQUE inside, and a side laid inside the shape (as every
/// side the app draws is): the inside's fill is what draws the side's inner
/// edge, so a translucent inside would let the side's colour show through
/// it. Such a face is drawn as [ShapeDecoration] draws it.
class SuperellipseFace extends ShapeDecoration {
  const SuperellipseFace({
    required Color super.color,
    required this.edge,
    super.shadows,
  }) : super(shape: edge);

  /// The shape, its side the edge — what [shape] is, typed.
  final RoundedSuperellipseBorder edge;

  /// Whether the edge is drawn by fills: there is one, laid inside, over an
  /// opaque inside.
  bool get _edgedByFills =>
      edge.side.style == BorderStyle.solid &&
      edge.side.width > 0 &&
      edge.side.strokeAlign == BorderSide.strokeAlignInside &&
      color!.a == 1;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _edgedByFills
      ? _SuperellipseFacePainter(this, onChanged)
      : super.createBoxPainter(onChanged);
}

class _SuperellipseFacePainter extends BoxPainter {
  _SuperellipseFacePainter(this._face, super.onChanged);

  final SuperellipseFace _face;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final side = _face.edge.side;
    final inside = Paint()..color = _face.color!;
    final room = offset & configuration.size!;
    final corners = _face.edge.borderRadius.resolve(
      configuration.textDirection,
    );
    final outer = corners.toRSuperellipse(room);
    for (final shadow in _face.shadows ?? const <BoxShadow>[]) {
      canvas.drawRSuperellipse(
        corners.toRSuperellipse(
          room.shift(shadow.offset).inflate(shadow.spreadRadius),
        ),
        shadow.toPaint(),
      );
    }
    // A translucent side lies over the inside, as its stroke did.
    if (side.color.a < 1) {
      canvas.drawRSuperellipse(outer, inside);
    }
    canvas
      ..drawRSuperellipse(outer, Paint()..color = side.color)
      ..drawRSuperellipse(outer.deflate(side.width), inside);
  }
}

/// The cursor of everything a press acts on — a button, a toggle, a menu's
/// row, a tab, a swatch: the HAND while it is live, the arrow while it is
/// dead. A Material button reads it from this theme; an `InkWell`, which no
/// theme reaches, names it (`a_press_points_with_the_hand_test` holds
/// every one to it); the app's own faces resolve it ([PressFace]).
///
/// 🗣️유저 2026-10-25 (board `frame-panels-build-in-one-frame-Q2`):
/// 「손가락으로 통일」. ↩️Until then the app showed both, and nobody had
/// chosen either: its own faces the hand (since 2026-09-10), every
/// Material button and `InkWell` the arrow — Flutter 3.47's
/// `adaptiveClickable`, which is the hand on the web only.
///
/// ⛔Not the cursor of what a press merely LANDS on — a cell, a row, the
/// canvas, a barrier that closes an editor: a press claim says who owns a
/// press, not that the thing under it is a button.
abstract final class AppCursors {
  static const WidgetStateMouseCursor press = WidgetStateMouseCursor.clickable;

  /// [press] for a control that is [live] or not.
  static MouseCursor pressWhen({required bool live}) =>
      press.resolve({if (!live) WidgetState.disabled});
}

/// Every popup menu opens INSTANTLY (R4 #2): Material's default grow +
/// staggered item fade read as entries appearing one by one — pass this to
/// each `showMenu`/`PopupMenuButton` as `popUpAnimationStyle`.
const AnimationStyle instantMenuAnimation = AnimationStyle.noAnimation;

/// THE SUMMONED WINDOW'S SKIN — one definition for every surface the
/// pointer calls up: menus, flyouts, and the anchored sub-windows.
///
/// 🐛유저, R6 #4: 「앵커팝오버등이 규격들이 다 제각각임. 텍스트사이즈도 다
/// 다르고 이상함. 공통로직사용해서 통일화」. There were three of these, and
/// they disagreed about the two things anyone notices first — the outline
/// and the shadow:
///
///  * the anchored popup drew NO outline, at elevation 6;
///  * [PopupMenuThemeData] drew a hairline at whatever elevation Material
///    picked that year, with the M3 surface tint still switched on, so its
///    fill was not even the same colour as the other two;
///  * [MenuStyle] drew a hairline at elevation 0 — no shadow at all.
///
/// Three windows wearing one name. Restyling any of them restyles all of
/// them now, which is what the shared shell was supposed to buy in the
/// first place (R28 #9).
abstract final class AppPopupSurface {
  /// The one summoned surface (FILL 3): menus, tooltips and popovers are
  /// the same kind of thing — chrome the pointer called up, sitting over
  /// chrome that was already there.
  /// 🚨유저 2026-08-28: 「겹이랑 팝오버랑 색이 다르거든? 겹은 **진한 검정**이고
  /// 팝오버는 회색인데, 이 **진한검정 아주 마음에들었어.** 이 색을 바탕으로
  /// **공통창 다 변경**하고싶어」.
  ///
  /// The submenu had that black only because it bypassed this token and named
  /// [AppColors.surface] itself — which is the whole reason the two could
  /// differ at all. The darker value moves HERE instead, so 「뭐 하나 바꾸면
  /// 알아서 변경되겟지?」 is true: menus, tooltips, dialogs and popovers all
  /// read it. ⛔A window that spells the value out is a copy even while the
  /// two happen to match — `one_summoned_surface_test` scans for that.
  static Color get color => AppColors.surface;

  /// Enough shadow to lift the window off the panel under it. A summoned
  /// window is not docked to anything, so it may not read as flush.
  static const double elevation = 6;

  static BorderSide get edge => BorderSide(color: AppColors.hairline);

  /// ⚠️Material 3 tints an elevated surface with the primary colour unless
  /// it is told not to. The app paints its own greys and any tint is a
  /// drift, so every consumer passes this.
  static const Color surfaceTint = Colors.transparent;

  static RoundedSuperellipseBorder get shape =>
      AppShapes.container(AppShapes.windowRadius, side: edge);
}

/// The one outline every text input wears: hairline at rest, accent on
/// focus, danger on error, 4px corners. Inline cell editors that must stay
/// bare opt out of ALL of it at the call site — the fill, the padding and
/// the border of every state: what a decoration leaves unset, the theme
/// fills in (`InlineEditField`, `SheetTextEditLayer`).
/// A field is the one control that cannot take [AppShapes]: Material wants
/// an [InputBorder] here, and the superellipse borders are [OutlinedBorder]s.
/// It still reads its radius from the same place, so the well corner moves
/// once when it moves.
OutlineInputBorder _fieldBorder(Color color) => OutlineInputBorder(
  borderRadius: const BorderRadius.all(Radius.circular(AppShapes.wellRadius)),
  borderSide: BorderSide(color: color),
);

/// The accent washed into the panel surface.
///
/// The container roles used to be six frozen teal literals that did NOT
/// follow the live accent, so any of the seven non-teal presets stranded the
/// active-row tint, the storyboard chips and the layer controls on green —
/// and painted dark teal text on a red fill in the export queue. Deriving
/// them costs two lines and makes the accent mean something again.
///
/// The alphas are chosen to land on the values those literals had, so
/// switching to a derivation is not also a visual change.
Color _accentWash(double alpha) => Color.alphaBlend(
  AppColors.accent.withValues(alpha: alpha),
  AppColors.surface,
);

ColorScheme _buildColorScheme() {
  // Non-const: the accent is LIVE now (UI-R22 #5) — the app root
  // rebuilds the theme when the accent settings change.
  final onAccent = AppColors.onAccent;
  return ColorScheme(
    brightness: switch (AppColors.mode) {
      AppColorMode.dark => Brightness.dark,
      AppColorMode.light => Brightness.light,
    },
    primary: AppColors.accent,
    onPrimary: onAccent,
    primaryContainer: _accentWash(0.26),
    onPrimaryContainer: AppColors.text,
    secondary: AppColors.accent,
    onSecondary: onAccent,
    secondaryContainer: _accentWash(0.20),
    onSecondaryContainer: AppColors.text,
    error: AppColors.danger,
    onError: AppColors.backdrop,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    // THREE FILLS. Everything inert is one surface; the container ladder
    // below is not six steps of chrome any more, it is one chrome plus the
    // floor beneath it plus the one level reserved for state.
    surfaceDim: AppColors.backdrop,
    surfaceContainerLowest: AppColors.backdrop,
    surfaceContainerLow: AppColors.surface,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surfaceHigh,
    surfaceContainerHighest: AppColors.surface,
    onSurfaceVariant: AppColors.textDim,
    outline: AppColors.hairlineStrong,
    outlineVariant: AppColors.hairline,
  );
}

/// The single app theme: flat dark surfaces, hairline borders, compact

/// icon-first controls with tooltips.
/// 🚨★★★앱이 무슨 글씨로 말하는가 — **한 곳에서 정한다.**
///
/// 유저 확정 2026-08-28: 일본어 **BIZ UDPGothic**(「작은크기 가독성 목표로해서
/// 아주 읽기쉬워」) + 한글 **나눔고딕**. 그 전까지 앱은 **자기 폰트가 없어서**
/// OS 가 주는 것을 입었고, 같은 화면이 Windows·mac·Android 에서 달랐다.
///
/// ⛔**진짜 폰트 이름을 여기 말고 어디에도 쓰지 않는다.** `TextStyle` 하나가
/// 자기 `fontFamily` 를 적는 순간 그 위젯만 다른 글씨가 되고, 그건 값이 같을
/// 때는 안 보이다가 폰트를 바꾸는 날 갈라진다.
///
/// ⚠️예외는 **제네릭 `'monospace'`** 하나다(실측 8곳 · 5파일). 그건 폰트를
/// 고르는 게 아니라 「고정폭이면 된다」는 말이라 OS 에 맡기는 것이 맞다 —
/// 진짜 이름은 `the_app_has_one_face_test` 가 소스를 훑어 막는다.
/// 🔜고정폭까지 통일하려면 모노스페이스 폰트를 한 벌 더 번들해야 한다(미결).
abstract final class AppTypography {
  /// 🚨★★★**언어를 받는다 — 한자가 언어마다 다른 글자이기 때문이다.**
  ///
  /// 일본과 중국은 한자의 **코드포인트를 공유하지만 자형이 다르다.** 앞에 선
  /// 폰트가 그 자형을 정하므로, 일본어 폰트를 그대로 중국어에 씌우면 중국
  /// 사람에게는 틀린 글자로 보인다.
  ///
  /// 🗣️gpu-int-spec-word-bake-Q2 (유저 2026-11-05): 「중국어 글꼴을
  /// 번들한다」 — 중국어는 간체 글꼴 [_simplifiedFamily] 가 앞에 서고, 그 뒤는
  /// 다른 언어의 순서 그대로다. 블록 글자를 GPU 엔진이 직접 그리게 되면서
  /// (같은 카드 Q1) 엔진은 OS 글꼴을 볼 수 없으므로, Flutter 와 엔진이 같은
  /// 파일을 쓴다. 🔬앱의 중국어 한자 803자를 이 파일이 전부 갖는다(11-05 실측
  /// — `the_app_has_one_face_test` 가 파일로 지킨다).
  ///
  /// ⚠️뒤에 BIZ 를 남긴 것은 세션이 정했다(11-05): 간체 글꼴에 없는 글자 —
  /// 라틴 확장 A 128자 중 98자(프랑스어 œ 등), 한자 16자 — 를 OS 가 아니라
  /// 번들 글꼴이 그리게. 한글은 그 뒤 나눔고딕이 그린다.
  ///
  /// ↩️I-4-Q10 (2026-08-28, 답 1)은 중국어를 OS 에 맡겼다: BIZ 는 앱의 중국어
  /// 한자를 다 갖지 않아(그때 582자 중 174자, 11-05 에 다시 세면 803자 중
  /// 240자) 한 문장 안에서 일본 자형과 OS 폰트로 섞였기 때문이다.
  ///
  /// 🗣️I-230-Q1 (유저 2026-12-20): 「둘다 추천대로」 — 번체는 대만 글꼴이 앞에
  /// 선다: 간체 글꼴도 Big5 의 한자를 다 갖지만, 그 자형은 대륙의 것이다.
  static String familyFor(AppLanguage language) => switch (language) {
    AppLanguage.zhHans => _simplifiedFamily,
    AppLanguage.zhHant => _traditionalFamily,
    _ => _family,
  };

  /// 🗣️connection-round-checklist-Q21 (유저 2026-11-08): 「UI 글꼴 끝에 Noto
  /// Sans SC 를 더한다」 — outside the Chinese UI, a letter neither BIZ nor
  /// 나눔고딕 has is drawn by the bundled Chinese face, not the machine's.
  /// The GPU engine, which draws a narrowed block word, sees no OS face, so
  /// Flutter and the engine set the UI in this one order (the canvas
  /// letters' answer to the same question, engine-canvas-letters-Q2).
  /// ↩️Such a letter was the OS's face's until then — and the engine's
  /// empty box in a narrowed word.
  ///
  /// 🗣️I-230-Q1 (유저 2026-12-20): the Traditional face is the last of
  /// them, for the 1,695 letters it alone has. Every UI goes down the one
  /// order, its own face taken to the front.
  static List<String> fallbackFor(AppLanguage language) => switch (language) {
    AppLanguage.zhHans => const [_family, ..._fallback, _traditionalFamily],
    AppLanguage.zhHant => const [_family, ..._fallback, _simplifiedFamily],
    _ => documentFallback,
  };

  /// [style] in the face the app speaks in now.
  ///
  /// 🚨★★★**A THEME SLOT THAT TAKES A WHOLE TEXT STYLE NEVER HEARS
  /// `ThemeData.fontFamily`.** That one reaches the TEXT THEME. A button's
  /// style and a tooltip's REPLACE the text theme's style rather than merge
  /// into it, so a style written there with a size and no face printed in
  /// the machine's own face: a window's 취소 · 확인, the timeline bar's
  /// 1 · 2 · 3 · 4 · N and every tooltip (found 2026-10-01 — a test that
  /// loads only the app's faces printed a Korean label as boxes; measured
  /// slot by slot 2026-10-06).
  ///
  /// ⛔So every `textStyle:` in this file goes through here, and
  /// `the_app_has_one_face_test` reads the file to hold that.
  static TextStyle inTheAppFace(TextStyle style) => style.copyWith(
    fontFamily: familyFor(AppText.language),
    fontFamilyFallback: fallbackFor(AppText.language),
  );

  /// One line of [style], as tall as the face in front has it whichever faces
  /// draw its words — for words laid by the foot of their line beside others.
  ///
  /// korean-tab-names-without-a-space-stand-a-hair-higher (검증/서피스
  /// 2026-12-22): a line is as tall as the faces in it ask. 나눔고딕 leaves
  /// more under its letters than BIZ UDPGothic, so a name of Hangul alone
  /// stood a pixel or two over its neighbours.
  static StrutStyle oneLineOf(TextStyle style) => StrutStyle.fromTextStyle(
    inTheAppFace(style),
    forceStrutHeight: true,
  );

  /// ⚠️이름이 아니라 **순서가 각 문자를 어느 폰트로 보낼지 정한다** — Flutter 는
  /// 글리프가 없는 폰트를 건너뛰므로, 앞의 폰트에 없는 글자만 뒤로 내려간다.
  ///
  /// 🚨**일본어가 앞이다.** 이 앱은 일본 애니메이션 제작 도구이므로 한자는 일본
  /// 자형이어야 한다(유저: 「난 한글이 아니라 **일본어 폰트가 중요해**」).
  static const String _family = 'BIZ UDPGothic';

  /// 나눔고딕은 **한글만** 그린다 — 앞의 BIZ 가 라틴·프랑스어 악센트·가나·한자를
  /// 전부 가져가므로. ⚠️순서가 반대였으면 é 가 두부가 됐을 것이다: 나눔고딕에는
  /// 라틴 확장이 없고 BIZ 에는 프랑스어 32/32 가 다 있다(실측).
  ///
  /// 🔬**크기로 골랐다**: BIZ 의 作 은 em 의 95×95%를 쓰는데(흔한 고딕은 88~92 —
  /// 그게 UD 다), 나눔고딕의 가는 87×92 로 후보 중 가장 가깝다. 작으면 같은
  /// 12px 에서 **한글만 작아 보이고** 폰트가 둘이라는 사실이 화면에 드러난다.
  ///
  /// 🚨F-524 (유저 2026-11-01): 「2~4를 쓴다치면 물결표모양이 위에 붙어서
  /// 써짐 … 중앙에 써졌으면하는데」. The keyboard's `~` (U+007E, not the
  /// 〜 · ～ a Japanese IME types) was BIZ's, which draws it as a small high
  /// tilde: its middle at 71.7% of the em, the digits' at 38.5% and
  /// 나눔고딕's `~` at 36.9%. The order cannot send a letter on while the
  /// face in front of it has one — so that ONE code point is taken out of
  /// the bundled BIZ files' cmaps (F-524-Q1: 「나눔고딕의 물결을 쓴다」) and
  /// 나눔고딕 draws it, on the screen and in the conte's PDF.
  /// ⚠️A fresh copy of the files brings the high tilde back:
  /// `the_keyboard_tilde_is_nanums_test` holds them.
  static const List<String> _fallback = <String>['Nanum Gothic'];

  /// The faces of the two Chinese UIs, each in front of [_family] in its own
  /// ([familyFor]).
  static const String _simplifiedFamily = 'Noto Sans SC';
  static const String _traditionalFamily = 'Noto Sans TC';

  /// The two files behind each of them as `pubspec.yaml` declares them.
  ///
  /// 🗣️connection-round-checklist-Q32 (유저 2026-11-09): 「가변 글꼴을 이 두
  /// 파일로 바꾼다」 — the conte's PDF embeds them, and the PDF writer copies
  /// a file's default outlines alone. ↩️One variable file until then, its
  /// weight set by the style's and its default outlines weight 100: the PDF
  /// would have printed those letters thin.
  static const ({String regular, String bold}) simplifiedFiles = (
    regular: 'assets/fonts/NotoSansSC-Regular.ttf',
    bold: 'assets/fonts/NotoSansSC-Bold.ttf',
  );
  static const ({String regular, String bold}) traditionalFiles = (
    regular: 'assets/fonts/NotoSansTC-Regular.ttf',
    bold: 'assets/fonts/NotoSansTC-Bold.ttf',
  );

  /// 🚨THE BUNDLED FACES, whatever the UI language — for what has to print
  /// the same on every machine and in every file (유저 2026-09-25: 「글꼴
  /// 앱에서 정한거 통일하는거 해주고」): the conte, whose PDF embeds these
  /// very files, and a text cel, which bakes into the picture. Only the UI
  /// follows the language ([familyFor]) — a Chinese UI wears its own face in
  /// front of these two, any other UI both behind them ([fallbackFor]).
  ///
  /// ↩️The conte printed in faces of its own (M PLUS 1p + IBM Plex Sans KR)
  /// and a text cel caught CJK in them: two more families, bundled for two
  /// jobs these two already do.
  static const String bundledFamily = _family;
  static const List<String> bundledFallback = _fallback;

  /// What a document's words fall back on, in the order its PDF embeds them:
  /// [bundledFallback], then the Chinese faces — the order of every UI but the
  /// Chinese ones ([fallbackFor]).
  ///
  /// 🗣️connection-round-checklist-Q22 (유저 2026-11-08): 「콘티도 끝에 Noto
  /// Sans SC 를 더한다」. ↩️A letter neither of the two has was the OS's face's
  /// on the conte's screen, and the first face's empty box in its PDF.
  static const List<String> documentFallback = <String>[
    ..._fallback,
    _simplifiedFamily,
    _traditionalFamily,
  ];

  /// The files behind [bundledFamily] and [bundledFallback], as
  /// `pubspec.yaml` declares them under those names — what a PDF embeds.
  static const ({String regular, String bold}) bundledFiles = (
    regular: 'assets/fonts/BIZUDPGothic-Regular.ttf',
    bold: 'assets/fonts/BIZUDPGothic-Bold.ttf',
  );
  static const ({String regular, String bold}) bundledFallbackFiles = (
    regular: 'assets/fonts/NanumGothic-Regular.ttf',
    bold: 'assets/fonts/NanumGothic-Bold.ttf',
  );

  /// 🚨THE FACES A CANVAS LETTER IS SET IN, in the order a letter goes down
  /// them — [bundledFamily], [bundledFallback], then the Chinese UIs' faces —
  /// each one's files as `pubspec.yaml` declares them: the names the app
  /// sets its canvas letters in (`canvasLetterTextStyle`) and the files the
  /// GPU engine is handed (`engine_letters.dart`), one order read by both.
  ///
  /// 🗣️engine-canvas-letters-Q2 (유저 2026-11-07): 「이미 들어 있는 Noto Sans
  /// SC 를 마지막 글꼴로 더한다」. ↩️A simplified character neither of the two
  /// has was the OS's face's, as each machine had one.
  static final List<({String family, List<String> files})> canvasLetterFaces =
      [
        (
          family: _family,
          files: [bundledFiles.regular, bundledFiles.bold],
        ),
        (
          family: _fallback.single,
          files: [bundledFallbackFiles.regular, bundledFallbackFiles.bold],
        ),
        (
          family: _simplifiedFamily,
          files: [simplifiedFiles.regular, simplifiedFiles.bold],
        ),
        (
          family: _traditionalFamily,
          files: [traditionalFiles.regular, traditionalFiles.bold],
        ),
      ];
}

/// 🚨★★★**THE APP HAS NO PAGE ROUTES, AND PAYS FOR NO PAGE TRANSITION.**
///
/// `MaterialApp(home:)` still puts the whole editor inside a `PageRoute`,
/// and the route asks the theme how to animate itself in. Whatever it
/// builds STAYS in the tree after the animation is over — and what
/// Flutter's defaults build is not free at rest:
///
///  * android (the tablet target, and what a widget test sees by default)
///    gets `FadeForwardsPageTransitionsBuilder`, whose four
///    `FadeTransition`s keep a full-window **`OpacityLayer` for ever**.
///    ⛔That is not a 255-alpha no-op: `RenderAnimatedOpacityMixin` is a
///    repaint boundary at ANY alpha above zero and always hands the engine
///    an opacity layer, so the whole app composites through four
///    offscreens on every frame the app produces.
///  * windows/linux get `ZoomPageTransitionsBuilder`, whose
///    `SnapshotWidget`s leave one more boundary in the chain.
///
/// 🔬Measured with the F-130 layer census (2026-09-22, one cursor move,
/// nothing else on screen): layers re-added per move **13 on android
/// (four of them `OpacityLayer`s) · 9 on windows**. With this builder the
/// android chain is the windows one.
///
/// ⛔Nothing is lost: `Navigator.push`, `MaterialPageRoute` and
/// `PageRouteBuilder` appear **nowhere** in `lib/` — the editor is the one
/// route there is, so the only transition ever built is the one nobody
/// sees, on the frame the app starts. Dialogs are `PopupRoute`s and keep
/// their own fades.
///
/// ⚠️If a real page route is ever added, this is the line that decides how
/// it animates — take the decision here rather than deleting it, and
/// `the_app_pays_for_no_page_transition_test` will be the one that argues.
class _NoPageTransition extends PageTransitionsBuilder {
  const _NoPageTransition();

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext? context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// The app theme for the live accent and language — the SAME instance for
/// as long as both hold.
///
/// 🚨auto-frame-toggle-hitch (유저 2026-09-11: 「자동생성 누르면 0.5초정도
/// 버벅임이 생겻어」). The root rebuilds for more than the theme — the
/// timing overlay, the UI scale, and until this the input settings — and a
/// theme built afresh is never `==` the last one (its scrollbar thumb
/// resolves through a closure). Every such rebuild handed `AnimatedTheme` a
/// "new" theme to lerp to, and the whole app rebuilt on each frame of the
/// lerp: 7,777 widgets over four frames for one toggle, measured in the
/// test harness 2026-09-29 (the first frame alone showed 117). Same inputs,
/// same instance: the theme animates only when it changes.
/// ⚠️A reader that took a setting at BUILD time rode that cascade without
/// saying so; it listens for itself now (the timeline's edit pans).
/// ⚠️The PLATFORM is an input too: a theme takes `defaultTargetPlatform`
/// when it is built, and the scroll behaviour reads it back. It never moves
/// in the app; a test that varies it must get that platform's theme.
ThemeData buildAppTheme() => _appTheme.resolve(
  identity: AppColors.accentSettings.value,
  key: (AppText.language, defaultTargetPlatform),
  build: _buildAppTheme,
);

final _appTheme = IdentityMemo<ThemeData>();

/// What a window's action row prints in — cancel and confirm alike.
const TextStyle _actionLabel = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w500,
);

ThemeData _buildAppTheme() {
  final colorScheme = _buildColorScheme();
  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: _NoPageTransition(),
        TargetPlatform.fuchsia: _NoPageTransition(),
        TargetPlatform.iOS: _NoPageTransition(),
        TargetPlatform.linux: _NoPageTransition(),
        TargetPlatform.macOS: _NoPageTransition(),
        TargetPlatform.windows: _NoPageTransition(),
      },
    ),
    // The app speaks in one face — see [AppTypography] for why the ORDER of
    // the fallback is what routes each script.
    fontFamily: AppTypography.familyFor(AppText.language),
    fontFamilyFallback: AppTypography.fallbackFor(AppText.language),
    scaffoldBackgroundColor: AppColors.backdrop,
    canvasColor: AppColors.surface,
    dividerColor: AppColors.hairline,
    visualDensity: VisualDensity.compact,
    // 🚨★★★**THE APP PRESSES WITHOUT INK.**
    //
    // 유저 2026-09-14 (F-132), on seeing one rail that had none: 「x시트
    // 레이어라벨만 클릭했을때 **흰색으로 채워지는 애니메이션 없는데, 이거
    // 맘에듬**. 일단 그부분 타임라인이랑 스토리보드패널이랑 법 하나로
    // 통일시키고, 애니메이션 없도록」 — and 2026-09-16 (F-138), widening it:
    // 「눌림 흰색 채움 애니메이션 제거. **이 앱은 기본적으로 이런거 off임.
    // 없는채로 통일**」.
    //
    // ⛔BOTH HALVES, because they are two different effects and turning off
    // only one leaves the press half-lit: [splashFactory] is the ink that
    // SPREADS from the touch point (M3's default is `InkSparkle`, which also
    // sparkles), [highlightColor] is the flat fill that sits there WHILE the
    // control is held.
    //
    // ⚠️Here and nowhere else. ↩️F-132 closed this with a pair of constants
    // in `timeline_cell_style.dart` that three rail widgets spelled by
    // hand — which is why it reopened: every control written since had to
    // remember, and none of them did. A theme is what a default is.
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.text,
      elevation: 0,
      toolbarHeight: 40,
      titleTextStyle: TextStyle(
        color: AppColors.textDim,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    iconTheme: IconThemeData(color: AppColors.text, size: 20),
    // THE line that makes "one button shape" true rather than aspirational.
    // Without a shape here every IconButton in the app falls through to M3's
    // default StadiumBorder — a PILL, which is further from the app's corner
    // than the plain rounding it replaced — and there are 71 of them across
    // 32 files, including every button in the timeline. One line reaches all
    // of them; the alternative is 32 files of hand-application, which is
    // exactly how the shape ended up living in 12 places.
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: AppColors.text,
        disabledForegroundColor: AppColors.textDim.withValues(alpha: 0.5),
        iconSize: 20,
        padding: const EdgeInsets.all(6),
        minimumSize: const Size(32, 32),
        shape: AppShapes.control(AppShapes.controlSmall),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ).copyWith(mouseCursor: AppCursors.press),
    ),
    // Dialog actions are the only place these two buttons appear (the one
    // toolbar TextButton — the comma group — sets its own minimumSize), so
    // sizing them here gives every window the same generous action row: a
    // 34px tall pair with 6px corners, cancel and confirm the same size.
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.text,
        disabledForegroundColor: AppColors.textDim.withValues(alpha: 0.5),
        minimumSize: const Size(96, AppShapes.controlMedium),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: AppTypography.inTheAppFace(_actionLabel),
        shape: AppShapes.control(AppShapes.controlMedium),
      ).copyWith(mouseCursor: AppCursors.press),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(96, AppShapes.controlMedium),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: AppTypography.inTheAppFace(_actionLabel),
        shape: AppShapes.control(AppShapes.controlMedium),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ).copyWith(mouseCursor: AppCursors.press),
    ),
    // The one other button family the app draws (the canvas size's
    // 「캔버스에서 조정」) — it says nothing but the cursor ([AppCursors]).
    outlinedButtonTheme: const OutlinedButtonThemeData(
      style: ButtonStyle(mouseCursor: AppCursors.press),
    ),
    // Every window's MATERIAL, decided once: the panel surface, a hairline
    // border and 6px corners (M3's default is a 28px tinted blob that
    // floats off the charcoal), no elevation tint, and a barrier light
    // enough to keep the drawing visible behind it.
    dialogTheme: DialogThemeData(
      backgroundColor: AppPopupSurface.color,
      surfaceTintColor: AppPopupSurface.surfaceTint,
      elevation: 0,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      // The same window shape the other summoned surfaces wear — corner and
      // hairline both. It spelled the border out, which is the smaller
      // cousin of the colour copy this file just lost.
      shape: AppPopupSurface.shape,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
      titleTextStyle: TextStyle(
        color: AppColors.text,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      contentTextStyle: TextStyle(color: AppColors.text, fontSize: 13),
      actionsPadding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
    ),
    // Boxed fields sunk to the backdrop, so a field reads as a well on the
    // panel surface rather than as a stray underline.
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: AppColors.backdrop,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      border: _fieldBorder(AppColors.hairlineStrong),
      enabledBorder: _fieldBorder(AppColors.hairlineStrong),
      focusedBorder: _fieldBorder(AppColors.accent),
      disabledBorder: _fieldBorder(AppColors.hairline),
      errorBorder: _fieldBorder(AppColors.danger),
      focusedErrorBorder: _fieldBorder(AppColors.danger),
      labelStyle: TextStyle(color: AppColors.textDim, fontSize: 13),
      floatingLabelStyle: TextStyle(color: AppColors.accent, fontSize: 12),
      hintStyle: TextStyle(color: AppColors.textDim, fontSize: 13),
      errorStyle: TextStyle(color: AppColors.danger, fontSize: 11),
    ),
    // ⛔NOT "stragglers only" — that comment was wrong for as long as it
    // stood. `MaterialScrollBehavior.buildScrollbar` puts a framework
    // Scrollbar on EVERY vertical scrollable on desktop, so this theme has
    // been dressing some thirty real surfaces, not a hypothetical one.
    //
    // It keeps them on the same visuals as [AppScrollbar]: thin grey thumb,
    // brighter under the pointer, accent while pressed, no track. 🐛And the
    // THICKNESS is constant, which it was not: this property used to resolve
    // 6 on hover/drag, so the app's own bars held still under the pointer
    // while the framework's grew — the one divergence the user could see
    // (유저: 호버중에 크기가 커지는데? 안커지도록). It came from here, not
    // from Flutter's defaults.
    //
    // What this theme still governs after the scroll BEHAVIOUR takes over
    // the rest: the framework surfaces that build their own Scrollbar, so
    // no ScrollBehavior can reach them and this is their only styling — the
    // About dialog's license page, now that every picker is the shared
    // flyout (F-230) rather than a dropdown or MenuAnchor menu.
    scrollbarTheme: ScrollbarThemeData(
      thumbVisibility: const WidgetStatePropertyAll<bool>(true),
      trackVisibility: const WidgetStatePropertyAll<bool>(false),
      thickness: const WidgetStatePropertyAll<double>(4),
      radius: const Radius.circular(3),
      thumbColor: WidgetStateProperty.resolveWith<Color>((states) {
        if (states.contains(WidgetState.dragged)) {
          return AppColors.accent;
        }
        if (states.contains(WidgetState.hovered)) {
          return AppColors.gripHover;
        }
        return AppColors.hairlineStrong;
      }),
      trackColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      trackBorderColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      crossAxisMargin: 2,
      mainAxisMargin: 2,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppPopupSurface.color,
      shape: AppPopupSurface.shape,
      elevation: AppPopupSurface.elevation,
      surfaceTintColor: AppPopupSurface.surfaceTint,
      mouseCursor: AppCursors.press,
      // ↩️A text style stood here — 12px in the text colour — that no row
      // read: under Material 3 a menu row takes its LABEL style, which falls
      // to the text theme's and so wears the app's face (measured
      // 2026-10-06: the row printed in it while this style named none).
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(
          AppPopupSurface.color,
        ),
        surfaceTintColor: const WidgetStatePropertyAll<Color>(
          AppPopupSurface.surfaceTint,
        ),
        elevation: const WidgetStatePropertyAll<double>(
          AppPopupSurface.elevation,
        ),
        shape: WidgetStatePropertyAll<OutlinedBorder>(AppPopupSurface.shape),
      ),
    ),
    // A tooltip carries a SHAPE now rather than a BoxDecoration's radius,
    // which is the only way a Material tooltip can wear a superellipse.
    tooltipTheme: TooltipThemeData(
      // 🚨★★★NO WAIT (유저 2026-08-31, F-53: 「안내창 열리는 대기시간 삭제.
      // 400ms였나? … 그냥 대기하지 않고 **바로** 뜨게 하고 싶음. 그게
      // 직관적이고 사용감이 좋음」).
      //
      // ⚠️Material's own default is 0 and this theme had raised it to 400ms.
      // The wait exists to stop tooltips firing as a pointer sweeps ACROSS
      // controls on the way somewhere — but this app's controls are large and
      // deliberately aimed at, and a pen or a finger does not sweep at all.
      // What the delay actually bought was a beat of nothing after you had
      // already stopped and looked.
      waitDuration: Duration.zero,
      decoration: SuperellipseFace(
        // ⛔It named [AppColors.surfaceHigh] itself — a grey, while the menu
        // beside it was charcoal. 유저 2026-08-28: 「이 색을 바탕으로 공통창
        // 다 변경하고싶어」 — a tooltip is a summoned window too.
        color: AppPopupSurface.color,
        // Its edge and its shadow too: over a window of the same colour
        // nothing told the tooltip from the words behind it (검증/서피스
        // 2026-12-31).
        edge: AppShapes.container(
          AppShapes.wellRadius,
          side: AppPopupSurface.edge,
        ),
        shadows: kElevationToShadow[AppPopupSurface.elevation.toInt()],
      ),
      // Its lines stand as far apart as every other text's of this size (the
      // text theme's `bodySmall`), whose words are half over and half under
      // — a slot that takes a whole style hears neither from the theme, and
      // the face's own line is its letters' height: a long tooltip's lines
      // touched (검증/메인PC 2026-12-30). One line is as tall as it was, the
      // window's least height.
      textStyle: AppTypography.inTheAppFace(
        TextStyle(
          color: AppColors.text,
          fontSize: 12,
          height: 1.33,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
    ),
  );
}
