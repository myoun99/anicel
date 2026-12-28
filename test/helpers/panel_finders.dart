// PANEL-SCOPED finders (R26 #31).
//
// The default workspace docks the TIMESHEET open on the right, and the
// sheet is not a picture of a canvas — it mounts real
// InteractiveBrushEditCanvasViews (its ink planes) inside a real
// BrushCanvasPanel shell (its paper viewport, panbars and bottom bar).
// So an app-wide `find.byType(InteractiveBrushEditCanvasView)` matches
// twice and blows up with `Bad state: Too many elements`, and a bare
// `find.byKey('canvas-viewport-zoom-label')` finds the sheet's zoom, not
// the drawing canvas's.
//
// The answer is to name the panel, not to hide the sheet: a test that
// means "the drawing canvas" says so. Reach for these whenever a finder
// targets something a panel OWNS rather than something the app has
// exactly one of.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/brush/canvas_visible_rect.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';

/// The drawing canvas panel (the editor's center dock).
Finder mainCanvasPanel() => find.byType(MainCanvasBrushHost);

/// The timesheet panel (the right dock by default).
Finder timesheetPanel() => find.byType(TimesheetTabHost);

/// [matching], restricted to the drawing canvas panel.
Finder inMainCanvas(Finder matching) =>
    find.descendant(of: mainCanvasPanel(), matching: matching);

/// [matching], restricted to the timesheet panel.
Finder inTimesheet(Finder matching) =>
    find.descendant(of: timesheetPanel(), matching: matching);

/// The drawing canvas's interactive view — the one a stroke goes into.
Finder mainCanvasView() =>
    inMainCanvas(find.byType(InteractiveBrushEditCanvasView));

/// The drawing canvas's panel shell (its status strip, panbars and the
/// bottom bar's zoom/rotate controls all live under here).
Finder mainCanvasPanelShell() => inMainCanvas(find.byType(BrushCanvasPanel));

/// A point on the drawing canvas you could actually put a pen on.
///
/// The canvas is the app's FLOOR now: it is laid out full-bleed and the
/// panels lie on top of it, so `getCenter(mainCanvasView())` is the centre
/// of the BOX and is quite likely under the always-open timeline. A gesture
/// aimed there lands on the timeline and the stroke never starts — which is
/// correct behaviour and a broken test.
///
/// So a test that means "draw on the canvas" asks for a point in the WINDOW
/// rather than in the box: the centre of what the artist can see, taken
/// from the same visible rect every framing verb uses.
Offset visibleCanvasPoint(WidgetTester tester, {Offset offset = Offset.zero}) =>
    visibleCanvasRect(tester).center + offset;

/// What the artist can SEE of the drawing canvas, in window coordinates.
///
/// The half of [visibleCanvasPoint] that a test capturing PIXELS needs: the
/// window is mostly chrome, and chrome is dark in this app, so an ink count
/// taken over the whole frame is a count of the panels. Ask inside this
/// rectangle and dark means drawing.
Rect visibleCanvasRect(WidgetTester tester) {
  final shell = tester.getRect(mainCanvasPanelShell());
  return canvasVisibleRect(
    shell.size,
    canvasFloorCover(tester),
  ).shift(shell.topLeft);
}

/// Frames the drawing canvas one artwork pixel to a display pixel, the
/// paper's corner in the box's — for a test that stands on how many of
/// the artwork's pixels a hand crosses or the screen shows. A canvas
/// nobody has framed opens on its whole paper
/// ([BrushCanvasPanel.opensOn]), at a zoom its window and panels decide.
void frameOneToOne(EditorSessionManager session) =>
    session.canvasViewport.value = CanvasViewport();

/// The edges of the drawing canvas the panels lying on it cover.
EdgeInsets canvasFloorCover(WidgetTester tester) =>
    CanvasFloorInsets.maybeOf(tester.element(mainCanvasPanelShell()))?.insets ??
    EdgeInsets.zero;
