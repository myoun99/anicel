import 'versioned_settings_file.dart';

import '../../models/app_ui_scale.dart';
import 'app_support_path.dart';

/// Loads and saves the UI scale. Editor/app state, not project data — an
/// app-support JSON file beside the accents and the language.
///
/// 🚨**This one is loaded BEFORE `runApp`, unlike its neighbours.** The
/// others restore asynchronously and the app simply repaints when they
/// land; a scale that restores late would lay the whole window out at 100%,
/// paint it, and then jump. "한 프레임 보이는 건 무조건 걸린다" — and this
/// is the most visible frame there is. The cost is one small file read
/// before the first frame, which is itself far more expensive.
class AppUiScaleStore {
  AppUiScaleStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() => appSettingsFilePath('ui_scale.json');

  /// 2 since 100% stands for what 80% was ([AppUiScale.base], 유저
  /// 2026-12-20). A file at 1 holds a stop of before.
  static const int version = 2;

  /// The stored stop, SNAPPED to the ladder, or null when there is nothing
  /// usable on disk.
  ///
  /// ⚠️Snapping here and not at the call site: a file written by a build
  /// with a different ladder is the normal way an off-ladder value arrives,
  /// and a value the settings row cannot show would leave every stop
  /// looking unselected.
  ///
  /// A stop of before is brought forward here and nowhere else
  /// ([AppUiScale.fromBeforeTheBase]), so the device's own file and one a
  /// settings file put in its place (I-142) are read by one rule. The file
  /// keeps what it says till the next pick writes it at [version], and says
  /// the same stop every time it is read before then.
  Future<double?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: (json) {
      final stop = (json['scale'] as num?)?.toDouble();
      if (stop == null || !stop.isFinite || stop <= 0) {
        return null;
      }
      return (json['version'] as int? ?? 0) < version
          ? AppUiScale.fromBeforeTheBase(stop)
          : AppUiScale.snap(stop);
    },
  );

  Future<void> save(double stop) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: {'scale': stop},
  );
}
