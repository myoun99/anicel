import 'dart:ui' as ui show SemanticsUpdate;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/the_longest.dart';
import '../../core/ui_work_clock.dart';

/// A frame of the UI's thread part by part, in microseconds — [begin]: its
/// animations and the other callbacks a frame begins with
/// (`handleBeginFrame`); [build]: its widgets built; [layout]: laid out,
/// what a layout builder builds inside it; [paint]: painted, its
/// compositing bits with it; [scene]: handed on — the scene composited,
/// the semantics sent, the tree finalized. Together they are the frame's
/// build as `FrameTiming.buildDuration` says it whole. [after]: what ran
/// once the scene had gone — the post-frame callbacks —, in no frame's
/// build.
typedef UiFrameParts = ({
  int begin,
  int build,
  int layout,
  int paint,
  int scene,
  int after,
});

/// What of a frame's paint ([UiFrameParts.paint]) went on the work the
/// clock of the UI's work says apart ([UiWork]), in microseconds: the
/// engine screens' frames drawn, and the steps written into a canvas's
/// picture — some within a screen's frame, some before it.
typedef UiPaintWork = ({int screens, int steps});

/// 🔬The UI frame that took the longest since it was last forgotten, part
/// by part ([UiFrameParts]), with when it began, in microseconds since
/// 1970 — kept of every frame, the debug window shown or not, as Flutter's
/// longest builds are (`FrameStats.longestBuilds`).
///
/// 🔬브러시/렌더링 2026-12-11 (cards the-start-of-every-stroke-stalls-on-
/// the-galaxy-tab · the-galaxy-tab-canvas-went-slow-on-build-1095): on a
/// Galaxy Tab a fresh app's first stroke waited on one frame that held the
/// UI's thread 59 ms, and a zoom's steps on frames of 30–35 — and a census
/// of that first frame built 39 elements. What those frames spent the time
/// on, building, laying out or painting, no line said.
abstract final class UiFrameClock {
  static final TheLongest<
    ({int atMicros, UiFrameParts parts, UiPaintWork painting})
  >
  longest = TheLongest(1);

  static final Stopwatch _clock = Stopwatch()..start();

  /// The frame under way.
  static UiFrameStamps _stamps = UiFrameStamps();

  /// Test seam: the clock the stamps read, in microseconds.
  @visibleForTesting
  static int Function()? debugMicros;

  static int _now() => debugMicros?.call() ?? _clock.elapsedMicroseconds;

  static void _beginning() {
    _stamps = UiFrameStamps()
      ..wallMicros = DateTime.now().microsecondsSinceEpoch
      ..beginFrom = _now();
  }

  static void _handled(void Function() handle) {
    final stamps = _stamps..handleFrom = _now();
    handle();
    stamps.handleTo = _now();
    final parts = stamps.parts;
    longest.tell(
      parts.begin + parts.build + parts.layout + parts.paint + parts.scene,
      () => (
        atMicros: stamps.wallMicros,
        parts: parts,
        painting: stamps.painting,
      ),
    );
  }
}

/// The UI frame that took the longest ([longest] — [UiFrameClock]) as the
/// debug window's row under Flutter's own: its milliseconds, the build
/// Flutter times, then its parts' — whole milliseconds, as the window's
/// longest frames are said —; `—` where no frame was told.
String uiLongestRow(UiLongestFrame? longest) {
  if (longest == null) {
    return ' longest —';
  }
  final parts = longest.what.parts;
  return ' longest ${_ms(longest.micros)}  begin ${_ms(parts.begin)}  '
      'build ${_ms(parts.build)}  layout ${_ms(parts.layout)}  '
      'paint ${_ms(parts.paint)}  scene ${_ms(parts.scene)}  '
      'after ${_ms(parts.after)}';
}

/// What of the longest UI frame's paint went on the work said apart
/// ([UiPaintWork]), as words the window puts after the UI's own row —
/// whole milliseconds, as [uiLongestRow] says the paint; `—` where no
/// frame was told.
///
/// ⚠️Not on [uiLongestRow]: that row at its widest is 79 of the 84
/// letters a column of the Galaxy Tab holds (the window's fit test), and
/// the UI's row above it 39.
String uiLongestPaintWords(UiLongestFrame? longest) {
  if (longest == null) {
    return '  longest\'s paint —';
  }
  final painting = longest.what.painting;
  return '  longest\'s paint  screens ${_ms(painting.screens)} · '
      'step ${_ms(painting.steps)}';
}

/// The longest UI frame as [UiFrameClock.longest] tells it.
typedef UiLongestFrame = ({
  int micros,
  ({int atMicros, UiFrameParts parts, UiPaintWork painting}) what,
});

/// Whole milliseconds, as the window's longest frames are said.
String _ms(int micros) => '${(micros / 1000).round()}';

/// When a frame of the UI's thread did each part ([UiFrameClock]), in
/// microseconds: a part it never came to stands unstamped.
@visibleForTesting
final class UiFrameStamps {
  int wallMicros = 0;
  int beginFrom = 0;
  int beginTo = 0;
  int handleFrom = 0;
  int handleTo = 0;
  int? drawFrom;
  int? drawTo;
  int? laidFrom;
  int? laidTo;
  int? paintTo;

  /// What of each [UiWork] had been spent as the paint began.
  UiPaintWork? workAtPaint;

  /// What of the paint went on the work said apart ([UiPaintWork]).
  UiPaintWork painting = (screens: 0, steps: 0);

  /// The frame's parts: built from its draw's start to its layout's, laid
  /// out to the layout's end, painted from there — its compositing bits,
  /// which come next with nothing between, then its paint — to the
  /// paint's end, and handed on to the draw's end — a draw it was not let
  /// to make, none of them.
  UiFrameParts get parts {
    final begin = beginTo - beginFrom;
    final handled = handleTo - handleFrom;
    final (drawFrom, drawTo) = (this.drawFrom, this.drawTo);
    if (drawFrom == null || drawTo == null) {
      return (
        begin: begin,
        build: 0,
        layout: 0,
        paint: 0,
        scene: 0,
        after: handled,
      );
    }
    final laidFrom = this.laidFrom ?? drawTo;
    final laidTo = this.laidTo ?? laidFrom;
    final paintTo = this.paintTo ?? laidTo;
    return (
      begin: begin,
      build: laidFrom - drawFrom,
      layout: laidTo - laidFrom,
      paint: paintTo - laidTo,
      scene: drawTo - paintTo,
      after: handled - (drawTo - drawFrom),
    );
  }
}

/// Times each frame of the UI's thread part by part ([UiFrameClock]).
///
/// ⚠️LAST AMONG THE BINDING'S MIXINS (`AnicelBinding`): its `drawFrame`
/// stands over every other, so a frame one of them does not draw
/// (`LostScreenFrames`, `LookOnlyFrames`) is timed too — as a frame that
/// built, laid out and painted nothing.
mixin UiFrameTimed on WidgetsBinding {
  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    UiFrameClock._beginning();
    super.handleBeginFrame(rawTimeStamp);
    UiFrameClock._stamps.beginTo = UiFrameClock._now();
  }

  @override
  void handleDrawFrame() =>
      UiFrameClock._handled(() => super.handleDrawFrame());

  @override
  void drawFrame() {
    UiFrameClock._stamps.drawFrom = UiFrameClock._now();
    super.drawFrame();
    UiFrameClock._stamps.drawTo = UiFrameClock._now();
  }

  /// The root of the frame's pipelines, its layout and paint timed: each
  /// view's pipeline is laid out and painted inside the root's.
  @override
  PipelineOwner createRootPipelineOwner() => _TimedRootPipelineOwner();
}

/// The root pipeline owner the binding makes by default (one with no node
/// of its own, its views' owners its children), its layout and paint
/// stamped on the frame under way ([UiFrameStamps]).
final class _TimedRootPipelineOwner extends PipelineOwner {
  _TimedRootPipelineOwner() : super(onSemanticsUpdate: _noNode);

  /// Never called: a root with no node has no semantics of its own.
  static void _noNode(ui.SemanticsUpdate _) {}

  @override
  void flushLayout() {
    UiFrameClock._stamps.laidFrom = UiFrameClock._now();
    super.flushLayout();
    UiFrameClock._stamps
      ..laidTo = UiFrameClock._now()
      ..workAtPaint = _work();
  }

  static UiPaintWork _work() => (
    screens: UiWorkClock.spent(UiWork.screens),
    steps: UiWorkClock.spent(UiWork.steps),
  );

  @override
  void flushPaint() {
    super.flushPaint();
    final stamps = UiFrameClock._stamps..paintTo = UiFrameClock._now();
    if (stamps.workAtPaint case (:final screens, :final steps)?) {
      final now = _work();
      stamps.painting = (
        screens: now.screens - screens,
        steps: now.steps - steps,
      );
    }
  }
}
