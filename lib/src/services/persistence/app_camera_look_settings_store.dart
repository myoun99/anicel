import 'versioned_settings_file.dart';

import '../../models/app_camera_look_settings.dart';
import 'app_support_path.dart';

/// Loads and saves how a picture shot through the camera lands — a user
/// setting in app support beside the frame grid's; a missing or corrupt
/// file yields the defaults.
class AppCameraLookSettingsStore {
  AppCameraLookSettingsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() =>
      appSettingsFilePath('camera_look_settings.json');

  static const int version = 1;

  Future<AppCameraLookSettings?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: AppCameraLookSettings.fromJson,
  );

  Future<void> save(AppCameraLookSettings settings) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: settings.toJson(),
  );
}
