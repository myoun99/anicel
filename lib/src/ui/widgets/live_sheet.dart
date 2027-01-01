import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../effective_device_pixel_ratio.dart';
import 'still_raster.dart'
    show PaintsOnATick, RenderStillRaster, TickSceneLayer;

/// WHERE WHAT A POINTER LIGHTS IS DRAWN — two layers, one under what
/// [child] holds and one over it, each a still region of its own
/// ([_StillLooks]) that the region around draws between its strata and
/// never in them ([TickSceneLayer.alwaysLive]). What stands in
/// [child] lays its looks on them ([LaidLook]) — a face its hover, its
/// press and its focus UNDER its glyph, a grip its band OVER what it
/// lifts — and the region around them keeps its image.
///
/// 🚨WHY (card the-left-tool-strip-rebakes-on-every-hover, 2026-11-22): a
/// face painted its state layer in its own picture, so a pointer passing
/// over a button changed the picture of everything painted with it — and
/// the still region around it let its image go and took it again
/// ([StillRaster]). 🔬A pointer passing down the left tool strip took the
/// strip's image eleven times in 1.1 s (the real app, 144 Hz, the
/// timeline's probe run of 11-22; the same eleven for ten buttons in
/// `a_hover_keeps_its_regions_image_test`). What follows a pointer is not a
/// still region's to hold — the tool cursor's law (F-428, 「펜으로 호버해서
/// 움직이면 그쪽 칸 라인만 진해졌다 연해졌다 반복함」) and a hovered panel
/// tab's (`EditorPanelTabs`, 10-24), said for every light face.
///
/// ⛔Not the region's content on a tick layer, as the panel tabs' strip is:
/// a tick is drawn live WHOLE, and a tool strip drawn live is what F-533
/// took out of every frame. ⛔Not a layer a face: a face new to the pointer
/// is a layer the strata were not cut at, and they are taken again. ⛔Not
/// one layer: a band lies over what it lifts — the colour pair, under the
/// band of its button — and a hover under what it lights.
///
/// ⚠️IT STANDS ON THE GROUND ITS FACES STAND ON: a look laid under is drawn
/// under ALL [child] paints, one laid over, over all of it. So nothing
/// opaque may lie between the sheet and a face that lays a look under —
/// the tool strips' ground is their dock's, painted around the region,
/// and a canvas capsule's its own, around its region (`CanvasCapsule`) —
/// and what something is painted over in place stands aside
/// ([LiveSheet.inPlace]). Where a ground is painted inside its region, the
/// sheet lies on it, and what stands on the sheet is a layer of its own, so
/// the sheet cuts the region's image no wider than that layer (card
/// a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again). ↩️A
/// panel's header row was that, until the sill took its controls (I-212).
///
/// ⚠️WHAT A LOOK KEEPS OF ITS BOX: where it stands, how large, and the
/// clips it is painted in — in the frame any of them changes in, whatever
/// changed it ([_RenderHost]). Not what is laid over the box's picture as a
/// layer — an opacity, a filter: a box under one stands aside too (none
/// does on the strips, `a_pointer_passing_over_a_strip_takes_no_image_test`).
class LiveSheet extends StatefulWidget {
  const LiveSheet({super.key, this.ground, required this.child});

  final Widget child;

  /// The ground [child] stands on, painted under the sheet's under layer —
  /// so a look laid under lies on it, and the still region around holds
  /// none of it. Null for a sheet that lies on a ground painted around it.
  ///
  /// 🚨WHERE A REGION PAINTS ITS GROUND INSIDE ITSELF (card
  /// an-ink-well-repaints-its-material-for-a-hover-it-lays-no-ink-for,
  /// 2026-11-25): a dock's panel stands on the dock's own ground, which
  /// the dock does not know the shape of from outside. Painted by the
  /// sheet, the ground is what a capsule's is around its region
  /// (`CanvasCapsule`): drawn live, a picture that stays the same, and no
  /// part of the region's image. ⚠️A layer that is drawn live in every
  /// frame — the ground's rectangle, as the capsule's shape is — but
  /// painted only when it changes.
  final Color? ground;

  /// [child] with what it holds painting its looks in place, as where no
  /// sheet is — what a ground of its own is painted under, or a mark over,
  /// in the order they are painted in — on a layer of its own that a still
  /// region draws live, as the sheet's ([_RenderInPlace]).
  static Widget inPlace({required Widget child}) => _InPlace(child: child);

  /// The looks laid under what the sheet [context] is built over holds, or
  /// null where it is built over none.
  static LiveLooks? underOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LiveSheetScope>()?.under;

  /// The looks laid over it ([underOf]).
  static LiveLooks? overOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LiveSheetScope>()?.over;

  @override
  State<LiveSheet> createState() => _LiveSheetState();
}

class _LiveSheetState extends State<LiveSheet> {
  final LiveLooks _under = LiveLooks._();
  final LiveLooks _over = LiveLooks._();

  @override
  void dispose() {
    _under.dispose();
    _over.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Host(
    looks: [_under, _over],
    child: Stack(
      // The child's own box: the sheet takes no part in its layout.
      fit: StackFit.passthrough,
      children: [
        if (widget.ground case final ground?)
          Positioned.fill(
            child: LiveSheet.inPlace(
              child: IgnorePointer(child: ColoredBox(color: ground)),
            ),
          ),
        Positioned.fill(child: _StillLooks(child: _Sheet(_under))),
        _LiveSheetScope(under: _under, over: _over, child: widget.child),
        Positioned.fill(child: _StillLooks(child: _Sheet(_over))),
      ],
    ),
  );
}

/// What the sheet's layers lie in, with what they lie under and over — the
/// box a look's place is read in.
class _Host extends SingleChildRenderObjectWidget {
  const _Host({required this.looks, required super.child});

  final List<LiveLooks> looks;

  @override
  _RenderHost createRenderObject(BuildContext context) => _RenderHost(looks);
}

/// 🚨A LOOK IS DRAWN WHERE ITS BOX STANDS IN THE FRAME THE BOX MOVES IN, and
/// no other frame asks where that is. A box is moved with no word to
/// anything — by a layout above it, by a scroll, by a transform that only
/// moved the layer it is painted in, by a stack that shows another child —
/// but not without a layer under this one changing, and this one's own is
/// then added to the frame's scene ([_HostLayer]), everything laid out and
/// painted by then: the looks are asked there ([_RenderSheet._follow]).
///
/// ↩️Until 2027-01-02 a sheet asked once every frame was DRAWN, for as long
/// as a look was laid on it — a filled face lays one at rest. 🔬So the
/// Surface asked in every frame of a hand on the canvas, in which no dock
/// changed: 28 of 868 samples of the frames' interface thread (a profile
/// build, a mesh's point dragged at 200 Hz). And such a move was seen in
/// the look one frame after the box, but for a scroll and for the tool
/// settings' stack, which each said so themselves.
class _RenderHost extends RenderProxyBox {
  _RenderHost(this._looks);

  final List<LiveLooks> _looks;

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OffsetLayer? oldLayer,
  }) => oldLayer ?? _HostLayer(this);

  // In the tree before anything it holds: a box that comes into the tree
  // under it finds it there ([LiveLooks._holds]).
  @override
  void attach(PipelineOwner owner) {
    for (final looks in _looks) {
      looks._host = this;
    }
    super.attach(owner);
  }

  @override
  void detach() {
    super.detach();
    for (final looks in _looks) {
      looks._host = null;
    }
  }
}

/// The layer of what the sheet's layers lie in: added to a scene where
/// something under it changed, and kept as it was where nothing did —
/// drawn from a still region's image too, which adds it again for that
/// (`_StillLayer._addWhatChanged`).
class _HostLayer extends OffsetLayer {
  _HostLayer(this._host);

  final _RenderHost _host;

  @override
  void addToScene(ui.SceneBuilder builder) {
    for (final looks in _host._looks) {
      looks._sheet?._follow(this);
    }
    super.addToScene(builder);
  }
}

/// A BOX WHAT STANDS IN WHICH PAINTS ITS LOOKS IN PLACE, as where no sheet
/// is ([LiveLooks._holds]) — what paints a ground of its own under them, or
/// a mark over them ([LiveSheet.inPlace]; a row's plate, `RenderRowPlate`).
///
/// 🚨ASKED OF THE RENDER TREE, NOT OF THE BUILD (card a-timeline-rows-hover-
/// is-hidden-under-its-plate, 2026-11-26): a sheet holds a box only where
/// it stands under the sheet's host in the render tree, so where it stands
/// aside is said there too — by the box that paints over it, with no
/// element of its own. ↩️It was a scope that told what stood in it there
/// was no sheet: inside a row's plate, one more widget a kept row built
/// again on every switch (`a_kept_row_acts_on_the_layer_it_stands_for_test`).
abstract interface class HoldsLooksInPlace {}

class _InPlace extends SingleChildRenderObjectWidget {
  const _InPlace({required super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderInPlace();
}

/// 🚨ON A LAYER A STILL REGION DRAWS LIVE ([TickSceneLayer.alwaysLive]),
/// as the sheet's are: what lights in place is painted in this box's own
/// picture, never in the region's image. Always there, so the region is
/// cut at it from its first image, not at the first look. ↩️It painted in
/// the picture around it: a pointer onto a panel's ⋮ on its tab's sill
/// changed the strip's tick, and the dock's image was taken again to cut
/// it out (I-212's sill, master_check 12-11 —
/// `a_pointer_over_a_panel_sill_takes_no_image_test`).
class _RenderInPlace extends RenderProxyBox
    with PaintsOnATick
    implements HoldsLooksInPlace {
  @override
  bool get isRepaintBoundary => true;

  @override
  TickSceneLayer tickOf(Size size) =>
      TickSceneLayer(size: size, alwaysLive: true);
}

class _LiveSheetScope extends InheritedWidget {
  const _LiveSheetScope({
    required this.under,
    required this.over,
    required super.child,
  });

  final LiveLooks? under;
  final LiveLooks? over;

  @override
  bool updateShouldNotify(_LiveSheetScope oldWidget) =>
      !identical(oldWidget.under, under) || !identical(oldWidget.over, over);
}

/// THE LOOKS LAID ON ONE LAYER OF A SHEET ([LiveSheet]) — each box's own,
/// painted where that box stands: a box's under what stands in it, as the
/// boxes paint ([_inPaintOrder]), else in the order they were laid.
///
/// 🚨A filled face lays its inside at rest (Q3 of card a-hover-in-a-capsule-
/// or-a-dock-takes-the-regions-image-again — the shown project tab), and a
/// face in it lays its hover over that (its ✕): laid in the order they came
/// to show, a fill laid after the ✕'s hover — a tab shown by a key while the
/// pointer rests on its ✕ — would have hidden it.
final class LiveLooks extends ChangeNotifier {
  LiveLooks._();

  final Map<RenderBox, void Function(Canvas canvas)> _laid =
      <RenderBox, void Function(Canvas canvas)>{};

  /// The sheet's host, while it is in the tree.
  _RenderHost? _host;

  /// The layer of the sheet that draws them, while it is in the tree.
  _RenderSheet? _sheet;

  /// How many looks are laid — for tests.
  @visibleForTesting
  int get debugLaid => _laid.length;

  /// The boxes that laid them — for tests.
  @visibleForTesting
  Iterable<RenderBox> get debugBoxes => _laid.keys;

  /// The still region they are kept in ([_StillLooks]) — for tests.
  @visibleForTesting
  RenderStillRaster? get debugRegion => _sheet?.parent as RenderStillRaster?;

  /// Whether [box] stands in what the sheet lies under and over in the
  /// render tree too. A thing built there and drawn elsewhere — an
  /// overlay's — does not, and paints its own look; nor does one standing
  /// in a box that holds its looks in place ([HoldsLooksInPlace]).
  bool _holds(RenderObject box) {
    final host = _host;
    if (host == null) {
      return false;
    }
    for (var above = box.parent; above != null; above = above.parent) {
      if (identical(above, host)) {
        return true;
      }
      if (above is HoldsLooksInPlace) {
        return false;
      }
    }
    return false;
  }

  void _lay(RenderBox box, void Function(Canvas canvas) look) {
    _laid[box] = look;
    notifyListeners();
  }

  void _lift(RenderBox box) {
    if (_laid.remove(box) != null) {
      notifyListeners();
    }
  }

}

/// WHAT A BOX LAYS ON A SHEET — one look of [L], drawn live there where
/// the box stands, in the box's own coordinates ([LiveSheet]). Where no
/// sheet is under the box it lays nothing, and the box paints its look in
/// its own picture ([onSheet]).
///
/// 🚨THE BOX SAYS WHAT ITS LOOK IS, AND THIS ASKS: as the box says it may
/// be another ([changed]), as the box comes into the tree, and as it comes
/// to stand over another layer. ↩️Each box laid its look again after those
/// two itself until 2026-11-22, and a face did not — one that came to a
/// sheet with the keyboard's focus on it showed that focus in no picture
/// (`live_sheet_test`, a face moved onto a sheet).
///
/// What lays one: a light face's state layer (`PressFace`), a well's face
/// and the face a strip of wells shares (`FaceWell`, `SharedFace`), a
/// scrollbar's lit thumb.
final class LaidLook<L extends Object> {
  LaidLook(this._box, this._look, this._paint);

  final RenderBox _box;

  /// What the box's look is now — null where it shows none.
  final L? Function() _look;

  /// Paints a look of the box where the box stands at [offset].
  final void Function(Canvas canvas, Offset offset, L look) _paint;

  LiveLooks? _looks;
  bool _onSheet = false;
  L? _laid;

  /// Whether the sheet draws the box's look, and the box paints none.
  bool get onSheet => _onSheet;

  /// The layer the box is built over, as its widget reads it building the
  /// box and building it again ([LiveSheet.underOf], [LiveSheet.overOf]).
  void wear(LiveLooks? looks) {
    if (identical(looks, _looks)) {
      return;
    }
    _liftIt();
    _looks = looks;
    if (_box.attached) {
      attached();
    }
  }

  /// The box came into the tree.
  void attached() {
    final onSheet = _looks?._holds(_box) ?? false;
    if (onSheet != _onSheet) {
      _onSheet = onSheet;
      _box.markNeedsPaint();
    }
    changed();
  }

  /// The box left the tree.
  void detached() {
    _liftIt();
    _onSheet = false;
  }

  /// The box's look in the picture the box paints, standing at [offset]
  /// there — nothing where the sheet draws it.
  void paint(Canvas canvas, Offset offset) {
    if (_onSheet) {
      return;
    }
    if (_look() case final look?) {
      _paint(canvas, offset, look);
    }
  }

  /// The box's look is another now, by nothing the box paints again for:
  /// the sheet draws it again — or the box does, where it stands on none.
  void turned() {
    changed();
    if (!_onSheet) {
      _box.markNeedsPaint();
    }
  }

  /// The box's look may be another now, where the sheet draws it. Equal
  /// looks are one look: said again, nothing is drawn again.
  void changed() {
    final shown = _onSheet ? _look() : null;
    if (shown == _laid) {
      return;
    }
    _laid = shown;
    if (shown == null) {
      _looks?._lift(_box);
    } else {
      _looks!._lay(_box, _draw);
    }
  }

  void _draw(Canvas canvas) {
    if (_laid case final look?) {
      _paint(canvas, Offset.zero, look);
    }
  }

  void _liftIt() {
    if (_laid != null) {
      _laid = null;
      _looks?._lift(_box);
    }
  }
}

/// Where a box stands in the sheet's host, how large, and what every clip
/// between the two leaves of the host — null where none stands there.
typedef _Place = ({Matrix4 at, Size size, Rect? cut});

/// 🚨LOOKS THAT LIE STILL ARE ONE IMAGE, as a dock's pictures are — a still
/// region of their own, each look a part of its image cut to itself
/// ([RenderStillRaster.apart]). A region around it draws it live
/// (`_StillLayer`), so a pointer that lights a face throws the looks' image
/// away and never the region's.
///
/// 🗣️유저 「극한으로 성능개선」. 🔬A look drawn as it is costs the raster
/// thread about 7 µs in every frame the app draws, and every well of a dock
/// lays one at rest since they lie on the sheet: the brush's library and its
/// settings open and still, seventeen wells took such a frame from 1.58 to
/// 1.73 ms, and as one image it is 1.61, no more than the turns differ by
/// (the Surface, a profile build, 2027-01-02, nine turns; strokes drawn in
/// the app's frames, as its plain Flutter engine draws them — beneath the
/// window a stroke asks for none).
class _StillLooks extends SingleChildRenderObjectWidget {
  const _StillLooks({required super.child});

  @override
  RenderStillRaster createRenderObject(BuildContext context) =>
      RenderStillRaster(
        debugLabel: 'looks',
        devicePixelRatio: EffectiveDevicePixelRatio.of(context),
        apart: true,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderStillRaster renderObject,
  ) => renderObject.devicePixelRatio = EffectiveDevicePixelRatio.of(context);
}

class _Sheet extends LeafRenderObjectWidget {
  const _Sheet(this.looks);

  final LiveLooks looks;

  @override
  _RenderSheet createRenderObject(BuildContext context) => _RenderSheet(looks);

  @override
  void updateRenderObject(BuildContext context, _RenderSheet renderObject) {
    assert(identical(renderObject._looks, looks), 'a layer keeps its looks');
  }
}

/// One layer of the sheet: as large as what it lies under or over, each look
/// a picture of its own on it ([_SheetLayer]).
class _RenderSheet extends RenderBox {
  _RenderSheet(this._looks);

  final LiveLooks _looks;

  /// Where each look was last drawn — its box's place in the sheet's host,
  /// or null where it was not, its box painted by nothing.
  final Map<RenderBox, _Place?> _drawnAt = <RenderBox, _Place?>{};

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.biggest;

  /// What is drawn here is seen, not met: a pointer meets the boxes.
  @override
  bool hitTestSelf(Offset position) => false;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OffsetLayer? oldLayer,
  }) => oldLayer ?? _SheetLayer();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _looks
      .._sheet = this
      ..addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _looks
      .._sheet = null
      ..removeListener(markNeedsPaint);
    super.detach();
  }

  /// Draws the looks again where a box stands elsewhere than its look was
  /// drawn, for the scene [added], the layer of what the sheet lies in, is
  /// being added to ([_RenderHost]).
  ///
  /// ⛔Not by painting the sheet again: the frame's painting is over.
  void _follow(_HostLayer added) {
    final host = _looks._host!;
    if (_drawnAt.entries.every(
      (drawn) => _placeOf(drawn.key, host) == drawn.value,
    )) {
      return;
    }
    (layer! as _SheetLayer).show(_drawn(Offset.zero), within: added);
  }

  /// [laid] as their boxes paint: one standing in another after it — the
  /// shallower first, those as deep in the order they were laid (a sort
  /// that keeps the order of equals).
  static List<MapEntry<RenderBox, void Function(Canvas canvas)>>
  _inPaintOrder(Map<RenderBox, void Function(Canvas canvas)> laid) {
    final order = laid.entries.toList();
    mergeSort(order, compare: (a, b) => a.key.depth - b.key.depth);
    return order;
  }

  /// Where [box] stands in [host] — null where something between them
  /// paints not what stands in it ([RenderObject.paintsChild]).
  ///
  /// 🚨A LOOK IS SEEN ONLY WHILE ITS BOX IS (card an-outlined-button-leaves-
  /// its-edge-behind, 유저 2026-12-01: 「브러시 도구설정에서만 보이는 리셋이나
  /// 설정버튼이 다른 도형도구 툴설정패널에서 버튼 외곽선만 등장 … 근본/구조적으로
  /// 해결」): the tool settings keep each tool's panel built and show one
  /// (`KeyedKeepAliveStack`), and the brush's outlined buttons, kept with
  /// the shape tool in hand, went on laying their edge here — drawn over the
  /// shape's settings, their glyph, painted in their own picture, nowhere.
  /// Flutter's own law for a look an ancestor draws for a box: an ink
  /// feature is drawn only where every box between paints the one below it
  /// (`InkFeature._getPaintTransform`).
  static _Place? _placeOf(RenderBox box, RenderObject host) {
    RenderObject below = box;
    for (var above = box.parent; above != null; above = above.parent) {
      if (!above.paintsChild(below)) {
        return null;
      }
      if (identical(above, host)) {
        break;
      }
      below = above;
    }
    return (
      at: box.getTransformTo(host),
      size: box.size,
      cut: _cutOf(box, host),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      _drawn(offset).forEach(context.addLayer);

  /// A picture a look, in the order they are painted in, each as large as
  /// what shows of it — the sheet standing at [offset]. A look no part of
  /// which shows is none.
  List<PictureLayer> _drawn(Offset offset) {
    _drawnAt.clear();
    final host = _looks._host!;
    // The host's coordinates, from where the layer lies in it.
    final origin = offset - localToGlobal(Offset.zero, ancestor: host);
    final drawn = <PictureLayer>[];
    for (final MapEntry(key: box, value: look) in _inPaintOrder(
      _looks._laid,
    )) {
      final place = _placeOf(box, host);
      _drawnAt[box] = place;
      if (place == null) {
        continue;
      }
      final (:at, :size, :cut) = place;
      final whole = MatrixUtils.transformRect(at, Offset.zero & size);
      final shown = cut == null ? whole : whole.intersect(cut);
      if (shown.isEmpty) {
        continue;
      }
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..translate(origin.dx, origin.dy);
      // A clip that cuts nothing costs the card what one that does.
      if (cut != null && shown != whole) {
        canvas.clipRect(cut);
      }
      look(canvas..transform(at.storage));
      drawn.add(
        PictureLayer(shown.shift(origin))..picture = recorder.endRecording(),
      );
    }
    return drawn;
  }

  /// What every clip between [box] and [host] leaves of the host — null
  /// where none stands between them. A look is drawn outside the clips its
  /// box is painted in.
  static Rect? _cutOf(RenderBox box, RenderObject host) {
    Rect? cut;
    RenderObject below = box;
    for (var above = box.parent; above != null; above = above.parent) {
      final clip = above.describeApproximatePaintClip(below);
      if (clip != null) {
        final inHost = MatrixUtils.transformRect(
          above.getTransformTo(host),
          clip,
        );
        cut = cut?.intersect(inHost) ?? inHost;
      }
      if (identical(above, host)) {
        break;
      }
      below = above;
    }
    return cut;
  }
}

/// The layer one of a sheet's two draws on.
class _SheetLayer extends OffsetLayer {
  /// Shows [drawn] in place of what it was painted with, in the scene
  /// [within] is being added to: every layer between the two is added to it
  /// again.
  void show(List<PictureLayer> drawn, {required _HostLayer within}) {
    removeAllChildren();
    drawn.forEach(append);
    for (ContainerLayer? changed = this;
        changed != null && !identical(changed, within);
        changed = changed.parent) {
      changed.markNeedsAddToScene();
    }
  }
}
