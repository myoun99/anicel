import 'dart:ui' as ui show SceneBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/one_pass_at_a_time.dart';
import '../../native/beneath_the_window.dart';
import '../canvas/picture_up_view.dart' show PicturesUpTogether;
import '../listenable_rebind.dart';
import '../widgets/asked_as_the_scene_is_built.dart';
import 'tool_cursor_look.dart';

/// A tool cursor, drawn by the app and moved by the app — the same law on
/// every platform (유저, F-130, 2026-09-15: 「앱 커서만 최대한 가볍게」; the
/// OS pointer hides while a tool cursor is up).
///
/// 🚀★It is a SMALL LAYER THAT MOVES, not a panel-sized one that repaints
/// (유저, R3 #13: 브러시툴이나 지우개툴선택된상황에서 커서가 매우느림). It
/// began as a `Positioned.fill` CustomPaint whose painter took the pointer
/// position, so every hover event re-rastered a repaint boundary the size
/// of the whole canvas to move an ellipse a few pixels. The next shape made
/// the box the footprint and the POSITION its layout: a `Positioned` inside
/// a Stack of its own, re-offsetting a cached layer. That still cost a
/// widget rebuild, a Stack relayout and a re-record of everything between
/// the shell boundary and the deck, once per pointer event (F-130 measured
/// it: three widgets, two relayouts, 84 layers re-added, every move).
///
/// 🚨★★★F-130 takes the last step: the position is not even LAYOUT now.
/// This render object listens to the aim itself and moves its own inner
/// layer's offset — no build, no layout, no paint; the frame it asks for
/// is compositing only, which is as light as a drawn cursor gets. The
/// picture is recorded again only when the LOOK changes (a size, a zoom)
/// or when the cursor appears or vanishes.
///
/// ⚠️R3 #8's oracle (선택툴 누르고 다른 툴 누르면 커서가 사라짐) used to be
/// `find.byKey(...)` answering `findsNothing` before the pointer had been
/// anywhere, kept alive by returning `SizedBox.shrink()` while the aim was
/// null. The sprite is mounted whenever its tool is armed and simply shows
/// nothing until there is an aim — the oracle is [RenderToolCursorSprite.debugPosition]
/// now, null for the same reason `findsNothing` used to be.
///
/// 🚨★★★AND WHERE THE CANVAS'S PICTURE IS SEEN BENEATH THE WINDOW ([over]),
/// SO IS THE SPRITE, OVER IT (`BeneathTheWindow.standsOver`): a move asks for
/// no frame of the app's at all. A brush's outline moves with every point of
/// the pen that draws, and each of the frames it asked for stood in the way
/// of the next step of the very line it aims (card
/// the-line-stands-within-ten-ms-of-the-pen).
class ToolCursorSprite extends LeafRenderObjectWidget {
  const ToolCursorSprite({
    super.key,
    required this.position,
    required this.look,
    this.over,
  });

  /// The canvas's pictures it goes beneath the window with, as they do —
  /// null for a cursor that is always the app's frames' own.
  final PicturesUpTogether? over;

  /// The aim, in the sprite's own (panel-local) coordinates; null while
  /// nothing is aimed.
  final ValueListenable<Offset?> position;

  final ToolCursorLook look;

  @override
  RenderToolCursorSprite createRenderObject(BuildContext context) =>
      RenderToolCursorSprite(
        position: position,
        look: look,
        over: over,
        devicePixelRatio: _ratioIn(context),
      );

  /// A sprite that never goes beneath the window hears of no ratio.
  double _ratioIn(BuildContext context) =>
      over == null ? 1 : MediaQuery.devicePixelRatioOf(context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderToolCursorSprite renderObject,
  ) {
    renderObject
      ..position = position
      ..look = look
      ..over = over
      ..devicePixelRatio = _ratioIn(context);
  }
}

/// The render object behind [ToolCursorSprite]: a repaint boundary whose
/// one child layer holds the look's picture and moves by offset.
class RenderToolCursorSprite extends RenderBox {
  RenderToolCursorSprite({
    required ValueListenable<Offset?> position,
    required ToolCursorLook look,
    PicturesUpTogether? over,
    double devicePixelRatio = 1,
  }) : _position = position,
       _look = look,
       _over = over,
       _devicePixelRatio = devicePixelRatio;

  /// The moving layer. A handle keeps it alive across the boundary's own
  /// repaints, which drop every child layer before painting again.
  late final LayerHandle<OffsetLayer> _sprite = LayerHandle<OffsetLayer>(
    _LookLayer(this),
  );

  ValueListenable<Offset?> _position;
  ValueListenable<Offset?> get position => _position;
  set position(ValueListenable<Offset?> value) {
    if (identical(value, _position)) {
      return;
    }
    if (attached) {
      rebindListener(_position, value, _aimMoved);
    }
    _position = value;
    markNeedsPaint();
  }

  ToolCursorLook _look;
  ToolCursorLook get look => _look;
  set look(ToolCursorLook value) {
    final old = _look;
    if (identical(old, value)) {
      return;
    }
    _look = value;
    if (attached) {
      rebindListener(old.painter, value.painter, _looksOtherwise);
    }
    // The same rule `RenderCustomPaint` applies to a swapped painter, plus
    // the box and the hot spot, which the picture and its offset depend on.
    if (old.painter.runtimeType != value.painter.runtimeType ||
        value.painter.shouldRepaint(old.painter) ||
        old.extent != value.extent ||
        old.hotspot != value.hotspot) {
      _looksOtherwise();
    }
  }

  void _looksOtherwise() {
    _looks += 1;
    markNeedsPaint();
  }

  /// How many looks it has had: which of them [_made] is.
  int _looks = 0;

  PicturesUpTogether? get over => _over;
  PicturesUpTogether? _over;
  set over(PicturesUpTogether? value) {
    if (!identical(value, _over)) {
      _over = value;
      markNeedsPaint();
    }
  }

  double get devicePixelRatio => _devicePixelRatio;
  double _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (value != _devicePixelRatio) {
      _devicePixelRatio = value;
      markNeedsPaint();
    }
  }

  /// The look in pixels, made for beneath the window: of which look, where
  /// its box's point is, and at what ratio. The one before stands till the
  /// next is made.
  ({int look, double ratio, Offset hotspot, SmallPicture picture})? _made;

  /// Whether the app's last frame left the look to beneath the window.
  bool _isBeneath = false;

  /// ⛔NOT ONE LARGER THAN THE CANVAS IT AIMS ON: its texels are handed over
  /// whole, and the outline of a brush that large is hardly on the canvas.
  bool get _fitsBeneath =>
      !_look.extent.isEmpty && _look.extent.longestSide <= size.longestSide;

  late final OnePassAtATime _makes = OnePassAtATime(
    due: () =>
        attached &&
        _seenOver &&
        (_made?.look != _looks || _made?.ratio != _devicePixelRatio) &&
        _fitsBeneath,
    pass: _makesTheLook,
  );

  bool get _seenOver => _over?.seenBeneath ?? false;

  Future<bool> _makesTheLook() async {
    final (look, looks, ratio) = (_look, _looks, _devicePixelRatio);
    final box = look.extent * ratio;
    final (width, height) = (box.width.ceil(), box.height.ceil());
    final pixels = await look.pixels(
      width: width,
      height: height,
      scale: ratio,
    );
    if (pixels == null) {
      return false;
    }
    final before = _made?.picture;
    _made = (
      look: looks,
      ratio: ratio,
      hotspot: look.hotspot,
      picture: SmallPicture(
        pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
        width: width,
        height: height,
      ),
    );
    if (!attached) {
      return false;
    }
    // In the place of the one before where that is seen; else the next frame
    // leaves the look to it.
    if (before == null || !_movesBeneath()) {
      markNeedsCompositedLayerUpdate();
    }
    return true;
  }

  /// Whether the look, as it stands, is seen beneath the window in the
  /// app's last frame — moved there, if it is.
  bool _movesBeneath() => _isBeneath = _isBeneath && _standsBeneath();

  /// The frame being put together: whether the look is left to beneath the
  /// window in it — where the canvas's picture is, and the look was made.
  bool _isLeftToBeneath() {
    if (!_seenOver) {
      return _isBeneath = false;
    }
    _makes.ask().ignore();
    return _isBeneath = _standsBeneath();
  }

  bool _standsBeneath() {
    final (at, made) = (_shownAt, _made);
    if (at == null || made == null || !_fitsBeneath) {
      _leavesBeneath();
      return false;
    }
    final corner = localToGlobal(at - made.hotspot) * _devicePixelRatio;
    return BeneathTheWindow.standsOver(
      made.picture,
      (x: corner.dx.round(), y: corner.dy.round()),
    );
  }

  /// It stands beneath the window no more.
  ///
  /// ⛔NOT ONLY WHERE THE APP'S LAST FRAME LEFT IT THERE ([_isBeneath]): it
  /// stands on while the canvas is the app's frames' for a while, and would
  /// be seen as that goes beneath again.
  void _leavesBeneath() {
    _isBeneath = false;
    if (_made case final made?) {
      BeneathTheWindow.goesFromOver(made.picture);
    }
  }

  /// Where the sprite is shown — the aim it last painted or moved to — or
  /// null while it shows nothing. The R3 #8 oracle.
  Offset? get debugPosition => _shownAt;
  Offset? _shownAt;

  /// The paint offset the boundary was last painted at, so a move between
  /// paints places the layer against the same origin.
  Offset _paintOffset = Offset.zero;

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  /// Never a hit: the cursor is drawn over the canvas and takes nothing
  /// from it.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(_aimMoved);
    _look.painter.addListener(_looksOtherwise);
  }

  @override
  void detach() {
    _leavesBeneath();
    _position.removeListener(_aimMoved);
    _look.painter.removeListener(_looksOtherwise);
    super.detach();
  }

  @override
  void dispose() {
    _sprite.layer = null;
    super.dispose();
  }

  /// The aim moved. Appearing and vanishing change the picture, so they
  /// paint; a move between two aims is an offset on the layer and a
  /// compositing-only frame — none at all where the look is seen beneath the
  /// window; and a sprite that showed nothing and still
  /// shows nothing — the aim of a pointer the system shows its own cursor
  /// (`appDrawsLook`) — costs no frame at all.
  void _aimMoved() {
    final at = _position.value;
    if (at == null && _shownAt == null) {
      return;
    }
    if (at == null || _shownAt == null) {
      if (at == null) {
        _leavesBeneath();
      }
      markNeedsPaint();
      return;
    }
    _shownAt = at;
    _sprite.layer!.offset = _paintOffset + at - _look.hotspot;
    if (!_movesBeneath()) {
      markNeedsCompositedLayerUpdate();
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _paintOffset = offset;
    final at = _position.value;
    _shownAt = at;
    if (at == null) {
      return;
    }
    final sprite = _sprite.layer!;
    sprite.offset = offset + at - _look.hotspot;
    context.pushLayer(
      sprite,
      _paintLook,
      Offset.zero,
      childPaintBounds: Offset.zero & _look.extent,
    );
  }

  void _paintLook(PaintingContext context, Offset offset) {
    _look.painter.paint(context.canvas, _look.extent);
  }
}

/// The moving layer of a [RenderToolCursorSprite]: nothing in a frame that
/// leaves the look to beneath the window. ⚖️Asked as the frame is put
/// together, after the canvas's picture below it has said whether this frame
/// lays the hole it is seen through (`SeenThroughAHole`).
final class _LookLayer extends OffsetLayer with AskedAsTheSceneIsBuilt {
  _LookLayer(this._of);

  final RenderToolCursorSprite _of;

  /// Where a hole may be laid, and where the last frame was left without it:
  /// over a canvas the app's frames show, it stands with all around it.
  @override
  bool asksAnew() =>
      engineLayer == null || (_of._over?.mayLayAHole ?? false);

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (_of._isLeftToBeneath()) {
      engineLayer = null;
      return;
    }
    super.addToScene(builder);
  }
}
