import 'package:flutter/foundation.dart';

/// Where the layers inside a CLIP STUDIO file's cels come in.
enum ClipCelLayersAs {
  /// The top one of every cel in the row of the cels, the others in attach
  /// rows under it.
  attachRows,

  /// Each cel its own, with the folders they stand in there.
  innerLayers,
}

/// How a CLIP STUDIO file comes in — a user preference, one for every open
/// project.
class ClipImportSettings {
  const ClipImportSettings({this.celLayers = ClipCelLayersAs.attachRows});

  /// 🗣️a-clip-comes-in-as-rows-unless-asked (유저 2026-12-31: 「이너레이어
  /// 안쓰는사람은 기존이랑 동작 전혀 다른게 없도록 하고싶어」 → 「a로하자」): as
  /// rows, the way 1.0.1 brought them, until the person says otherwise — and
  /// what they said last is what the next file is offered. ↩️Inside the cels
  /// alone from 2026-12-30.
  final ClipCelLayersAs celLayers;

  Map<String, dynamic> toJson() => {'celLayers': celLayers.name};

  /// What was saved — a word no build of this age knows reads as the
  /// constructor's default, the one place it is written.
  factory ClipImportSettings.fromJson(Map<String, dynamic> json) =>
      switch (ClipCelLayersAs.values.asNameMap()[json['celLayers']]) {
        final said? => ClipImportSettings(celLayers: said),
        null => const ClipImportSettings(),
      };

  @override
  bool operator ==(Object other) =>
      other is ClipImportSettings && other.celLayers == celLayers;

  @override
  int get hashCode => celLayers.hashCode;

  /// The LIVE app-wide value (the pixel verbs' idiom): the window every .clip
  /// is asked of in opens on it, and the session restores and persists it.
  static final ValueNotifier<ClipImportSettings> settings =
      ValueNotifier<ClipImportSettings>(const ClipImportSettings());
}
