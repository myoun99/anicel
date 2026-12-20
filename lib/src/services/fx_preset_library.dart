import 'package:flutter/foundation.dart';

import '../models/fx_preset.dart';
import '../models/layer_effect.dart';
import '../models/reorder_target.dart';
import 'persistence/app_support_path.dart';
import 'persistence/settings_file.dart';
import 'persistence/versioned_settings_file.dart';

/// THE FX PRESETS ON THIS DEVICE (I-224) — ONE for every open project, as
/// the company papers are (`SheetFormLibrary`): a preset kept in one tab is
/// in every tab's Fx list. Kept in the settings room, so it leaves with
/// every setting as one file and comes back with it (I-142).
///
/// What a preset holds is a copy's effects under a name ([FxPreset]); the
/// list is the person's, in the order they put it in.
class FxPresetLibrary extends ChangeNotifier {
  FxPresetLibrary({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;
  List<FxPreset> _presets = const [];
  bool _disposed = false;

  /// Its document's name in a settings file ([fxPresetSettingsFile]): its
  /// file's in the settings room. ⚠️Spelled out again below, as the
  /// palettes' is (`ColorPaletteFileService.fileName`).
  static const String fileName = 'fx_presets.json';

  /// ⚠️Sandboxed under `FLUTTER_TEST`, as every library of the room is: a
  /// widget test reaching it through the production wiring would list, and
  /// write into, the developer's own presets.
  static String defaultFilePath() =>
      testRedirectedAppSettingsPath('fx_presets.json', sandbox: 'fx_presets');

  /// The file's version.
  static const int version = 1;

  /// An id for a preset made on this device — what every device its file
  /// reaches knows it by: the moment it was made, as a paper's is.
  static String mintPresetId() =>
      'fx-preset-${DateTime.now().microsecondsSinceEpoch}';

  /// The presets, in the person's order.
  List<FxPreset> get presets => _presets;

  /// Reads the library — at the start, and again when a settings file put
  /// it back in place (`SettingsReader.fxPresets`). A missing or unreadable
  /// file is an empty library, never an error; a preset that is not a
  /// whole one is left out.
  Future<void> load() async {
    final presets =
        await loadVersionedSettings(
          filePath: filePath,
          version: version,
          fromJson: _presetsIn,
        ) ??
        const <FxPreset>[];
    if (_disposed) {
      return;
    }
    _presets = presets;
    notifyListeners();
  }

  /// [effects] kept as a new preset called [name], at the end.
  Future<FxPreset> save(String name, List<LayerEffect> effects) async {
    final preset = FxPreset(id: mintPresetId(), name: name, effects: effects);
    return keep(preset);
  }

  /// Keeps [preset]: in the place of the preset of its id where there is
  /// one — a file of it brought back in — and at the end where there is
  /// none, as a paper is kept (`SheetFormLibrary.keep`).
  Future<FxPreset> keep(FxPreset preset) async {
    await _write([
      for (final kept in _presets)
        if (kept.id == preset.id) preset else kept,
      if (!_presets.any((kept) => kept.id == preset.id)) preset,
    ]);
    return preset;
  }

  /// The preset of [id] under [name].
  Future<void> rename(String id, String name) => _write([
    for (final preset in _presets)
      if (preset.id == id) preset.renamed(name) else preset,
  ]);

  /// [moved] put back before [anchor] — at the end where [anchor] is null:
  /// the move a palette and a brush group make ([movedBefore]).
  Future<void> move(FxPreset moved, FxPreset? anchor) =>
      _write(movedBefore(_presets, moved: moved, anchor: anchor));

  /// Takes the preset of [id] off this device.
  Future<void> remove(String id) => _write([
    for (final preset in _presets)
      if (preset.id != id) preset,
  ]);

  Future<void> _write(List<FxPreset> presets) async {
    await saveVersionedSettings(
      filePath: filePath,
      version: version,
      json: _documentOf(presets),
    );
    _presets = List.unmodifiable(presets);
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Map<String, dynamic> _documentOf(List<FxPreset> presets) => {
  'presets': [for (final preset in presets) preset.toJson()],
};

List<FxPreset> _presetsIn(Map<String, dynamic> json) => [
  for (final entry in json['presets'] as List<dynamic>)
    ?FxPreset.fromJson(entry),
];

/// [preset] alone as a settings file: the library's own document, holding
/// just it — what a preset leaves this device as, and comes into another's
/// as (🗣️I-224-Q1 시안 3: 「파일로 내보내기 · 읽어 오기」).
String fxPresetSettingsFile(FxPreset preset) => encodeSettingsFile({
  FxPresetLibrary.fileName: versionedSettingsDocument(
    FxPresetLibrary.version,
    _documentOf([preset]),
  ),
});

/// The fx presets [file] holds — null where it holds none this build reads.
List<FxPreset>? fxPresetsInSettingsFile(SettingsFile file) =>
    readStoreDocument(
      file,
      FxPresetLibrary.fileName,
      version: FxPresetLibrary.version,
      read: _presetsIn,
    );
