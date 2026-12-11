// A GUIDE KIND ROUND-TRIPS THROUGH ITS JSON NAME, AND AN UNKNOWN NAME IS
// NONE OF THEM.
//
// The mutation campaign (2026-09-03) turned the `==` in GuideKind.fromJson
// into `!=` — every name then decoded to the first kind that was NOT it —
// and nothing noticed. These pins do.
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/drawing_guide.dart';

void main() {
  test('every kind a file names decodes from its own json name', () {
    for (final kind in GuideKind.values) {
      if (kind == GuideKind.unread) {
        continue;
      }
      expect(GuideKind.fromJson(kind.jsonValue), kind, reason: kind.jsonValue);
    }
  });

  test('a name no kind owns is none of them — the unread kind\'s own empty '
      'word among them, for a file never names that one', () {
    // ↩️🗣️It was refused, and the whole file with it, till a guide of a
    // family this build has no word for stayed as a warning (유저 12-10, card
    // files-open-across-versions-from-the-public-release -Q3;
    // a_guide_of_a_family_unread_stays_as_written_test.dart).
    expect(GuideKind.fromJson('ruler'), isNull);
    expect(GuideKind.fromJson(null), isNull);
    expect(GuideKind.fromJson(GuideKind.unread.jsonValue), isNull);
  });
}
