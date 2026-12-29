import 'dart:math' as math;

import 'package:collection/collection.dart' show IterableExtension;

import '../../models/cut.dart';
import '../../models/export_overrides.dart';
import '../../models/export_spec.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../canvas/flip_hud_controller.dart' show FlipHudController;
import '../canvas/flip_hud_model.dart';
import '../timeline/layer_timeline_display_adapter.dart';
import '../widgets/boolean_dot.dart';
import 'export_cel_group_plan.dart';
import 'export_cels_board.dart';
import 'export_cels_selection.dart';
import 'export_settings_modules.dart' show exportCelKindLabel;

/// THE CUT THE CELS LIST SHOWS, read under the tab's rules: its FILE rows
/// — a row a series of files ([rows]) — and, for the row stood on, the
/// STACK its files hold ([stackOf]).
///
/// 🗣️export-four-tabs (유저 2026-10-09, the consult): the list says 「무슨
/// 파일이 나가나」 and the attach column 「그 파일에 무엇이 담기나」 — 「결국
/// 나가는건 파일 하나니까 파일기준 행이니까 접기 펼치기 없이 한 행만
/// 보이면되」. ↩️It listed the cut's layers: folders with a switch over
/// their rows, attach rows under their base behind a twirl.
class ExportCelsListing {
  const ExportCelsListing(this.cut, this.spec);

  final Cut cut;
  final CelsExportSpec spec;

  /// The list's rows: the cut's file rows ([layerRows]), and under them the
  /// documents the plan lists for it ([documentRows]).
  List<ExportCelsBoardRow> rows(ExportCelGroupPlan plan) => [
    ...layerRows(
      plan.sheets.where((sheet) => sheet.cut.id == cut.id),
      leftOut: plan.leftOutOf(cut.id),
      unnamed: plan.unnamedOf(cut.id),
    ),
    ...documentRows(
      plan.documents.where((sheet) => sheet.listedIn.id == cut.id),
    ),
  ];

  /// One row a kind of document in [sheets], in the order the kinds are
  /// declared — the timesheet, then the cut envelope ([exportRowState]: a
  /// 겸용 group's cuts each keep a timesheet, and may disagree).
  List<ExportCelsDocumentRow> documentRows(
    Iterable<ExportDocumentSheet> sheets,
  ) => [
    for (final kind in ExportCelKind.values)
      if (sheets.where((sheet) => sheet.kind == kind).toList()
          case final files when files.isNotEmpty)
        ExportCelsDocumentRow(
          kind: kind,
          name: exportCelKindLabel(kind),
          state: exportRowState(files),
          sheets: files,
        ),
  ];

  /// The cut's FILE rows, top to bottom as the timeline draws the stack: a
  /// row a stack ([exportCelsHeadsAStack]), its files the drawings the plan
  /// files on its bundle's axis ([sheets]) — or, while the files hold no
  /// picture of the stack, the ones it would write ([leftOut]), the row
  /// switched off — but for a base that wears no label the colour label
  /// leaves out ([_listsLeftOut]).
  ///
  /// 🗣️(유저 2026-10-09): 「블록 없어도 그냥 행 보이게하는게 좋을거같단
  /// 생각들었어 … 그냥 말없이 출력행에서 안보이면 별로라. 보이더라도
  /// 다른거처럼 이름 흐리게 이런거 동일하게」. ↩️The consult first left a row
  /// with no file to write out of the list (「안보이게 해도 된다고생각」), and
  /// took it back within the hour. ↩️Such a row had no block till it was
  /// switched on once (F-751).
  ///
  /// [unnamed] is how many drawings of each stack are no file for want of a
  /// name ([ExportCelGroupPlan.unnamedOf]).
  List<ExportCelsLayerRow> layerRows(
    Iterable<ExportCelSheet> sheets, {
    required Iterable<ExportCelSheet> leftOut,
    required Map<LayerId, int> unnamed,
  }) {
    final layers = cut.layers;
    Map<LayerId, List<ExportCelSheet>> byBase(Iterable<ExportCelSheet> sheets) =>
        sheets.groupListsBy((sheet) => exportCelsStackOf(sheet.row, layers));
    final held = byBase(sheets);
    final wouldBe = byBase(leftOut);
    return [
      for (final layer in horizontalLayerDisplayOrder(layers))
        if (exportCelsHeadsAStack(layer, layers, spec) &&
            (held.containsKey(layer.id) || _listsLeftOut(layer)))
          if (held[layer.id] ?? wouldBe[layer.id] ?? const [] case final files)
            ExportCelsLayerRow(
              layer: layer,
              state: exportRowState(files),
              sheets: files,
              leftOut: !held.containsKey(layer.id),
              unnamed: unnamed[layer.id] ?? 0,
            ),
    ];
  }

  /// Whether the base [layer], with no file held, is a row of the list: not
  /// where it wears no label and the colour label leaves it out
  /// ([exportCelsLabelAdmits]) — under 「라벨 없음」 it is the label's own.
  ///
  /// 🗣️F-614 (유저 2026-11-19): 「색라벨 lo했을때 라벨없음행이 마지막
  /// 출력리스트에서만 사라지면됨」 — the row with no label alone: a row of
  /// another label stays, off and dimmed, for the hand to switch on
  /// (F-614-Q1 「지금대로」: the hand's switch wins, of any row), the attach
  /// column ([stackOf]) is as it was (Q2: 「출력레이어 리스트는 지금처럼
  /// 다른필터행있어도됨」), and a row with a file is a row whatever its base
  /// wears (Q2 「지금대로」: the file keeps its base's name). ↩️A row with no
  /// label stood in every label's list.
  bool _listsLeftOut(Layer layer) =>
      !layer.mark.isNone ||
      exportCelsLabelAdmits(
        layer,
        exportCelKindOf(layer, cut.layers)!,
        spec,
      );

  /// What [row]'s files can hold, top to bottom as the timeline draws the
  /// stack: its base — always, as what the stack is — and the attach rows
  /// riding it that the tab's filters admit ([rules]: the rules without
  /// the hand). Another document than the film holds no rows.
  ///
  /// 🗣️(유저 2026-10-09): 「색라벨이나 테이크, 어태치행에도 그거만
  /// 보이게하도록 하는게 맞을거같은데」 — 「너말대로 필터전부」: an attach
  /// row a filter leaves out is not offered, and comes back with the filter.
  List<Layer> stackOf(ExportCelsBoardRow row, ExportCelsSelection rules) =>
      switch (row) {
        ExportCelsLayerRow(layer: Layer(id: final base)) => [
          for (final layer in horizontalLayerDisplayOrder(cut.layers))
            if (layer.id == base ||
                (layer.attachedToLayerId == base && rules.includes(layer)))
              layer,
        ],
        // 🗣️F-618 ①: the film is drawn of rows too — every one it offers.
        ExportCelsDocumentRow(kind: ExportCelKind.video) => [
          for (final layer in horizontalLayerDisplayOrder(cut.layers))
            if (exportFilmOffers(layer)) layer,
        ],
        ExportCelsDocumentRow() => const [],
      };
}

/// A row's switch over [files]: on while every one of them that can be a
/// file is written, off while none is, mixed between.
///
/// 🗣️export-four-tabs ③ (유저 2026-10-09): a row whose files are all off
/// IS a row switched off — 「한 장만 있을때 그 블록 빈블록만들면 해당 행
/// 체크해제랑 동일한 로직으로 … 법 통일」.
BooleanMix exportRowState(Iterable<ExportListSheet> files) => BooleanMix.of([
  for (final file in files)
    if (file.planned) file.written,
]);

/// [overrides] with the switch of the row [files] stand on pressed to [on].
///
/// 🚨TWO ANSWERS, the row's and each block's, and a file is written while
/// neither says off: the switch writes its own and leaves the blocks', so a
/// row that was off comes back as the hand had left it. Where the hand had
/// left every block off there is nothing to come back to, and on is every
/// one of them on. A block that can be no file keeps its answer throughout.
///
/// 🗣️F-745 (유저 2026-12-22): 「셀출력에서 블록 개별로 on/off한게 행을 출력
/// on/off하면 사라짐. 행 on/off해도 블록 개별로 한건 남아있도록. 블록이
/// 하나뿐이면 지금처럼 블록=행 조작」 — the last falls out of the two answers,
/// and a row of one is asked nothing of its own. ↩️The switch turned every
/// file of its row (export-four-tabs ③, 유저 2026-10-09).
ExportProjectOverrides exportRowSwitched(
  ExportProjectOverrides overrides,
  List<ExportListSheet> files, {
  required bool on,
}) {
  final planned = files.where((file) => file.planned);
  final switched = _eachIn(
    overrides,
    planned,
    (file, delta) => file.rowOffIn(delta, off: !on),
  );
  final comesBack = planned.any(
    (file) => !file.isOffIn(_deltaOf(switched, file)),
  );
  return !on || comesBack
      ? switched
      : _eachIn(
          switched,
          planned,
          (file, delta) => file.offIn(delta, off: false),
        );
}

/// [delta] — what the hand did to the cut of [row] — with the row's stack
/// put into the cut's files where they hold nothing of it
/// ([ExportCelsBoardRow.leftOut]), or nothing that can be a file: its base
/// in, as its blocks showed it — kept as the hand's answer only where it is
/// not the [rules]' — and its own switch [off] or on. A row that was left
/// out is a row switched off from there, and its switch and its blocks' are
/// turned by the one law ([exportRowSwitched] · [exportFileSwitched]).
ExportCelsCutDelta exportRowPutIn(
  ExportCelsCutDelta delta,
  ExportCelsBoardRow row, {
  required ExportCelsSelection rules,
  required bool off,
}) {
  final holdsSome = !row.leftOut && row.sheets.any((file) => file.planned);
  if (row is! ExportCelsLayerRow || holdsSome) {
    return delta;
  }
  final base = row.layer;
  return delta
      .withLayerOverride(base.id, rules.includes(base) ? null : true)
      .withRowOff(base.id, off);
}

/// [overrides] with the block of [file], one of the [files] of its row,
/// turned off — or back on.
///
/// Turned on while its row is off, it comes on ALONE: the row is on again,
/// and the blocks beside it stay off as the list shows them, answers of the
/// hand's own from then on.
ExportProjectOverrides exportFileSwitched(
  ExportProjectOverrides overrides,
  List<ExportListSheet> files,
  ExportListSheet file, {
  required bool off,
}) {
  final rowOn = off
      ? overrides
      : _eachIn(
          overrides,
          [
            for (final each in files)
              if (each.planned && each.isRowOffIn(_deltaOf(overrides, each)))
                each,
          ],
          (each, delta) =>
              each.offIn(each.rowOffIn(delta, off: false), off: true),
        );
  return _eachIn(rowOn, [file], (each, delta) => each.offIn(delta, off: off));
}

/// What the hand did to the cut [file] answers to.
ExportCelsCutDelta _deltaOf(
  ExportProjectOverrides overrides,
  ExportListSheet file,
) => overrides.deltaFor(file.deltaCut) ?? ExportCelsCutDelta();

/// [overrides] with [edit] made for each of [files], in the delta of its own
/// cut: a 겸용 group's cuts each keep a timesheet.
ExportProjectOverrides _eachIn(
  ExportProjectOverrides overrides,
  Iterable<ExportListSheet> files,
  ExportCelsCutDelta Function(ExportListSheet file, ExportCelsCutDelta delta)
  edit,
) => files.fold(
  overrides,
  (next, file) =>
      next.withCelsDelta(file.deltaCut, edit(file, _deltaOf(next, file))),
);

/// WHERE THE CELS LIST STANDS: a row, the drawing of it the preview shows,
/// and the place in its row that was last chosen.
///
/// 🗣️유저 2026-10-06: 「서있는걸 일단 레이어별로 서있도록 하고싶어.
/// BG레이어에 서있으면 타임라인처럼 해당 행 강조색으로 좀 칠해지고,
/// 미리보기창엔 서있는 레이어를 보여주는거지 … 서있는 행의 그림들만
/// 보여주도록」 — and of the place: 「미리보기 창의 프레임 인덱스
/// 기억하기로하자」.
///
/// Window state, never saved: it says what is LOOKED at, not what is
/// written.
class ExportCelsStanding {
  const ExportCelsStanding({this.row, this.shown, this.place = 0});

  /// The row stood on ([ExportCelsBoardRow.idValue]); null stands on the
  /// first row that holds a drawing.
  final String? row;

  /// The file of [row] the preview shows ([ExportListSheet.idValue]).
  final String? shown;

  /// Where in its row the drawing last CHOSEN stands. Standing on another
  /// row shows that row's drawing at the same place when it has one to
  /// show, so A's 2 goes to its retake's 2.
  final int place;

  /// The row of [rows] stood on: [row] while the list shows it, the first
  /// row whose drawings the files hold otherwise — the first row in a list
  /// with none at all, and null in an empty one.
  ///
  /// 🗣️유저 2026-10-08: 「그림 자체가 존재안하는 레이어는 서있는것도
  /// 불가능한데, 서있을수는 있게하고」 — a row with no file is stood on like
  /// any: its attach column is where its pictures are put back
  /// (export-four-tabs). ↩️Only a row that held a drawing could be.
  ExportCelsBoardRow? rowIn(List<ExportCelsBoardRow> rows) {
    ExportCelsBoardRow? drawn;
    for (final each in rows) {
      if (each.idValue == row) {
        return each;
      }
      if (drawn == null && !each.leftOut && each.sheets.isNotEmpty) {
        drawn = each;
      }
    }
    return drawn ?? (rows.isEmpty ? null : rows.first);
  }

  /// The drawing of [rows] the preview shows, or null when the row stood on
  /// has none to show.
  ExportListSheet? sheetIn(List<ExportCelsBoardRow> rows) {
    final stood = rowIn(rows);
    if (stood == null) {
      return null;
    }
    for (final sheet in exportCelsPagesShowing(stood, shown)) {
      if (sheet.idValue == shown) {
        return sheet;
      }
    }
    return null;
  }

  /// Standing on [rowId]: its drawing at the remembered [place] when that
  /// one is among what it shows, its first otherwise — none, on a row with
  /// no file. A row the list does not show is not stood on.
  ExportCelsStanding standingOn(String rowId, List<ExportCelsBoardRow> rows) {
    final target = ExportCelsStanding(row: rowId, place: place).rowIn(rows);
    if (target == null || target.idValue != rowId) {
      return this;
    }
    final pages = exportCelsPages(target);
    final remembered = place < target.sheets.length
        ? target.sheets[place]
        : null;
    final show = pages.contains(remembered)
        ? remembered
        : pages.isEmpty
        ? null
        : pages.first;
    return ExportCelsStanding(row: rowId, shown: show?.idValue, place: place);
  }

  /// Standing on [rowId] and showing its file [sheetId] — a block pressed,
  /// or come to by a drag along its row (F-688: 「블럭 클릭=해당 블럭 그림
  /// 표시」) — written or not ([exportCelsPagesShowing], F-688-Q1), and that
  /// place is the one remembered. A drawing that can be no file is not
  /// shown, and its row not stood on.
  ExportCelsStanding showing(
    String rowId,
    String sheetId,
    List<ExportCelsBoardRow> rows,
  ) {
    final target = ExportCelsStanding(row: rowId, place: place).rowIn(rows);
    if (target == null || target.idValue != rowId) {
      return this;
    }
    final shows = exportCelsPagesShowing(
      target,
      sheetId,
    ).any((sheet) => sheet.idValue == sheetId);
    if (!shows) {
      return this;
    }
    return ExportCelsStanding(
      row: rowId,
      shown: sheetId,
      place: target.sheets.indexWhere((sheet) => sheet.idValue == sheetId),
    );
  }

  /// [steps] drawings on from the one shown, held to what the row shows —
  /// and that place is the one remembered. From a file turned off, the
  /// nearest written either side ([exportCelsPagesShowing]).
  ExportCelsStanding stepped(int steps, List<ExportCelsBoardRow> rows) {
    final stood = rowIn(rows);
    if (stood == null) {
      return this;
    }
    final pages = exportCelsPagesShowing(stood, shown);
    final at = pages.indexWhere((sheet) => sheet.idValue == shown);
    if (pages.isEmpty || at < 0) {
      return this;
    }
    final next = pages[(at + steps).clamp(0, pages.length - 1)];
    return ExportCelsStanding(
      row: stood.idValue,
      shown: next.idValue,
      place: stood.sheets.indexOf(next),
    );
  }

  /// Standing on the row [steps] rows down [rows] from the one stood on —
  /// up, for a negative step — held to the list's ends: the sheet's row
  /// keys and a flip across the rows (I-153-Q2: 「레일의 위/아래 행에 섬」).
  ExportCelsStanding rowStepped(int steps, List<ExportCelsBoardRow> rows) {
    final stood = rowIn(rows);
    if (stood == null) {
      return this;
    }
    final next = (rows.indexOf(stood) + steps).clamp(0, rows.length - 1);
    return standingOn(rows[next].idValue, rows);
  }

  /// This standing over [rows] as they are NOW: on a row the list shows,
  /// and showing a drawing that row still shows.
  ///
  /// The row went (its kind was turned off) → the first row that holds a
  /// drawing. The drawing went (it is gone, or can be no file) → the
  /// nearest one written in its row, the next before the previous — and
  /// that is the place remembered from then on. A drawing turned off is
  /// still shown ([exportCelsPagesShowing]). ↩️It went too, while the
  /// preview showed only what is written (till F-688-Q1).
  ExportCelsStanding settledOn(List<ExportCelsBoardRow> rows) {
    final stood = rowIn(rows);
    if (stood == null) {
      return ExportCelsStanding(place: place);
    }
    if (stood.idValue != row) {
      return ExportCelsStanding(place: place).standingOn(stood.idValue, rows);
    }
    final stillShown = exportCelsPagesShowing(
      stood,
      shown,
    ).any((sheet) => sheet.idValue == shown);
    if (stillShown) {
      return this;
    }
    final pages = exportCelsPages(stood);
    if (pages.isEmpty) {
      return ExportCelsStanding(row: row, place: place);
    }
    final was = stood.sheets.indexWhere((sheet) => sheet.idValue == shown);
    final from = was < 0 ? place : was;
    var nearest = pages.first;
    var gap = (stood.sheets.indexOf(nearest) - from).abs();
    for (final sheet in pages.skip(1)) {
      final at = stood.sheets.indexOf(sheet);
      final away = (at - from).abs();
      if (away < gap || (away == gap && at > from)) {
        nearest = sheet;
        gap = away;
      }
    }
    return ExportCelsStanding(
      row: row,
      shown: nearest.idValue,
      place: stood.sheets.indexOf(nearest),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExportCelsStanding &&
      other.row == row &&
      other.shown == shown &&
      other.place == place;

  @override
  int get hashCode => Object.hash(row, shown, place);
}

/// The Cels list as a flip reads where it landed (I-153-Q2): a row a row,
/// a run a drawing — a step onto another picture is another
/// [FlipHudSnapshot.contentKey], which is when the flip ticks
/// ([FlipHudController.refresh]). The list shows itself, so nothing draws
/// this.
FlipHudSnapshot exportCelsFlipSnapshot(
  List<ExportCelsBoardRow> rows,
  ExportCelsStanding standing,
) {
  final stood = standing.rowIn(rows);
  final shown = standing.sheetIn(rows);
  return FlipHudSnapshot(
    rows: [
      for (final row in rows)
        FlipHudRow(
          name: row.name,
          // A document is no layer: it stands as a track row does
          // (`flipHudTrackRow`), and nothing draws it here.
          kind: switch (row) {
            ExportCelsLayerRow(:final layer) => layer.kind,
            ExportCelsDocumentRow() => LayerKind.storyboard,
          },
          runs: [
            for (var index = 0; index < row.sheets.length; index += 1)
              FlipHudRun(startIndex: index, length: 1),
          ],
        ),
    ],
    rowIndex: stood == null ? 0 : rows.indexOf(stood),
    frameIndex: shown == null ? 0 : stood!.sheets.indexOf(shown),
    frameCount: rows.fold(
      0,
      (most, row) => math.max(most, row.sheets.length),
    ),
  );
}

/// What the preview turns through on [row]: its files that are written —
/// or, while none of them is (the row is off), every one that can be a
/// file. A drawing that can be none is in neither.
///
/// 🗣️유저 2026-10-06: 「미리보기는 활성화된 것만 보여줌 … 1,3비활성화하면
/// 미리보기창에서 1,3만 리스트에 보이는거지. 그 상태에서 콘티행 off해도 1,3
/// 활성화되있으니까 서서 보여줄수있게」. ↩️The row's switch was an answer of
/// its own then, so a row switched off still had the drawings left on to
/// show; it turns every file of the row now (export-four-tabs ③), and a
/// row switched off shows them all — it is still stood on to be looked at.
/// ↩️F-688-Q1: the preview showed these alone; a block pressed shows its
/// file written or not ([exportCelsPagesShowing]), and this law stays with
/// ◀ ▶, which step what is written.
List<ExportListSheet> exportCelsPages(ExportCelsBoardRow row) {
  final files = [
    for (final sheet in row.sheets)
      if (sheet.planned) sheet,
  ];
  final written = [
    for (final sheet in files)
      if (!sheet.skipped) sheet,
  ];
  return written.isEmpty ? files : written;
}

/// What the preview turns through on [row] while it shows [shownId]: what
/// it writes ([exportCelsPages]) — and the file shown where its switch has
/// turned it off, among them where it stands in the row. ◀ ▶ step from it
/// to the nearest file written either side.
///
/// 🗣️F-688-Q1 (유저 2026-12-10): 「꺼진 블록도 누르면 띄운다 (아랫줄은
/// 무엇이든 띄움)」 — a block pressed, or passed by a drag along its row,
/// is shown written or not. A drawing that can be no file is still shown
/// by none: it has no file to show.
List<ExportListSheet> exportCelsPagesShowing(
  ExportCelsBoardRow row,
  String? shownId,
) {
  final pages = exportCelsPages(row);
  final shown = row.sheets
      .where((sheet) => sheet.idValue == shownId && sheet.planned)
      .firstOrNull;
  if (shown == null || pages.contains(shown)) {
    return pages;
  }
  return [
    for (final sheet in row.sheets)
      if (sheet == shown || pages.contains(sheet)) sheet,
  ];
}
