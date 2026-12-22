import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bottom panel — the timeline, the storyboard — pulled up by its edge
/// as tall as a hand takes it, for a test that points at more rows than it
/// opens with (the-bottom-panel-jumps-on-its-first-pull-Q1, 유저 2026-12-20:
/// it opens at a third of the window).
Future<void> pullTheBottomPanelUp(WidgetTester tester) async {
  final edge = find.byKey(const ValueKey<String>('dock-resize-bottom'));
  // Past the window's top: the panel's own ceiling is what stops it.
  await tester.drag(edge, Offset(0, -tester.getCenter(edge).dy));
  await tester.pumpAndSettle();
}
