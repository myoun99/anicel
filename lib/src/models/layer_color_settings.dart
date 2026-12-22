import 'package:flutter/foundation.dart';

import 'layer_color.dart';

/// The colours a row is first shown in, where it was never given any — CLIP
/// STUDIO's レイヤーカラー saved as the default (a-row-shows-in-one-colour;
/// 유저 2026-12-20: 「판단 알아서 클튜기준으로 해줘」). A user preference, not
/// project data: one for every open project, as the onion skin's pegs are.
class LayerColorSettings {
  const LayerColorSettings({this.first = const LayerColor(main: _blue)});

  /// The blue CLIP STUDIO's own default is.
  static const int _blue = 0xFF3E8CEC;

  /// The colours, shown: what a row takes at its first press.
  final LayerColor first;

  Map<String, dynamic> toJson() => first.toJson();

  /// What was saved, or the constructor's default where the file says no
  /// colour.
  factory LayerColorSettings.fromJson(Map<String, dynamic> json) =>
      switch (LayerColor.fromJson(json)) {
        final saved? => LayerColorSettings(first: saved.copyWith(isOn: true)),
        null => const LayerColorSettings(),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerColorSettings && other.first == first;

  @override
  int get hashCode => first.hashCode;

  /// The LIVE app-wide value (the workspace colours' idiom): the button
  /// reads it at its press, and the session restores and persists it.
  static final ValueNotifier<LayerColorSettings> settings =
      ValueNotifier<LayerColorSettings>(const LayerColorSettings());
}
