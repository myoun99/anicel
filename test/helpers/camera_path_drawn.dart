import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/sheet_marks.dart';

/// What the canvas draws of the camera's path — what its painter holds, not
/// what the overlay would make again: the overlay hands back the path as
/// drawn while what it is drawn from holds (🔬F-657), so a test that asked
/// the widget would see a path the screen never got.
({List<SheetMark> marks, List<Offset> centreTrail}) cameraPathDrawn(
  WidgetTester tester,
) {
  final Object drawn = tester
      .widget<CustomPaint>(
        find.byKey(const ValueKey<String>('camera-path-overlay')),
      )
      .painter!;
  return (
    // ignore: avoid_dynamic_calls
    marks: (drawn as dynamic).marks as List<SheetMark>,
    // ignore: avoid_dynamic_calls
    centreTrail: (drawn as dynamic).centreTrail as List<Offset>,
  );
}
