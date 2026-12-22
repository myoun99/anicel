import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/widgets/superellipse_clip.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/brush/brush_settings_panel.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/color/color_slot_pair.dart';
import 'package:anicel/src/ui/color/color_status_bar.dart';
import 'package:anicel/src/ui/color/color_wheel_panel.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/dock_edge_splitter.dart';
import 'package:anicel/src/ui/widgets/face_ink_well.dart';

import '../helpers/app_icon_button_probe.dart';
import '../helpers/drawn_shapes.dart';
import '../helpers/panel_finders.dart';
import '../helpers/settings_flyout.dart';
import '../helpers/rail_group_button.dart';
import '../helpers/the_bottom_panel_up.dart';

/// A rail button is a GROUP of panels, and the rail is a column of them.
///
/// The docks were a fixed left one and a fixed right one; now each side has
/// a POOL of group slots, a button per occupied slot, and a column showing
/// whichever groups are open. Three things carry the design: several groups
/// can be open at once and divide the rail's height, the rail has ONE width
/// that all of them share, and a panel dragged onto a button joins that
/// group.
void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(1600, 1000),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
  }

  group('the strips', () {
    testWidgets('BOTH exist — the sub-strip is no longer a 0px dock', (
      tester,
    ) async {
      await pumpApp(tester);

      final left = find.byKey(
        const ValueKey<String>('editor-panel-dock-tool-left'),
      );
      final right = find.byKey(
        const ValueKey<String>('editor-panel-dock-tool-right'),
      );
      expect(left, findsOneWidget);
      expect(right, findsOneWidget);
      expect(tester.getRect(left).width, ToolsPanel.dockWidth);
      expect(tester.getRect(right).width, ToolsPanel.dockWidth);

      // The tool column is on ONE of them; the other carries only its
      // side's group buttons.
      expect(
        find.descendant(of: left, matching: find.byType(ToolsPanel)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: right, matching: find.byType(ToolsPanel)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: right,
          matching: railGroupButton(EditorWorkspace.rightGroupId),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a button exists for each OCCUPIED slot and no others', (
      tester,
    ) async {
      await pumpApp(tester);

      expect(railGroupButton(EditorWorkspace.leftGroupId), findsOneWidget);
      expect(railGroupButton(EditorWorkspace.rightGroupId), findsOneWidget);
      // The tool settings hold the left rail's second slot (유저, R3 #10),
      // so that one is a button too — and it is a button whether or not its
      // group is open.
      expect(
        railGroupButton(toolSettingsGroupId),
        findsOneWidget,
      );
      // The tool sizes hold the third, under the tool settings (유저
      // 2026-12-14, the public build's arrangement).
      expect(
        railGroupButton(EditorWorkspace.railGroupId(right: false, slot: 3)),
        findsOneWidget,
      );
      // The effects and the finishing panels the fourth and the fifth (유저
      // 2026-12-15, the-onion-group-holds-five-panels-Q2 = A).
      for (final slot in [4, 5]) {
        expect(
          railGroupButton(EditorWorkspace.railGroupId(right: false, slot: slot)),
          findsOneWidget,
        );
      }
      // An empty slot is not a button you can press — it appears only as a
      // drop target, and only while something is in flight.
      expect(
        railGroupButton(EditorWorkspace.railGroupId(right: false, slot: 6)),
        findsNothing,
      );
    });

    testWidgets('both strips fill from the TOP — the tool column does not '
        'push its group buttons to the far end', (tester) async {
      await pumpApp(tester);

      final leftStrip = tester.getRect(
        find.byKey(const ValueKey<String>('editor-panel-dock-tool-left')),
      );
      final tools = tester.getRect(
        find.byKey(const ValueKey<String>('tools-panel')),
      );
      final leftButton = tester.getRect(
        railGroupButton(EditorWorkspace.leftGroupId),
      );
      final rightButton = tester.getRect(
        railGroupButton(EditorWorkspace.rightGroupId),
      );

      // The sub-strip has always started at the top; the tool strip's
      // buttons used to sit ~460px lower, because the tool column was
      // handed the strip's whole spare height and the buttons took what
      // was left at the bottom.
      expect(rightButton.top - leftStrip.top, lessThan(16));
      expect(
        leftButton.top - tools.bottom,
        // The rule between the tools and the panel buttons costs 17 of this
        // (유저, R3 #15) — 8 above, the hairline, 8 below — and the button
        // column's own top padding the rest. "Immediately" means one seam,
        // not no gap.
        lessThan(32),
        reason: 'the group buttons follow the tools immediately',
      );
      expect(leftButton.bottom, lessThan(leftStrip.bottom - 100));
    });

    testWidgets('a group button\'s band MOVES the group — and a tool button '
        'wears none', (tester) async {
      // ↩️R2 #5 (유저 정정): R1 gave every strip button an 8px lift zone and
      // nothing was wired to it — it painted, it took the grab cursor, and
      // dragging it moved nothing. 🗣️I-147 (유저 2026-10-30) gave the GROUP
      // buttons the tab's band again, and this time it carries the button
      // with its panels (canvas_base_panels_lie_on_the_floor_from_the_top_
      // strip_test). A band that moves nothing is still the R2 #5 bug.
      await pumpApp(tester);
      final band = find.byKey(
        const ValueKey<String>(
          'rail-group-band-${EditorWorkspace.leftGroupId}',
        ),
      );
      final firstEmptyRight = EditorWorkspace.railGroupId(
        right: true,
        slot: 6,
      );
      final gesture = await tester.startGesture(tester.getCenter(band));
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(railGroupButton(firstEmptyRight)));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(railGroupButton(EditorWorkspace.leftGroupId), findsNothing);
      expect(railGroupButton(firstEmptyRight), findsOneWidget);
      expect(find.byType(BrushPresetPanel), findsOneWidget);

      // The tools are switches, not places.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('tool-brush-button')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget.key is ValueKey<String> &&
                (widget.key! as ValueKey<String>).value.startsWith(
                  'rail-group-band-',
                ),
          ),
        ),
        findsNothing,
      );
    });
  });

  group('the colour group', () {
    Color swatchColor(WidgetTester tester, String key) {
      final container = tester.widget<Container>(
        find.byKey(ValueKey<String>(key)),
      );
      return (container.decoration! as BoxDecoration).color!;
    }

    testWidgets('its BUTTON is the dual swatch — the two colours you paint '
        'with are readable without opening anything', (tester) async {
      await pumpApp(tester);

      expect(
        find.byKey(const ValueKey<String>('tool-color-button')),
        findsOneWidget,
      );
      expect(swatchColor(tester, 'tool-color-foreground-swatch'), isNotNull);
      // …and it is exactly the rail's button cell.
      expect(ColorSlotPair.extent, ToolsPanel.buttonExtent);
    });

    testWidgets('there is NO swap glyph — the back slot already is one', (
      tester,
    ) async {
      // 유저 확정, 두 번: a separate swap button says the same verb the pair
      // already says by being a pair. This guards the glyph from growing
      // back where the swatch now lives.
      await pumpApp(tester);

      expect(
        find.byKey(const ValueKey<String>('tool-color-swap-button')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('tool-color-button')),
          matching: find.wornIcon(Icons.swap_horiz),
        ),
        findsNothing,
      );
    });

    testWidgets('tapping the background slot swaps', (tester) async {
      await pumpApp(tester);

      final before = swatchColor(tester, 'tool-color-foreground-swatch');
      final behind = swatchColor(tester, 'tool-color-background-swatch');
      expect(before, isNot(behind));

      await tester.tap(
        find.byKey(const ValueKey<String>('tool-color-background-swatch')),
      );
      await tester.pumpAndSettle();

      expect(swatchColor(tester, 'tool-color-foreground-swatch'), behind);
      expect(swatchColor(tester, 'tool-color-background-swatch'), before);
    });

    testWidgets('the colour and the palette are two PANELS of the group, not '
        'tabs inside one', (tester) async {
      // A strip inside a strip asked "which panel" and "how am I picking"
      // in the same place twice (유저, R2 #8); how the colour is picked is
      // its ⋮'s (F-684).
      await pumpApp(tester);
      await tester.tap(railGroupButton(EditorWorkspace.rightGroupId));
      await tester.pumpAndSettle();

      for (final id in ['color', 'color-palette']) {
        expect(
          find.byKey(ValueKey<String>('panel-tab-$id')),
          findsOneWidget,
          reason: '$id is a tab of the rail group',
        );
      }
      // The group's strip is the ONLY strip in it: no second row of icons
      // belonging to the thing inside.
      expect(
        find.descendant(
          of: find
              .ancestor(
                of: find.byKey(const ValueKey<String>('panel-tab-color')),
                matching: find.byType(EditorPanelTabs),
              )
              .first,
          matching: find.byType(EditorPanelTabs),
        ),
        findsNothing,
      );
      // Every colour panel carries the same reading underneath.
      expect(find.byType(ColorStatusBar), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('panel-tab-color-palette')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ColorStatusBar), findsOneWidget);
    });
  });

  group('open and closed', () {
    testWidgets('the button closes its group and opens it again', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.byType(TimesheetTabHost), findsOneWidget);
      final sheetGroup = EditorWorkspace.railGroupId(right: true, slot: 2);
      final railWidth = tester
          .getRect(
            find.byKey(const ValueKey<String>('editor-panel-dock-right')),
          )
          .width;
      expect(railWidth, greaterThan(0));

      await tester.tap(railGroupButton(sheetGroup));
      await tester.pumpAndSettle();
      expect(find.byType(TimesheetTabHost), findsNothing);
      // The rail's column is gone, so the drawing gets the width back.
      expect(
        find.byKey(const ValueKey<String>('editor-panel-dock-right')),
        findsNothing,
      );
      // …and the BUTTON is still there. Closing a group is not closing the
      // panels: the grouping survives, which is the whole point of a fixed
      // slot pool.
      expect(railGroupButton(sheetGroup), findsOneWidget);

      await tester.tap(railGroupButton(sheetGroup));
      await tester.pumpAndSettle();
      expect(find.byType(TimesheetTabHost), findsOneWidget);
    });

    testWidgets('a second group FLOATS below the first — it does not resize '
        'it — and they share ONE width', (tester) async {
      await pumpApp(tester);

      final beforeLibrary = tester.getRect(find.byType(BrushPresetPanel));

      // The tool SETTINGS are the left rail's second group now (유저, R3
      // #10) — one button under the library's, closed until pressed.
      await pressToolSettingsButton(tester);
      await tester.pumpAndSettle();

      // Both groups are open and both are on screen.
      expect(find.byType(BrushPresetPanel), findsOneWidget);
      expect(find.byType(BrushSettingsPanel), findsOneWidget);
      final library = tester.getRect(find.byType(BrushPresetPanel));
      final media = tester.getRect(find.byType(BrushSettingsPanel));
      expect(
        media.top,
        greaterThan(library.bottom),
        reason: 'the new group floats below, with pasteboard between them',
      );
      // ★A group KEEPS ITS HEIGHT (유저 확정). The rail used to divide its
      // height between whatever was open, so opening a second panel
      // resized the first — a column's behaviour, not a floating panel's.
      expect(
        library.height,
        closeTo(beforeLibrary.height, 0.5),
        reason: 'opening a neighbour must not resize this panel',
      );
      // 레일당 폭 하나: the two groups are exactly as wide as each other.
      expect(media.width, closeTo(library.width, 0.5));

      // And widening the rail widens BOTH, because there is one splitter
      // and one number behind it.
      await tester.drag(
        find.byKey(const ValueKey<String>('dock-resize-rail-L1')),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();
      final grownLibrary = tester.getRect(find.byType(BrushPresetPanel));
      final grownMedia = tester.getRect(find.byType(BrushSettingsPanel));
      expect(grownLibrary.width, greaterThan(library.width));
      expect(grownMedia.width, closeTo(grownLibrary.width, 0.5));
    });

    testWidgets('the height grip banks nothing: dragging back moves the edge '
        'by exactly what the cursor moved', (tester) async {
      // The same defect this round fixed for the floating region, missed on
      // the grip it added: with no ceiling the stored height climbed past
      // what the rail could ever show, and the drag back spent that surplus
      // before the edge moved at all. Measured before: 60px of return
      // travel moved the edge 9px.
      await pumpApp(tester);
      final grip = find.byKey(
        const ValueKey<String>('dock-resize-rail-L1-height'),
      );

      await tester.drag(grip, const Offset(0, 600));
      await tester.pumpAndSettle();
      final atCeiling = tester.getRect(grip).top;

      await tester.drag(grip, const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(atCeiling - tester.getRect(grip).top, closeTo(60, 0.5));
    });

    testWidgets('the rail scrolls only when the saved heights overflow it', (
      tester,
    ) async {
      // 유저 확정: the heights are FIXED and the rail scrolls when they will
      // not all fit — and not a moment sooner, because a scrolling rail
      // hands vertical drags to the scroll arena before the panel tabs see
      // them (the reason 띠는 스크롤하지 않는다 in the first place).
      //
      // 🚨R6-⑤ (2026-08-12) moved WHERE this is asked. The scroller is always
      // MOUNTED now and only sometimes LIVE — two different trees either side
      // of the overflow boundary used to swap under a live drag and dispose
      // the splitter the hand was holding. So "does it scroll" is read from
      // the scroll POSITION and from the bar, not from whether the widget
      // exists: a `SingleChildScrollView` whose content fits has no extent to
      // move and Flutter drops its drag recognizer by itself.
      await pumpApp(tester);
      Finder railThumb() =>
          find.byKey(const ValueKey<String>('rail-scroll-thumb-left'));
      double railExtent() =>
          railPosition(tester, right: false).maxScrollExtent;

      expect(railExtent(), 0, reason: 'one group fits — nothing to scroll');
      expect(railThumb(), findsNothing, reason: 'and no bar says otherwise');

      // Open the left rail's second group (the tool settings).
      await pressToolSettingsButton(tester);
      await tester.pumpAndSettle();

      // Two 320px panels and a gap need 648; the rail has ~589.
      expect(railScroll(right: false), findsOneWidget);
      expect(
        railExtent(),
        greaterThan(0),
        reason: 'now it overflows, so the same scroller has somewhere to go',
      );
      expect(railThumb(), findsOneWidget);
      // …and both panels are still there to be scrolled to.
      expect(find.byType(BrushPresetPanel), findsOneWidget);
      expect(find.byType(BrushSettingsPanel), findsOneWidget);
      // The bar rides the gap between the strip and the panels (유저, R3
      // #12), not the panels' far edge.
      final thumb = tester.getRect(
        find.byKey(const ValueKey<String>('rail-scroll-thumb-left')),
      );
      final panel = tester.getRect(
        find
            .ancestor(
              of: find.byType(BrushPresetPanel),
              matching: find.byType(SuperellipseClip),
            )
            .first,
      );
      expect(thumb.right, lessThanOrEqualTo(panel.left));
    });

    testWidgets('a rail panel FLOATS on the canvas: a gap from the strip, a '
        'gap above it, and it ends where its own height ends', (tester) async {
      await pumpApp(tester);

      final strip = tester.getRect(
        find.byKey(const ValueKey<String>('editor-panel-dock-tool-left')),
      );
      final rail = tester.getRect(
        find.byKey(const ValueKey<String>('editor-panel-dock-left')),
      );

      // The rail's BOX starts at the strip now — the gap between them is
      // inside it, because that gap is where the rail's own scrollbar rides
      // (유저, R3 #12). What has to float is the PANEL.
      final panel = tester.getRect(
        find
            .ancestor(
              of: find.byType(BrushPresetPanel),
              matching: find.byType(SuperellipseClip),
            )
            .first,
      );
      expect(
        panel.left,
        greaterThan(strip.right),
        reason: 'pasteboard between the strip and the panel beside it',
      );
      expect(rail.top, greaterThan(strip.top));
      // It is a panel, not a column: it stops at its own saved height, well
      // short of the rail's own box. The width grip runs the panel's height
      // one corner short of each end (I-60), so it measures the panel less
      // two corners.
      final group = tester.getRect(
        find.byKey(const ValueKey<String>('dock-resize-rail-L1')),
      );
      expect(
        group.height + 2 * DockEdgeSplitter.endInset,
        closeTo(EditorWorkspace.railGroupHeight, 0.5),
      );
      expect(
        group.bottom,
        lessThan(rail.bottom - 100),
        reason: 'the panel does not swell to fill the rail',
      );
    });

    testWidgets('a panel\'s grips lie ON its own edges, inside its clip — '
        'so the lit edge follows the silhouette', (tester) async {
      // A 5px band cannot carry a 14px corner by itself; being inside the
      // panel's clip is what makes the hover read as the panel's edge
      // lighting up rather than as a bar parked beside it (유저, R2 #11).
      await pumpApp(tester);

      final panel = tester.getRect(
        find
            .ancestor(
              of: find.byType(BrushPresetPanel),
              matching: find.byType(SuperellipseClip),
            )
            .first,
      );
      final width = tester.getRect(
        find.byKey(const ValueKey<String>('dock-resize-rail-L1')),
      );
      final height = tester.getRect(
        find.byKey(const ValueKey<String>('dock-resize-rail-L1-height')),
      );

      // The width grip is the panel's inner edge; the height grip is its
      // bottom edge. Both inside, neither beside.
      expect(width.right, closeTo(panel.right, 0.5));
      expect(width.left, greaterThanOrEqualTo(panel.left));
      expect(height.bottom, closeTo(panel.bottom, 0.5));
      expect(height.top, greaterThanOrEqualTo(panel.top));
    });

    testWidgets('the canvas scrollbar keeps its place along the edge and '
        'steps IN when a rail opens', (tester) async {
      // Both halves matter. The bar used to ride the cover inset, so
      // raising the timeline walked it halfway up the panel (유저: furniture
      // does not move because a drawer opened). Then it sat on the raw
      // panel — and an open side panel covered it outright.
      await pumpApp(tester);

      // The FLOOR's bar. Every canvas panel wears one now (R2 #13), so an
      // app-wide finder matches the timesheet's too.
      Rect panbar() => tester.getRect(
        find.descendant(
          of: inMainCanvas(find.byType(BrushCanvasPanel)),
          matching: find.byKey(
            const ValueKey<String>('canvas-panbar-vertical'),
          ),
        ),
      );
      final rail = tester.getRect(
        find.byKey(const ValueKey<String>('editor-panel-dock-right')),
      );
      final opened = panbar();
      expect(
        opened.right,
        lessThanOrEqualTo(rail.left),
        reason: 'the bar is beside the panel, not under it',
      );

      // Close the rail: the bar takes the width back, and its centre along
      // the edge has not moved.
      await tester.tap(
        railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 2)),
      );
      await tester.pumpAndSettle();
      final closed = panbar();
      expect(closed.right, greaterThan(opened.right));
      expect(closed.center.dy, closeTo(opened.center.dy, 0.5));
    });

    testWidgets('reopening a panel into a CLOSED group opens the group — a '
        'panel is never placed out of sight', (tester) async {
      await pumpApp(tester);

      // The tool SETTINGS are the case: their group is the left rail's
      // second slot, holds only them, and ships CLOSED (유저, R3 #10) — so
      // "reopen a panel whose group is not open" is the default state
      // rather than something the test has to build.
      expect(find.byType(BrushSettingsPanel), findsNothing);

      // The tab has no X any more — 패널 프레임 최소화 took it — so the
      // settings list IS the switch, in both directions.
      Future<void> togglePanel() =>
          tapPanelsDrawerRow(tester, 'panels-menu-item-brush-settings');

      // Hide it, then ask for it back. Its home group is still closed.
      await togglePanel();
      expect(find.byType(BrushSettingsPanel), findsNothing);
      await togglePanel();

      expect(
        find.byType(BrushSettingsPanel),
        findsOneWidget,
        reason: 'reopening put it somewhere the user can see',
      );
    });

    testWidgets('the region narrows SYMMETRICALLY, and the columns run past '
        'it once it has pulled in far enough', (tester) async {
      await pumpApp(tester);

      Rect region() => tester.getRect(
        find.byKey(const ValueKey<String>('floating-bottom-region')),
      );
      Rect leftColumn() => tester.getRect(
        find.byKey(const ValueKey<String>('editor-panel-dock-right')),
      );

      final host = tester.getRect(
        find.byKey(const ValueKey<String>('editor-panel-dock-tool-left')),
      );
      final wide = region();
      // Flush: the columns stop at the region's top edge.
      expect(leftColumn().bottom, closeTo(wide.top, 6));

      // Pull the LEFT grip in. The RIGHT edge follows by the same amount —
      // one number, mirrored — so the region stays centred on the window.
      await tester.drag(
        find.byKey(const ValueKey<String>('bottom-inset-left')),
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();

      final narrow = region();
      expect(narrow.left - wide.left, closeTo(wide.right - narrow.right, 1.0));
      expect(narrow.width, lessThan(wide.width));
      // Centred on the WINDOW, not on the visible canvas: opening a column
      // must not slide the region sideways.
      expect(
        narrow.center.dx,
        closeTo(wide.center.dx, 1.0),
        reason: 'the centre did not move',
      );
      expect(narrow.left, greaterThan(host.right));

      // 300px is past a 260px rail, so the columns now go all the way down.
      expect(
        leftColumn().bottom,
        greaterThan(narrow.top),
        reason: 'the column runs past the region to the window bottom',
      );
    });

    testWidgets('the colour group wears the SWATCH as its button, and opens '
        'sideways', (tester) async {
      await pumpApp(tester);

      // The picker is the top group of the sub-strip (유저 확정), closed
      // until you reach for it — but its colours are readable the whole
      // time, because the button that opens it IS the pair.
      final swatch = find.byKey(const ValueKey<String>('tool-color-button'));
      expect(swatch, findsOneWidget);
      expect(find.byType(ColorWheelPanel), findsNothing);

      final strip = tester.getRect(
        find.byKey(const ValueKey<String>('editor-panel-dock-tool-right')),
      );
      expect(tester.getRect(swatch).center.dx, closeTo(strip.center.dx, 6));

      // Open, the button's face is filled the way a lit glyph button's is
      // (a-live-dock-frame-costs-a-whole-draw-Q12).
      final face = find
          .ancestor(of: swatch, matching: find.byType(FaceInkWell))
          .first;
      final open = Theme.of(tester.element(swatch)).colorScheme;
      expect(
        face,
        isNot(paintsShape(color: open.surfaceContainerHigh)),
        reason: 'shut',
      );

      await tester.tap(swatch);
      await tester.pumpAndSettle();

      expect(
        face,
        paintsShape(color: open.surfaceContainerHigh),
        reason: 'open',
      );
      final panel = find.byType(ColorWheelPanel);
      expect(panel, findsOneWidget);
      // SIDEWAYS: beside the strip, not hanging off it downward the way the
      // strip popup did.
      expect(tester.getRect(panel).right, lessThanOrEqualTo(strip.left + 0.5));
      expect(
        find.byKey(const ValueKey<String>('panel-tab-color')),
        findsOneWidget,
      );
    });

    testWidgets('a group is ONE section however many panels it holds', (
      tester,
    ) async {
      await pumpApp(tester);

      // A group is a rail BUTTON's set of panels, switched by one icon
      // strip. It cannot be a stack: the drop that split a dock into
      // sections is gone, and reopening a panel joins the strip instead of
      // minting a second one.
      expect(find.byType(BrushPresetPanel), findsOneWidget);
      expect(find.byType(BrushSettingsPanel), findsNothing);
    });
  });

  // 🚨A GROUP OPENED IS A GROUP ON SCREEN (card
  // the-media-button-lights-but-no-media-panel-shows, 2026-11-15, a Surface
  // at 2880×1814 · 150%: 「버튼만 켜진 색이 되고 소재 목록 패널은 어디에도 안
  // 뜬다」). A group keeps its height and the rail scrolls, so the media
  // pool — third on its rail — opened below the window, its button lit.
  //
  // ⛔Only a group the window shows NONE of: one it shows a part of opens
  // where it always did.
  //
  // ⚠️What the rail does once it is asked — in the frame the content grows
  // in, once for each asking — is `ScrollStoodInLayout`'s, pinned beside it
  // (test/ui/layout). Here: who asks, and for where.
  group('a group opened is brought into its rail\'s window', () {
    // The Surface's window, in logical pixels.
    const surface = Size(1920, 1209);
    final sheets = EditorWorkspace.railGroupId(right: true, slot: 2);
    final media = EditorWorkspace.railGroupId(right: true, slot: 3);
    final onion = EditorWorkspace.railGroupId(right: true, slot: 4);

    /// The surface with its bottom panel pulled up: a rail's window that the
    /// first two groups fill.
    Future<void> pumpTheSurface(WidgetTester tester) async {
      await pumpApp(tester, size: surface);
      await pullTheBottomPanelUp(tester);
    }

    Rect bodyOf(WidgetTester tester, String railId) => tester.getRect(
      find.byKey(ValueKey<String>('rail-group-body-$railId')),
    );

    void expectInTheWindow(WidgetTester tester, String railId) {
      final window = tester.getRect(railScroll(right: true));
      final body = bodyOf(tester, railId);
      expect(
        body.top,
        greaterThanOrEqualTo(window.top - 0.5),
        reason: '$railId begins above the rail\'s window: $body in $window',
      );
      expect(
        body.bottom,
        lessThanOrEqualTo(window.bottom + 0.5),
        reason: '$railId runs below the rail\'s window: $body in $window',
      );
    }

    // ONE frame: the frame the group opens in is the frame it is seen in.
    Future<void> press(WidgetTester tester, String railId) async {
      await tester.tap(railGroupButton(railId));
      await tester.pump();
    }

    testWidgets('its button never lights over nothing: the third group of a '
        'rail whose first two fill the window', (tester) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      // The colours and the sheets already run past the window's end.
      expect(
        bodyOf(tester, sheets).bottom,
        greaterThan(tester.getRect(railScroll(right: true)).bottom),
      );

      await press(tester, media);

      expect(find.byType(MediaPoolPanel), findsOneWidget);
      expectInTheWindow(tester, media);
      await tester.pumpAndSettle();
      expectInTheWindow(tester, media);
    });

    testWidgets('by the least scroll — its far edge comes to the window\'s, '
        'and no further', (tester) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      await press(tester, onion);
      // Back at the top, with room left to scroll past the media pool once
      // it opens between the sheets and the onion.
      railPosition(tester, right: true).jumpTo(0);
      await tester.pumpAndSettle();

      await press(tester, media);

      expectInTheWindow(tester, media);
      expect(
        bodyOf(tester, media).bottom,
        closeTo(tester.getRect(railScroll(right: true)).bottom, 0.5),
        reason: 'it came in from below, so it stands at the window\'s end',
      );
      expect(
        railPosition(tester, right: true).pixels,
        lessThan(railPosition(tester, right: true).maxScrollExtent - 1),
        reason: 'the rail could have gone further, and did not',
      );
    });

    testWidgets('a group the window shows a part of stays where it opens — '
        'the settings under the library, as they always opened', (
      tester,
    ) async {
      await pumpApp(tester);
      final leftRail = railScroll(right: false);

      await pressToolSettingsButton(tester);
      await tester.pumpAndSettle();

      final window = tester.getRect(leftRail);
      final settings = bodyOf(tester, toolSettingsGroupId);
      expect(settings.top, lessThan(window.bottom), reason: 'premise: shown');
      expect(
        settings.bottom,
        greaterThan(window.bottom),
        reason: 'premise: and cut by the window\'s end',
      );
      expect(
        railPosition(tester, right: false).pixels,
        0,
        reason: 'the rail is where the hand left it',
      );
    });

    testWidgets('it is the group asked for that comes, not another the '
        'window does not show', (tester) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      await press(tester, media);
      await press(tester, onion);
      // Four groups, and the rail scrolled past the sheets: the colours
      // and the sheets above the window.
      final position = railPosition(tester, right: true);
      position.jumpTo(
        position.pixels +
            bodyOf(tester, sheets).bottom -
            tester.getRect(railScroll(right: true)).top +
            10,
      );
      await tester.pumpAndSettle();
      expect(
        bodyOf(tester, sheets).bottom,
        lessThan(tester.getRect(railScroll(right: true)).top),
        reason: 'premise',
      );

      // The stopwatch rides with the sheets: hidden and asked for again, it
      // lands in the group above the window. ↩️It rode with the onion till
      // it took the sheets' button (the-onion-group-holds-five-panels-Q3,
      // 유저 2026-12-15); the tool sizes did, till they took the left
      // strip's third button (유저 2026-12-14).
      await tapPanelsDrawerRow(tester, 'panels-menu-item-stopwatch');
      await tapPanelsDrawerRow(tester, 'panels-menu-item-stopwatch');

      expectInTheWindow(tester, sheets);
    });

    testWidgets('a group already in view leaves the rail where it was', (
      tester,
    ) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      await press(tester, media);
      // The sheets, between the colours and the media pool: all of them in
      // the window, at neither of its edges.
      railPosition(tester, right: true).jumpTo(200);
      await tester.pumpAndSettle();
      expectInTheWindow(tester, sheets);
      expect(
        bodyOf(tester, sheets).top,
        greaterThan(tester.getRect(railScroll(right: true)).top + 1),
      );

      // The cut envelope is one of the sheets' three panels: hidden and
      // asked for again, it lands in a group that is in view.
      await tapPanelsDrawerRow(tester, 'panels-menu-item-envelope');
      await tapPanelsDrawerRow(tester, 'panels-menu-item-envelope');

      expect(railPosition(tester, right: true).pixels, 200);
    });

    testWidgets('an asking the window answers by showing its group is spent: '
        'the rail is not brought back to it once scrolled away from', (
      tester,
    ) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      await press(tester, media);
      railPosition(tester, right: true).jumpTo(0);
      await tester.pumpAndSettle();
      expectInTheWindow(tester, EditorWorkspace.rightGroupId);

      // Asked for where the window shows all of it: there is nothing to
      // answer.
      await tapPanelsDrawerRow(tester, 'panels-menu-item-color-palette');
      await tapPanelsDrawerRow(tester, 'panels-menu-item-color-palette');
      expect(railPosition(tester, right: true).pixels, 0);

      // Scrolled away from by hand — the colours out of the window by its
      // top — and the workspace built again, as a window drawn a pixel
      // shorter builds it.
      final position = railPosition(tester, right: true);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      final left = position.pixels;
      expect(
        bodyOf(tester, EditorWorkspace.rightGroupId).bottom,
        lessThan(tester.getRect(railScroll(right: true)).top),
        reason: '⛔premise: the window shows none of the colours',
      );
      await tester.binding.setSurfaceSize(
        Size(surface.width, surface.height - 1),
      );
      await tester.pump();

      expect(position.pixels, left);
    });

    testWidgets('a panel put back into a CLOSED group below the window is '
        'on screen', (tester) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      expect(find.byType(MediaPoolPanel), findsNothing);

      // Hidden, then asked for again: its home group — third on the rail —
      // is still closed.
      await tapPanelsDrawerRow(tester, 'panels-menu-item-media');
      await tapPanelsDrawerRow(tester, 'panels-menu-item-media');

      expect(find.byType(MediaPoolPanel), findsOneWidget);
      expectInTheWindow(tester, media);
    });

    testWidgets('a panel put back into an OPEN group scrolled out of the '
        'window is on screen', (tester) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      await press(tester, media);
      // The rail went down to the media pool, and the colours left the
      // window by its top.
      expect(
        bodyOf(tester, EditorWorkspace.rightGroupId).top,
        lessThan(tester.getRect(railScroll(right: true)).top),
      );

      // The palette is one of the colour group's two panels: hidden, the
      // group stays open on the colour; asked for again, it lands in a
      // group that is open and out of sight.
      await tapPanelsDrawerRow(tester, 'panels-menu-item-color-palette');
      await tapPanelsDrawerRow(tester, 'panels-menu-item-color-palette');

      expectInTheWindow(tester, EditorWorkspace.rightGroupId);
    });

    testWidgets('a rail still moving stops for it', (tester) async {
      await pumpTheSurface(tester);
      await press(tester, EditorWorkspace.rightGroupId);
      await tester.pumpAndSettle();
      // On its way back to the top from as far down as two groups let it go.
      final position = railPosition(tester, right: true);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      unawaited(
        position.animateTo(
          0,
          duration: const Duration(milliseconds: 400),
          curve: Curves.linear,
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      await press(tester, media);
      await tester.pumpAndSettle();

      expectInTheWindow(tester, media);
    });
  });
}
