import 'package:flutter/widgets.dart';

import '../theme/strip_ground.dart';
import 'device_grid.dart';
import 'device_grid_safe_area.dart';
import 'top_strip_bottom.dart';
import '../widgets/strip_pill.dart';

/// HOW FAR THE APP'S STRIPS RUN: a side strip down ([Size.height]) and the
/// top one across ([Size.width]) — what decides which strip a pill stands on
/// (`arrangeStrips`), asked by the strips from both sides of the workspace.
///
/// The window's own size, less what its safe area and the top strip take: a
/// keyboard that slides over the window takes nothing from it, so no pill
/// moves as one is typed on.
class StripRoom extends InheritedWidget {
  const StripRoom._({
    required this.room,
    required this.edges,
    required this.groundEdges,
    required super.child,
  });

  final Size room;
  final EdgeInsets edges;
  final EdgeInsets groundEdges;

  /// [child] told of the window it stands in. ⚠️Above the editor's safe
  /// area, which hands on no inset of what it kept.
  static Widget ofWindow({required Widget child}) => _WindowStrips(child);

  /// Endless where nothing tells it — a workspace with no window's strips
  /// around it, as a test mounts one.
  static Size of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StripRoom>()?.room ??
      Size.infinite;

  /// What the strips take of the edges of the workspace's own box: with a
  /// ground the two side ones, for that box starts under the top strip and
  /// inside the safe area; with none all three and the safe area too, for it
  /// is the whole window ([StripGround]).
  static EdgeInsets edgesOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StripRoom>()?.edges ??
      EdgeInsets.symmetric(horizontal: _sideOf(context));

  /// Of [edgesOf], what the strips themselves take — each its whole width,
  /// whether pills stand there or not. The rest is the window's own: the
  /// safe area.
  static EdgeInsets stripsOf(BuildContext context) {
    final strip = _sideOf(context);
    return EdgeInsets.fromLTRB(strip, strip, strip, 0);
  }

  /// [edgesOf], as far in as a ground of the strips' own would reach: with
  /// none the pills stand further in than that, for the room round them.
  static EdgeInsets groundEdgesOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StripRoom>()?.groundEdges ??
      EdgeInsets.symmetric(horizontal: _sideOf(context, StripGround.laid));

  static double _sideOf(BuildContext context, [StripGround? ground]) =>
      DeviceGrid.of(
        context,
      ).position(StripPill.stripExtentOn(ground ?? StripGround.worn));

  @override
  bool updateShouldNotify(StripRoom oldWidget) =>
      room != oldWidget.room ||
      edges != oldWidget.edges ||
      groundEdges != oldWidget.groundEdges;
}

class _WindowStrips extends StatelessWidget {
  const _WindowStrips(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final safe = deviceGridInsetsOf(context, bottom: false);
    EdgeInsets edges(StripGround ground) {
      final strip = StripRoom._sideOf(context, ground);
      return EdgeInsets.symmetric(horizontal: strip) +
          StripGround.worn.onCanvas(
            EdgeInsets.fromLTRB(safe.left, safe.top + strip, safe.right, 0),
          );
    }

    return StripRoom._(
      room: Size(
        window.width - safe.horizontal,
        window.height - topStripBottomOf(context),
      ),
      edges: edges(StripGround.worn),
      groundEdges: edges(StripGround.laid),
      child: child,
    );
  }
}
