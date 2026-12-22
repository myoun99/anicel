import 'versioned_settings_file.dart';

import '../../models/sheet_laying_settings.dart';
import 'app_support_path.dart';

/// Loads and saves what a digital timesheet was last laid with — a user
/// setting in app support beside the pixel verbs'; a missing or corrupt
/// file yields the defaults.
class AppSheetLayingSettingsStore {
  AppSheetLayingSettingsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() =>
      appSettingsFilePath('sheet_laying_settings.json');

  static const int version = 1;

  Future<SheetLayingSettings?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: SheetLayingSettings.fromJson,
  );

  Future<void> save(SheetLayingSettings settings) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: settings.toJson(),
  );
}
