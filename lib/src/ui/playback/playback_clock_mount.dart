import 'package:flutter/widgets.dart';

import 'canvas_playback_controller.dart';

/// 🚨★★★THE CLOCK'S TICKER LIVES HERE — where the workspace is, whatever
/// lies on its floor: the canvas, the timesheet, the conte paper or a
/// viewer. A run ticks while the app shows the workspace, and a route that
/// covers it still silences the ticker (the framework's own `TickerMode`).
///
/// 🗣️conte-paper-follows-the-active-cut-and-the-playhead Q4 (유저
/// 2026-12-14, 관제 전달): 「시계를 옮겨 어느 바닥에서나 재생이 돈다 ·
/// 버튼은 끄지 않는다」. ↩️It was the run's layer over the canvas
/// (`PlaybackRunLayer`), so with another panel on the floor the canvas was
/// not built and a run stood on its first frame — the play button said
/// 「playing」 and nothing moved (🔬12-13, widget test: canvas on the floor
/// 0 → 23, the timesheet · the conte paper · the viewer 0 → 0).
class PlaybackClockMount extends StatefulWidget {
  const PlaybackClockMount({
    super.key,
    required this.controller,
    required this.child,
  });

  final CanvasPlaybackController controller;
  final Widget child;

  @override
  State<PlaybackClockMount> createState() => _PlaybackClockMountState();
}

// TickerProviderStateMixin (multi), NOT the single variant: the controller
// disposes and recreates its ticker on every pause/resume/seek, and a single
// ticker provider asserts after the first creation (pause → play was dead).
class _PlaybackClockMountState extends State<PlaybackClockMount>
    with TickerProviderStateMixin {
  @override
  void initState() {
    super.initState();
    widget.controller.attachTicker(this);
  }

  @override
  void didUpdateWidget(PlaybackClockMount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.detachTicker(this);
      widget.controller.attachTicker(this);
    }
  }

  @override
  void dispose() {
    widget.controller.detachTicker(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
