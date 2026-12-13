import 'package:flutter/widgets.dart';

/// Where a canvas panel's content may stand on its STAGE rather than on its
/// page: the window it is seen through ([canvasVisibleRect] — the panel less
/// its pill's band, its lanes, its transport and what lies on the floor over
/// it), less the band the document's name stands in along its foot. In the
/// panel's own coordinates, which are the content's.
///
/// For content that neither pans nor scales with the view — a sound's face
/// (F-71-Q7), which lays its rows out here and reads only the view's zoom,
/// and what stands at the middle ([StandsOnTheStage]). A page is framed
/// into the window by Fit instead, and never asks.
class CanvasStage extends InheritedWidget {
  const CanvasStage({super.key, required this.rect, required super.child});

  final Rect rect;

  /// The stage around [context], or null outside a canvas panel's content.
  static Rect? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CanvasStage>()?.rect;

  @override
  bool updateShouldNotify(CanvasStage oldWidget) => oldWidget.rect != rect;
}

/// Stands [child] on the stage around it ([CanvasStage]), [inset] in from
/// it on every side — or fills its parent as it is, outside one. ONE place
/// for what a canvas panel's content stands at the middle of what is seen
/// and not of the panel: a sound's face, the line a panel with nothing to
/// show says, the mark of a page still to come.
///
/// 🗣️F-515 (유저 2026-10-31): 「배경이면 바닥이나 상단에 도킹된 패널 …
/// 그걸 기준으로 영역 정하도록」 — and the canvas's own wait mark, moved off
/// the panel's middle for the same reason (gpu-canonical-store-Q12).
/// ↩️The viewer's empty line stood at the middle of the whole panel, half
/// behind the timeline lying over the floor
/// (an-empty-viewer-on-the-floor-says-so-behind-the-timeline, 2026-12-12).
///
/// Laid in a box at the content's own origin, as the stage is in its
/// coordinates.
class StandsOnTheStage extends StatelessWidget {
  const StandsOnTheStage({super.key, this.inset = 0, required this.child});

  /// How far in from the stage [child] stands — none outside one.
  final double inset;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final stage = CanvasStage.maybeOf(context);
    if (stage == null) {
      return child;
    }
    return Stack(
      children: [
        Positioned.fromRect(
          rect: stage,
          child: Padding(padding: EdgeInsets.all(inset), child: child),
        ),
      ],
    );
  }
}
