import 'package:flutter/widgets.dart' show EdgeInsets, Size;
import 'package:flutter_test/flutter_test.dart';

/// The test's window at [size] logical pixels: what the app is laid out in
/// and what it is told its window is (`MediaQuery.sizeOf`) — which strip a
/// pill stands on is asked of that (`StripRoom`). A device's notch and its
/// home bar take [insets] of it — not given, what the test took of its view
/// stands.
///
/// ⛔Not `setSurfaceSize` where that matters: it lays the app out in the size
/// and leaves the window saying 800×600.
void openTestWindow(
  WidgetTester tester,
  Size size, {
  EdgeInsets? insets,
}) {
  final ratio = tester.view.devicePixelRatio;
  tester.view.physicalSize = size * ratio;
  addTearDown(tester.view.resetPhysicalSize);
  if (insets == null) {
    return;
  }
  final taken = FakeViewPadding(
    left: insets.left * ratio,
    top: insets.top * ratio,
    right: insets.right * ratio,
    bottom: insets.bottom * ratio,
  );
  tester.view
    ..padding = taken
    ..viewPadding = taken;
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
}
