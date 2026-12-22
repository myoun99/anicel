import 'package:flutter/foundation.dart';

import '../models/kept_preset.dart';
import '../models/reorder_target.dart';
import 'persistence/settings_file.dart';
import 'persistence/versioned_settings_file.dart';

/// ONE KIND OF PRESETS ON THIS DEVICE ([KeptPreset]) — ONE list for every
/// open project, as the company papers are (`SheetFormLibrary`): a preset
/// kept in one tab is in every tab's menu. Kept in the settings room, so it
/// leaves with every setting as one file and comes back with it (I-142).
///
/// The list is the person's, in the order they put it in.
class KeptPresetLibrary<P extends KeptPreset<P>> extends ChangeNotifier {
  KeptPresetLibrary({
    required this.document,
    required this.filePath,
    required int version,
    required P? Function(Object? json) read,
  }) : _version = version,
       _read = read;

  /// Its document's name in a settings file ([settingsFileOf]): its file's
  /// in the settings room.
  final String document;

  final String filePath;
  final int _version;

  /// One entry of the file read back — null where it is not a whole preset.
  final P? Function(Object? json) _read;

  List<P> _presets = const [];
  bool _disposed = false;

  /// An id for a preset of [kind] made on this device — what every device
  /// its file reaches knows it by: the moment it was made, as a paper's is.
  static String mintId(String kind) =>
      '$kind-${DateTime.now().microsecondsSinceEpoch}';

  /// The presets, in the person's order.
  List<P> get presets => _presets;

  /// Reads the library — at the start, and again when a settings file put
  /// it back in place (`SettingsReader`). A missing or unreadable file is an
  /// empty library, never an error; a preset that is not a whole one is
  /// left out.
  Future<void> load() async {
    final presets =
        await loadVersionedSettings(
          filePath: filePath,
          version: _version,
          fromJson: _presetsIn,
        ) ??
        <P>[];
    if (_disposed) {
      return;
    }
    _presets = presets;
    notifyListeners();
  }

  /// Keeps [preset]: in the place of the preset of its id where there is
  /// one — a file of it brought back in — and at the end where there is
  /// none, as a paper is kept (`SheetFormLibrary.keep`).
  Future<void> keep(P preset) => _write([
    for (final kept in _presets)
      if (kept.id == preset.id) preset else kept,
    if (!_presets.any((kept) => kept.id == preset.id)) preset,
  ]);

  /// The preset of [id] under [name].
  Future<void> rename(String id, String name) => _write([
    for (final preset in _presets)
      if (preset.id == id) preset.renamed(name) else preset,
  ]);

  /// [moved] put back before [anchor] — at the end where [anchor] is null:
  /// the move a palette and a brush group make ([movedBefore]).
  Future<void> move(P moved, P? anchor) =>
      _write(movedBefore(_presets, moved: moved, anchor: anchor));

  /// Takes the preset of [id] off this device.
  Future<void> remove(String id) => _write([
    for (final preset in _presets)
      if (preset.id != id) preset,
  ]);

  /// [preset] alone as a settings file: the library's own document, holding
  /// just it — what a preset leaves this device as, and comes into another's
  /// as (🗣️I-224-Q1 시안 3: 「파일로 내보내기 · 읽어 오기」).
  String settingsFileOf(P preset) => encodeSettingsFile({
    document: versionedSettingsDocument(_version, _documentOf([preset])),
  });

  /// This kind's presets in [file] — null where it holds none this build
  /// reads.
  List<P>? presetsOf(SettingsFile file) =>
      readStoreDocument(file, document, version: _version, read: _presetsIn);

  Map<String, dynamic> _documentOf(List<P> presets) => {
    'presets': [for (final preset in presets) preset.toJson()],
  };

  List<P> _presetsIn(Map<String, dynamic> json) => [
    for (final entry in json['presets'] as List<dynamic>) ?_read(entry),
  ];

  Future<void> _write(List<P> presets) async {
    await saveVersionedSettings(
      filePath: filePath,
      version: _version,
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
