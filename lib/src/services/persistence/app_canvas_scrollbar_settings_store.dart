import 'versioned_settings_file.dart';

import '../../models/app_canvas_scrollbar_settings.dart';
import 'app_support_path.dart';

/// Loads and saves whether the canvas wears its scroll bars — a user setting
/// in app support beside the camera's look; a missing or corrupt file yields
/// the defaults.
class AppCanvasScrollbarSettingsStore {
  AppCanvasScrollbarSettingsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() =>
      appSettingsFilePath('canvas_scrollbar_settings.json');

  static const int version = 1;

  Future<AppCanvasScrollbarSettings?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: AppCanvasScrollbarSettings.fromJson,
  );

  Future<void> save(AppCanvasScrollbarSettings settings) =>
      saveVersionedSettings(
        filePath: filePath,
        version: version,
        json: settings.toJson(),
      );
}
