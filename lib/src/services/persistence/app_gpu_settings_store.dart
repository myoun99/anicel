import '../../models/app_gpu_settings.dart';
import 'app_support_path.dart';
import 'versioned_settings_file.dart';

/// Where [AppGpuSettings] lives between runs — and where the Windows runner
/// reads it before the engine is made (`windows/runner/main.cpp`).
class AppGpuSettingsStore {
  AppGpuSettingsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  /// In the container, OUTSIDE every version's settings room.
  ///
  /// 🗣️files-open-across-versions-from-the-public-release-Q8 (유저 12-10
  /// 「GPU 파일만 판 방 밖에」): the runner reads the choice before Dart
  /// runs, and a raised version's room is empty at its first launch — Dart
  /// copies the room before it only after the runner has read — so that one
  /// launch took no GPU choice. Every version reads this one file instead,
  /// and one that meets a shape stamped later than it knows reads no
  /// choice ([version]). ↩️It was in the room (`appSettingsFilePath`) from
  /// -Q7 till then. Built outside tests alone (HomePage, `_unlessTesting`):
  /// this is the person's own file.
  static String defaultFilePath() => appSupportFilePath('gpu_settings.json');

  /// ⚠️The runner reads this number too — a file stamped later is no
  /// choice there as here (`the_runner_reads_the_gpu_setting_test`).
  static const int version = 1;

  Future<AppGpuSettings?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: AppGpuSettings.fromJson,
  );

  Future<void> save(AppGpuSettings settings) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: settings.toJson(),
  );
}
