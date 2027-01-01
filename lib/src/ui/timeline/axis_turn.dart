/// Boxes turned by a frame axis — ONE spelling of "along the strip" and
/// "across it" for every widget the timeline shows on both orientations.
///
/// The x-sheet is the timeline turned on its side (F-26, R10 R6), and every
/// widget that serves both used to spell the turn by hand —
/// `horizontal ? SizedBox(width: e) : SizedBox(height: e)` — a dozen times
/// per file, each a fork the ratchet counts and a place for one side to lag
/// the other. The words are the rail's slot skeleton's own: a slot has an
/// extent ALONG the strip, the strip has one ACROSS.
library;

import 'package:flutter/widgets.dart';

import '../text/vertical_writing_text.dart';
import '../widgets/ellipsis_text.dart';

/// A box of [extent] along [axis]; the other dimension is the child's own.
SizedBox alongBox(Axis axis, double extent, {Widget? child}) =>
    axis == Axis.horizontal
    ? SizedBox(width: extent, child: child)
    : SizedBox(height: extent, child: child);

/// A box of [extent] across [axis]; the other dimension is the child's own.
///
/// ↩️The rail wrapped its icon buttons in one while they were M3
/// IconButtons, which inflate to the 48px tap target. A rail button's box
/// is its slot's now (`railSlotBox`), so the wrap held nothing and went
/// (card frame-panels-build-in-one-frame, 2026-10-25).
SizedBox acrossBox(Axis axis, double extent, {Widget? child}) =>
    axis == Axis.horizontal
    ? SizedBox(height: extent, child: child)
    : SizedBox(width: extent, child: child);

/// A stack child placed [along] the axis and [across] it, with both extents
/// — a band over a run of frames on a run of rows.
Positioned placedAlong(
  Axis axis, {
  required double along,
  required double across,
  required double alongExtent,
  required double acrossExtent,
  required Widget child,
}) => axis == Axis.horizontal
    ? Positioned(
        left: along,
        top: across,
        width: alongExtent,
        height: acrossExtent,
        child: child,
      )
    : Positioned(
        top: along,
        left: across,
        height: alongExtent,
        width: acrossExtent,
        child: child,
      );

/// A stack child spanning the WHOLE main axis at [across] — a row's strip.
/// [fromEnd] measures [across] from the far side instead (a lane laid along
/// a panel's bottom, a caret after a row); with no [acrossExtent] the strip
/// is as thick as its child. [alongStart] holds the strip's near end off the
/// main axis's start: a drop's line on a rail row starts past the row's
/// leading slot, which the section band is painted over (F-423②).
Positioned stripAcross(
  Axis axis, {
  required double across,
  double? acrossExtent,
  double alongStart = 0,
  required Widget child,
  bool fromEnd = false,
  Key? key,
}) {
  final horizontal = axis == Axis.horizontal;
  return Positioned(
    key: key,
    left: horizontal ? alongStart : (fromEnd ? null : across),
    right: horizontal ? 0 : (fromEnd ? across : null),
    top: horizontal ? (fromEnd ? null : across) : alongStart,
    bottom: horizontal ? (fromEnd ? across : null) : 0,
    width: horizontal ? null : acrossExtent,
    height: horizontal ? acrossExtent : null,
    child: child,
  );
}

/// A stack child spanning the WHOLE cross axis at [along] — a grip line at
/// a frame. [fromEnd] measures [along] from the strip's far end instead
/// (a fade-out mark sits that many frames before the clip ends).
Positioned stripAlong(
  Axis axis, {
  required double along,
  required double alongExtent,
  required Widget child,
  bool fromEnd = false,
  Key? key,
}) {
  final horizontal = axis == Axis.horizontal;
  return Positioned(
    key: key,
    top: horizontal ? 0 : (fromEnd ? null : along),
    bottom: horizontal ? 0 : (fromEnd ? along : null),
    left: horizontal ? (fromEnd ? null : along) : 0,
    right: horizontal ? (fromEnd ? along : null) : 0,
    width: horizontal ? alongExtent : null,
    height: horizontal ? null : alongExtent,
    child: child,
  );
}

/// A stack child from [along] to the far end of the main axis, across the
/// whole cross axis — what lies past a frame (the out-of-cut wash). Past
/// the stack's end it is empty.
Positioned pastAlong(
  Axis axis, {
  required double along,
  required Widget child,
}) => axis == Axis.horizontal
    ? Positioned(left: along, top: 0, right: 0, bottom: 0, child: child)
    : Positioned(top: along, left: 0, right: 0, bottom: 0, child: child);

/// Text a person READS, turned by the axis: across the strip it is one line
/// that ellipsises; down a column it STANDS UP — upright letters, the column
/// beginning at its top (user, 2026-08-08: the rail's left-aligned name,
/// transposed). 'Position' will not fit across 28px, and an ellipsis there
/// would have left one glyph and a dot. Three cells spelled this fork by
/// hand — the layer name, the lane group header, the lane member — before it
/// had a name.
///
/// [whole] is what [text] says in short, where it does
/// ([EllipsisText.whole]).
Widget readableText(
  Axis axis,
  String text, {
  String? whole,
  TextStyle? style,
}) =>
    axis == Axis.horizontal
    ? EllipsisText(text, whole: whole, style: style)
    : ClipRect(
        child: VerticalWritingText(
          text: text,
          latinForm: VerticalLatinForm.upright,
          mainAlignment: 0,
          style: style,
        ),
      );

/// A box that states BOTH extents — [along] the axis and [across] it — a
/// spacer, or a band cell.
SizedBox sizedAlong(
  Axis axis, {
  required double along,
  required double across,
  Widget? child,
  Key? key,
}) => axis == Axis.horizontal
    ? SizedBox(key: key, width: along, height: across, child: child)
    : SizedBox(key: key, width: across, height: along, child: child);

/// A painter's box measured ALONG [axis] — the strip's length. The painter
/// twin of [alongBox]: every `paint(canvas, size)` that serves both
/// orientations used to open with `horizontal ? size.width : size.height`.
double extentAlong(Axis axis, Size size) =>
    axis == Axis.horizontal ? size.width : size.height;

/// A painter's box measured ACROSS [axis] — the strip's thickness.
double extentAcross(Axis axis, Size size) =>
    axis == Axis.horizontal ? size.height : size.width;

/// The part of a movement — or of a point — that runs ALONG [axis]: what
/// moves a scroller on that axis, where a press stands on the strip. The
/// offset twin of [extentAlong]: every gesture and painter that serves both
/// orientations used to spell `horizontal ? delta.dx : delta.dy` by hand
/// (card one-axis-part-of-an-offset-is-one-function — thirty lines on
/// 2026-10-17; `one_axis_turn_test` holds them at none).
double partAlong(Axis axis, Offset offset) =>
    axis == Axis.horizontal ? offset.dx : offset.dy;

/// The part of a movement — or of a point — that runs ACROSS [axis]: which
/// row a press stands on, how far a drag has left its strip.
double partAcross(Axis axis, Offset offset) =>
    axis == Axis.horizontal ? offset.dy : offset.dx;

/// A canvas point [along] the axis and [across] it — the painter twin of
/// [placedAlong]. Called per bucket in the waveform loop, so it is a
/// top-level one-expression function and not a per-paint closure.
Offset offsetAlong(
  Axis axis, {
  required double along,
  required double across,
}) => axis == Axis.horizontal ? Offset(along, across) : Offset(across, along);

/// A size [along] the axis and [across] it — the measured twin of
/// [sizedAlong], for a render box's own size and a painter's.
Size sizeAlong(Axis axis, {required double along, required double across}) =>
    axis == Axis.horizontal ? Size(along, across) : Size(across, along);

/// The rect spanning [along] along [axis] and [across] across it — a cell,
/// a block, a band. A span is its two edges, not a start and an extent: a
/// caller holding those adds them, which is the sum `Rect.fromLTWH` makes
/// itself, so the edge lands where it did. (card
/// values-built-by-the-axis-are-one-function — this, the edges below and
/// the other builds were sixty-three lines by hand on 2026-10-17;
/// `one_axis_turn_test` holds them at its ledger's three.)
Rect rectAlong(
  Axis axis, {
  required ({double from, double to}) along,
  required ({double from, double to}) across,
}) => axis == Axis.horizontal
    ? Rect.fromLTRB(along.from, across.from, along.to, across.to)
    : Rect.fromLTRB(across.from, along.from, across.to, along.to);

/// Where [rect] begins along [axis]: its left on a strip that runs across,
/// its top on one that runs down.
double startAlong(Axis axis, Rect rect) =>
    axis == Axis.horizontal ? rect.left : rect.top;

/// Where [rect] ends along [axis].
double endAlong(Axis axis, Rect rect) =>
    axis == Axis.horizontal ? rect.right : rect.bottom;

/// Where [rect] begins across [axis].
double startAcross(Axis axis, Rect rect) =>
    axis == Axis.horizontal ? rect.top : rect.left;

/// Where [rect] ends across [axis].
double endAcross(Axis axis, Rect rect) =>
    axis == Axis.horizontal ? rect.bottom : rect.right;

/// The middle of the edge [axis] runs from — where a strip's run begins, a
/// fade sets off.
Alignment centerStartAlong(Axis axis) =>
    axis == Axis.horizontal ? Alignment.centerLeft : Alignment.topCenter;

/// The middle of the edge [axis] runs to.
Alignment centerEndAlong(Axis axis) =>
    axis == Axis.horizontal ? Alignment.centerRight : Alignment.bottomCenter;
