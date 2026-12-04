import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/app_camera_look_settings.dart';

/// 🗣️F-652-Q1 (유저 2026-12-05): 「기본값은 프로방식」 — what the camera
/// shoots lands smooth unless this machine's preference says otherwise, and
/// a store that holds nothing this app can read reads as that same default.
void main() {
  test('smooth by default', () {
    expect(const AppCameraLookSettings().landing, PictureLanding.smooth);
  });

  test('a store with nothing readable in it is the default; one with a '
      'value keeps it', () {
    for (final unsaid in [
      const <String, dynamic>{},
      const {'landing': 'sharp'},
      const {'landing': 3},
    ]) {
      expect(
        AppCameraLookSettings.fromJson(unsaid),
        const AppCameraLookSettings(),
        reason: '$unsaid',
      );
    }
    for (final landing in PictureLanding.values) {
      final settings = AppCameraLookSettings(landing: landing);
      expect(AppCameraLookSettings.fromJson(settings.toJson()), settings);
    }
  });
}
