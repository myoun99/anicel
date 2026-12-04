import 'ruler_marker.dart' show RulerMarkerColor;

/// One MARKER on a cell of a frame block: a note in a colour (I-186).
///
/// 🗣️유저 2026-12-01: 「블록에 마크를 달 수 있도록」 — 「색 바꿀수있고 메모
/// 적을수있음」, 「마커 색은 룰러 마커랑 법 통일」, and 「블록마커는 범위기능은
/// 없음. 항상 1코마만」. So it is a ruler marker's note without the span: the
/// block holds it by the cell, as it holds its inbetween dots
/// ([TimelineExposure.markers]).
final class BlockMarker {
  const BlockMarker({this.text = '', this.color = RulerMarkerColor.yellow});

  /// What it says — one line, empty where nothing is written.
  final String text;

  final RulerMarkerColor color;

  BlockMarker copyWith({String? text, RulerMarkerColor? color}) =>
      BlockMarker(text: text ?? this.text, color: color ?? this.color);

  /// Written as a ruler marker writes its note: what is the default is left
  /// out.
  Map<String, Object> toJson() => {
    if (text.isNotEmpty) 'text': text,
    if (color != RulerMarkerColor.yellow) 'color': color.name,
  };

  factory BlockMarker.fromJson(Map<String, dynamic> json) => BlockMarker(
    text: '${json['text'] ?? ''}',
    color: RulerMarkerColor.named(json['color']),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BlockMarker && other.text == text && other.color == color;

  @override
  int get hashCode => Object.hash(text, color);

  @override
  String toString() => 'BlockMarker($color, "$text")';
}
