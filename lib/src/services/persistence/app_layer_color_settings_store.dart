import '../../models/layer_color_settings.dart';
import 'app_support_path.dart';
import 'versioned_settings_file.dart';

/// Loads and saves the colours a row is first shown in — a user setting in
/// app support beside the pixel verbs'; a missing or corrupt file yields
/// the defaults.
class AppLayerColorSettingsStore {
  AppLayerColorSettingsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() =>
      appSettingsFilePath('layer_color_settings.json');

  static const int version = 1;

  Future<LayerColorSettings?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: LayerColorSettings.fromJson,
  );

  Future<void> save(LayerColorSettings settings) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: settings.toJson(),
  );
}
