import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../canvas/canvas_under_the_hand.dart';
import '../input/control_press_claim.dart';
import '../present_pacing.dart' show tellWithTheFilm;
import 'canvas_playback_controller.dart';
import 'playback_prerender_scheduler.dart';

/// What a RUN puts over whatever draws it on the canvas — the one press
/// that stops it, and the bar that says how much of what the run wants is
/// made. [child] rides over the picture with them (the ADR streamer).
///
/// One of these is mounted, in one place, for as long as a run is active —
/// whatever draws the picture: the canvas or the track stack
/// (playback-plays-the-screen-material).
///
/// ↩️The clock's ticker lived here (and before, in the composite view), so
/// a run stood still while the canvas was not on the floor: it lives where
/// the workspace is now ([PlaybackClockMount]).
class PlaybackRunLayer extends StatefulWidget {
  const PlaybackRunLayer({
    super.key,
    required this.controller,
    required this.prerenderProgress,
    this.child,
  });

  final CanvasPlaybackController controller;
  final ValueListenable<PrerenderProgress> prerenderProgress;

  /// What rides over the picture with the layer — the ADR streamer.
  final Widget? child;

  @override
  State<PlaybackRunLayer> createState() => _PlaybackRunLayerState();
}

class _PlaybackRunLayerState extends State<PlaybackRunLayer> {
  @override
  void dispose() {
    CanvasUnderTheHand.report(this, aimed: false);
    super.dispose();
  }

  /// 🗣️F-658-Q2 (유저 2026-12-08, 「Alt 는 손이 있는 곳의 것」): a playing
  /// canvas is a canvas. This layer covers it whole, so the canvas's own
  /// census under it (its tool entrance) hears no hover while a run plays —
  /// the hand on it is told the app from here, and I-15's held eyedropper
  /// is the tool playing or not. The press still only stops (T28-c).
  /// ⚠️A mouse or a stylus alone: Flutter tracks no other device's hover.
  /// ⛔Opaque, as the press is: a region that is not lets the hit test go on
  /// to the canvas under it, and its tool entrance hears the press too.
  Widget _toldTheHand(Widget child) => MouseRegion(
    onEnter: (_) => CanvasUnderTheHand.report(this, aimed: true),
    onExit: (_) => CanvasUnderTheHand.report(this, aimed: false),
    child: child,
  );

  /// The whole layer as one press that stops playback.
  ///
  /// 🚨A CLAIMED PRESS, not a tap recogniser (H24, 2026-09-15). The canvas
  /// surface this sits on takes the arena on the first movement, and a tap
  /// recogniser loses its tap to whatever wins it — so a finger that wobbled
  /// would no longer have stopped playback. The claim fires on the release,
  /// and not for a press the canvas turned into a gesture: D13's 「a press
  /// that navigates nothing」, kept exactly.
  @override
  Widget build(BuildContext context) => _toldTheHand(
    ControlPressClaim(
      onPressed: widget.controller.stop,
      child: GestureDetector(
        key: const ValueKey<String>('canvas-playback-view'),
        behavior: HitTestBehavior.opaque,
        onTap: silentPress(widget.controller.stop),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ?widget.child,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _MadeAheadBar(widget.prerenderProgress),
            ),
          ],
        ),
      ),
    ),
  );
}

/// How much of what the run wants ahead of its playhead is made: a bar
/// whose seat is always there (유저 답 F-296-Q5: 「자리를 늘 두는 막대로
/// 바꾼다」). While a run waits for its picture it is the one thing on the
/// canvas that moves; while its clock goes, it moves with the film
/// ([tellWithTheFilm]). ↩️It was a strip that came with the English words
/// 「caching N/M」 while pictures were being made and went when they were
/// — 없다가 생기는 UI, and what it said the ruler's green bar said too.
class _MadeAheadBar extends StatefulWidget {
  const _MadeAheadBar(this.progress);

  final ValueListenable<PrerenderProgress> progress;

  @override
  State<_MadeAheadBar> createState() => _MadeAheadBarState();
}

class _MadeAheadBarState extends State<_MadeAheadBar> {
  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_moved);
  }

  @override
  void didUpdateWidget(_MadeAheadBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.progress, widget.progress)) {
      oldWidget.progress.removeListener(_moved);
      widget.progress.addListener(_moved);
    }
  }

  @override
  void dispose() {
    widget.progress.removeListener(_moved);
    super.dispose();
  }

  void _moved() => tellWithTheFilm(_show);

  void _show() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress.value;
    return LinearProgressIndicator(
      key: const ValueKey<String>('canvas-playback-progress'),
      // Nothing asked for is nothing left to make.
      value: progress.total == 0
          ? 1.0
          : (progress.cached / progress.total).clamp(0.0, 1.0),
      minHeight: 2,
    );
  }
}
