import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/bounded_memo.dart';
import '../../core/signed_memo.dart';
import '../../models/app_frame_grid_settings.dart';
import '../../models/frame.dart'
    show InbetweenMark, defaultUnnamedDrawingMark, drawingHeadOf;
import '../timeline/axis_turn.dart'
    show
        centerEndAlong,
        centerStartAlong,
        endAcross,
        endAlong,
        offsetAlong,
        startAcross,
        startAlong;
import '../timeline/head_ring.dart' show headRingCentredIn, paintHeadRing;
import '../timeline/inbetween_mark_painter.dart';
import '../timeline/key_mark_glyph.dart' show keyMarkIsHollow, paintKeyMark;
import '../timeline/layer_label_controls.dart' show layerKindIcon;
import '../timeline/timeline_cell_style.dart';
import '../text/laid_out_glyph.dart';
import '../timeline/timeline_glyph_cache.dart';
import '../timeline/timeline_lane_rows.dart'
    show
        strokeKeysLineClearOf,
        timelineKeysLineStretchesOf,
        timelineLaneKeyMarkerSizeOf;
import '../timeline/timeline_playhead.dart' show timelinePlayheadWashColor;
import 'flip_hud_controller.dart';
import 'flip_hud_model.dart';
import '../repaint_props.dart';
import '../text/word_bake.dart' show RepaintOnWordBakes;
import '../timeline/memo_token.dart';
import '../text/app_face.dart';
import '../text/vertical_writing_text.dart';
import '../text/word_condensation.dart';

/// The flip HUD's metrics. One place, because the two axes are the same
/// window turned ninety degrees.
abstract final class FlipHudMetrics {
  /// The label rail — kind icon plus name, right-aligned so it sits
  /// against the strip and trails off to the left.
  static const double railWidth = 88;

  static const double rowExtent = 40;

  /// A block-axis column: one drawing block, or one uncovered frame.
  static const double blockSlotWidth = 56;

  /// A frame-axis column.
  static const double frameCellWidth = 18;

  /// Five columns readable, with the sixth caught in the end fade.
  static const double visibleSlots = 5.5;
  static const double visibleRows = 5.4;

  /// The paper body's inset inside its column.
  static const double bodyInset = 3;

  /// How far the end fade eats in, as a fraction of the extent.
  static const double edgeFade = 0.14;

  /// The rail's own fade, which runs one way only.
  static const double railFade = 0.34;

  /// Distance from the touch point, across the drag axis. A left/right
  /// flip puts the window ABOVE the hand (wrist and palm own everything
  /// below); an up/down flip puts it beside. On the timeline that is the
  /// frame axis above and the row axis beside; on the sheet, the reverse.
  static const double sidewaysFlipLift = 72;
  static const double upDownFlipSideOffset = 88;

  /// Never closer than this to the panel's edge.
  static const double edgeInset = 16;

  /// The strip's slide between steps, at its LONGEST — a leisurely flip.
  static const Duration slide = Duration(milliseconds: 120);

  /// Below this a leg is a cut in all but name; there is no point asking
  /// the compositor for a two-frame tween.
  static const Duration slideFloor = Duration(milliseconds: 16);

  /// How long this leg of the slide should take.
  ///
  /// An implicit animation restarts at FULL duration whenever its target
  /// moves, so a leg longer than the gap between steps never finishes:
  /// the strip falls behind the hand and stays there, and because the
  /// selection rides the strip the window ends up pointing at the wrong
  /// column while you sweep. Sizing the leg to the interval that preceded
  /// it makes the strip arrive just as the next step lands — smooth when
  /// flipping slowly, and honest when sweeping fast.
  static Duration slideFor(Duration? stepInterval) {
    if (stepInterval == null || stepInterval >= slide) {
      return slide;
    }
    return stepInterval <= slideFloor ? Duration.zero : stepInterval;
  }

  /// Where the current column's CENTRE sits in strip content pixels — the
  /// one number the slide animates.
  static double scrollCentreFor({
    required FlipHudSnapshot snapshot,
    required FlipHudAxis axis,
    required bool frameStep,
  }) {
    // The window outlives the snapshot: a cut can empty out (a close, a
    // gap) while the release hold is still drawing the last picture, and
    // clamping into an empty row list would throw rather than fade.
    if (snapshot.isEmpty) {
      return 0;
    }
    if (axis == FlipHudAxis.row) {
      return (snapshot.rowIndex.clamp(0, snapshot.rows.length - 1) + 0.5) *
          rowExtent;
    }
    final row = snapshot.currentRow;
    if (row == null) {
      return 0;
    }
    final slots = frameStep
        ? flipHudFrameSlots(row, snapshot.frameCount)
        : flipHudBlockSlots(row, snapshot.frameCount);
    if (slots.isEmpty) {
      return 0;
    }
    final width = frameStep ? frameCellWidth : blockSlotWidth;
    return (flipHudSlotIndexAt(slots, snapshot.frameIndex) + 0.5) * width;
  }

  /// The window's box. [standing] is the X-sheet's window: the timeline's
  /// turned a quarter (F-28), so its sides swap.
  static Size sizeFor(FlipHudAxis axis, {bool standing = false}) {
    final laidOut = axis == FlipHudAxis.frame
        ? const Size(railWidth + visibleSlots * blockSlotWidth, rowExtent)
        : const Size(railWidth + blockSlotWidth, visibleRows * rowExtent);
    return standing ? laidOut.flipped : laidOut;
  }

  /// Pins the window beside the hand, clamped inside the panel.
  ///
  /// Where it goes follows the DRAG, not the axis: a strip that runs
  /// [sideways] rides above the hand and one that runs down rides beside it.
  static Offset placementFor({
    required Offset anchor,
    required Size size,
    required bool sideways,
    required Size bounds,
  }) {
    double left;
    double top;
    if (sideways) {
      left = anchor.dx - size.width / 2;
      top = anchor.dy - sidewaysFlipLift - size.height;
    } else {
      // Away from the nearer wall, so the window has room to be read.
      final toTheLeft = anchor.dx > bounds.width / 2;
      left = toTheLeft
          ? anchor.dx - upDownFlipSideOffset - size.width
          : anchor.dx + upDownFlipSideOffset;
      top = anchor.dy - size.height / 2;
    }
    final maxLeft = math.max(edgeInset, bounds.width - size.width - edgeInset);
    final maxTop = math.max(edgeInset, bounds.height - size.height - edgeInset);
    return Offset(left.clamp(edgeInset, maxLeft), top.clamp(edgeInset, maxTop));
  }
}

/// The flip HUD: a timeline window that appears beside the hand while a
/// one-finger flip is live.
///
/// It draws nothing the timeline does not — paper blocks, the timesheet
/// `X` on an empty run's first cell, lane diamonds, the selected-cell
/// border and the active-row wash — and reads its colours from
/// `timeline_cell_style.dart` rather than restating them, so a later
/// change there (frame blocks taking the layer's label colour) arrives
/// here for free.
class FlipHudOverlay extends StatelessWidget {
  const FlipHudOverlay({super.key, required this.controller});

  final FlipHudController controller;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final axis = controller.displayAxis;
          final anchor = controller.anchor;
          if (axis == null || anchor == null) {
            return const SizedBox.shrink();
          }
          // 🚨F-28 (유저 2026-09-17): 「플립ui도 x시트에 맞춰서 회전해서
          // 미세조정은 알아서 맞추도록. x시트랑 동일하면됨」. The window takes
          // its shape from the sheet the flip reads its axis off, asked the
          // way every entrance asks it ([FlipHudController.framesRunAlong]):
          // where a sideways step does not walk frames — the X-sheet — it
          // stands.
          final framesSideways = controller.framesRunAlong(horizontal: true);
          final standing = !framesSideways;
          final size = FlipHudMetrics.sizeFor(axis, standing: standing);
          return LayoutBuilder(
            builder: (context, constraints) {
              final offset = FlipHudMetrics.placementFor(
                anchor: anchor,
                size: size,
                // A strip runs sideways exactly when a sideways step walks
                // the axis it shows.
                sideways: framesSideways == (axis == FlipHudAxis.frame),
                bounds: constraints.biggest,
              );
              return Stack(
                children: [
                  Positioned(
                    key: const ValueKey<String>('flip-hud'),
                    left: offset.dx,
                    top: offset.dy,
                    width: size.width,
                    height: size.height,
                    // Tween rather than AnimatedOpacity: this subtree is
                    // BORN when the axis locks, and AnimatedOpacity would
                    // simply start at its end value — no fade in at all.
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: 0,
                        end: controller.visible ? 1 : 0,
                      ),
                      duration: _motion(
                        context,
                        controller.visible
                            ? const Duration(milliseconds: 90)
                            : FlipHudController.fadeOut,
                      ),
                      builder: (context, opacity, child) =>
                          Opacity(opacity: opacity, child: child),
                      child: _slidingStrip(context, axis, standing),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  static Duration _motion(BuildContext context, Duration duration) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? Duration.zero
      : duration;

  /// The strip slides between steps rather than cutting: what makes the
  /// window read as one continuous film.
  ///
  /// The KEY carries the mode, so switching between block and frame
  /// columns starts a fresh animation at its own target instead of
  /// sliding through a distance measured in the other mode's units.
  Widget _slidingStrip(
    BuildContext context,
    FlipHudAxis axis,
    bool standing,
  ) {
    final snapshot = controller.snapshot;
    final frameStep = controller.frameStep;
    final centre = FlipHudMetrics.scrollCentreFor(
      snapshot: snapshot,
      axis: axis,
      frameStep: frameStep,
    );
    return TweenAnimationBuilder<double>(
      key: ValueKey<String>('flip-hud-${axis.name}-$frameStep-$standing'),
      // begin is read only on this key's first build, where it equals end
      // and nothing moves; later builds animate from wherever it is.
      tween: Tween<double>(begin: centre, end: centre),
      duration: _motion(
        context,
        FlipHudMetrics.slideFor(controller.lastStepInterval),
      ),
      curve: Curves.easeOutCubic,
      builder: (context, scrollCentre, _) =>
          ValueListenableBuilder<AppFrameGridSettings>(
            valueListenable: AppFrameGridSettings.settings,
            builder: (context, grid, _) => CustomPaint(
              painter: FlipHudPainter(
                snapshot: snapshot,
                axis: axis,
                frameStep: frameStep,
                scrollCentre: scrollCentre,
                colorScheme: Theme.of(context).colorScheme,
                standing: standing,
                // The app's face for every word it writes (「앱은 한 글꼴」).
                baseTextStyle: DefaultTextStyle.of(context).style,
                blockFrameLines: grid.blockFrameLines,
                unnamedMark: grid.unnamedMark,
              ),
            ),
          ),
    );
  }
}

class FlipHudPainter extends CustomPainter
    with RepaintOnProps, RepaintOnWordBakes {
  const FlipHudPainter({
    required this.snapshot,
    required this.axis,
    required this.frameStep,
    required this.colorScheme,
    required this.baseTextStyle,
    this.scrollCentre,
    this.standing = false,
    this.blockFrameLines = false,
    this.unnamedMark = defaultUnnamedDrawingMark,
  });

  /// Whether the frame lines cross a block's body — the user's switch
  /// (Preferences ▸ Display, 유저 2026-09-24), which the timeline's blocks
  /// answer too. Off, the strip's grid goes UNDER the bodies, as the
  /// timeline's sheet lies under its paper.
  final bool blockFrameLines;

  /// The mark a drawing with no name wears — the user's pick beside that
  /// switch (F-489), which the timeline's heads wear too.
  final InbetweenMark unnamedMark;

  final FlipHudSnapshot snapshot;
  final FlipHudAxis axis;
  final bool frameStep;
  final ColorScheme colorScheme;

  /// The app's face — a bare `TextStyle` names none and falls to the OS's.
  final TextStyle baseTextStyle;

  /// The X-sheet's window (F-28): the timeline's layout turned a quarter
  /// clockwise, which is exactly what the sheet is — the rail stands on top
  /// as column headers, the frames run down, and the row stack reads right
  /// to left. Every SHAPE is painted in the timeline's own layout under
  /// that one turn; every WORD is set upright again, the way the sheet sets
  /// its own.
  final bool standing;

  /// The animating position of the current column's centre, in strip
  /// content pixels. Null pins it to wherever the snapshot says, which is
  /// what a still frame wants.
  final double? scrollCentre;

  double _scroll(FlipHudSnapshot snapshot) =>
      scrollCentre ??
      FlipHudMetrics.scrollCentreFor(
        snapshot: snapshot,
        axis: axis,
        frameStep: frameStep,
      );

  static const Color _railInk = Color(0xFF9DA2A6);
  static const Color _railInkActive = Color(0xFFE6E9EB);

  /// The rail is not a panel — it is a wash that thickens toward the
  /// strip and is gone by its left edge, so the window can sit over
  /// artwork without reading as a slab dropped on top.
  static const List<Color> _railWash = [
    Color(0x00181A1C),
    Color(0x8C181A1C),
    Color(0xED181A1C),
  ];
  static const List<double> _railWashStops = [0, 0.38, 1];

  @override
  void paintWords(Canvas canvas, Size size) {
    if (snapshot.isEmpty) {
      return;
    }
    if (!standing) {
      _paintLaidOut(canvas, size);
      return;
    }
    // A quarter turn clockwise: the timeline's layout drawn into the
    // swapped box, so its left edge (the rail) lands on top and its top
    // row on the right.
    canvas.save();
    canvas.translate(size.width, 0);
    canvas.rotate(math.pi / 2);
    _paintLaidOut(canvas, size.flipped);
    canvas.restore();
  }

  /// Runs [paint] with the canvas set upright again about [rect]'s centre
  /// on a [standing] window, handing it the box as the READER sees it —
  /// [rect] with its sides swapped. A laid-out window passes [rect] through.
  void _upright(Canvas canvas, Rect rect, void Function(Rect box) paint) {
    if (!standing) {
      paint(rect);
      return;
    }
    canvas.save();
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.rotate(-math.pi / 2);
    paint(
      Rect.fromCenter(
        center: Offset.zero,
        width: rect.height,
        height: rect.width,
      ),
    );
    canvas.restore();
  }

  void _paintLaidOut(Canvas canvas, Size size) {
    final railRect = Rect.fromLTWH(0, 0, FlipHudMetrics.railWidth, size.height);
    final stripRect = Rect.fromLTWH(
      FlipHudMetrics.railWidth,
      0,
      size.width - FlipHudMetrics.railWidth,
      size.height,
    );
    if (axis == FlipHudAxis.frame) {
      _paintFrameAxis(canvas, railRect, stripRect);
    } else {
      _paintRowAxis(canvas, railRect, stripRect);
    }
  }

  // --- the frame axis: one row, its blocks running left to right --------

  void _paintFrameAxis(Canvas canvas, Rect railRect, Rect stripRect) {
    final row = snapshot.currentRow;
    if (row == null) {
      return;
    }
    final slotWidth = frameStep
        ? FlipHudMetrics.frameCellWidth
        : FlipHudMetrics.blockSlotWidth;
    final slots = frameStep
        ? flipHudFrameSlots(row, snapshot.frameCount)
        : flipHudBlockSlots(row, snapshot.frameCount);
    if (slots.isEmpty) {
      return;
    }
    final currentIndex = flipHudSlotIndexAt(slots, snapshot.frameIndex);

    _inFadedLayer(canvas, stripRect, Axis.horizontal, () {
      // The current column sits at the strip's centre; the strip slides.
      final originX = stripRect.center.dx - _scroll(snapshot);
      final first = flipHudFirstPaintedIndex(
        slots,
        ((stripRect.left - originX) / slotWidth).floor() - 1,
      );
      final last = math.min(
        slots.length - 1,
        ((stripRect.right - originX) / slotWidth).ceil(),
      );
      void grid() => _paintGrid(canvas, stripRect, (
        axis: Axis.horizontal,
        origin: originX,
        step: slotWidth,
      ));
      if (!blockFrameLines) {
        grid();
      }
      _paintKeysLine(canvas, row, slots, (
        origin: originX,
        step: slotWidth,
        cross: stripRect.height,
        centre: stripRect.center.dy,
      ));
      for (var index = first; index <= last; index += 1) {
        final slot = slots[index];
        final run = slot.run;
        final isHead = run == null || run.startIndex == slot.startIndex;
        _paintSlot(
          canvas,
          Rect.fromLTWH(
            originX + index * slotWidth,
            stripRect.top,
            slotWidth,
            stripRect.height,
          ),
          row: row,
          slot: slot,
          outsidePlayback: snapshot.outsidePlayback(slot.startIndex),
          // On the frame axis a block's body spans its whole run and only
          // its first cell carries the name — the timeline's own shape.
          spanWidth: frameStep && run != null
              ? run.length * slotWidth
              : slotWidth,
          isRunHead: isHead,
        );
      }
      if (blockFrameLines) {
        grid();
      }
      _paintCurrent(
        canvas,
        Rect.fromLTWH(
          originX + currentIndex * slotWidth,
          stripRect.top,
          slotWidth,
          stripRect.height,
        ),
      );
    });

    _inRailLayer(canvas, railRect, false, () {
      _paintRailRow(canvas, railRect, row, active: true);
    });
  }

  // --- the row axis: the row stack at one frame --------------------------

  void _paintRowAxis(Canvas canvas, Rect railRect, Rect stripRect) {
    final rows = snapshot.rows;
    final rowIndex = snapshot.rowIndex.clamp(0, rows.length - 1);
    const extent = FlipHudMetrics.rowExtent;
    final originY = stripRect.center.dy - _scroll(snapshot);
    final washTop = originY + rowIndex * extent;
    final first = math.max(0, ((stripRect.top - originY) / extent).floor() - 1);
    final last = math.min(
      rows.length - 1,
      ((stripRect.bottom - originY) / extent).ceil(),
    );

    _inFadedLayer(canvas, stripRect, Axis.vertical, () {
      canvas.drawRect(
        Rect.fromLTWH(stripRect.left, washTop, stripRect.width, extent),
        Paint()..color = timelineActiveRowWashColor(colorScheme),
      );
      for (var index = first; index <= last; index += 1) {
        final row = rows[index];
        _paintSlot(
          canvas,
          Rect.fromLTWH(
            stripRect.left,
            originY + index * extent,
            FlipHudMetrics.blockSlotWidth,
            extent,
          ),
          row: row,
          slot: FlipHudSlot(
            startIndex: snapshot.frameIndex,
            frames: 1,
            run: row.runAt(snapshot.frameIndex),
          ),
          spanWidth: FlipHudMetrics.blockSlotWidth,
          isRunHead: true,
        );
      }
      _paintGrid(canvas, stripRect, (
        axis: Axis.vertical,
        origin: originY,
        step: extent,
      ));
      _paintCurrent(
        canvas,
        Rect.fromLTWH(
          stripRect.left,
          washTop,
          FlipHudMetrics.blockSlotWidth,
          extent,
        ),
      );
    });

    _inRailLayer(canvas, railRect, true, () {
      canvas.drawRect(
        Rect.fromLTWH(railRect.left, washTop, railRect.width, extent),
        Paint()..color = timelineActiveRowWashColor(colorScheme),
      );
      for (var index = first; index <= last; index += 1) {
        _paintRailRow(
          canvas,
          Rect.fromLTWH(
            railRect.left,
            originY + index * extent,
            railRect.width,
            extent,
          ),
          rows[index],
          active: index == rowIndex,
        );
      }
    });
  }

  // --- pieces ------------------------------------------------------------

  /// Paints [body] into its own layer, then eats both of its ends along
  /// [axis] away.
  void _inFadedLayer(
    Canvas canvas,
    Rect rect,
    Axis axis,
    VoidCallback body,
  ) {
    canvas.saveLayer(rect, Paint());
    canvas.save();
    canvas.clipRect(rect);
    body();
    canvas.restore();
    _fadeEnds(canvas, rect, axis);
    canvas.restore();
  }

  /// The rail: its wash, its labels, then the leftward fade — plus the
  /// row-axis end fade, which multiplies with it in the same layer.
  void _inRailLayer(
    Canvas canvas,
    Rect rect,
    bool fadeAcross,
    VoidCallback body,
  ) {
    canvas.saveLayer(rect, Paint());
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: _railWash,
          stops: _railWashStops,
        ).createShader(rect),
    );
    body();
    canvas.restore();
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0x00000000), Color(0xFF000000)],
          stops: [0, FlipHudMetrics.railFade],
        ).createShader(rect),
    );
    if (fadeAcross) {
      _fadeEnds(canvas, rect, Axis.vertical);
    }
    canvas.restore();
  }

  /// The app's face alone — the ambient line height would move every name.
  /// One style object a look ([BoundedMemoOn]), as every word a paint sets
  /// is (`styleInked`).
  TextStyle _railNameStyle(FlipHudRow row, Color ink) => _railNames.resolve(
    baseTextStyle,
    (row.isLane, ink),
    () => appFaceOf(baseTextStyle).copyWith(
      fontSize: row.isLane ? 10.5 : 11.5,
      fontWeight: row.isLane ? FontWeight.w400 : FontWeight.w600,
      color: row.isLane ? ink.withValues(alpha: 0.82) : ink,
    ),
  );

  TextPainter _kindIconPainter(FlipHudRow row, Color ink) {
    final icon = layerKindIcon(row.kind);
    return laidOutGlyph(
      String.fromCharCode(icon.codePoint),
      TextStyle(
        fontSize: 13,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: ink,
      ),
    );
  }

  void _paintRailRow(
    Canvas canvas,
    Rect rect,
    FlipHudRow row, {
    required bool active,
  }) {
    final ink = active ? _railInkActive : _railInk;
    if (standing) {
      _upright(canvas, rect, (box) => _paintRailHeader(canvas, box, row, ink));
      return;
    }
    final namePainter = laidOutGlyph(
      row.name,
      _railNameStyle(row, ink),
      maxWidth: rect.width - (row.isLane ? 12 : 26),
    );
    const gap = 5.0;
    const rightPad = 9.0;
    final nameLeft = rect.right - rightPad - namePainter.width;
    namePainter.paint(
      canvas,
      Offset(nameLeft, rect.center.dy - namePainter.height / 2),
    );
    if (!row.showsKindIcon) {
      return;
    }
    _kindIconPainter(
      row,
      ink,
    ).paint(canvas, Offset(nameLeft - gap - 13, rect.center.dy - 6.5));
  }

  /// A rail row stood up as a column HEADER: the name reads down the column
  /// in upright letters, the way the sheet writes its own column names, and
  /// sits against the strip below it — trailing off upward into the fade
  /// the way the laid-out name trails off leftward. The kind icon rides
  /// above the name, where it rode left of it.
  void _paintRailHeader(Canvas canvas, Rect box, FlipHudRow row, Color ink) {
    const gap = 5.0;
    const stripPad = 9.0;
    const iconExtent = 13.0;
    final style = _railNameStyle(row, ink);
    final fontSize = style.fontSize!;
    final iconRoom = row.showsKindIcon ? iconExtent + gap : 0.0;
    final top = box.top + iconRoom;
    final bottom = box.bottom - stripPad;
    final painted = paintVerticalText(
      canvas,
      row.name,
      style: style,
      centerX: box.center.dx,
      top: top,
      mainExtent: bottom - top,
      naturalCellExtent: fontSize * 1.15,
      setWord: paintFittedText,
      cellPadding: fontSize * 0.15,
      maxCellWidth: box.width - 4,
      mainAlignment: 1,
      latinForm: VerticalLatinForm.upright,
      overflow: VerticalTextOverflow.ellipsis,
    );
    if (!row.showsKindIcon) {
      return;
    }
    _kindIconPainter(row, ink).paint(
      canvas,
      Offset(
        box.center.dx - iconExtent / 2,
        bottom - painted - gap - iconExtent,
      ),
    );
  }

  void _paintSlot(
    Canvas canvas,
    Rect rect, {
    required FlipHudRow row,
    required FlipHudSlot slot,
    required double spanWidth,
    required bool isRunHead,
    bool outsidePlayback = false,
  }) {
    final run = slot.run;
    if (run == null) {
      // The timesheet X, on the first cell of an empty stretch, only on
      // rows that hold drawings, and never past the cut's last frame —
      // the cells painter's own three conditions. The runway beyond the
      // cut is bare grid there, so it is bare grid here.
      if (row.holdsDrawings &&
          !outsidePlayback &&
          row.emptyRunStartsAt(slot.startIndex)) {
        _paintGlyph(
          canvas,
          rect,
          'X',
          color: colorScheme.onSurface.withValues(alpha: 0.55),
        );
      }
      return;
    }
    if (run.keyMark case final mark?) {
      // The lane's own drawing of the key ([paintKeyMark]), at the lane's
      // own size in this slot ([_keyMarkSizeIn]).
      paintKeyMark(
        canvas,
        mark,
        center: rect.center,
        box: _keyMarkSizeIn(row, rect.size),
        // In the timeline's layout: a standing window turns all of it.
        standing: false,
        color: timelineDrawingHeldColor,
      );
      return;
    }
    if (!isRunHead) {
      // The head painted the whole body already.
      return;
    }
    final bodyHeight = rect.height - FlipHudMetrics.bodyInset * 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          rect.left,
          rect.top + FlipHudMetrics.bodyInset,
          spanWidth,
          bodyHeight,
        ),
        // The block law over this slot's cell (F-219: 「법 통일」). ↩️A
        // fixed 4px, a corner no timeline block wore.
        timelineBlockCornerRadiusAt(
          cellExtent: rect.width,
          crossExtent: bodyHeight,
        ),
      ),
      Paint()..color = timelineDrawingHeldColor,
    );
    _paintRunHead(canvas, rect, row, run);
  }

  /// A block's head in its slot [rect]: its cel number — in its drawing's
  /// head ring, where it wears one (I-185) — or, with none, the mark, at the
  /// size the number would take ([drawingHeadOf] answers for [row]'s kind).
  void _paintRunHead(
    Canvas canvas,
    Rect rect,
    FlipHudRow row,
    FlipHudRun run,
  ) {
    final head = drawingHeadOf(
      run.label,
      kind: row.kind,
      unnamedMark: unnamedMark,
      headMark: run.headMark,
    );
    final mark = head.mark;
    if (mark != null) {
      paintInbetweenMark(canvas, mark, (
        center: rect.center,
        size: timelineInbetweenMarkSize(_headWordSize, cell: rect.size),
      ), timelineDrawingInkColor);
      return;
    }
    // An image row's unnamed cel writes nothing at all — not an empty word.
    if (head.word.isEmpty) {
      return;
    }
    _paintGlyph(
      canvas,
      rect,
      head.word,
      color: timelineDrawingInkColor,
      bold: true,
      ring: head.ring,
    );
  }

  /// THE LINE BETWEEN A ROW'S KEYS, in the flip window too (I-73-lines-Q1,
  /// 유저 2026-10-09: 「플립 창에도 긋는다」): the panels' own — over each
  /// stretch it runs, from the middle of its first key's slot to the middle
  /// of its last's ([timelineKeysLineStretchesOf]: the row's own, the
  /// camera's moves, else its first key to its last), none beside a key
  /// alone — under the marks, as thick as the panels draw it, in its keys'
  /// colour, and kept out of a hollow mark's box as theirs is
  /// ([strokeKeysLineClearOf]). [strip] is where the slots stand: the first
  /// one's leading edge, how wide each is, how deep the strip is across and
  /// the middle of it.
  void _paintKeysLine(
    Canvas canvas,
    FlipHudRow row,
    List<FlipHudSlot> slots,
    ({double origin, double step, double cross, double centre}) strip,
  ) {
    final spans = timelineKeysLineStretchesOf([
      for (final run in row.runs)
        if (run.isKey) run.startIndex,
    ], said: row.keyLineStretches);
    if (spans.isEmpty) {
      return;
    }
    double centreOf(int frame) =>
        strip.origin + (flipHudSlotIndexAt(slots, frame) + 0.5) * strip.step;
    final box = _keyMarkSizeIn(row, Size(strip.step, strip.cross));
    strokeKeysLineClearOf(
      canvas,
      [
        for (final run in row.runs)
          if (run.keyMark case final mark? when keyMarkIsHollow(mark))
            Rect.fromCenter(
              center: Offset(centreOf(run.startIndex), strip.centre),
              width: box.width,
              height: box.height,
            ),
      ],
      () {
        final paint = Paint()
          ..color = timelineDrawingHeldColor
          ..strokeWidth = timelineJoiningLineWidth;
        for (final span in spans) {
          canvas.drawLine(
            Offset(centreOf(span.first), strip.centre),
            Offset(centreOf(span.last), strip.centre),
            paint,
          );
        }
      },
    );
  }

  /// A key's box in a [slot] of [row]: the panels' own size for its lane
  /// ([timelineLaneKeyMarkerSizeOf]) — the slot a frame's cell, a header's
  /// union filling it, a member's key the step under it (F-367).
  ///
  /// ↩️A fixed 9px box — the one the diamond and the square stood in before
  /// the halves, and a second answer beside the panels'.
  static Size _keyMarkSizeIn(FlipHudRow row, Size slot) =>
      timelineLaneKeyMarkerSizeOf(
        slot.height,
        frameCellExtent: slot.width,
        heads: row.isGroupHeader,
      );

  /// The type a block's head word is set in — its cel number, or the mark's
  /// size when it has none.
  static const double _headWordSize = 14;

  /// [text] centred in [rect] as the reader sees it — upright on a
  /// [standing] window, the way the sheet sets a cel number. 🚨A block word
  /// like every other (B, 유저 2026-09-24): its type at every width, narrowed
  /// into the slot; ↩️it shrank, and was cut to an ellipsis past the slot.
  void _paintGlyph(
    Canvas canvas,
    Rect rect,
    String text, {
    required Color color,
    bool bold = false,
    InbetweenMark? ring,
  }) {
    _upright(canvas, rect, (box) {
      // Two pixels of air either side, as the ellipsis used to keep.
      final room = Rect.fromCenter(
        center: box.center,
        width: math.max(0, box.width - 4),
        height: box.height,
      );
      // The block word's own print — the face, and the box that makes
      // centring read as centred ([timelineBlockWordStyle]) — its letter
      // gaps giving way first, then narrowing (F-234-Q1).
      final set = timelineWordSetOnto(
        text,
        timelineBlockWordStyle(
          _regularOf.resolve(
            baseTextStyle,
            null,
            () => baseTextStyle.copyWith(fontWeight: FontWeight.w400),
          ),
          ink: color,
          fontSize: bold ? _headWordSize : 12,
          bold: bold,
        ),
        room.width,
      );
      if (ring == null) {
        paintWordCentredIn(canvas, set.glyph, room);
      } else {
        final laid = headRingCentredIn(set.glyph.size, room);
        paintHeadRing(canvas, ring, laid.box, color);
        paintFittedText(canvas, set.glyph, laid.word, laid.fit);
      }
    });
  }

  /// ONE overlay owns every plain per-cell line, the way the timeline's
  /// grid does — a border per cell would fight the bodies that span.
  ///
  /// [axis] is the direction the cells run in: [Axis.horizontal] steps
  /// along x and draws vertical rules, [Axis.vertical] the mirror. Both
  /// used to be written out, which is a law stated twice about one grid.
  void _paintGrid(
    Canvas canvas,
    Rect rect,
    ({Axis axis, double origin, double step}) grid,
  ) {
    final paint = Paint()
      ..color = timelineBaseGridInk(colorScheme, frameCellExtent: grid.step)
      ..strokeWidth = 1;
    final axis = grid.axis;
    final from = startAlong(axis, rect);
    final to = endAlong(axis, rect);
    var at =
        grid.origin + (((from - grid.origin) / grid.step).ceil()) * grid.step;
    for (; at <= to; at += grid.step) {
      canvas.drawLine(
        offsetAlong(axis, along: at, across: startAcross(axis, rect)),
        offsetAlong(axis, along: at, across: endAcross(axis, rect)),
        paint,
      );
    }
  }

  /// The timeline's reading of where you are, verbatim: the playhead's
  /// wash over the current slot ([timelinePlayheadWashColor]).
  ///
  /// 🗣️F-212 (유저 2026-09-28): 「현재 블록이나 갭 등 위치를 알리는 실루엣
  /// 라인 … 삭제하고싶음. 현재 재생헤드의 세로 바탕색 오버레이만으로
  /// 충분」. ↩️The timeline's selected-cell reading: a 12% accent tint under
  /// a two-pixel accent edge.
  void _paintCurrent(Canvas canvas, Rect rect) {
    canvas.drawRect(rect, Paint()..color = timelinePlayheadWashColor);
  }

  void _fadeEnds(Canvas canvas, Rect rect, Axis axis) {
    const f = FlipHudMetrics.edgeFade;
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          begin: centerStartAlong(axis),
          end: centerEndAlong(axis),
          colors: const [
            Color(0x00000000),
            Color(0xFF000000),
            Color(0xFF000000),
            Color(0x00000000),
          ],
          stops: const [0, f, 1 - f, 1],
        ).createShader(rect),
    );
  }

  @override
  Object get props => (
    ByIdentity(snapshot),
    axis,
    frameStep,
    scrollCentre,
    colorScheme,
    baseTextStyle,
    standing,
    blockFrameLines,
    unnamedMark,
  );
}

/// The rail's names, one style object a look a base
/// (`_railNameStyle`).
final BoundedMemoOn<(bool, Color), TextStyle> _railNames = BoundedMemoOn(
  "a base's flip rail names",
  16,
);

/// A base at the regular weight the window's block words start from — one
/// object a base.
final SignedMemo<Null, TextStyle> _regularOf = SignedMemo(
  'a base at the regular weight',
);
