import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_canvas_scrollbar_settings.dart';

/// The canvas wears its scroll bars unless this machine's preference says
/// otherwise, and a store that holds nothing this app can read reads as that
/// same default.
void main() {
  test('shown by default', () {
    expect(const AppCanvasScrollbarSettings().shown, isTrue);
  });

  test('a store with nothing readable in it is the default; one with a '
      'value keeps it', () {
    for (final unsaid in [
      const <String, dynamic>{},
      const {'shown': 'no'},
      const {'shown': 0},
    ]) {
      expect(
        AppCanvasScrollbarSettings.fromJson(unsaid),
        const AppCanvasScrollbarSettings(),
        reason: '$unsaid',
      );
    }
    for (final shown in [true, false]) {
      final settings = AppCanvasScrollbarSettings(shown: shown);
      expect(AppCanvasScrollbarSettings.fromJson(settings.toJson()), settings);
    }
  });
}
