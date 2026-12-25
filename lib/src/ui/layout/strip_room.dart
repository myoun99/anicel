import 'package:flutter/widgets.dart';

import 'device_grid_safe_area.dart';
import 'top_strip_bottom.dart';

/// HOW FAR THE APP'S STRIPS RUN: a side strip down ([Size.height]) and the
/// top one across ([Size.width]) — what decides which strip a pill stands on
/// (`arrangeStrips`), asked by the strips from both sides of the workspace.
///
/// The window's own size, less what its safe area and the top strip take: a
/// keyboard that slides over the window takes nothing from it, so no pill
/// moves as one is typed on.
class StripRoom extends InheritedWidget {
  const StripRoom._({required this.room, required super.child});

  final Size room;

  /// [child] told of the window it stands in. ⚠️Above the editor's safe
  /// area, which hands on no inset of what it kept.
  static Widget ofWindow({required Widget child}) => _WindowStrips(child);

  /// Endless where nothing tells it — a workspace with no window's strips
  /// around it, as a test mounts one.
  static Size of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StripRoom>()?.room ??
      Size.infinite;

  @override
  bool updateShouldNotify(StripRoom oldWidget) => room != oldWidget.room;
}

class _WindowStrips extends StatelessWidget {
  const _WindowStrips(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return StripRoom._(
      room: Size(
        window.width - deviceGridInsetsOf(context).horizontal,
        window.height - topStripBottomOf(context),
      ),
      child: child,
    );
  }
}
