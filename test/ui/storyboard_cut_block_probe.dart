import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/ui/panel_picture_paint.dart' show panelBandHeight;
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_hover.dart'
    show TimelineHoverWash;
import 'package:anicel/src/ui/widgets/hover_wash.dart' show Wash;

/// The cut row's blocks are PAINTED, so tests read them off the painter's
/// probe instead of hunting for a widget key per cut.
///
/// Same idea as the timeline's row probes: the painter is the single source
/// of what the row shows, and a finder that walked widgets would only find
/// the chrome above it.
Finder cutBlocksFinder({String? trackId}) => trackId == null
    ? find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter is StoryboardCutBlocksPainter,
      )
    : find.byKey(ValueKey<String>('storyboard-cut-blocks-$trackId'));

List<StoryboardCutBlocksPainter> cutBlocksPainters(
  WidgetTester tester, {
  String? trackId,
}) => [
  for (final paint in tester.widgetList<CustomPaint>(
    cutBlocksFinder(trackId: trackId),
  ))
    paint.painter! as StoryboardCutBlocksPainter,
];

StoryboardCutBlocksPainter cutBlocksPainter(
  WidgetTester tester, {
  String? trackId,
}) => cutBlocksPainters(tester, trackId: trackId).first;

/// Every block the panel would draw, track by track.
List<StoryboardCutBlockVisual> cutBlocks(
  WidgetTester tester, {
  String? trackId,
}) => [
  for (final painter in cutBlocksPainters(tester, trackId: trackId))
    ...painter.blocks(),
];

/// One cut's block, or null when no row draws it (off-window, or no such
/// cut). Searches every V row unless [trackId] narrows it.
StoryboardCutBlockVisual? cutBlock(
  WidgetTester tester,
  String cutId, {
  String? trackId,
}) {
  for (final painter in cutBlocksPainters(tester, trackId: trackId)) {
    final block = painter.blockForCut(CutId(cutId));
    if (block != null) {
      return block;
    }
  }
  return null;
}

/// The block for [cutId], failing the test when the row does not draw it.
StoryboardCutBlockVisual requireCutBlock(
  WidgetTester tester,
  String cutId, {
  String? trackId,
}) {
  final block = cutBlock(tester, cutId, trackId: trackId);
  expect(block, isNotNull, reason: 'no painted cut block for $cutId');
  return block!;
}

/// [cutId]'s block in SCREEN coordinates — what a gesture needs.
Rect cutBlockScreenRect(WidgetTester tester, String cutId, {String? trackId}) {
  final finder = cutBlocksFinder(trackId: trackId);
  final painters = cutBlocksPainters(tester, trackId: trackId);
  for (var index = 0; index < painters.length; index += 1) {
    final block = painters[index].blockForCut(CutId(cutId));
    if (block != null) {
      return block.rect.shift(tester.getTopLeft(finder.at(index)));
    }
  }
  fail('no painted cut block for $cutId');
}

/// The wash of the V row's cut you stand on, in SCREEN coordinates — the
/// band ground it covers ([StoryboardCutBandWash]) — or null where no V
/// row's cut is stood on. It lies over the row, on the group's standing
/// layer (F-657-Q2).
({Rect rect, StoryboardCutBandWash wash})? standingCutWash(
  WidgetTester tester,
) {
  final washes = find.byKey(const ValueKey<String>('storyboard-standing-wash'));
  for (final (index, element) in washes.evaluate().indexed) {
    if ((element.widget as DecoratedBox).decoration
        case final StoryboardCutBandWash wash) {
      return (rect: tester.getRect(washes.at(index)), wash: wash);
    }
  }
  return null;
}

/// The hover's wash where the pointer stands, in SCREEN coordinates — a
/// V row's cut's over its band ground ([StoryboardCutBandWash]), any other
/// unit's over its box — or null where it shows none.
Wash? hoverWashOnScreen(WidgetTester tester) {
  final hovers = find.byType(TimelineHoverWash);
  for (final (index, element) in hovers.evaluate().indexed) {
    final hover = element.widget as TimelineHoverWash;
    final at = hover.hover.value;
    final wash = at == null ? null : hover.washOf(at);
    if (wash != null) {
      return (
        rect: wash.rect.shift(tester.getTopLeft(hovers.at(index))),
        decoration: wash.decoration,
      );
    }
  }
  return null;
}

/// Whether [wash], laid at [rect] on screen, lies over [cutId]'s block.
bool washLiesOverCut(
  WidgetTester tester,
  Rect rect,
  String cutId, {
  String? trackId,
}) {
  final block = cutBlockScreenRect(tester, cutId, trackId: trackId);
  return (rect.left - block.left).abs() <= 1 &&
      (rect.right - block.right).abs() <= 1 &&
      (rect.top - block.top).abs() <= 0.5 &&
      (rect.bottom - block.bottom).abs() <= 0.5;
}

Offset cutBlockCenter(WidgetTester tester, String cutId, {String? trackId}) =>
    cutBlockScreenRect(tester, cutId, trackId: trackId).center;

/// A point on the cut's TOP BAND — the CUT's own handle.
///
/// The block's middle is the strip, and the strip belongs to the cut's
/// panels, so a drag that means "this cut" (slide it, select the run) has
/// to start on a band. The centre still works for a plain tap, which both
/// gestures pass through to the cells press underneath.
Offset cutBlockBandCenter(
  WidgetTester tester,
  String cutId, {
  String? trackId,
}) {
  final rect = cutBlockScreenRect(tester, cutId, trackId: trackId);
  return Offset(
    rect.center.dx,
    rect.top + panelBandHeight / 2,
  );
}
