import '../core/argb_channels.dart';
import '../core/color_matrix.dart';

/// A row's LAYER COLOUR — the row's whole picture shown in one colour,
/// CLIP STUDIO's レイヤーカラー: what is drawn black shows in [main], what is
/// drawn white in [sub], and what lies between in the mix of the two its
/// lightness says. Its pixels stay as they were drawn.
///
/// 🗣️a-row-shows-in-one-colour (유저 2026-12-19): 「레이어컬러 … 어태치 레이어에
/// 색 트레스」 · 12-20 「판단 알아서 클튜기준으로 해줘」 — so it is CLIP
/// STUDIO's in what it does: whole pictures, folders too, what is exported
/// is what is shown, and the colours stay with the row while it is off.
///
/// ⛔Not the row's colour LABEL (`LayerMark`), which paints the rail and no
/// pixel.
class LayerColor {
  const LayerColor({
    required this.main,
    this.sub = white,
    this.isOn = true,
  });

  /// What the sub colour is until one is picked — white stays white.
  static const int white = 0xFFFFFFFF;

  /// What black shows as, an opaque ARGB.
  final int main;

  /// What white shows as, an opaque ARGB.
  final int sub;

  /// Whether the row shows in it. Off, its picture shows as drawn and the
  /// colours wait for the next press.
  final bool isOn;

  LayerColor copyWith({int? main, int? sub, bool? isOn}) => LayerColor(
    main: main ?? this.main,
    sub: sub ?? this.sub,
    isOn: isOn ?? this.isOn,
  );

  /// This colour under one laid over it — a layer in a folder, each in a
  /// colour of its own — as the one colour the two come to: [outer] shows
  /// what this makes of black and of white, and all between lies between.
  LayerColor shownIn(LayerColor outer) {
    final matrix = layerColorMatrix(main: outer.main, sub: outer.sub);
    int through(int argb) {
      final (:r, :g, :b, a: _) = applyColorMatrixToStraightColor(
        matrix,
        argbRed(argb).toDouble(),
        argbGreen(argb).toDouble(),
        argbBlue(argb).toDouble(),
        255,
      );
      return 0xFF000000 | (r.round() << 16) | (g.round() << 8) | b.round();
    }

    return LayerColor(main: through(main), sub: through(sub));
  }

  // R8's rule: a default is silence.
  Map<String, dynamic> toJson() => {
    'main': main,
    if (sub != white) 'sub': sub,
    if (!isOn) 'on': false,
  };

  /// [json] as [toJson] wrote it — null for a row with none.
  static LayerColor? fromJson(Object? json) => switch (json) {
    {'main': final int main} => LayerColor(
      main: main,
      sub: json['sub'] as int? ?? white,
      isOn: json['on'] as bool? ?? true,
    ),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerColor &&
          other.main == main &&
          other.sub == sub &&
          other.isOn == isOn;

  @override
  int get hashCode => Object.hash(main, sub, isOn);

  @override
  String toString() =>
      'LayerColor(${main.toRadixString(16)}, ${sub.toRadixString(16)}, '
      'isOn: $isOn)';
}
