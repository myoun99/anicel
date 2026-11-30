import 'versioned_settings_file.dart';

import '../../models/app_input_settings.dart';
import 'app_support_path.dart';

/// Loads and saves the pointer-input policy (UI-R22 #6). Editor/app
/// state — an app-support JSON file beside the language/accent settings;
/// missing/corrupt files yield the defaults.
class AppInputSettingsStore {
  AppInputSettingsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() =>
      appSettingsFilePath('input_settings.json');

  /// 2: the wheel click's default went from PAN to none (I-15).
  /// 3: and back to PAN (I-183).
  static const int version = 3;

  Future<AppInputSettings?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: _fromStored,
  );

  /// The wheel click's default when a file of [stored] version was written,
  /// or null for a file that keeps whatever is mapped.
  static CanvasPointerAction? _wheelDefaultWrittenAt(int stored) =>
      switch (stored) {
        < 2 => CanvasPointerAction.pan,
        2 => CanvasPointerAction.none,
        _ => null,
      };

  /// 🗣️I-15 (유저 2026-09-11): 「휠클릭은 왜 남아있는거지? 잔재 삭제해주고」,
  /// then I-183 (유저 2026-11-30): 「기본값 없음인데 손바닥으로 두자」.
  /// A file writes every mapping out, so a wheel mapping that is the default
  /// its version was written under is that default sitting in the file
  /// rather than a choice anyone made — it goes with the default. Any other
  /// mapping stays, and a file of this version keeps whatever is mapped.
  static AppInputSettings _fromStored(Map<String, dynamic> json) {
    final settings = AppInputSettings.fromJson(json);
    final writtenDefault = _wheelDefaultWrittenAt(
      json['version'] as int? ?? 0,
    );
    if (writtenDefault == null ||
        settings.canvasWheelClick.action != writtenDefault) {
      return settings;
    }
    return settings.copyWith(
      canvasWheelClick: AppInputSettings.defaultCanvasWheelClick,
    );
  }

  Future<void> save(AppInputSettings settings) =>
      saveVersionedSettings(
        filePath: filePath,
        version: version,
        json: settings.toJson(),
      );
}
