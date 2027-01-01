import '../canvas/interactive_brush_edit_canvas_view.dart' show StrokeLander;
import '../canvas/shape_show.dart' show GradientRangeHold, ShapeShow;
import '../canvas/view_hand.dart';

/// What the view of each window of a sheet holds up, by the window's id.
///
/// Counted ([ViewHand]): a view built anew comes up before the one it
/// replaces goes down, and the one going down must not take the new one's
/// away. This count came first (F-420); the main canvas panel's, which took
/// the last word, lost its shapes for a session (F-419).
final class SheetViewHands {
  final Map<String, ViewHand<ShapeShow>> _shapes = {};
  final Map<String, ViewHand<StrokeLander>> _landers = {};
  final Map<String, ViewHand<GradientRangeHold>> _ranges = {};

  /// Its hand for a shape.
  ViewHand<ShapeShow> shapeOf(String id) =>
      _shapes.putIfAbsent(id, ViewHand.new);

  /// Its hand for a save: the stroke in flight there landed as the pen's
  /// lift lands it.
  ViewHand<StrokeLander> landerOf(String id) =>
      _landers.putIfAbsent(id, ViewHand.new);

  /// Its hold of a range for its gradient.
  ViewHand<GradientRangeHold> rangeOf(String id) =>
      _ranges.putIfAbsent(id, ViewHand.new);

  /// The one of them that holds a range.
  GradientRangeHold? get heldRange => [
    for (final hand in _ranges.values)
      if (hand.now case final hold? when hold.holdsARange) hold,
  ].firstOrNull;

  /// Every stroke in flight landed — and what of them is still worked out.
  List<Future<void>> landForASave() => [
    for (final hand in [..._landers.values]) ?hand.now?.call().coming,
  ];

  /// Lets go of what was kept for a window not among the [mounted], once no
  /// view of it holds any up.
  void releaseGone(Set<String> mounted) {
    for (final hands in <Map<String, ViewHand<Object>>>[
      _shapes,
      _landers,
      _ranges,
    ]) {
      hands.removeWhere((id, hand) => hand.now == null && !mounted.contains(id));
    }
  }
}
