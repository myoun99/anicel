import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart' show AppCursors, AppShapes, SuperellipseFace;
import 'icon_button_box.dart';
import 'keyboard_press.dart';
import 'live_sheet.dart';
import 'superellipse_clip.dart' show SuperellipseCut;

/// A WELL WHOSE HOVER AND FOCUS ARE ITS FACE'S INSIDE — [edge] filled with
/// [fill] over the ground it stands on ([FaceGround]), the hover and the
/// focus over that, the edge drawn by fills ([iconButtonLayerOf]), as a
/// rail's plate draws itself (`RailPlateButton`). The well is the tap, the
/// double tap, the cursor, the keyboard's focus and press
/// ([KeyboardPress]) and the semantics of a tap — and, unlike the plate, no
/// claim on a press: what a press does is said around it, where a list
/// scrolls by its wells and a row is dragged by one.
///
/// 🗣️a-live-dock-frame-costs-a-whole-draw-Q12 (유저 2026-11-08, 2: 「호버 ·
/// 포커스를 테두리 안쪽 채움의 색으로 그리고, 넷도 채우기 둘로」).
/// ↩️Each was a [Material] and an [InkWell] whose hover was ink on the ground
/// behind a stroked edge — and hidden where the inside was filled.
///
/// ⚠️The hover shows at once, as the icon buttons' does; the well's ink faded
/// in over 50 ms (the card's cost, answered).
///
/// 🚨WHERE A SHEET IS UNDER IT, THE SHEET DRAWS THE WHOLE FACE ([LaidLook]),
/// as it does a button's (`PressFace` has the user's word): a pointer onto
/// or off a well takes no image of the region it stands in. ↩️Until
/// 2027-01-02 the well painted it in its own picture, and the region's image
/// was taken again for each of the two, its frames drawn whole in between —
/// 🔬every well on the workspace's docks
/// (`a_pointer_over_a_dock_panel_takes_no_image_test`).
///
/// ⛔NOT AN [InkWell] ANY MORE, as no button of a dock is one: its highlight
/// has the [Material] under it paint again for a hover it lays no ink for,
/// and that is the region's own picture (card an-ink-well-repaints-its-
/// material-for-a-hover-it-lays-no-ink-for).
class FaceWell extends StatefulWidget {
  const FaceWell({
    super.key,
    required this.edge,
    this.fill,
    this.margin = EdgeInsets.zero,
    required this.onTap,
    this.onDoubleTap,
    required this.child,
  });

  /// A well with no face of its own: its hover, its focus and its [fill]
  /// are its share of the [SharedFace] it stands in — that face's inside,
  /// cut by the well's box.
  const FaceWell.share({
    super.key,
    this.fill,
    required this.onTap,
    required this.child,
  }) : edge = null,
       margin = EdgeInsets.zero,
       onDoubleTap = null;

  /// The face's shape, its side the edge — none is a clear face, its hover
  /// filling the shape; null is a share ([FaceWell.share]).
  final RoundedSuperellipseBorder? edge;

  /// The face's own colour over its ground — a chosen cell's — or null.
  final Color? fill;

  /// How far inside the well the face stands: the well is the press's, the
  /// face the eye's.
  final EdgeInsets margin;

  /// What a key's press does and a screen reader's — null is a dead well,
  /// which shows no hover and takes no focus.
  ///
  /// 🚨A POINTER'S PRESS IS NOT ITS: every well stands in what hears the
  /// pointer itself and acts for it (`ControlPressClaim`,
  /// `InstantTapRegion`), and the well says nothing of it. ↩️Until
  /// 2027-01-02 it passed a tap on, and each wearer kept that quiet by
  /// `silentPress` — which cannot where a double tap is heard too: the tap
  /// comes only once that window is over, long after the lift the silence
  /// is read of. So a group's tab did nothing for a key at all (card
  /// a-group-tab-is-not-pressed-by-a-key; 🗣️유저 2026-10-23, F-450-Q1,
  /// 「통일 — 아이콘 버튼도 Enter · Space 로 눌린다」).
  final VoidCallback? onTap;

  /// What a double tap does.
  final VoidCallback? onDoubleTap;

  final Widget child;

  @override
  State<FaceWell> createState() => _FaceWellState();
}

class _FaceWellState extends State<FaceWell> with KeyboardPress {
  @override
  VoidCallback? get keyboardPress => widget.onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final margin = widget.margin;
    return keyboardReaches(
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The face's node says the tap.
        excludeFromSemantics: true,
        // Held, for nothing around the well to take it, and said to nobody.
        onTap: widget.onTap == null ? null : () {},
        onDoubleTap: widget.onDoubleTap,
        child: _InkFace(
          look: (
            edge: widget.edge,
            fill: widget.fill,
            ground: FaceGround.of(context),
            focus: keyboardFocus,
            hoverInk: theme.hoverColor,
            focusInk: theme.focusColor,
            margin: margin,
            textDirection: Directionality.of(context),
          ),
          onTap: widget.onTap,
          looks: LiveSheet.underOf(context),
          child: margin == EdgeInsets.zero
              ? widget.child
              : Padding(padding: margin, child: widget.child),
        ),
      ),
    );
  }
}

/// A CHOSEN CELL'S FACE — a grid's or a rail's ([FaceWell]): while
/// [selected], its edge the primary colour and half a pixel thicker over a
/// fill; while not, the outline's colour around nothing. Selection reads
/// from the border colour, not a glyph, which would shift the grid.
({RoundedSuperellipseBorder edge, Color? fill}) chosenCellFace(
  ColorScheme colorScheme, {
  required bool selected,
}) => (
  edge: AppShapes.container(
    AppShapes.wellRadius,
    side: BorderSide(
      color: selected ? colorScheme.primary : colorScheme.outlineVariant,
      width: selected ? 1.5 : 1,
    ),
  ),
  fill: selected ? colorScheme.surfaceContainerHigh : null,
);

/// Everything an [_InkFace] paints with.
typedef _Look = ({
  RoundedSuperellipseBorder? edge,
  Color? fill,
  Color? ground,
  IconButtonFocus focus,
  Color hoverInk,
  Color focusInk,
  EdgeInsets margin,
  TextDirection textDirection,
});

/// What an [_InkFace] shows now: what it paints with, and its inside's
/// colour over the ground — null for none.
typedef _Shown = ({_Look look, Color? inside});

class _InkFace extends SingleChildRenderObjectWidget {
  const _InkFace({
    required this.look,
    required this.onTap,
    required this.looks,
    required Widget super.child,
  });

  final _Look look;

  /// [FaceWell.onTap].
  final VoidCallback? onTap;

  /// The layer of the sheet under the face, where one is.
  final LiveLooks? looks;

  @override
  _RenderInkFace createRenderObject(BuildContext context) =>
      _RenderInkFace(look, onTap)..wear(looks);

  @override
  void updateRenderObject(BuildContext context, _RenderInkFace renderObject) {
    renderObject
      ..look = look
      ..onTap = onTap
      ..wear(looks);
  }
}

class _RenderInkFace extends RenderProxyBox implements MouseTrackerAnnotation {
  _RenderInkFace(this._look, this._onTap);

  _Look _look;
  _Look get look => _look;
  set look(_Look value) {
    if (value == _look) {
      return;
    }
    final said = value.focus != _look.focus;
    _look = value;
    _laid.turned();
    if (said) {
      markNeedsSemanticsUpdate();
    }
  }

  VoidCallback? _onTap;
  VoidCallback? get onTap => _onTap;
  set onTap(VoidCallback? value) {
    if (value == _onTap) {
      return;
    }
    final turned = (value == null) != (_onTap == null);
    _onTap = value;
    if (turned && _hovered) {
      _laid.turned();
    }
    markNeedsSemanticsUpdate();
  }

  // Kept while the well is dead: live again under a resting pointer, it
  // shows its hover without the pointer having to move.
  bool _hovered = false;

  void _hover(bool value) {
    if (value != _hovered) {
      _hovered = value;
      _laid.turned();
    }
  }

  @override
  MouseCursor get cursor => AppCursors.pressWhen(live: onTap != null);

  @override
  PointerEnterEventListener get onEnter =>
      (_) => _hover(true);

  @override
  PointerExitEventListener get onExit =>
      (_) => _hover(false);

  @override
  bool get validForMouseTracker => attached;

  @override
  bool hitTestSelf(Offset position) => true;

  late final IconButtonLayer _layer = IconButtonLayer(markNeedsPaint);

  /// The face as the sheet under it draws it, or the box itself.
  late final LaidLook<_Shown> _laid = LaidLook<_Shown>(
    this,
    () => _shown,
    _paintFace,
  );

  void wear(LiveLooks? looks) => _laid.wear(looks);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _laid.attached();
  }

  @override
  void detach() {
    _laid.detached();
    super.detach();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (onTap case final onTap?) {
      config
        ..onTap = onTap
        ..isFocused = _look.focus != IconButtonFocus.away;
    }
  }

  /// The well's highlights where it shows them ([KeyboardPress] says when
  /// the focus is) over the face's own fill.
  Color? get _inside {
    final overlay = inkWellOverlay(
      focus: _look.focus == IconButtonFocus.shown ? _look.focusInk : null,
      hover: _hovered && onTap != null ? _look.hoverInk : null,
    );
    return switch ((overlay, _look.fill)) {
      (final overlay?, final fill?) => Color.alphaBlend(overlay, fill),
      (final overlay, final fill) => overlay ?? fill,
    };
  }

  /// Null where nothing shows: a clear face with no fill and no highlight,
  /// a share with neither.
  _Shown? get _shown {
    final inside = _inside;
    final shows = switch (_look.edge) {
      final edge? => inked(_faceOf(edge, inside)) != null,
      null => inside != null,
    };
    return shows ? (look: _look, inside: inside) : null;
  }

  ShapeDecoration _faceOf(RoundedSuperellipseBorder edge, Color? inside) =>
      iconButtonLayerOf(edge, inside, ground: _look.ground);

  @override
  void paint(PaintingContext context, Offset offset) {
    _laid.paint(context.canvas, offset);
    super.paint(context, offset);
  }

  void _paintFace(Canvas canvas, Offset offset, _Shown shown) {
    final face = _look.margin.deflateRect(offset & size);
    final inside = shown.inside;
    if (_look.edge case final edge?) {
      _layer.paint(canvas, face, _faceOf(edge, inside), _look.textDirection);
    } else if (inside != null) {
      _paintShare(canvas, offset, face, inside);
    }
  }

  /// Its share of the [SharedFace] it stands in: that face's inside where
  /// [face] lies, filled with [inside].
  void _paintShare(Canvas canvas, Offset offset, Rect face, Color inside) {
    final shared = _sharedFace;
    assert(shared != null, 'a FaceWell.share stands in a SharedFace');
    if (shared == null) {
      return;
    }
    final at = localToGlobal(Offset.zero, ancestor: shared);
    canvas.drawRSuperellipseCut(
      shared.inside.shift(offset - at),
      face,
      Paint()..color = inside,
    );
  }

  RenderSharedFace? get _sharedFace {
    for (var at = parent; at != null; at = at.parent) {
      if (at is RenderSharedFace) {
        return at;
      }
    }
    return null;
  }

  @override
  void dispose() {
    _layer.dispose();
    super.dispose();
  }
}

/// A FACE SEVERAL WELLS SHARE — a strip of pills (`PillStrip`): [edge]
/// filled with [fill] over the ground it stands on, its edge by fills, as a
/// well's own face is ([iconButtonLayerOf]). A well inside it with no face
/// of its own ([FaceWell.share]) shows its hover, its focus and its fill
/// as its share of the inside — the inside cut by the well's box
/// ([SuperellipseCut.drawRSuperellipseCut]).
///
/// 🗣️a-live-dock-frame-costs-a-whole-draw-Q12 (유저 2026-11-08, 2: 「호버 ·
/// 포커스를 테두리 안쪽 채움의 색으로 그리고, 넷도 채우기 둘로」).
/// ↩️A strip was clipped to its shape, its pills' hover ink on the Material
/// behind it — where an even strip's opaque frame hid it
/// (an-even-pill-strip-hides-its-hover).
///
/// ⚠️Drawn by the sheet under it where one is ([LaidLook]), as its wells'
/// shares are: they lie over it there, as they stand in it.
class SharedFace extends SingleChildRenderObjectWidget {
  const SharedFace({
    super.key,
    required this.edge,
    this.fill,
    required Widget super.child,
  });

  /// The face's shape, its side the edge.
  final RoundedSuperellipseBorder edge;

  /// The face's own colour over its ground, or null.
  final Color? fill;

  @override
  RenderSharedFace createRenderObject(BuildContext context) =>
      RenderSharedFace(_faceIn(context))..wear(LiveSheet.underOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSharedFace renderObject,
  ) {
    renderObject
      ..face = _faceIn(context)
      ..wear(LiveSheet.underOf(context));
  }

  SharedFaceLook _faceIn(BuildContext context) => (
    edge: edge,
    fill: fill,
    ground: FaceGround.of(context),
    textDirection: Directionality.of(context),
  );
}

/// Everything a [SharedFace] paints with.
typedef SharedFaceLook = ({
  RoundedSuperellipseBorder edge,
  Color? fill,
  Color? ground,
  TextDirection textDirection,
});

/// What paints a [SharedFace] — and what its shares find above them.
class RenderSharedFace extends RenderProxyBox {
  RenderSharedFace(this._face);

  SharedFaceLook _face;
  SharedFaceLook get face => _face;
  set face(SharedFaceLook value) {
    if (value == _face) {
      return;
    }
    _face = value;
    _laid.turned();
  }

  late final IconButtonLayer _layer = IconButtonLayer(markNeedsPaint);

  /// The face as the sheet under it draws it, or the box itself.
  late final LaidLook<SharedFaceLook> _laid = LaidLook<SharedFaceLook>(
    this,
    () => _face,
    (canvas, offset, face) => _layer.paint(
      canvas,
      offset & size,
      iconButtonLayerOf(face.edge, face.fill, ground: face.ground),
      face.textDirection,
    ),
  );

  void wear(LiveLooks? looks) => _laid.wear(looks);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _laid.attached();
  }

  @override
  void detach() {
    _laid.detached();
    super.detach();
  }

  /// Its inside where it lies — what its wells' shares are cut from: the
  /// shape its edge's width in, as its face fills it ([SuperellipseFace]).
  RSuperellipse get inside => _face.edge.borderRadius
      .resolve(_face.textDirection)
      .toRSuperellipse(Offset.zero & size)
      .deflate(_face.edge.side.width);

  @override
  void paint(PaintingContext context, Offset offset) {
    _laid.paint(context.canvas, offset);
    super.paint(context, offset);
  }

  @override
  void dispose() {
    _layer.dispose();
    super.dispose();
  }
}
