import '../core/read_each_once.dart';

/// A drawing's id: its spelling, and at run time nothing around it.
///
/// ↩️It was a `StringId` from the first model (06-02): an object around the
/// string, so every drawing held two objects for its id — 277,125 of each
/// in the 1500-cut file, the wrapper 16 B apiece (card
/// a-drawing-is-three-objects-on-the-dart-heap; 유저 2026-12-03, -Q1 「B+C
/// 한 라운드」). As an extension type the id IS its string while the app
/// runs: the wrapper costs no object, and equality is the string's.
///
/// ⚠️What the wrapper's runtime type also said — `FrameId('a') !=
/// LayerId('a')` — still holds (a `StringId` equals only a `StringId`, a
/// String only a String), but a drawing id now equals a plain String of its
/// spelling. Kept apart by the static types only: a table keyed by `Object`
/// that held both would take them for one key — only the one read's set
/// does ([theOne]), where one spelling is one string anyway (12-03).
extension type const FrameId(String value) implements Object {
  factory FrameId.fromJson(Map<String, dynamic> json) =>
      FrameId(theOne(json['value'] as String));

  Map<String, dynamic> toJson() => {'value': value};
}
