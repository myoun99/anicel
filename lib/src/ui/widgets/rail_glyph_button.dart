import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/lru.dart';
import '../input/control_press_claim.dart';
import 'icon_button_box.dart';
import 'app_tooltip.dart';
import 'named.dart';
import 'press_face.dart';

/// What a rail glyph draws: a glyph of an icon font ([RailIconGlyph]), or a
/// word set in type ([RailTextGlyph] — the fx switch's `fx`).
sealed class RailGlyph {
  const RailGlyph();
}

/// An [Icon]'s glyph — drawn as [Icon] draws it, in the button's ink unless
/// [color] says otherwise (the eye's off colour, a soloed speaker), and
/// upside down where it is [flipped] (the attach arrow of a row above its
/// base).
final class RailIconGlyph extends RailGlyph {
  const RailIconGlyph(this.icon, {this.color, this.flipped = false});

  final IconData icon;
  final Color? color;
  final bool flipped;

  @override
  bool operator ==(Object other) =>
      other is RailIconGlyph &&
      other.icon == icon &&
      other.color == color &&
      other.flipped == flipped;

  @override
  int get hashCode => Object.hash(icon, color, flipped);
}

/// A word set in [style] over the ambient text style, as a [Text] with no
/// text scaling sets it — an icon does not follow the OS text size.
final class RailTextGlyph extends RailGlyph {
  const RailTextGlyph(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  bool operator ==(Object other) =>
      other is RailTextGlyph && other.text == text && other.style == style;

  @override
  int get hashCode => Object.hash(text, style);
}

/// THE RAIL'S BUTTON — what a rail's toggles and doors are made of (the eye,
/// the speaker, the fx switch, the sheet toggle, the twirls), drawn by ONE
/// render object each.
///
/// 🚨WHY (I-57 ①, 유저 10-09 「가볍기만하면 레일전용버튼해도 상관없어 …
/// 통일할거 알아서 통일하고」): a cut switch mounts every visible rail row
/// anew — their keys are the layers', and the layers are another cut's — and
/// one row was ~400 elements, most of them its buttons: each an
/// [AppIconButton] of ~35 (the claim, a stateful face, a semantics node, a
/// tooltip of nine, focus, actions, a mouse region, a listener, three boxes,
/// two builders and an [Icon] of six). Measured in a profile build on the
/// user's project: the frame after a cut switch spent ~45% of its time on
/// the rail. This is ONE leaf: it paints the box, the state layer and the
/// glyph (laid out once for the whole app), says the semantics, shows the
/// cursor, summons the one tooltip window the rail's buttons share
/// ([SummonedTooltip]) — and is the claim.
///
/// ⛔THE PRESS IS UNTOUCHED: the claim every control wears fires it
/// ([PressClaim], the code a [ControlPressClaim] is), as it fires an
/// [AppIconButton]'s, and [PressFireScope] says when — the leaf only enters
/// the do-nothing tap every light face enters ([PressFace]), so an
/// ancestor's tap still loses to a press on a button.
///
/// 🪶ONE ELEMENT (card frame-panels-build-in-one-frame, 2026-10-25): it was
/// a widget that built a [ControlPressClaim], a [Named] and the face —
/// four elements and two render objects for each of the seven buttons a
/// rail row holds, built again on every panel reopen. The face is the
/// claim now, and it carries its own name ([NamesItself]).
///
/// ⛔ONE INK, ONE SHAPE: [IconButtonInk] and [appIconButtonShape] are the
/// [AppIconButton]'s own, so the rail looks exactly as it did.
///
/// ⚠️What a rail button no longer has is KEYBOARD FOCUS — the Tab key's
/// stop and the focus ring. Its Enter/Space were already silent by 유저's
/// call (2026-09-10: 「탭은 다른 숏컷 쓸수도있어서 굳이 필요없을거같고」), so
/// focus led nowhere. A screen reader still finds and presses it.
/// ⚠️That premise fell on 2026-10-23 (board `F-450-Q1`: every other icon
/// button now answers Enter/Space); whether the rail takes its focus back,
/// at the cost the leaf was built to shed, is board `F-450-Q2`.
class RailGlyphButton extends LeafRenderObjectWidget implements NamesItself {
  const RailGlyphButton({
    super.key,
    required String this.name,
    required this.tooltip,
    required this.glyph,
    required this.onPressed,
    required this.size,
    this.isSelected = false,
    this.danger = false,
    this.resets = false,
    this.semanticLabel,
  }) : looksOff = false,
       outlined = false,
       focus = null,
       _ofARail = true;

  /// The face an [AppIconButton] wears around a plain [Icon] (2026-10-25)
  /// — that button, not one of its own: its key is the handle above it,
  /// its `Focus` the keyboard's, and its action is named where it is
  /// called (`a_button_names_an_action_or_says_why_test`).
  const RailGlyphButton.face({
    super.key,
    required this.tooltip,
    required this.glyph,
    required this.onPressed,
    required this.size,
    required this.isSelected,
    required this.danger,
    required this.resets,
    required this.looksOff,
    required this.outlined,
    required IconButtonFocus this.focus,
  }) : name = null,
       semanticLabel = null,
       _ofARail = false;

  /// Whether it stands on a rail, a cell of one of its columns: what every
  /// button made as the rail's is, and none that is an [AppIconButton]'s
  /// face ([AppIconButtonMetrics.isACell]).
  final bool _ofARail;

  /// What a finder calls this button, the box the user sees and presses —
  /// the tests' handle, a name and never a key: a rail row shows one layer
  /// and then another in the same elements (I-57, 10-13), and a key spelled
  /// from the layer remade every button of every row on every cut switch.
  /// Null on a [RailGlyphButton.face], whose button's key is its handle.
  @override
  final String? name;

  /// Empty is no tooltip at all, as an [AppTooltip]'s empty message is.
  final String tooltip;
  final RailGlyph glyph;

  /// What a press does — the pointer's, through the claim, and a screen
  /// reader's activation, which the claim never hears. Null is a dead
  /// button.
  final VoidCallback? onPressed;

  /// What a screen reader calls a button whose glyph says what it is and
  /// that shows no tooltip — the type button's kind.
  final String? semanticLabel;

  /// The box: the rail's slot as an [AppIconButtonBox] the parent promised,
  /// or a token where the button stands outside a rail.
  final AppIconButtonMetrics size;

  /// The ON state — accent ink only ([AppIconButton.isSelected]).
  final bool isSelected;

  /// Something is wrong with what this button is about ([AppIconButton.
  /// danger]).
  final bool danger;

  /// The button puts something back to its default ([AppIconButton.
  /// resets]) — lit in the accent while it can be pressed.
  final bool resets;

  /// A dead button's ink on one that answers ([AppIconButton.looksOff]).
  final bool looksOff;

  /// The box's edge is drawn ([AppIconButton.outlined]).
  final bool outlined;

  /// Where the keyboard's focus is, for a button the keyboard reaches —
  /// an [AppIconButton]'s, whose `Focus` stands above this. Null for a rail
  /// button, which takes no focus at all (board `F-450-Q2`): its node says
  /// nothing about focus, where `away` says 「focusable, not focused」.
  final IconButtonFocus? focus;

  bool get enabled => onPressed != null;

  @override
  RenderRailGlyphFace createRenderObject(BuildContext context) =>
      RenderRailGlyphFace(spec: _specIn(context), tooltipContext: context)
        ..wearPlace(context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRailGlyphFace renderObject,
  ) {
    renderObject
      ..spec = _specIn(context)
      ..tooltipContext = context
      ..wearPlace(context);
  }

  RailGlyphSpec _specIn(BuildContext context) {
    final ambient = IconTheme.of(context);
    final box = appIconButtonBoxOnGrid(context, size);
    return RailGlyphSpec(
      tooltip: tooltip,
      glyph: glyph,
      onPressed: onPressed,
      semanticLabel: semanticLabel,
      isSelected: isSelected,
      ink: IconButtonInk.of(
        context,
        isSelected: isSelected,
        danger: danger,
        fillsWhenOn: size.fillsWhenOn,
        litReset: resetWearsAccent(resets: resets, live: enabled),
        looksOff: looksOff,
      ),
      focus: focus,
      shape: appIconButtonShape(
        size.height,
        outlined: outlined,
        danger: danger,
        isSelected: isSelected,
      ),
      isACell: _ofARail || size.isACell,
      ground: FaceGround.of(context),
      minWidth: box.minWidth,
      maxWidth: box.maxWidth,
      height: box.height,
      // The face's own `IconTheme.merge(color: ink, size: iconSize)` over
      // the ambient one — its fill, weight, grade, optical size, opacity and
      // shadows stay the ambient's.
      iconTheme: ambient.copyWith(size: size.iconSize),
      textStyle: DefaultTextStyle.of(context).style,
      textDirection: Directionality.of(context),
      triggerMode: AppTooltipLook.triggerModeIn(context),
    );
  }
}

/// Everything a [RenderRailGlyphFace] draws and says, resolved from the
/// context by its widget. Equal while nothing it shows would change.
@immutable
final class RailGlyphSpec implements FaceSpec<RailGlyphSpec> {
  const RailGlyphSpec({
    required this.tooltip,
    required this.glyph,
    required this.onPressed,
    required this.semanticLabel,
    required this.isSelected,
    required this.focus,
    required this.ink,
    required this.shape,
    required this.isACell,
    required this.ground,
    required this.minWidth,
    required this.maxWidth,
    required this.height,
    required this.iconTheme,
    required this.textStyle,
    required this.textDirection,
    required this.triggerMode,
  });

  final String tooltip;
  final RailGlyph glyph;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final bool isSelected;

  /// [RailGlyphButton.focus].
  final IconButtonFocus? focus;
  final IconButtonInk ink;
  final ShapeBorder shape;

  /// [AppIconButtonMetrics.isACell].
  final bool isACell;

  /// The ground it stands on ([FaceGround]).
  final Color? ground;
  final double minWidth;
  final double maxWidth;
  final double height;
  final IconThemeData iconTheme;
  final TextStyle textStyle;
  final TextDirection textDirection;
  final TooltipTriggerMode triggerMode;

  bool get enabled => onPressed != null;

  @override
  bool laysOutAs(RailGlyphSpec other) =>
      other.glyph == glyph &&
      other.minWidth == minWidth &&
      other.maxWidth == maxWidth &&
      other.height == height &&
      other.iconTheme == iconTheme &&
      other.textStyle == textStyle &&
      other.textDirection == textDirection;

  /// A host that hands down a fresh closure every build changes what a
  /// screen reader's activation calls, never a pixel.
  @override
  bool paintsAs(RailGlyphSpec other) =>
      laysOutAs(other) &&
      other.enabled == enabled &&
      other.isSelected == isSelected &&
      (other.focus == IconButtonFocus.shown) ==
          (focus == IconButtonFocus.shown) &&
      other.ink == ink &&
      other.shape == shape &&
      other.ground == ground;

  @override
  bool operator ==(Object other) =>
      other is RailGlyphSpec &&
      paintsAs(other) &&
      other.isACell == isACell &&
      other.focus == focus &&
      other.tooltip == tooltip &&
      other.onPressed == onPressed &&
      other.semanticLabel == semanticLabel &&
      other.triggerMode == triggerMode;

  @override
  int get hashCode => Object.hash(
    tooltip,
    glyph,
    onPressed,
    semanticLabel,
    isSelected,
    focus,
    ink,
    shape,
    isACell,
    ground,
    minWidth,
    maxWidth,
    height,
    iconTheme,
    textStyle,
    textDirection,
    triggerMode,
  );
}

/// The rail button's face: its box, its state layer and its glyph, as one
/// render object, on the press every light face is ([PressFace]).
class RenderRailGlyphFace extends RenderBox
    with PressClaim, SummonsTooltip, PressFace {
  RenderRailGlyphFace({
    required RailGlyphSpec spec,
    required BuildContext tooltipContext,
  }) : _spec = spec {
    this.tooltipContext = tooltipContext;
  }

  RailGlyphSpec _spec;
  RailGlyphSpec get spec => _spec;
  set spec(RailGlyphSpec value) {
    final old = _spec;
    _spec = value;
    respec(old, value);
  }

  @override
  VoidCallback? get onPress => _spec.onPressed;

  @override
  bool get pressOffered => pressEnabled && !_spec.ink.looksOff;

  @override
  bool get pressSelected => _spec.isSelected;

  @override
  String? get pressSemanticLabel => _spec.semanticLabel;

  @override
  TextDirection get pressTextDirection => _spec.textDirection;

  @override
  TooltipTriggerMode get pressTriggerMode => _spec.triggerMode;

  @override
  String get tooltipMessage => _spec.tooltip;

  /// The ink the glyph was last painted in.
  Color? _paintedInk;

  /// The state layer is laid without the face ([PressFace]): its glyph is
  /// painted again only where the hover or the press changes its ink.
  @override
  void pressLookChanged() {
    if (_spec.ink.foreground(_states) != _paintedInk) {
      markNeedsPaint();
    }
  }

  @override
  ShapeDecoration get stateLayer => iconButtonLayerOf(
    _spec.shape,
    _spec.ink.overlay(_states),
    ground: _spec.ground,
    fill: _spec.ink.fill,
  );

  @override
  ShapeBorder? get pressedShape => _spec.isACell ? null : _spec.shape;

  /// What this face's ink is resolved against: the hover and the press,
  /// and the keyboard's focus where it is shown ([IconButtonFocus]).
  Set<WidgetState> get _states => <WidgetState>{
    ...pressStates,
    if (_spec.focus == IconButtonFocus.shown) WidgetState.focused,
  };

  /// The colour the glyph is painted in right now — for tests.
  @visibleForTesting
  Color? get debugGlyphInk =>
      _glyphPainter(_spec.ink.foreground(_states)).text?.style?.color;

  /// The state layer painted right now — for tests.
  @visibleForTesting
  Color? get debugLayerInk => _spec.ink.overlay(_states);

  /// Where the glyph is drawn, in the face's own space — for tests.
  @visibleForTesting
  Rect get debugGlyphRect =>
      _glyphOffset & _glyphPainter(_spec.ink.foreground(_states)).size;

  // ── layout ──────────────────────────────────────────────────────────
  //
  // ⛔Every way a parent can ask the box's size answers what the widgets it
  // stands for answered — the layout, the dry layout, the intrinsics and
  // the baselines — since an [AppIconButton] wearing this stands in rows,
  // wraps and dialogs that ask each of them.

  /// Where the glyph is painted inside the face — [Icon]'s square of its
  /// size centred and the glyph centred in it, or the word's paragraph
  /// centred — summed as the widgets summed their offsets.
  Offset _glyphOffset = Offset.zero;

  BoxConstraints get _box => BoxConstraints(
    minWidth: _spec.minWidth,
    maxWidth: _spec.maxWidth,
    minHeight: _spec.height,
    maxHeight: _spec.height,
  );

  /// The face's box under [constraints] and where its glyph's paragraph
  /// stands in it — the one answer layout, dry layout and baseline read.
  ({Size size, Offset glyphOffset}) _layOut(BoxConstraints constraints) {
    final painter = _glyphPainter(_spec.ink.foreground(_states));
    var inGlyph = Offset.zero;
    final box = layOutIconButtonBox(constraints, _box, (loose) {
      switch (_spec.glyph) {
        case RailIconGlyph():
          final square = _spec.iconTheme.size!;
          final glyph = loose.constrain(Size(square, square));
          // [Icon]'s `Center` inside its square: its paragraph held to the
          // square, then centred — so a glyph a squeezed square cannot hold
          // starts at the square's corner, as the paragraph did.
          inGlyph = Alignment.center.alongOffset(
            glyph - BoxConstraints.loose(glyph).constrain(painter.size)
                as Offset,
          );
          return glyph;
        case RailTextGlyph():
          return loose.constrain(painter.size);
      }
    });
    return (size: box.size, glyphOffset: box.glyphOffset + inGlyph);
  }

  @override
  void performLayout() {
    final laid = _layOut(constraints);
    size = laid.size;
    _glyphOffset = laid.glyphOffset;
  }

  @override
  bool get sizedByParent => false;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _layOut(constraints).size;

  /// The glyph's own width: [Icon]'s square, or the word's paragraph.
  double get _glyphWidth => switch (_spec.glyph) {
    RailIconGlyph() => _spec.iconTheme.size!,
    RailTextGlyph() => _glyphPainter(_spec.ink.foreground(_states)).width,
  };

  @override
  double computeMinIntrinsicWidth(double height) =>
      _box.constrainWidth(_glyphWidth);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _box.constrainWidth(_glyphWidth);

  @override
  double computeMinIntrinsicHeight(double width) => _spec.height;

  @override
  double computeMaxIntrinsicHeight(double width) => _spec.height;

  double _baselineIn(Offset glyphOffset, TextBaseline baseline) =>
      glyphOffset.dy +
      _glyphPainter(
        _spec.ink.foreground(_states),
      ).computeDistanceToActualBaseline(baseline);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _baselineIn(_glyphOffset, baseline);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => _baselineIn(_layOut(constraints).glyphOffset, baseline);

  // ── paint ──────────────────────────────────────────────────────────

  @override
  void paint(PaintingContext context, Offset offset) {
    paintStateLayer(context.canvas, offset & size);
    final ink = _spec.ink.foreground(_states);
    _paintedInk = ink;
    final painter = _glyphPainter(ink);
    final at = offset + _glyphOffset;
    if (_spec.glyph case RailIconGlyph(flipped: true)) {
      final middle = at.dy + painter.height / 2;
      context.canvas
        ..save()
        ..translate(0, middle * 2)
        ..scale(1, -1);
      painter.paint(context.canvas, at);
      context.canvas.restore();
      return;
    }
    painter.paint(context.canvas, at);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    // The focus is said HERE rather than by `Focus` — that would add a node
    // per button for a fact this one already states ([AppIconButton]).
    if (_spec.focus case final focus?) {
      config.isFocused = focus != IconButtonFocus.away;
    }
  }

  /// The glyph laid out in [ink] — or in its own colour where it has one —
  /// from the app's one cache: a glyph is laid out once however many rows
  /// show it.
  TextPainter _glyphPainter(Color ink) => switch (_spec.glyph) {
    RailIconGlyph(:final icon, :final color) => _GlyphCache.icon(
      icon,
      color: color ?? ink,
      theme: _spec.iconTheme,
      textDirection: _spec.textDirection,
    ),
    RailTextGlyph(:final text, :final style) => _GlyphCache.text(
      text,
      // `DefaultTextStyle.merge(color: ink)` under the word's own style.
      style: _spec.textStyle.merge(TextStyle(color: ink)).merge(style),
      textDirection: _spec.textDirection,
      maxWidth: _spec.maxWidth,
    ),
  };
}

/// A rail PLATE that is pressed — the mark's and the take's ([RailPlateButton]).
/// What it shows is its child's own: the plate paints itself, opaque, so no
/// state layer would show over it — and the [InkWell] the plate used to wear
/// drew its ink UNDER it, unseen. Everything else is the press every light
/// face is ([PressFace]).
///
/// A CLEAR plate — an edge and a word, the blend chip's — let that ink show:
/// the hover, the one ink the app keeps (its theme turns the splash and the
/// held fill off, F-132 · F-138). Such a face paints it, UNDER the plate as
/// the [InkWell] drew it ([RailPlateSpec.shape]) — and, where the
/// keyboard reaches the plate ([RailPlateSpec.focus]), the focus the
/// [InkWell] drew there too.
class RenderRailPlateFace extends RenderProxyBox
    with PressClaim, SummonsTooltip, PressFace {
  RenderRailPlateFace({
    required RailPlateSpec spec,
    required BuildContext tooltipContext,
  }) : _spec = spec {
    this.tooltipContext = tooltipContext;
  }

  RailPlateSpec _spec;
  RailPlateSpec get spec => _spec;
  set spec(RailPlateSpec value) {
    final old = _spec;
    _spec = value;
    respec(old, value);
  }

  /// The [InkWell]'s two highlights as one overlay ([inkWellOverlay]).
  Color? get _overlay => inkWellOverlay(
    focus: _spec.focus == IconButtonFocus.shown ? _spec.focusInk : null,
    hover: hovered && _spec.enabled ? _spec.hoverInk : null,
  );

  /// A clear plate's ink, under the plate — none for a plate that paints
  /// itself, opaque.
  ///
  /// 🗣️a-live-dock-frame-costs-a-whole-draw-Q10 (유저 2026-11-08, 2: 「그림
  /// 안의 자르기를 『자르지 않고 그 모양으로 칠하는』 그리기로 다시 짠다」):
  /// the shape is FILLED, not clipped to ([SuperellipseClip] says why).
  /// ↩️It was the box clipped to the shape, as an `InkHighlight` paints
  /// inside its `Material`.
  ///
  /// 🗣️a-live-dock-frame-costs-a-whole-draw-Q12 (유저 2026-11-08, 2: 「호버
  /// · 포커스를 테두리 안쪽 채움의 색으로 그리고, 넷도 채우기 둘로」): an
  /// outlined plate is drawn whole, as an outlined icon button is — its
  /// inside the ground it stands on with the hover and the focus over
  /// that, its edge by fills ([iconButtonLayerOf]).
  @override
  ShapeDecoration? get stateLayer => switch (_spec.shape) {
    null => null,
    final shape => iconButtonLayerOf(
      shape,
      _overlay,
      ground: _spec.ground,
      fill: _spec.fill,
    ),
  };

  @override
  void paint(PaintingContext context, Offset offset) {
    paintStateLayer(context.canvas, offset & size);
    super.paint(context, offset);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    // The focus is said HERE rather than by `Focus`, as the glyph face says
    // it ([RenderRailGlyphFace]) — for a plate the keyboard reaches.
    if (_spec.focus case final focus?) {
      config.isFocused = focus != IconButtonFocus.away;
    }
  }

  @override
  VoidCallback? get onPress => _spec.onPressed;

  @override
  bool get pressSelected => false;

  @override
  String? get pressSemanticLabel => _spec.semanticLabel;

  @override
  TextDirection get pressTextDirection => _spec.textDirection;

  @override
  TooltipTriggerMode get pressTriggerMode => _spec.triggerMode;

  @override
  String get tooltipMessage => _spec.tooltip;
}

/// Everything a [RenderRailPlateFace] says, resolved from the context by
/// its widget.
@immutable
final class RailPlateSpec implements FaceSpec<RailPlateSpec> {
  const RailPlateSpec({
    required this.tooltip,
    required this.onPressed,
    required this.semanticLabel,
    required this.textDirection,
    required this.triggerMode,
    required this.shape,
    required this.hoverInk,
    required this.focus,
    required this.focusInk,
    required this.ground,
    this.fill,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final TextDirection textDirection;
  final TooltipTriggerMode triggerMode;

  /// A clear plate's shape — its hover's, and an outlined one its edge's
  /// ([RailPlateButton.shape]); null for an opaque plate, whose ink nobody
  /// saw.
  final RoundedSuperellipseBorder? shape;

  /// The hover's colour: the theme's, as an [InkWell] with none of its own
  /// takes it.
  final Color hoverInk;

  /// Where the keyboard's focus is, for a plate the keyboard reaches
  /// ([RailPlateButton.focus]) — null for a rail's, which takes none.
  final IconButtonFocus? focus;

  /// The focus's colour: the theme's, as an [InkWell] takes it.
  final Color focusInk;

  /// The ground it stands on ([FaceGround]) — what an outlined [shape]
  /// fills its inside with.
  final Color? ground;

  /// A filled plate's own inside ([RailPlateButton.fill]).
  final Color? fill;

  bool get enabled => onPressed != null;

  /// The plate lays itself out — the face is its size.
  @override
  bool laysOutAs(RailPlateSpec other) => true;

  /// Whether [other] paints the same hover.
  @override
  bool paintsAs(RailPlateSpec other) =>
      other.shape == shape &&
      other.hoverInk == hoverInk &&
      (other.focus == IconButtonFocus.shown) ==
          (focus == IconButtonFocus.shown) &&
      other.focusInk == focusInk &&
      other.ground == ground &&
      other.fill == fill &&
      other.enabled == enabled &&
      other.textDirection == textDirection;

  @override
  bool operator ==(Object other) =>
      other is RailPlateSpec &&
      paintsAs(other) &&
      other.focus == focus &&
      other.tooltip == tooltip &&
      other.onPressed == onPressed &&
      other.semanticLabel == semanticLabel &&
      other.triggerMode == triggerMode;

  @override
  int get hashCode => Object.hash(
    tooltip,
    onPressed,
    semanticLabel,
    textDirection,
    triggerMode,
    shape,
    hoverInk,
    focus,
    focusInk,
    ground,
    fill,
  );
}

/// THE RAIL'S PLATE BUTTON — [child] painted as it paints itself, and this
/// one render object around it is the button: the claim, the cursor, the
/// tooltip, the semantics and the arena's tap. What a pressed plate of a
/// rail is, whatever the press does. A list's door is this with the list
/// as its press ([RailFlyoutTrigger]); the legend's headings are this, on
/// the legend's plate (`TimelineLayerControlsHeader`). Null [onPressed] is a
/// dead plate that still shows its tooltip, as a dead [RailGlyphButton]
/// does.
///
/// 🪶ONE ELEMENT around the plate, for the reason a [RailGlyphButton] is
/// one (card frame-panels-build-in-one-frame, 2026-10-25).
class RailPlateButton extends SingleChildRenderObjectWidget
    implements NamesItself {
  const RailPlateButton({
    super.key,
    this.name,
    required this.tooltip,
    required this.onPressed,
    required Widget super.child,
    this.semanticLabel,
    this.shape,
    this.focus,
    this.fill,
  });

  /// What a finder calls this plate — a name, as a [RailGlyphButton.name]
  /// is and for its reason; null names nothing (a [Named]'s null).
  @override
  final String? name;
  final String tooltip;

  /// What a press does — the pointer's, through the claim, and a screen
  /// reader's activation, which the claim never hears. Null is a dead
  /// plate, unless the plate answers a press where it stands ([pressIn]).
  final VoidCallback? onPressed;

  /// What a screen reader calls it.
  final String? semanticLabel;

  /// A CLEAR plate's shape: its hover and its focus fill it, under the
  /// plate, where an [InkWell] drew its ink ([RenderRailPlateFace]) — and an
  /// OUTLINED one is the plate's edge too, drawn by the face with its
  /// inside the ground it stands on (Q12). Null for an opaque plate.
  final RoundedSuperellipseBorder? shape;

  /// Where the keyboard's focus is, for a plate the keyboard reaches — a
  /// toolbar's name cell, whose [KeyboardPress] stands above this. Null for
  /// a rail's plate, which takes no focus at all (board `F-450-Q2`).
  final IconButtonFocus? focus;

  /// A FILLED plate's own inside at rest, its hover over it — the selected
  /// panel tab, the panel's foot — laid with them on the sheet under the
  /// plate (🗣️a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again-Q3,
  /// `iconButtonLayerOf`). Null for a clear plate.
  final Color? fill;

  @override
  RenderRailPlateFace createRenderObject(BuildContext context) =>
      RenderRailPlateFace(spec: _specIn(context), tooltipContext: context)
        ..wearPlace(context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRailPlateFace renderObject,
  ) {
    renderObject
      ..spec = _specIn(context)
      ..tooltipContext = context
      ..wearPlace(context);
  }

  /// What a press does where this plate stands: [onPressed], for a plate
  /// whose press needs no place — a list's door opens its list from here
  /// ([RailFlyoutTrigger]).
  @protected
  VoidCallback? pressIn(BuildContext context) => onPressed;

  RailPlateSpec _specIn(BuildContext context) => RailPlateSpec(
    tooltip: tooltip,
    onPressed: pressIn(context),
    semanticLabel: semanticLabel,
    textDirection: Directionality.of(context),
    triggerMode: AppTooltipLook.triggerModeIn(context),
    shape: shape,
    hoverInk: Theme.of(context).hoverColor,
    focus: focus,
    focusInk: Theme.of(context).focusColor,
    ground: FaceGround.of(context),
    fill: fill,
  );
}

/// The glyphs the rail buttons draw, each laid out ONCE for the app — six
/// rows wear one eye, and a cut switch lays out none of them again.
abstract final class _GlyphCache {
  /// Enough for every glyph × ink × size the rails show, with room; the
  /// least recently drawn goes first past it.
  static const int _capacity = 256;
  static final Lru<Object, TextPainter> _painters = Lru(
    limit: () => _capacity,
    letGo: (_, painter) => painter.dispose(),
  );

  static TextPainter icon(
    IconData icon, {
    required Color color,
    required IconThemeData theme,
    required TextDirection textDirection,
  }) {
    final size = theme.size!;
    // [Icon]'s opacity: the theme's, on top of the colour's own.
    final opacity = theme.opacity ?? 1.0;
    final ink = opacity == 1.0
        ? color
        : color.withValues(alpha: color.a * opacity);
    final key = (
      icon,
      ink,
      size,
      theme.fill,
      theme.weight,
      theme.grade,
      theme.opticalSize,
      theme.shadows,
      textDirection,
    );
    return _painters.resolve(
      key,
      () => TextPainter(
        textDirection: textDirection,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          // [Icon]'s own style, field for field.
          style: TextStyle(
            fontVariations: <FontVariation>[
              if (theme.fill != null) FontVariation('FILL', theme.fill!),
              if (theme.weight != null) FontVariation('wght', theme.weight!),
              if (theme.grade != null) FontVariation('GRAD', theme.grade!),
              if (theme.opticalSize != null)
                FontVariation('opsz', theme.opticalSize!),
            ],
            inherit: false,
            color: ink,
            fontSize: size,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontFamilyFallback: icon.fontFamilyFallback,
            shadows: theme.shadows,
            height: 1.0,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
      )..layout(),
    );
  }

  static TextPainter text(
    String text, {
    required TextStyle style,
    required TextDirection textDirection,
    required double maxWidth,
  }) => _painters.resolve(
    (text, style, textDirection, maxWidth),
    () => TextPainter(
      textDirection: textDirection,
      text: TextSpan(text: text, style: style),
    )..layout(maxWidth: maxWidth.isFinite ? maxWidth : double.infinity),
  );
}

/// The rail glyphs' painter for [text] in [style] — the cache a pin asks to
/// see keep and let go ([_GlyphCache]).
@visibleForTesting
TextPainter debugRailTextGlyph(String text, TextStyle style) =>
    _GlyphCache.text(
      text,
      style: style,
      textDirection: TextDirection.ltr,
      maxWidth: double.infinity,
    );
