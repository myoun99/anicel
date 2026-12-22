/// SOMETHING A PERSON NAMED AND KEEPS ON THIS DEVICE, to put on a row at
/// once: a bundle of effects (`FxPreset`), the colours a row shows in
/// (`LayerColorPreset`).
///
/// 🗣️I-224-Q1 (유저 2026-12-16): 「메뉴엔 적용만, 관리는 창 하나」 — for
/// every kind: `KeptPresetLibrary` keeps its list, and `KeptPresetWindow`
/// is the one place that list is changed in.
abstract interface class KeptPreset<P extends KeptPreset<P>> {
  /// What the library knows it by — kept through a rename, and what a file
  /// of it brought back in comes in in the place of.
  String get id;

  /// What the menu that puts it on and the window say.
  String get name;

  P renamed(String name);

  Map<String, Object?> toJson();
}
