import '../models/motion_preset.dart';
import 'kept_preset_library.dart';
import 'persistence/app_support_path.dart';

/// THE WAYS OF MOVING KEPT ON THIS DEVICE ([MotionPreset]), as every kind of
/// preset is ([KeptPresetLibrary]).
class MotionPresetLibrary extends KeptPresetLibrary<MotionPreset> {
  MotionPresetLibrary({String? filePath})
    : super(
        form: const KeptPresetForm(
          fileName,
          version: version,
          read: MotionPreset.fromJson,
        ),
        filePath: filePath ?? defaultFilePath(),
      );

  /// ⚠️Spelled out again below, as the fx presets' is.
  static const String fileName = 'motion_presets.json';

  /// ⚠️Sandboxed under `FLUTTER_TEST`, as the fx presets' is.
  static String defaultFilePath() => testRedirectedAppSettingsPath(
    'motion_presets.json',
    sandbox: 'motion_presets',
  );

  /// The file's version.
  static const int version = 1;

  /// [text] kept as a new preset called [name], at the end.
  Future<MotionPreset> save(String name, String text) async {
    final preset = MotionPreset(
      id: KeptPresetLibrary.mintId('motion-preset'),
      name: name,
      text: text,
    );
    await keep(preset);
    return preset;
  }
}
