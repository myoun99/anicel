import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The canvas pill's settings list — where a control that did not fit on
/// the pill went (유저 확정 2026-08-13).
///
/// 🚨WHICH controls are in there depends on WHERE the panel is and how wide
/// it is, so a test that reaches for one has to know which pill it is
/// holding. A panel in a rail or a dock folds 1:1, rotate, flip, the
/// surface colours and the host's own verbs at every width, and that is the
/// bar most tests here are looking at. The FLOOR's two panels start with
/// all of it laid out and fold only what will not fit — so on a wide floor
/// the gear does not exist at all and this helper will not find it.
///
/// Pass [of] whenever more than one canvas panel is mounted — the default
/// workspace docks the timesheet open, and the sheet is a real
/// [BrushCanvasPanel] with a gear of its own (see `panel_finders.dart`).
Future<void> openViewSettings(WidgetTester tester, {Finder? of}) async {
  const key = ValueKey<String>('canvas-viewport-settings');
  final gear = of == null
      ? find.byKey(key)
      : find.descendant(of: of, matching: find.byKey(key));
  await tester.ensureVisible(gear);
  await tester.pumpAndSettle();
  await tester.tap(gear);
  await tester.pumpAndSettle();
}

/// Opens the settings list and presses one of its controls.
///
/// ⚠️A knob (rotate, flip, a swatch) leaves the list OPEN — it is a
/// [PanelFlyoutRow] and rows take no tap of their own. A command (1:1)
/// closes it. So a test pressing two knobs in a row should
/// [openViewSettings] once and tap directly rather than call this twice.
Future<void> tapInViewSettings(
  WidgetTester tester,
  String keyValue, {
  Finder? of,
}) async {
  await openViewSettings(tester, of: of);
  final control = find.byKey(ValueKey<String>(keyValue));
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  await tester.tap(control);
  await tester.pumpAndSettle();
}

/// How much of a canvas panel's top edge the pill's band takes from what
/// the panel frames — the pill with its margin above it and the same below
/// (the pill is cover to every frame the panel makes). Read off the pill as
/// it lies, so no test writes the pill's size down.
///
/// ⚠️For a panel nothing lies on: a floor cover moves the pill down by its
/// own top, which this would read as margin. Pass [of] whenever more than
/// one canvas panel is mounted.
double pillBandOf(WidgetTester tester, {Finder? of}) {
  Finder inPanel(String key) {
    final finder = find.byKey(ValueKey<String>(key));
    return of == null ? finder : find.descendant(of: of, matching: finder);
  }

  final shell = tester.getRect(inPanel('canvas-editor-panel-shell').first);
  final pill = tester.getRect(inPanel('canvas-view-pill').first);
  final margin = pill.top - shell.top;
  return margin + pill.height + margin;
}

/// How much of a canvas panel's left edge the left pill's band takes from
/// what the panel frames — the pill with its margin either side (F-346:
/// it is cover as the pill is). Read off the left pill as it lies, as
/// [pillBandOf] reads the pill.
///
/// ⚠️For a left pill on the box's own edge: one that stepped past a rail
/// beside it would read the rail as margin.
double leftPillBandOf(WidgetTester tester, {Finder? of}) {
  Finder inPanel(String key) {
    final finder = find.byKey(ValueKey<String>(key));
    return of == null ? finder : find.descendant(of: of, matching: finder);
  }

  final shell = tester.getRect(inPanel('canvas-editor-panel-shell').first);
  final pill = tester.getRect(inPanel('canvas-edge-brush').first);
  final margin = pill.left - shell.left;
  return margin + pill.width + margin;
}

/// How much of a DOCKED canvas panel's bottom edge the band under its lanes
/// takes from what the panel frames — a book's page turner, a movie's
/// player (F-383) — read off the band as it lies, as [pillBandOf] reads the
/// pill; 0 under a panel with no band.
///
/// ⚠️For a docked panel: on the floor the band is a capsule standing clear
/// of the edge, and what it covers is not its size. Pass [of] whenever more
/// than one canvas panel is mounted.
double bandCoverOf(WidgetTester tester, {Finder? of}) {
  final finder = find.byKey(const ValueKey<String>('canvas-transport'));
  final band = of == null ? finder : find.descendant(of: of, matching: finder);
  return tester.any(band) ? tester.getSize(band.first).height : 0;
}
