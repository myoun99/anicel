import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ViewportOffset;

import '../../models/app_input_settings.dart' show AppInput;
import '../session/row_span_selection.dart';
import '../text/app_strings.dart';
import '../text/byte_size_label.dart';
import '../text/pixel_size_label.dart';
import '../text/text_measure.dart';
import '../theme/app_theme.dart';
import '../../models/layer_id.dart';
import '../../models/layer_mark.dart';
import '../timeline/layer_label_controls.dart'
    show
        LayerMarkChip,
        LayerMarkEdit,
        RailSwipeColumnPointer,
        layerLabelSlotWidth,
        layerRowNameStyleFor,
        layerSectionLabelSlotWidth,
        railSelectedRowColor;
import '../timeline/layer_rail_columns.dart' show LayerFoldTwirl, layerRailSlot;
import '../timeline/layer_row_drag.dart'
    show KeyRowSubject, LayerRowDragTarget, TimelineRowDragHooks;
import '../timeline/rail_column_swipe.dart';
import '../timeline/timeline_row_edges.dart';
import '../timeline/timeline_visible_range.dart';
import '../widgets/anchored_popup.dart';
import '../widgets/answered_drag_chip.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/app_scrollbar.dart';
import '../widgets/app_spinner.dart';
import '../widgets/boolean_dot.dart';
import '../widgets/carry_edge_pan.dart';
import '../widgets/drag_chip.dart' show DragChipItem;
import '../widgets/ellipsis_text.dart';
import '../widgets/held_row.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/overflow_scrollers.dart';
import '../widgets/panel_flyout.dart' show PanelFlyoutEntry;
import '../widgets/owning_draggable.dart';
import '../widgets/settings_rows.dart' show settingsHelpTooltip;
import '../input/control_press_claim.dart';

part 'import_bundle_line.dart';

/// The import window's file list: one row per file, one COLUMN per question.
///
/// The window used to hold one answer for the whole batch, which meant the
/// answer was wrong for at least one file most of the time. Here the cell
/// shows what THIS file will do, and pressing it offers only the answers
/// this file can give.
///
/// A column's header is a button too: it applies one answer to every row,
/// because setting twenty files one at a time is not a feature.

/// The columns a bundle's line says something in: where its rows go, and
/// whether they stand together.
const String importIntoColumnId = 'into';
const String importBundleColumnId = 'bundle';

/// How a column's cells are drawn.
enum ImportColumnStyle {
  /// A chip that opens the column's answers.
  choice,

  /// An on/off boolean — the ring, dotted when on: the column's answers are
  /// `false` and `true`.
  toggle,
}

/// One question, asked of every row.
class ImportColumn<T> {
  const ImportColumn({
    required this.id,
    required this.label,
    required this.values,
    required this.labelOf,
    required this.valueOf,
    required this.appliesTo,
    required this.enabledFor,
    required this.onPick,
    this.style = ImportColumnStyle.choice,
    this.wordOf,
    this.gave,
    this.opensAQuestion,
    this.keepsRoomFor,
    this.valuesFor,
    this.help,
    this.whyLocked,
    this.saidByItsBundle,
  });

  /// What the keys are built from — the same in every language, which the
  /// [label] is not.
  final String id;
  final String label;
  final ImportColumnStyle style;

  /// What the question means, as a tooltip on its header — the law every
  /// field's cap keeps ([settingsHelpTooltip]; 🗣️F-366, 유저 2026-10-16:
  /// 「이런거 설명은 항목 헤더에 툴팁 띄워줬으면」). Null where the header says
  /// it on its own.
  final String? help;

  /// Every answer, in the order the popup lists them — and the header's
  /// popup, which speaks for every row, lists all of them.
  final List<T> values;

  /// The answers THIS row is asked, when a column asks different rows
  /// different things — the 넣을 곳 of a picture and of a sound (F-282).
  /// Null where every row is asked [values].
  final List<T> Function(String path)? valuesFor;

  /// The answers [path]'s cell offers.
  List<T> answersFor(String path) => valuesFor?.call(path) ?? values;

  final String Function(T value) labelOf;

  /// This row's current answer.
  final T Function(String path) valueOf;

  /// False when the question is meaningless for this file — the cell shows
  /// a dash rather than a value nobody chose.
  final bool Function(String path) appliesTo;

  /// False for an answer this file cannot give. Shown, and dim, in the
  /// popup: the row says what is impossible instead of hiding that it was
  /// ever asked. A row left with ONE answer shows it LOCKED — the context
  /// answered the question (a new cut's 1:1, an expanded PSD's bake), and
  /// the answer stays on screen, disabled (유저 2026-09-11: 「1:1로
  /// 고정시켜서 노출시키도록. 비활성화된상태로」).
  final bool Function(String path, T value) enabledFor;

  /// Why [path]'s cell is LOCKED ([lockedFor]), as a tooltip on it, where
  /// the user asked to be told — null where it is not said. Asked of every
  /// cell, so it answers only for a lock. 🗣️(유저 2026-12-13, a-media-file-picked-from-the-
  /// android-downloads-tab-cannot-be-linked-Q1: 「흐린 リンク 에 대면 이유
  /// 한 줄」): a file with no folder path is read through a copy and is
  /// never linked (PICK-7) — the cell says so.
  final String? Function(String path)? whyLocked;

  /// Whether [path]'s answer is its bundle's, on whose line it is given: the
  /// cell is its word alone, and asks nothing (I-233: 「폴더타입에 따라 내부가
  /// 고정되는」).
  final bool Function(String path)? saidByItsBundle;

  final void Function(Iterable<String> paths, T value) onPick;

  /// What a row says for an answer — on its cell, and in the popup its cell
  /// opens — when the row has more to say than the answer's [labelOf]; null
  /// where it has not. 🗣️F-282 시안 ④: a cut folder's layer's cell names
  /// the cels it brings, 「A1–A21 (22장)」, its one answer (a numbered run's
  /// file row says its span by its name — 🗣️H95). F-429-Q5: a cut folder's
  /// correction names the symbol it rides, 「A에 어태치 (싱크)」.
  final String? Function(String path, T value)? wordOf;

  /// Whether [value] is an answer [path]'s row gives — null where it gives
  /// one, [valueOf]. A row asked two things in one cell gives one of each: a
  /// timesheet's tab, and what becomes of the rows it does not name
  /// (🗣️유저 2026-12-22: 「임포트창에서 임포트할 탭 고르도록. 옵션같은
  /// 항목에서」).
  final bool Function(String path, T value)? gave;

  bool hasGiven(String path, T value) =>
      gave?.call(path, value) ?? value == valueOf(path);

  /// Whether [value] is the first answer to a question of its own: a line
  /// stands over it in the popup, where another's answers are above.
  final bool Function(T value)? opensAQuestion;

  /// The words this column keeps room for, where its rows say words of
  /// their own ([wordOf], or an answer's label that carries a name): the
  /// column is laid out for the widest of THESE and of its answers' labels,
  /// never for what a row says, and a row's longer word is cut and says its
  /// whole on hover ([EllipsisText]). One of each shape a row's word takes,
  /// since which is the widest is the language's to say. Null where the
  /// column is as wide as the widest word a row says.
  ///
  /// 🗣️F-582, 유저 2026-11-10: 「미디어 임포트시 옵션행이 길이에 따라 커져서
  /// 임포트창이 커지는데, 해당 옵션행은 고정길이로 둬서 길어지면 앱 규칙에
  /// 따라(ex: 파일이름 -> 파일이... 이런식으로 앱 규칙 따라서.) 생략. 풀네임은
  /// 호버해서 툴팁으로 알도록. 터치가 호버못하는건 받아들임」. ↩️Every column
  /// was measured by what its rows said (I-76, `6f2017e72` — nobody had
  /// asked for that), so a run of long file names widened the list, and
  /// again each time its span was picked on the preview.
  ///
  /// 🗣️F-582-Q1 (유저 2026-11-10: 「넣을 곳도 같은 법으로 — 고정 길이 ·
  /// 넘치면 생략 · 호버로 전체」): the place column keeps one too — a long
  /// layer's name no longer widens the window — and its rows' words take
  /// more than one shape, so the room is of several words.
  final List<String>? keepsRoomFor;

  /// The word [path]'s row says for [value].
  String wordFor(String path, T value) =>
      wordOf?.call(path, value) ?? labelOf(value);

  /// The word [path]'s cell shows.
  String cellWordOf(String path) => wordFor(path, valueOf(path));

  /// Whether [path]'s cell is left ONE answer — the context answered it,
  /// and the cell shows it locked ([enabledFor]).
  bool lockedFor(String path) =>
      answersFor(path).where((option) => enabledFor(path, option)).length <=
      1;
}

class ImportFileRow {
  const ImportFileRow({
    required this.path,
    required this.name,
    required this.extension,
    required this.modified,
    required this.size,
    required this.resolution,
    this.reading = false,
    this.bundle,
    this.inBundle,
  });

  final String path;

  /// The name WITHOUT its extension, which [extension] carries: the name is
  /// what gets cut short when room runs out, the extension never is.
  final String name;
  final String extension;

  /// Already formatted — the table does not know about dates, bytes or
  /// pixels. Each is empty till the disk has said it.
  final String modified;
  final String size;

  /// The file's size in pixels (F-375) — empty while it is being read.
  final String resolution;

  /// Whether the row is still being read — a numbered run's pictures being
  /// measured: the app's spinner turns in its resolution cell, the cell
  /// every row keeps for what is read of it.
  ///
  /// 🗣️F-678 (유저 2026-12-09): 「임포트시 로딩창, 묶음이 아직 들어오기
  /// 전이면 그 줄에 로딩창 표시하는게 투명한듯」 · 「드래그앤드롭으로
  /// 임포트시 로딩같은게 없어서 임포트중인건지 모르겟음. 항목에 로딩표시하면
  /// 같이 해결될듯」.
  final bool reading;

  /// What it says for the rows in it, where the row is a bundle's line.
  final ImportBundleLine? bundle;

  /// The key of the bundle's line the row stands under — null in none.
  final String? inBundle;

  ImportFileRow under(String? bundle) => ImportFileRow(
    path: path,
    name: name,
    extension: extension,
    modified: modified,
    size: size,
    resolution: resolution,
    reading: reading,
    bundle: this.bundle,
    inBundle: bundle,
  );
}

/// What a row's switch says: whether the row comes in when Import is
/// pressed ([on]), and whether that is the row's to change at all.
typedef ImportRowSwitch = ({bool on, bool locked});

/// What a row's colour label says: the label its rows come in wearing
/// ([mark]), and whether the row makes a row to wear it at all ([asked]).
typedef ImportRowLabel = ({LayerMark mark, bool asked});

/// 🗣️H91 (유저 2026-11-26): 「임포트 창 — 모두 선택 · 고른 줄들의 넣을 곳 ·
/// 래스터라이즈를 한 번에 · 불리언 칸은 레이어 비지블처럼 끌어서 일괄로 ·
/// 고르기는 레이어 패널의 선택 로직을 그대로(선 줄 하나만 미리보기)」. So a
/// row is picked as a rail row is, by the rail's own code: a press STANDS
/// on it ([standing] — the preview's), a press let go empties the
/// selection, a drag off the controls
/// sweeps one ([LayerRowDragTarget.selectOnly] over [picked]), and a
/// cell's press acts on the rows the press acts on ([rowsActedOnWithin]).
/// The switch and the on/off cells act on the press and paint the rows a
/// drag from them crosses ([RailColumnSwipe]). ↩️A tap toggled a row in
/// and out of a set, and the preview showed the row toggled in last.
class ImportFileTable extends StatefulWidget {
  const ImportFileTable({
    super.key,
    required this.rows,
    required this.columns,
    this.metrics,
    required this.picked,
    required this.standing,
    required this.onStand,
    this.enabled = true,
    this.switchOf,
    this.onSwitched,
    this.labelOf,
    this.onLabelEdited,
    this.labelListHead,
    this.bundles,
  });

  final List<ImportFileRow> rows;
  final List<ImportColumn<Object?>> columns;

  /// What [rows] and [columns] measure, where the one who made room for the
  /// table has measured them ([ImportTableMetrics.of]) — null for a table
  /// that measures them itself.
  final ImportTableMetrics? metrics;

  /// The rows selected, in the order they are drawn.
  final RowSpanSelection<String> picked;

  /// The row stood on — the one the preview shows.
  final String? standing;

  /// A press on [path]'s row stands there.
  final ValueChanged<String> onStand;
  final bool enabled;

  /// The switch before a row's name — null for a row with nothing to
  /// switch — and a row switched off is DRAWN off, every word of it
  /// (🗣️F-595 ②, 유저 2026-11-16: 「임포트시 이름왼쪽행으로 불리언버튼
  /// 만들어서 해제되있으면 임포트버튼 눌렀을때 임포트안하도록. 해제하면 물론
  /// 해당 행 비활성화표시도 같이」). Its slot is kept on every row and over
  /// the header, switch or none.
  ///
  /// ⛔Its questions stay answerable: 「비활성화표시」 asked for a look, and a
  /// settings row is switched off by its own 넣을 곳 (「제외」) — locked,
  /// that row could not be answered back on where it was answered off.
  final ImportRowSwitch? Function(String path)? switchOf;

  /// [paths] switched [on] — the rows a press on one speaks for
  /// ([rowsActedOnWithin]).
  final void Function(Iterable<String> paths, bool on)? onSwitched;

  /// The colour label after a row's switch — the timeline rail's own chip
  /// and picker ([LayerMarkChip]), in the slot the rail keeps it in — null
  /// for a row with no label to say. A row that makes no row
  /// ([ImportRowLabel.asked] false: a sound, a file only registered) wears
  /// its label OFF, as a hidden layer's, and is not pressed; its slot is
  /// kept on every row and over the header, label or none.
  ///
  /// 🗣️H96 (유저 2026-11-26): 「임포트창에 색라벨 만들어서 레이어로
  /// 생성될때 활성화해서 정해서 임포트할수있게」.
  final ImportRowLabel? Function(String path)? labelOf;

  /// [edit] made to the label of [paths] — the rows a press on one speaks
  /// for ([rowsActedOnWithin]).
  final void Function(Iterable<String> paths, LayerMarkEdit edit)?
  onLabelEdited;

  /// What the label list of [path]'s row has under its head, made as the
  /// list opens ([LayerMarkChip.listHead]).
  final List<PanelFlyoutEntry> Function(String path)? labelListHead;
  /// What the bundles' lines ask and do — null in a table that has none, and
  /// whose rows are not carried.
  final ImportBundleVerbs? bundles;

  /// The switch's slot: the timeline rail's section band, where the export
  /// window's cels list wears its own row switch.
  static const double switchWidth = layerSectionLabelSlotWidth;

  /// The colour label's slot: the rail's own, right after its section band.
  static const double labelWidth = layerLabelSlotWidth;

  /// Below this much room a name is no longer READ, and the name is the
  /// row's subject. The fixed columns used to take whatever they were given
  /// and leave the name 20px (유저 2026-09-11: 「이름은 표시도안되고」) — 120 of
  /// it a name's wherever it stands, a bundle's row as far in as it does.
  static const double nameMinWidth = 120 + _indent;

  /// The room its rows' switches, labels and names take, at the names' least:
  /// what is left of the list where it is given up for something beside it,
  /// its columns a scroll away.
  static const double namesWidth =
      _sidePadding + switchWidth + labelWidth + nameMinWidth;

  /// What a name is given when nothing asks the table to be narrower.
  static const double namePreferredWidth = 200;

  /// The scrollbar's lane. It is reserved beside the HEADER too: it used to
  /// stand beside the rows only, so every fixed column of a row sat 16px
  /// left of the header naming it (유저 2026-09-11: 「열끼리 길이 어긋났거든?
  /// 크기랑 실제 크기 쪽이랑 규격이 달라」).
  static const double laneWidth = AppScrollbarLane.thin;

  static const double _sidePadding = 8;

  /// How far in a bundle's rows stand under its line, and where in that the
  /// line down them runs.
  static const double _indent = 18;
  static const double _guideAt = 6;

  /// How wide the spinner a row being read turns is ([ImportFileRow.reading])
  /// — a line's text, so the cell it turns in stands as it always does.
  static const double _readingSpinner = 12;

  @override
  State<ImportFileTable> createState() => _ImportFileTableState();
}

/// Every width and height the table is laid out with, MEASURED from the
/// words it shows in the language it shows them. The columns used to be
/// fixed pixel widths sized for English words; the header and the cells
/// asked those numbers separately, and the name got what was left.
class ImportTableMetrics {
  ImportTableMetrics._({
    required this.modifiedWidth,
    required this.sizeWidth,
    required this.resolutionWidth,
    required this.columnWidths,
    required this.rowHeight,
  });

  factory ImportTableMetrics.of(
    BuildContext context, {
    required List<ImportFileRow> rows,
    required List<ImportColumn<Object?>> columns,
  }) {
    final text = TextMeasure(
      context,
      Theme.of(context).textTheme.labelSmall ?? const TextStyle(fontSize: 11),
    );

    final chipHeight = text.size('Ag').height + 2 * chipPadV + 2 * chipBorder;
    return ImportTableMetrics._(
      modifiedWidth: _roomKept(text, [
        AppText.strings.imModified,
        '00-00',
        for (final row in rows) row.modified,
      ]),
      sizeWidth: _roomKept(text, [
        AppText.strings.imSize,
        byteSizeLabel(999 * 1024 * 1024 * 1024),
        for (final row in rows) row.size,
      ]),
      resolutionWidth: _roomKept(text, [
        AppText.strings.imResolution,
        pixelSizeLabel(99999, 99999),
        for (final row in rows) row.resolution,
      ]),
      columnWidths: [
        for (final column in columns)
          if (text.widest([
                ...column.values.map(column.labelOf),
                // A room the column keeps is its width whatever its rows
                // say ([ImportColumn.keepsRoomFor]), as the resolution's is.
                if (column.keepsRoomFor case final kept?)
                  ...kept
                else
                  for (final row in rows)
                    if (column.appliesTo(row.path)) column.cellWordOf(row.path),
              ])
              case final word)
            math.max(
                  text.size(column.label).width,
                  column.style == ImportColumnStyle.toggle
                      ? dotSize + dotGap + word
                      : word + 2 * chipPadH + 2 * chipBorder,
                ) +
                gap,
      ],
      // The row is the chip plus its own padding, so the chip is never
      // cut: the row used to be a fixed 22px and its bordered chips lost
      // their bottom edge.
      rowHeight: math.max(chipHeight, dotSize) + 2 * rowPadV,
    );
  }

  /// The room of a column the disk fills, for [words]: its heading, the
  /// widest word it may come to say, and what it says already.
  ///
  /// ⛔Never the widest that has come in alone: a file's size comes after the
  /// rows are up, one by one, and a column that widened with it would shove
  /// every column past it while the person reads — the room is kept from the
  /// start and only what is in it changes (「없다가 생기는 UI 금지」).
  static double _roomKept(TextMeasure text, List<String> words) =>
      text.widest(words) + gap;

  static const double chipPadH = 6;
  static const double chipPadV = 2;
  static const double chipBorder = 1;
  static const double rowPadV = 3;
  static const double gap = 10;
  /// The boolean ring a toggle cell draws, square — the height the switch
  /// it replaced had, so the row keeps its height.
  static const double dotSize = 20;
  static const double dotGap = 4;

  final double modifiedWidth;
  final double sizeWidth;
  final double resolutionWidth;
  final List<double> columnWidths;
  final double rowHeight;

  /// A line's height inside its row's padding — what a switch stands in.
  double get lineHeight => rowHeight - 2 * rowPadV;

  double get _fixedWidth =>
      ImportFileTable.switchWidth +
      ImportFileTable.labelWidth +
      modifiedWidth +
      sizeWidth +
      resolutionWidth +
      columnWidths.fold(0.0, (sum, w) => sum + w);

  /// The narrowest the table may be laid out: every column at its measured
  /// width and the name still readable.
  double get minimumWidth => _tableWidthFor(ImportFileTable.nameMinWidth);

  /// The width that gives the name [ImportFileTable.namePreferredWidth].
  double get preferredWidth =>
      _tableWidthFor(ImportFileTable.namePreferredWidth);

  double _tableWidthFor(double nameWidth) =>
      2 * ImportFileTable._sidePadding +
      nameWidth +
      _fixedWidth +
      ImportFileTable.laneWidth;
}

/// One line of the table — the header and every row alike.
///
/// 🚨THE ALIGNMENT LAW LIVES HERE, and in the box it is laid out in. The
/// header and the row each used to spell the same cells with the same
/// widths; two copies of a column layout are two chances for the header to
/// stop sitting over the values it names. One line was not enough on its
/// own: the header's line was laid out 16px wider than the rows', because
/// only the rows stood beside the scrollbar lane.
///
/// [toggle] and [cell] are handed the width the line keeps for them and
/// stand as that box themselves: a row's switch stands as the rail's
/// slot ([layerRailSlot]), and a press anywhere but a button sweeps rows
/// (H91).
class _TableLine extends StatelessWidget {
  const _TableLine(
    this.metrics, {
    required this.columns,
    required this.toggle,
    this.label,
    required this.name,
    this.dated,
    required this.resolution,
    required this.cell,
  });

  final ImportTableMetrics metrics;
  final List<ImportColumn<Object?>> columns;
  final Widget Function(double width) toggle;
  final Widget? label;
  final Widget name;

  /// When its file was changed and how big it is — null for a line of no
  /// file, whose name has their room too.
  ///
  /// ↩️A bundle's line kept both cells empty beside a name cut short:
  /// 「c001」 was 「c…」 after 「新規プロジェクト」, on a window as wide as the
  /// screen (검증/서피스 2026-12-24 on I-233).
  final ({Widget modified, Widget size})? dated;
  final Widget resolution;
  final Widget Function(ImportColumn<Object?> column, double width) cell;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      toggle(ImportFileTable.switchWidth),
      SizedBox(
        width: ImportFileTable.labelWidth,
        height: metrics.lineHeight,
        child: label,
      ),
      Expanded(child: name),
      if (dated case (:final modified, :final size)) ...[
        SizedBox(
          width: metrics.modifiedWidth,
          child: Padding(
            padding: const EdgeInsets.only(left: ImportTableMetrics.gap),
            child: modified,
          ),
        ),
        SizedBox(width: metrics.sizeWidth, child: size),
      ],
      SizedBox(width: metrics.resolutionWidth, child: resolution),
      for (var index = 0; index < columns.length; index += 1)
        cell(columns[index], metrics.columnWidths[index]),
    ],
  );
}

TextStyle? _dimStyle(ThemeData theme) =>
    theme.textTheme.labelSmall?.copyWith(color: AppColors.textDim);

/// The cells of [row], a file's or a setting's.
class _FileCells extends StatelessWidget {
  const _FileCells(
    this.metrics, {
    required this.table,
    required this.row,
    required this.toggle,
    required this.label,
    required this.selected,
    required this.targets,
    required this.ink,
  });

  final ImportTableMetrics metrics;
  final ImportFileTable table;
  final ImportFileRow row;
  final Widget Function(double width) toggle;
  final Widget? label;
  final bool selected;

  /// The rows a press on one of its cells acts on.
  final Iterable<String> targets;

  /// A word's look, dim where the row is off.
  final TextStyle? Function(TextStyle? style) ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = ink(_dimStyle(theme));
    return _TableLine(
      metrics,
      columns: table.columns,
      toggle: toggle,
      label: label,
      name: Row(
        children: [
          if (row.inBundle != null)
            const SizedBox(width: ImportFileTable._indent),
          Flexible(
            child: EllipsisText(
              row.name,
              key: ValueKey<String>('import-name-${row.path}'),
              maxLines: 1,
              style: ink(
                theme.textTheme.labelSmall?.copyWith(
                  color: selected ? AppColors.accent : AppColors.text,
                ),
              ),
            ),
          ),
          Text(row.extension, maxLines: 1, style: dim),
        ],
      ),
      dated: (
        modified: Text(row.modified, style: dim, maxLines: 1),
        size: Text(
          row.size,
          style: dim,
          maxLines: 1,
          textAlign: TextAlign.right,
        ),
      ),
      resolution: _resolution(dim),
      cell: (column, width) => _OptionCell(
        column: column,
        path: row.path,
        width: width,
        enabled: table.enabled,
        targets: targets,
      ),
    );
  }

  /// Its pixels — a turning ring while they are being read.
  Widget _resolution(TextStyle? style) => row.reading
      ? Align(
          alignment: Alignment.centerRight,
          child: RepaintBoundary(
            child: SizedBox.square(
              key: ValueKey<String>('import-reading-${row.path}'),
              dimension: ImportFileTable._readingSpinner,
              child: const AppSpinner(),
            ),
          ),
        )
      : Text(
          row.resolution,
          key: ValueKey<String>('import-resolution-${row.path}'),
          style: style,
          maxLines: 1,
          textAlign: TextAlign.right,
        );
}

/// A list with its rows' [sweep] INSIDE its scroll, round the rows' viewport.
///
/// 🚨A press on a switch is the switch's, never the list's (F-475: 「버튼에서
/// 시작한 조작은 스크롤을 발동시키지않음」), and of two drags on one press the
/// deeper hears a move first. ↩️The sweep stood round the whole list, so a
/// mouse whose first step was over a pixel — any quick hand's — scrolled the
/// rows, and one switch of all it crossed was turned (검증/서피스 2026-12-26).
/// The rails need no such list: theirs stand in what their panel scrolls.
class _SweptList extends ListView {
  _SweptList({
    required this.sweep,
    super.controller,
    super.padding,
    super.itemExtent,
    super.itemCount,
    required super.itemBuilder,
  }) : super.builder();

  final Widget Function(Widget rows) sweep;

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) => sweep(super.buildViewport(context, offset, axisDirection, slivers));
}

class _ImportFileTableState extends State<ImportFileTable> {
  final ScrollController _scroll = ScrollController();

  /// Of the drag over the list: what its chip wears, and the bundle it would
  /// land in ([_BundleDropList]).
  final ValueNotifier<bool?> _verdict = ValueNotifier<bool?>(null);
  final ValueNotifier<String?> _over = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    // The lane is always visible ([[scrollbars-always-visible]]), so it has
    // to follow the list rather than appear when the list moves.
    _scroll.addListener(_onScrolled);
  }

  @override
  void didUpdateWidget(ImportFileTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final standing = widget.standing;
    if (standing != null && standing != oldWidget.standing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(standing));
    }
  }

  /// The row at [path], now stood on, in sight: one just made is the last.
  void _reveal(String path) {
    final top = _paths.indexOf(path) * _rowHeight;
    if (!mounted || top < 0 || !_scroll.hasClients) {
      return;
    }
    final past = top + _rowHeight - _scroll.position.viewportDimension;
    if (_scroll.offset > top || _scroll.offset < past) {
      _scroll.jumpTo(math.min(top, math.max(_scroll.offset, past)));
    }
  }

  /// A row's height, as the last build measured it.
  double _rowHeight = 0;

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScrolled)
      ..dispose();
    _verdict.dispose();
    _over.dispose();
    super.dispose();
  }

  void _onScrolled() {
    if (mounted) {
      setState(() {});
    }
  }

  /// The rows' paths, in the order they are drawn — what a sweep spans.
  List<String> get _paths => [for (final row in widget.rows) row.path];

  /// The selection as the list draws it: its rows that are still here.
  /// 🚨What disappears never keeps the selection (the rail's law) — said
  /// HERE, where the selection is read, so a row that leaves the list by
  /// any road (a landed import, a folder's rows) is no row a press acts
  /// on. ↩️The window took landed settings rows out of the selection by
  /// hand (dd9842e66), one road of several.
  List<String> get _selected {
    final drawn = _paths.toSet();
    return [
      for (final path in widget.picked.rows.value)
        if (drawn.contains(path)) path,
    ];
  }

  /// The select drag's hooks: a row is in the selection by its path, and a
  /// sweep starts there ([RowSpanSelection]). Read at the event, so one set
  /// serves every build.
  late final TimelineRowDragHooks _sweepHooks =
      TimelineRowDragHooks.selectOnly(
        isInRowSelection: (subject) =>
            subject is KeyRowSubject && _selected.contains(subject.key),
        onSelectBegin: (subject) {
          if (subject case KeyRowSubject(key: final String path)) {
            widget.picked.begin(path);
          }
        },
        // 🗣️I-182: Shift selects from the row the window stands on — the
        // one it previews — as the rail's rows do.
        onShiftSelectBegin: (subject) {
          if (subject case KeyRowSubject(key: final String path)) {
            widget.picked.beginFrom(widget.standing ?? path, path);
          }
        },
        onSelectEnd: () => widget.picked.end(),
      );

  /// Every row selected (H91 ①: 「모두 선택」).
  void _pickAll() => widget.picked.rows.value = _paths;

  /// [_selected] read once a build, for every row the build lays.
  List<String> _selectedAsBuilt = const [];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    _selectedAsBuilt = _selected;
    _carried = null;
    final metrics =
        widget.metrics ??
        ImportTableMetrics.of(
          context,
          rows: widget.rows,
          columns: widget.columns,
        );
    _rowHeight = metrics.rowHeight;
    // Below the width that keeps every column and a readable name, the
    // table scrolls sideways at that width instead of overflowing — the
    // media pool's rule for its own rows (R10-①). A long translation or a
    // large text scale is what brings it here.
    return OverflowScrollers(
      minWidth: metrics.minimumWidth,
      child: _table(theme, metrics),
    );
  }

  Widget _table(ThemeData theme, ImportTableMetrics metrics) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The header stands in the SAME box as the rows — beside the lane —
        // so its cells are laid out over exactly the width theirs are.
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  ImportFileTable._sidePadding,
                  6,
                  ImportFileTable._sidePadding,
                  5,
                ),
                child: _headerCells(theme, metrics),
              ),
            ),
            const SizedBox(width: ImportFileTable.laneWidth),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _takingRows(
                    metrics,
                    _rowList(theme, metrics, constraints.maxHeight),
                  ),
                ),
                SizedBox(
                  width: ImportFileTable.laneWidth,
                  child: _scrollbar(constraints, metrics),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// [list] taking the rows let go on it in the bundles there
  /// ([_BundleDropList]), and panned while it carries them.
  Widget _takingRows(ImportTableMetrics metrics, Widget list) =>
      switch (widget.bundles) {
        null => list,
        final verbs => Builder(
          builder: (context) => _BundleDropList(
            verbs: verbs,
            verdict: _verdict,
            over: _over,
            bundleAt: (position) {
              final box = context.findRenderObject()! as RenderBox;
              final along = box.globalToLocal(position).dy + _scroll.offset;
              final row = widget.rows.elementAtOrNull(
                math.max(0, along ~/ metrics.rowHeight),
              );
              return row?.bundle == null ? row?.inBundle : row!.path;
            },
            child: CarryEdgePan(scrolled: _scroll, child: list),
          ),
        ),
      };

  /// The rows a stretch of the list covers, as the swipe reads them — the
  /// strip's one division ([railRowsAlong]) over the rows the list has
  /// built, along the list as it stands under the swipe: a sweep scrolls
  /// nothing, so the scroll is read once a question.
  List<RailSwipeRow<String>> _rowsIn(
    double from,
    double to,
    double rowHeight,
    double viewport,
  ) {
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    final count = widget.rows.length;
    final paths = _paths;
    return [
      for (final row in railRowsAlong<String>(
        from: from + offset,
        to: to + offset,
        edges: TimelineRowEdges.uniform(count, rowHeight),
        built: TimelineVisibleRange(
          startIndex: (offset / rowHeight).floor().clamp(0, count),
          endIndexExclusive: ((offset + viewport) / rowHeight).ceil().clamp(
            0,
            count,
          ),
        ),
        rowAt: (index) => (row: paths[index], id: paths[index]),
      ))
        (
          row: row.row,
          id: row.id,
          start: row.start - offset,
          end: row.end - offset,
        ),
    ];
  }

  /// The swipe's columns: the row's switch, and every on/off question. A
  /// row with no such control there — no switch, a dash, a locked answer —
  /// reads null and is passed by, as a tap could not change it either.
  List<RailToggleColumn<String>> _swipeColumns() {
    final switchOf = widget.switchOf;
    final switchRows = widget.onSwitched;
    if (!widget.enabled) {
      return const [];
    }
    return [
      if (switchOf != null && switchRows != null)
        (
          column: _switchColumn,
          valueOf: (path) => switch (switchOf(path)) {
            (:final on, locked: false) => on,
            _ => null,
          },
          toggle: (path) => switchRows([path], !(switchOf(path)?.on ?? true)),
        ),
      for (final column in widget.columns)
        if (column.style == ImportColumnStyle.toggle)
          (
            column: column.id,
            valueOf: (path) =>
                column.appliesTo(path) && !column.lockedFor(path)
                ? column.valueOf(path) == true
                : null,
            toggle: (path) => column.onPick([path], column.valueOf(path) != true),
          ),
    ];
  }

  Widget _headerCells(ThemeData theme, ImportTableMetrics metrics) {
    final dim = _dimStyle(theme);
    final live = widget.enabled && widget.rows.isNotEmpty;
    return _TableLine(
      metrics,
      columns: widget.columns,
      // H91 ①: 「모두 선택」, over the rows' switches — the header's slot
      // there stood empty.
      toggle: (width) => AppIconButton(
        keyValue: 'import-select-all',
        tooltip: AppText.strings.imSelectAll,
        icon: const Icon(Icons.select_all),
        size: AppIconButtonBox(
          width: width,
          height: metrics.lineHeight,
          iconSize: 14,
        ),
        onPressed: live ? _pickAll : null,
      ),
      name: EllipsisText(
        AppText.strings.commonNameField,
        style: dim,
      ),
      dated: (
        modified: Text(AppText.strings.imModified, style: dim, maxLines: 1),
        size: Text(
          AppText.strings.imSize,
          style: dim,
          maxLines: 1,
          textAlign: TextAlign.right,
        ),
      ),
      resolution: Text(
        AppText.strings.imResolution,
        style: dim,
        maxLines: 1,
        textAlign: TextAlign.right,
      ),
      cell: (column, width) => SizedBox(
        width: width,
        child: _HeaderButton(column: column, enabled: live, paths: _paths),
      ),
    );
  }

  /// The room the list keeps past its last row, where bundles can stand: a row
  /// let go there is out of any ([_BundleDropList]). ↩️None till 2026-12-24 —
  /// a list as long as the window, its every row in a bundle, had no place to
  /// take one out to (검증/메인PC on I-233).
  double _roomPastTheRows(ImportTableMetrics metrics) =>
      widget.bundles == null ? 0 : metrics.rowHeight;

  Widget _rowList(
    ThemeData theme,
    ImportTableMetrics metrics,
    double viewport,
  ) =>
      _SweptList(
        sweep: (rows) => RailColumnSwipe<String>(
          axis: Axis.vertical,
          columns: _swipeColumns(),
          rowsIn: (from, to) =>
              _rowsIn(from, to, metrics.rowHeight, viewport),
          child: rows,
        ),
        controller: _scroll,
        padding: EdgeInsets.only(bottom: _roomPastTheRows(metrics)),
        itemCount: widget.rows.length,
        itemExtent: metrics.rowHeight,
        itemBuilder: (context, index) =>
            _fileRow(theme, metrics, widget.rows[index]),
      );

  Widget _fileRow(
    ThemeData theme,
    ImportTableMetrics metrics,
    ImportFileRow row,
  ) {
    final switched = widget.switchOf?.call(row.path);
    final on = switched?.on ?? true;
    // A row switched off reads as off in the rail's one language — its
    // name's ink at [AppColors.offAlpha], as a hidden layer's name wears it
    // ([layerRowNameStyleFor]) — and every word of the row with it.
    TextStyle? ink(TextStyle? style) =>
        style == null ? null : layerRowNameStyleFor(style, shown: on);
    final selected = _selectedAsBuilt;
    final isSelected = selected.contains(row.path);
    final standing = widget.standing == row.path;
    final targets = rowsActedOnWithin(selected, row.path);
    final toggle = _slotted(
      switched == null ? null : _switch(row, switched, metrics, targets),
    );
    final cells = switch (row.bundle) {
      null => _FileCells(
        metrics,
        table: widget,
        row: row,
        toggle: toggle,
        label: switch (widget.labelOf?.call(row.path)) {
          null => null,
          final said => _label(row, said, on: on, targets: targets),
        },
        selected: isSelected,
        targets: targets,
        ink: ink,
      ),
      final bundle => _BundleCells(
        metrics,
        table: widget,
        path: row.path,
        line: bundle,
        toggle: toggle,
        targets: targets,
        ink: ink,
      ),
    };
    // The rail's two marks (㊴): the wash says where you stand — the row the
    // preview shows — and the selection's tint, over it, what is selected;
    // a row can honestly be both.
    final line = Container(
      key: ValueKey<String>('import-row-${row.name}${row.extension}'),
      color: standing
          ? railSelectedRowColor(theme.colorScheme)
          : row.bundle != null
          ? AppColors.surfaceHigh
          : null,
      foregroundDecoration: isSelected
          ? BoxDecoration(color: AppColors.accent.withValues(alpha: 0.14))
          : null,
      child: _AmongBundles(
        row: row,
        over: _over,
        // ⛔Not [ImportTableMetrics.rowPadV] too: what stands in a row stands
        // in its middle, and the switch on all of it ([_switch]).
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ImportFileTable._sidePadding,
          ),
          child: cells,
        ),
      ),
    );
    // The row picks as a rail row does: on the PRESS, its controls too
    // (「레이어 쪽 버튼은 탭다운」 — a drag from a switch paints the column),
    // and a press let go empties the selection (「클릭하고 떼면 뭐든
    // 비우게」) — the layer row's own widgets, gate and all.
    final picks = PressFireScope(
      fireOn: PressFire.down,
      child: InstantTapRegion(
        pressSeeksFor: AppInput.timelineCellPressSeeks,
        // ⛔Not `Standing.standOnRow`'s clear on a press outside the
        // selection: here it had nothing left to do — the let-go below
        // empties it, and a drag from outside starts a fresh one.
        onTap: (_) {
          if (widget.enabled) {
            widget.onStand(row.path);
          }
        },
        onSettledTap: (_) {
          if (widget.enabled) {
            widget.picked.clear();
          }
        },
        child: MouseRegion(cursor: AppCursors.press, child: line),
      ),
    );
    return HeldRow(
      key: ValueKey<String>(row.path),
      builder: (taken, released) => LayerRowDragTarget.selectOnly(
        subject: KeyRowSubject(row.path),
        rowExtent: metrics.rowHeight,
        axis: Axis.horizontal,
        hooks: widget.enabled ? _sweepHooks : null,
        onSelectCrossed: (rowDelta) => widget.picked.over(_paths, rowDelta),
        onGripTaken: taken,
        onGripReleased: released,
        child: _lifted(picks, picked: isSelected),
      ),
    );
  }

  static Widget Function(double width) _slotted(Widget? toggle) =>
      (width) => layerRailSlot(Axis.horizontal, width, toggle);

  /// [row], a row picked with the others it is carried with ([_LiftedRow]) —
  /// but for the bundles' own lines, which stand in none.
  Widget _lifted(Widget row, {required bool picked}) =>
      switch (widget.bundles) {
        null => row,
        final verbs => _LiftedRow(
          carried: picked && widget.enabled ? _carriedAsBuilt : const [],
          chipOf: verbs.chipOf,
          verdict: _verdict,
          child: row,
        ),
      };

  /// The rows a drag of the selection carries, in their order.
  List<String> get _carriedAsBuilt => _carried ??= [
    for (final row in widget.rows)
      if (row.bundle == null && _selectedAsBuilt.contains(row.path)) row.path,
  ];
  List<String>? _carried;

  /// [row]'s switch: the app's boolean, in the box its slot promises, for
  /// [targets] — the rows a press on it acts on — and a drag from it paints
  /// the rows it crosses ([_swipeColumns]).
  ///
  /// As tall as the row, so that two rows' switches meet, as two rows' eyes
  /// do (`layerRailCellAcross`). ↩️It stood in the row's padding till
  /// 2026-12-26: a press between two of them picked the row, and a sweep
  /// from there picked six (검증/서피스).
  Widget _switch(
    ImportFileRow row,
    ImportRowSwitch switched,
    ImportTableMetrics metrics,
    Iterable<String> targets,
  ) {
    final switchRows = widget.onSwitched;
    return RailSwipeColumnPointer(
      column: _switchColumn,
      child: BooleanDotButton(
        keyValue: 'import-switch-${row.path}',
        tooltip: AppText.strings.imImport,
        value: switched.on,
        size: AppIconButtonBox(
          width: ImportFileTable.switchWidth,
          height: metrics.rowHeight,
          iconSize: 14,
          isACell: true,
        ),
        onChanged: widget.enabled && !switched.locked && switchRows != null
            ? (bool on) => switchRows(targets, on)
            : null,
      ),
    );
  }

  /// [row]'s colour label: the rail's chip, for every row a press on it
  /// speaks for — off and unpressed on a row that makes no row.
  Widget _label(
    ImportFileRow row,
    ImportRowLabel said, {
    required bool on,
    required Iterable<String> targets,
  }) {
    final edit = widget.onLabelEdited;
    final pressable = widget.enabled && said.asked && edit != null;
    return IgnorePointer(
      ignoring: !pressable,
      child: LayerMarkChip(
        keyPrefix: 'import',
        layerId: LayerId(row.path),
        mark: said.mark,
        isVisible: on && said.asked,
        onMarkSelected: (_, change) => edit?.call(targets, change),
        listHead: () => widget.labelListHead?.call(row.path) ?? const [],
      ),
    );
  }

  Widget _scrollbar(BoxConstraints constraints, ImportTableMetrics metrics) =>
      AppScrollbar(
        axis: Axis.vertical,
        offset: _scroll.hasClients ? _scroll.offset : 0,
        viewportExtent: constraints.maxHeight,
        contentExtent:
            widget.rows.length * metrics.rowHeight + _roomPastTheRows(metrics),
        onOffsetChanged: (offset) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(offset);
          }
        },
      );
}

/// The swipe's name for the rows' switch column — the questions' columns
/// go by their ids ([ImportColumn.id]).
const Object _switchColumn = #importSwitch;

/// The key a column's answer goes by: the enum's name, or the value itself.
String _optionKey(Object? value) => value is Enum ? value.name : '$value';

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.column,
    required this.enabled,
    required this.paths,
  });

  final ImportColumn<Object?> column;
  final bool enabled;
  final List<String> paths;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A header speaks for every row, so an answer only some of them can give
    // is still offered — the ones that cannot will resolve it away, and the
    // cells will say so.
    final open = enabled
        ? () => _openColumnPopup(
            context,
            column: column,
            answers: column.values,
            targets: paths,
            enabledFor: (value) => true,
            wordOf: column.labelOf,
            gave: (value) => false,
          )
        : null;
    return ControlPressClaim(
      onPressed: open,
      child: InkWell(
        mouseCursor: AppCursors.press,
        key: ValueKey<String>('import-column-${column.id}'),
        onTap: silentPress(open),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: settingsHelpTooltip(
            column.help,
            Text(
              column.label,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: enabled ? AppColors.textDim : theme.disabledColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionCell extends StatelessWidget {
  const _OptionCell({
    required this.column,
    required this.path,
    required this.width,
    required this.enabled,
    required this.targets,
  });

  final ImportColumn<Object?> column;
  final String path;

  /// The box the line keeps for this cell, which it stands as.
  final double width;
  final bool enabled;
  final Iterable<String> targets;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = ValueKey<String>('import-cell-${column.id}-$path');
    if (!column.appliesTo(path)) {
      // Keyed like any other cell: "this question does not apply here" is a
      // state of the cell, not the absence of one. No control, so a press
      // here is the row's.
      return SizedBox(
        width: width,
        child: Text(
          '—',
          key: key,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.disabledColor,
          ),
        ),
      );
    }
    if (column.saidByItsBundle?.call(path) ?? false) {
      return SizedBox(
        width: width,
        child: Center(
          child: EllipsisText(
            column.cellWordOf(path),
            key: key,
            maxLines: 1,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textDim,
            ),
          ),
        ),
      );
    }
    final value = column.valueOf(path);
    // A value the file was FORCED to (an expanded PSD is baked, a new cut is
    // 1:1) is shown, and shown quiet: it is the answer, and it is not one
    // the user can change here.
    //
    // 🪦The example used to be「a movie is never carried」. That ceiling
    // died 2026-08-14 — a movie's carry chip is a CHOICE now, starting on
    // Reference, so it is not one of the locked ones.
    final answers = column.answersFor(path);
    final locked = column.lockedFor(path);
    final press = !enabled || locked
        ? null
        : column.style == ImportColumnStyle.toggle
        ? () => column.onPick(targets, value != true)
        : () => _openColumnPopup(
            context,
            column: column,
            answers: answers,
            targets: targets,
            enabledFor: (option) => column.enabledFor(path, option),
            wordOf: (option) => column.wordFor(path, option),
            gave: (option) => column.hasGiven(path, option),
          );
    final wordStyle = theme.textTheme.labelSmall?.copyWith(
      color: locked ? theme.disabledColor : null,
    );
    final claim = ControlPressClaim(
      onPressed: press,
      child: InkWell(
        mouseCursor: AppCursors.press,
        key: key,
        // The app's own corner, not a circular one: a cell is a well cut
        // into the row, and every well in this app wears the same shape.
        customBorder: AppShapes.container(AppShapes.wellRadius),
        onTap: silentPress(press),
        child: column.style == ImportColumnStyle.toggle
            // As tall as the row, as the row's switch is: a swept column's
            // cells meet ([PressFace.pressedShape]).
            ? Center(
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The claim above fires the toggle; the ring is only
                    // its look (enabled, or dead when locked) — the app's
                    // one boolean, guide-sym ⑥⑧.
                    BooleanDot(
                      value: value == true,
                      enabled: !locked && enabled,
                      size: ImportTableMetrics.dotSize,
                    ),
                    const SizedBox(width: ImportTableMetrics.dotGap),
                    Text(column.cellWordOf(path), style: wordStyle),
                  ],
                ),
              )
            : Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: ImportTableMetrics.chipPadH,
                  vertical: ImportTableMetrics.chipPadV,
                ),
                decoration: _chipDecoration(theme, locked: locked),
                // Cut where the column keeps a room and the row says more
                // than it holds — the app's one cut, which says its whole
                // on hover (F-582).
                child: EllipsisText(
                  column.cellWordOf(path),
                  maxLines: 1,
                  style: wordStyle,
                ),
              ),
      ),
    );
    // An on/off cell is a swipe column's button (「불리언 칸은 레이어
    // 비지블처럼 끌어서 일괄로」): a drag from it paints the rows it crosses.
    final said = settingsHelpTooltip(column.whyLocked?.call(path), claim);
    final cell = Center(
      child: column.style == ImportColumnStyle.toggle
          ? RailSwipeColumnPointer(column: column.id, child: said)
          : said,
    );
    // A column that keeps a room ([ImportColumn.keepsRoomFor]) holds its
    // chip to it: a word cut to the room wears the chip the room's own word
    // would, the column's gap left around it — unheld, the cut chip would
    // run from one edge of the column to the other. ⛔Only that column: one
    // measured from its rows' words has nothing longer to hold, and a hold
    // there could only cut a word the measure came a hair short of
    // ([TextMeasure] does not carry the OS's bold-text setting, which a
    // `Text` merges in).
    //
    // ⛔Not marked a rail slot ([layerRailSlot]): its button holds its own
    // press against a sweep of rows ([ControlPressClaim]), and the room
    // around the button is no button — 「버튼 요소가 아닌 부분만」 (H1) is
    // where a row is grabbed. A rail's buttons fill their slots; a cell's
    // chip does not.
    return SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: column.keepsRoomFor == null
              ? 0
              : ImportTableMetrics.gap / 2,
        ),
        child: cell,
      ),
    );
  }
}

/// The well a chip of the table stands in.
ShapeDecoration _chipDecoration(ThemeData theme, {required bool locked}) =>
    ShapeDecoration(
      shape: AppShapes.container(
        AppShapes.wellRadius,
        side: BorderSide(
          color: locked ? theme.dividerColor : AppColors.hairlineStrong,
        ),
      ),
    );

/// One column's [answers], anchored under whatever was pressed — each in
/// the word [wordOf] gives it: the row's, under a row's cell.
void _openColumnPopup(
  BuildContext context, {
  required ImportColumn<Object?> column,
  required List<Object?> answers,
  required Iterable<String> targets,
  required bool Function(Object? value) enabledFor,
  required String Function(Object? value) wordOf,
  required bool Function(Object? value) gave,
}) {
  final rows = answers;
  final lined = {
    for (final value in rows)
      if (column.opensAQuestion?.call(value) ?? false) value,
  };
  final text = TextMeasure(context, Theme.of(context).textTheme.labelSmall);
  // A popup row is its word plus its own padding, as a table row is: at a
  // fixed 24px a larger text scale cut every answer in half.
  final rowHeight = text.size('Ag').height + 2 * _PopupRow.padV;
  unawaited(
    showAnchoredPopup<void>(
      context,
      label: column.label,
      width: math.max(
        132,
        text.widest(rows.map(wordOf)) + 2 * _PopupRow.padH + 8,
      ),
      height:
          8.0 + rows.length * rowHeight + lined.length * _PopupRow.lineHeight,
      builder: (context, close) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final value in rows) ...[
            if (lined.contains(value))
              const Divider(height: _PopupRow.lineHeight),
            _PopupRow(
              keyValue: 'import-option-${column.id}-${_optionKey(value)}',
              label: wordOf(value),
              height: rowHeight,
              selected: gave(value),
              enabled: enabledFor(value),
              onTap: () {
                column.onPick(targets, value);
                close();
              },
            ),
          ],
        ],
      ),
    ),
  );
}

class _PopupRow extends StatelessWidget {
  const _PopupRow({
    required this.keyValue,
    required this.label,
    required this.height,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  static const double padH = 8;
  static const double padV = 4;

  /// The room a line between two questions' answers takes.
  static const double lineHeight = 6;

  final String keyValue;
  final String label;
  final double height;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tap = enabled ? onTap : null;
    return ControlPressClaim(
      onPressed: tap,
      child: InkWell(
        mouseCursor: AppCursors.press,
        key: ValueKey<String>(keyValue),
        onTap: silentPress(tap),
        child: Container(
          height: height,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: padH),
          color: selected ? AppColors.accent.withValues(alpha: 0.18) : null,
          child: Text(
            label,
            maxLines: 1,
            style: theme.textTheme.labelSmall?.copyWith(
              color: !enabled
                  ? theme.disabledColor
                  : selected
                  ? AppColors.accent
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
