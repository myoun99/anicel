import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/effect_handle.dart';
import '../../models/layer_effect.dart';
import '../../services/effect_handle_places.dart';
import '../widgets/handle_mark.dart';
import 'box_chrome.dart' show boxCrossFootprint;
import 'canvas_viewport_offset.dart';
import 'marks_kept_apart.dart';
import 'row_transform_box.dart' show RowBoxGuide, RowBoxGuideInk;

/// One mark a value is carried by: how full its strip is, the colour it
/// holds, and what [valuesAt] a point of the canvas its values are — null
/// for one that takes the colour there. Asked on as the hand goes, so a turn
/// past half goes on round.
typedef EffectMarkCarried = ({
  EffectHandle handle,
  HandleMarkShape shape,
  CanvasPoint at,
  Offset aside,
  double? share,
  int? argb,
  Map<String, double> Function(CanvasPoint onCanvas)? valuesAt,
});

/// A colour of the effect chosen in the app's colour window, its button's
/// middle [at] on screen.
typedef EffectSwatch = ({String id, int argb, Offset at});

/// AN EFFECT'S MARKS AS THE CANVAS SHOWS THEM ([EffectHandlePlaces] on the
/// row's paper, the row laid where it is) — of value [lane] alone, where one
/// is stood on.
///
/// A strip, a colour and a colour to take that stand about nothing are side
/// by side at the picture's foot — in the view, where the foot is not; the
/// ones about a place hang beside it, a line back to it.
class EffectMarksShown {
  EffectMarksShown(
    this._effect,
    List<EffectHandle> handles, {
    required CanvasSize paper,
    required this.lane,
    required this.toCanvas,
    required this.fromCanvas,
  }) : _paper = paper,
       _places = EffectHandlePlaces.of(_effect, handles, paper);

  final ResolvedLayerEffect _effect;
  final CanvasSize _paper;
  final EffectHandlePlaces _places;
  final String? lane;

  /// A point of the row's paper on the canvas, and back.
  final CanvasPoint Function(CanvasPoint point) toCanvas;
  final CanvasPoint Function(CanvasPoint point) fromCanvas;

  late final List<EffectHandlePlace> _shown = _places.shown(lane: lane);

  /// The point each cross places, by its id.
  List<({String id, CanvasPoint at})> get points => [
    for (final (:handle, :at, from: _, past: _) in _shown)
      if (handle.mark == EffectMark.point)
        (id: handle.value!, at: toCanvas(at!)),
  ];

  /// The rest as [viewport] draws them in a view [room] large, and the lines
  /// beside them: the crosses keep their places, and of two marks that meet
  /// the later gives its way ([marksKeptApart]).
  ({
    List<EffectMarkCarried> carried,
    List<EffectSwatch> swatches,
    List<RowBoxGuide> guides,
  })
  laidOn(CanvasViewport viewport, Size room) {
    final crosses = [
      for (final (id: _, :at) in points)
        boxCrossFootprint(viewport.canvasToViewportOffset(at)),
    ];
    final hung = [
      ..._alongTheFoot(viewport, room),
      for (final place in _shown)
        if (place.at != null && place.handle.mark != EffectMark.point)
          _besideItsPlace(place, viewport),
    ];
    final given = marksKeptApart([
      for (final cross in crosses)
        (at: cross.center, size: cross.size, gives: Offset.zero),
      for (final (handle: _, :at, :off, :size, :gives) in hung)
        (at: at + off, size: size, gives: gives),
    ]).skip(crosses.length).toList();
    final laid = [
      for (final (index, mark) in hung.indexed)
        (mark: mark, aside: mark.off + given[index]),
    ];
    return (
      carried: [
        for (final (:mark, :aside) in laid)
          if (_shapeOf(mark.handle.mark) case final shape?)
            _carried(mark, shape, aside, viewport),
      ],
      swatches: [
        for (final (:mark, :aside) in laid)
          if (mark.handle.mark == EffectMark.swatch)
            (
              id: mark.handle.value!,
              argb: _argbOf(mark.handle),
              at: mark.at + aside,
            ),
      ],
      guides: [
        for (final (:line, :closed, :dashed, handle: _) in _places.guides(
          lane: lane,
        ))
          (
            line: [for (final at in line) toCanvas(at)],
            closed: closed,
            ink: dashed ? RowBoxGuideInk.soft : RowBoxGuideInk.whole,
          ),
        for (final (:mark, :aside) in laid)
          if (mark.handle.mark == EffectMark.swatch && aside != Offset.zero)
            (
              line: [
                viewport.viewportOffsetToCanvas(mark.at),
                viewport.viewportOffsetToCanvas(mark.at + aside),
              ],
              closed: false,
              ink: RowBoxGuideInk.leader,
            ),
      ],
    );
  }

  EffectMarkCarried _carried(
    _Hung mark,
    HandleMarkShape shape,
    Offset aside,
    CanvasViewport viewport,
  ) {
    final handle = mark.handle;
    // A colour is taken where its mark is drawn, so that is where it stands.
    final loose = handle.mark == EffectMark.pick;
    final at = viewport.viewportOffsetToCanvas(
      loose ? mark.at + aside : mark.at,
    );
    return (
      handle: handle,
      shape: shape,
      at: at,
      aside: loose ? Offset.zero : aside,
      share: handle.mark == EffectMark.bar ? _shareOf(handle) : null,
      argb: loose ? _argbOf(handle) : null,
      valuesAt: switch (handle.mark) {
        EffectMark.pick => null,
        EffectMark.bar => _valuesAcross(handle, at, viewport),
        _ => _valuesAlong(handle),
      },
    );
  }

  /// The marks that stand about nothing, side by side under the picture's
  /// middle — or as low as the view goes, where the picture goes lower.
  List<_Hung> _alongTheFoot(CanvasViewport viewport, Size room) {
    final marks = [
      for (final place in _shown)
        if (place.at == null)
          (handle: place.handle, size: _sizeOf(place.handle.mark)),
    ];
    if (marks.isEmpty) {
      return const [];
    }
    final corners = [
      for (final (x, y) in [(0, 0), (1, 0), (0, 1), (1, 1)])
        viewport.canvasToViewportOffset(
          CanvasPoint(
            x: x * _paper.width.toDouble(),
            y: y * _paper.height.toDouble(),
          ),
        ),
    ];
    final page = corners.fold(
      Rect.fromPoints(corners.first, corners.first),
      (box, at) => box.expandToInclude(Rect.fromPoints(at, at)),
    );
    final long =
        marks.fold(-_footGap, (sum, mark) => sum + mark.size.width + _footGap);
    double within(double at, double most) =>
        at.clamp(_footRoom, math.max(_footRoom, most - _footRoom)).toDouble();
    final y = within(page.bottom + _footDown, room.height);
    var x = within(page.center.dx - long / 2, room.width - long);
    return [
      for (final (:handle, :size) in marks)
        () {
          final at = Offset(x + size.width / 2, y);
          x += size.width + _footGap;
          return (
            handle: handle,
            at: at,
            off: Offset.zero,
            size: size,
            gives: Offset.zero,
          );
        }(),
    ];
  }

  _Hung _besideItsPlace(EffectHandlePlace place, CanvasViewport viewport) {
    Offset onScreen(CanvasPoint point) =>
        viewport.canvasToViewportOffset(toCanvas(point));
    final at = onScreen(place.at!);
    final step = onScreen(place.past!) - at;
    final way = step.distance == 0 ? Offset.zero : step / step.distance;
    final mark = place.handle.mark;
    return (
      handle: place.handle,
      at: at,
      off: switch (mark) {
        EffectMark.bar => const Offset(0, _barDown),
        EffectMark.swatch || EffectMark.pick => way * _colourBeside,
        _ => Offset.zero,
      },
      size: _sizeOf(mark),
      gives: mark == EffectMark.bar ? const Offset(0, 1) : way,
    );
  }

  int _argbOf(EffectHandle handle) =>
      _effect.color(handle.value!);

  EffectParameterSpec _specOf(EffectHandle handle) =>
      _effect.specs.firstWhere((spec) => spec.id == handle.value);

  double _shareOf(EffectHandle handle) {
    final spec = _specOf(handle);
    final wide = spec.maximum - spec.minimum;
    return wide <= 0
        ? 0
        : ((_effect.parameter(spec.id) - spec.minimum) / wide).clamp(0, 1);
  }

  /// What a strip's value is as the hand goes across the screen: its whole
  /// range in its own length, from where it stood.
  Map<String, double> Function(CanvasPoint onCanvas) _valuesAcross(
    EffectHandle handle,
    CanvasPoint from,
    CanvasViewport viewport,
  ) {
    final spec = _specOf(handle);
    final stood = _effect.parameter(spec.id);
    final wide = spec.maximum - spec.minimum;
    final start = viewport.canvasToViewportOffset(from).dx;
    return (onCanvas) => {
      spec.id:
          stood +
          (viewport.canvasToViewportOffset(onCanvas).dx - start) /
              handleStripLong *
              wide,
    };
  }

  /// What [handle]'s values are as its mark is carried, a drag's points in
  /// their order.
  Map<String, double> Function(CanvasPoint onCanvas) _valuesAlong(
    EffectHandle handle,
  ) {
    double? turned;
    return (onCanvas) {
      final values = _places.carried(
        handle,
        fromCanvas(onCanvas),
        turned: turned,
      );
      turned = values[handle.turn];
      return values;
    };
  }

  static Size _sizeOf(EffectMark mark) =>
      _shapeOf(mark)?.sizeOf(handleGrabSide) ?? const Size.square(_swatchSide);

  /// What each mark the box draws is drawn as — null for a cross, and for a
  /// colour, which is the app's own button.
  static HandleMarkShape? _shapeOf(EffectMark mark) => switch (mark) {
    EffectMark.size => HandleMarkShape.square,
    EffectMark.arm => HandleMarkShape.disc,
    EffectMark.ring => HandleMarkShape.diamond,
    EffectMark.lift => HandleMarkShape.pill,
    EffectMark.corner => HandleMarkShape.dotted,
    EffectMark.bar => HandleMarkShape.strip,
    EffectMark.pick => HandleMarkShape.pick,
    EffectMark.point || EffectMark.swatch => null,
  };
}

/// A mark and where it hangs on screen: [off] from its place [at], and which
/// way it gives where another stands there.
typedef _Hung = ({
  EffectHandle handle,
  Offset at,
  Offset off,
  Size size,
  Offset gives,
});

/// How far under a place its strip hangs, and how far beside it a colour.
const double _barDown = 24;
const double _colourBeside = 26;

/// The room a colour's button is given among the marks.
const double _swatchSide = 22;

/// The foot's row: how far under the picture, how far apart, and how far
/// from the view's edges.
const double _footDown = 14;
const double _footGap = 10;
const double _footRoom = 14;
