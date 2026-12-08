import '../cut.dart';
import '../layer.dart';
import '../layer_process.dart';

/// One 担当 row of a cut envelope: a cel's name and how many drawings each
/// stage holds of it.
///
/// 🗣️F-674 (유저 2026-12-09): 「동화란이나 트레스/페인트란, 액션란에 셀
/// 생기면 거기도 숫자 0으로 채워지는데 안채워지도록. 해당 공정의 셀이
/// 존재해야만 채워지도록」 — a stage the cel has no row in is NULL, and
/// prints nothing; a row it has with no drawings yet is 0. ↩️Both were 0.
class CutEnvelopeCelCount {
  const CutEnvelopeCelCount({
    required this.name,
    this.genga,
    this.douga,
    this.shiage,
  });

  /// The cel's letter — the LAYER's name (A, B, ABH…).
  final String name;

  /// 原画: the drawings of the cel's ACTION-block rows. Repeat ghosts
  /// re-expose drawings that exist, so they are not counted.
  final int? genga;

  /// 動画: the drawings of the cel's 動画-labelled rows.
  final int? douga;

  /// 仕上げ: the drawings of the cel's 仕上げ-labelled rows — トレス・
  /// ペイント on the paper form.
  final int? shiage;

  /// What the envelope's left column prints for the row: the name of the
  /// ACTION block's row, none where that block has no row of the name.
  ///
  /// 🗣️F-674: 「같은이름(액션란 왼쪽의 레이어 이름에 맞춰서 같은이름의
  /// 열에 숫자 배치)끼리 묶고, 안되면 해당 칸 내에서 (레이어이름) 장수
  /// 이런식으로 표시. (A) 5 이런식」 — so a stage's count stands in the row
  /// its 原画 names, or carries the name itself ([countText]).
  String? get nameInColumn => genga == null ? null : name;

  /// What a stage's box prints of [count], one of this row's — nothing
  /// for a stage with no row, and the name beside the count where the left
  /// column does not print it ([nameInColumn]): 「(A) 5」.
  String? countText(int? count) => switch (count) {
    null => null,
    final drawings when nameInColumn == null => '($name) $drawings',
    final drawings => '$drawings',
  };

  /// Equal rows print the same (`CutEnvelopeSource`'s `==`).
  @override
  bool operator ==(Object other) =>
      other is CutEnvelopeCelCount &&
      other.name == name &&
      other.genga == genga &&
      other.douga == douga &&
      other.shiage == shiage;

  @override
  int get hashCode => Object.hash(name, genga, douga, shiage);
}

/// The envelope's 担当 rows for [cut], top to bottom: one per cel name, in
/// the order the timesheet's cel rows first name it.
///
/// The rows counted are the timesheet's cel rows ([layerTakesSheetCelColumn]
/// — ONE gate with the sheet and the XDTS export, D24), so attach rows and
/// hidden rows follow the sheet rather than a second rule. Each row's
/// drawings count under its stage ([celStageOf]) — the sheet's ACTION block
/// is 原画, its CELL block 動画 and 仕上げ — so a cel whose 原画 and 動画 are
/// two rows of one name is one envelope row (F-498). A book is counted
/// under none, the one written in a column too (美術 — H103-Q4, 유저
/// 2026-11-30: 「셀로서 숫자를 세는것도 아니고」), and an image row labelled
/// as a cel is a cel here as on the sheet (H103-Q3).
///
/// ↩️Every cel row counted as 原画, and 動画 was an estimate of the same
/// drawings plus one per in-between dot.
List<CutEnvelopeCelCount> cutEnvelopeCelCounts(Cut cut) {
  final byName = <String, Map<LayerProcess, int>>{};
  for (final layer in cut.layers) {
    if (celStageOf(layer) case final stage?
        when layerTakesSheetCelColumn(layer)) {
      final stages = byName.putIfAbsent(layer.name, () => {});
      stages[stage] = (stages[stage] ?? 0) + _drawingsOf(layer);
    }
  }
  return [
    for (final MapEntry(key: name, value: stages) in byName.entries)
      CutEnvelopeCelCount(
        name: name,
        genga: stages[LayerProcess.key],
        douga: stages[LayerProcess.inbetween],
        shiage: stages[LayerProcess.finish],
      ),
  ];
}

/// How many drawings [layer] holds for its cut: its bank's — and, for a row
/// that holds one cel a cut, the picture its lane shows. That row's bank is
/// its link group's and holds the other 겸용 cuts' pictures as well
/// ([LayerKind.holdsSingleCel], F-98), which are not this cut's drawings.
int _drawingsOf(Layer layer) => layer.kind.holdsSingleCel
    ? (rowHoldsABlock(layer) ? 1 : 0)
    : layer.frames.length;

/// The envelope's 計 row: every cel's drawings added up, stage by stage —
/// none for a stage no cel has a row in (F-674).
CutEnvelopeCelCount cutEnvelopeCelTotal(
  List<CutEnvelopeCelCount> rows, {
  String name = '計',
}) {
  int? sum(int? Function(CutEnvelopeCelCount row) stage) {
    int? total;
    for (final row in rows) {
      if (stage(row) case final drawings?) {
        total = (total ?? 0) + drawings;
      }
    }
    return total;
  }

  return CutEnvelopeCelCount(
    name: name,
    genga: sum((row) => row.genga),
    douga: sum((row) => row.douga),
    shiage: sum((row) => row.shiage),
  );
}
