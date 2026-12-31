import '../../models/clip_import_settings.dart';
import 'app_support_path.dart';
import 'versioned_settings_file.dart';

/// Loads and saves how a CLIP STUDIO file comes in — a user setting in app
/// support beside the pixel verbs'; a missing or corrupt file yields the
/// defaults.
class AppClipImportSettingsStore {
  AppClipImportSettingsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() =>
      appSettingsFilePath('clip_import_settings.json');

  static const int version = 1;

  Future<ClipImportSettings?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: ClipImportSettings.fromJson,
  );

  Future<void> save(ClipImportSettings settings) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: settings.toJson(),
  );
}
