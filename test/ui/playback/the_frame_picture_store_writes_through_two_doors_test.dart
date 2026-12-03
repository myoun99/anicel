import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The frames' picture store writes its pictures through `_hold` and
/// `_drop` alone, and empties them with what those two count: the frames a
/// canvas's own picture stands on (`EngineFramePictureStore._standing`),
/// asked in place of a walk over every picture held
/// (`holdsOneStandingOn`). A write past them would leave it answering for
/// a picture that is gone, or for none where one is there — a behaviour
/// pin catches it only on the door it drives (card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
void main() {
  test("the store's pictures are written through its two doors alone", () {
    final source = File(
      'lib/src/ui/playback/engine_frame_picture_store.dart',
    ).readAsStringSync();
    int count(String pattern) => RegExp(pattern).allMatches(source).length;

    expect(count(r'_entries\[[^\]]+\]\s*=(?!=)'), 1, reason: '_hold alone');
    expect(count(r'_entries\.remove\('), 1, reason: '_drop alone');
    expect(
      count(r'_entries\.clear\(\);\s*_standing\.clear\(\);'),
      count(r'_entries\.clear\('),
      reason: 'emptied with what it counts',
    );
    expect(
      count(r'_entries\.(removeWhere|addAll|addEntries|putIfAbsent|update)'),
      0,
    );
  });
}
