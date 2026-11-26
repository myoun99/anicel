import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../text/app_strings.dart';
import '../text/pixel_size_label.dart';
import '../text/text_measure.dart';
import '../theme/app_theme.dart';
import '../../models/layer_id.dart';
import '../../models/layer_mark.dart';
import '../timeline/layer_label_controls.dart'
    show
        LayerMarkChip,
        LayerMarkEdit,
        layerLabelSlotWidth,
        layerRowNameStyleFor,
        layerSectionLabelSlotWidth;
import '../widgets/anchored_popup.dart';
import '../widgets/app_scrollbar.dart';
import '../widgets/boolean_dot.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/icon_button_box.dart';
import '../widgets/overflow_scrollers.dart';
import '../widgets/settings_rows.dart' show settingsHelpTooltip;
import '../input/control_press_claim.dart';

/// The import window's file list: one row per file, one COLUMN per question.
///
/// The window used to hold one answer for the whole batch, which meant the
/// answer was wrong for at least one file most of the time. Here the cell
/// shows what THIS file will do, and pressing it offers only the answers
/// this file can give.
///
/// A column's header is a button too: it applies one answer to every row,
/// because setting twenty files one at a time is not a feature.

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
    this.keepsRoomFor,
    this.valuesFor,
    this.help,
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

  final void Function(Iterable<String> paths, T value) onPick;

  /// What a row says for an answer — on its cell, and in the popup its cell
  /// opens — when the row has more to say than the answer's [labelOf]; null
  /// where it has not. 🗣️F-282 시안 ④: a cut folder's layer's cell names
  /// the cels it brings, 「A1–A21 (22장)」, its one answer (a numbered run's
  /// file row says its span by its name — 🗣️H95). F-429-Q5: a cut folder's
  /// correction names the symbol it rides, 「A에 어태치 (싱크)」.
  final String? Function(String path, T value)? wordOf;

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
}

class ImportFileRow {
  const ImportFileRow({
    required this.path,
    required this.name,
    required this.extension,
    required this.modified,
    required this.size,
    required this.resolution,
  });

  final String path;

  /// The name WITHOUT its extension, which [extension] carries: the name is
  /// what gets cut short when room runs out, the extension never is.
  final String name;
  final String extension;

  /// Already formatted — the table does not know about dates, bytes or
  /// pixels.
  final String modified;
  final String size;

  /// The file's size in pixels (F-375) — empty while it is being read.
  final String resolution;
}

/// What a row's switch says: whether the row comes in when Import is
/// pressed ([on]), and whether that is the row's to change at all.
typedef ImportRowSwitch = ({bool on, bool locked});

/// What a row's colour label says: the label its rows come in wearing
/// ([mark]), and whether the row makes a row to wear it at all ([asked]).
typedef ImportRowLabel = ({LayerMark mark, bool asked});

class ImportFileTable extends StatefulWidget {
  const ImportFileTable({
    super.key,
    required this.rows,
    required this.columns,
    required this.selected,
    required this.onRowTap,
    this.enabled = true,
    this.switchOf,
    this.onSwitched,
    this.labelOf,
    this.onLabelEdited,
  });

  final List<ImportFileRow> rows;
  final List<ImportColumn<Object?>> columns;
  final Set<String> selected;
  final ValueChanged<String> onRowTap;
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
  /// ([importRowsPressedWith]).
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
  /// for ([importRowsPressedWith]).
  final void Function(Iterable<String> paths, LayerMarkEdit edit)?
  onLabelEdited;

  /// The switch's slot: the timeline rail's section band, where the export
  /// window's cels list wears its own row switch.
  static const double switchWidth = layerSectionLabelSlotWidth;

  /// The colour label's slot: the rail's own, right after its section band.
  static const double labelWidth = layerLabelSlotWidth;

  /// Below this much room a name is no longer READ, and the name is the
  /// row's subject. The fixed columns used to take whatever they were given
  /// and leave the name 20px (유저 2026-09-11: 「이름은 표시도안되고」).
  static const double nameMinWidth = 120;

  /// What a name is given when nothing asks the table to be narrower.
  static const double namePreferredWidth = 200;

  /// The scrollbar's lane. It is reserved beside the HEADER too: it used to
  /// stand beside the rows only, so every fixed column of a row sat 16px
  /// left of the header naming it (유저 2026-09-11: 「열끼리 길이 어긋났거든?
  /// 크기랑 실제 크기 쪽이랑 규격이 달라」).
  static const double laneWidth = AppScrollbarLane.thin;

  static const double _sidePadding = 8;

  /// The narrowest this table may be laid out: every column at its measured
  /// width and the name still readable.
  static double minimumWidth(
    BuildContext context, {
    required List<ImportFileRow> rows,
    required List<ImportColumn<Object?>> columns,
  }) => _ImportTableMetrics.of(
    context,
    rows: rows,
    columns: columns,
  ).tableWidthFor(nameMinWidth);

  /// The width that gives the name [namePreferredWidth].
  static double preferredWidth(
    BuildContext context, {
    required List<ImportFileRow> rows,
    required List<ImportColumn<Object?>> columns,
  }) => _ImportTableMetrics.of(
    context,
    rows: rows,
    columns: columns,
  ).tableWidthFor(namePreferredWidth);

  @override
  State<ImportFileTable> createState() => _ImportFileTableState();
}

/// Every width and height the table is laid out with, MEASURED from the
/// words it shows in the language it shows them. The columns used to be
/// fixed pixel widths sized for English words; the header and the cells
/// asked those numbers separately, and the name got what was left.
class _ImportTableMetrics {
  _ImportTableMetrics._({
    required this.modifiedWidth,
    required this.sizeWidth,
    required this.resolutionWidth,
    required this.columnWidths,
    required this.rowHeight,
  });

  factory _ImportTableMetrics.of(
    BuildContext context, {
    required List<ImportFileRow> rows,
    required List<ImportColumn<Object?>> columns,
  }) {
    final text = TextMeasure(
      context,
      Theme.of(context).textTheme.labelSmall ?? const TextStyle(fontSize: 11),
    );

    final chipHeight = text.size('Ag').height + 2 * chipPadV + 2 * chipBorder;
    return _ImportTableMetrics._(
      modifiedWidth:
          text.widest([
            AppText.strings.imModified,
            for (final row in rows) row.modified,
          ]) +
          gap,
      sizeWidth:
          text.widest([
            AppText.strings.imSize,
            for (final row in rows) row.size,
          ]) +
          gap,
      // ⛔Not the widest that has come in: the sizes come in one by one
      // after the rows are up, and a column that widened with them would
      // shove every column past it while the person reads — the room is
      // kept and only what is in it changes (「없다가 생기는 UI 금지」). It
      // is kept for five digits a side from the start.
      resolutionWidth:
          text.widest([
            AppText.strings.imResolution,
            pixelSizeLabel(99999, 99999),
            for (final row in rows) row.resolution,
          ]) +
          gap,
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

  double tableWidthFor(double nameWidth) =>
      2 * ImportFileTable._sidePadding +
      nameWidth +
      _fixedWidth +
      ImportFileTable.laneWidth;
}

class _ImportFileTableState extends State<ImportFileTable> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // The lane is always visible ([[scrollbars-always-visible]]), so it has
    // to follow the list rather than appear when the list moves.
    _scroll.addListener(_onScrolled);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScrolled)
      ..dispose();
    super.dispose();
  }

  void _onScrolled() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = _ImportTableMetrics.of(
      context,
      rows: widget.rows,
      columns: widget.columns,
    );
    // Below the width that keeps every column and a readable name, the
    // table scrolls sideways at that width instead of overflowing — the
    // media pool's rule for its own rows (R10-①). A long translation or a
    // large text scale is what brings it here.
    return OverflowScrollers(
      minWidth: metrics.tableWidthFor(ImportFileTable.nameMinWidth),
      child: _table(theme, metrics),
    );
  }

  Widget _table(ThemeData theme, _ImportTableMetrics metrics) {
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
                Expanded(child: _rowList(theme, metrics)),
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

  /// One line of the table — the header and every row alike.
  ///
  /// 🚨THE ALIGNMENT LAW LIVES HERE, and in the box it is laid out in. The
  /// header and the row each used to spell the same cells with the same
  /// widths; two copies of a column layout are two chances for the header to
  /// stop sitting over the values it names. One line was not enough on its
  /// own: the header's line was laid out 16px wider than the rows', because
  /// only the rows stood beside the scrollbar lane.
  Widget _tableLine(
    _ImportTableMetrics metrics, {
    Widget? toggle,
    Widget? label,
    required Widget name,
    required Widget modified,
    required Widget size,
    required Widget resolution,
    required Widget Function(ImportColumn<Object?> column) cell,
  }) => Row(
    children: [
      SizedBox(
        width: ImportFileTable.switchWidth,
        height: metrics.lineHeight,
        child: toggle,
      ),
      SizedBox(
        width: ImportFileTable.labelWidth,
        height: metrics.lineHeight,
        child: label,
      ),
      Expanded(child: name),
      SizedBox(
        width: metrics.modifiedWidth,
        child: Padding(
          padding: const EdgeInsets.only(left: _ImportTableMetrics.gap),
          child: modified,
        ),
      ),
      SizedBox(width: metrics.sizeWidth, child: size),
      SizedBox(width: metrics.resolutionWidth, child: resolution),
      for (var index = 0; index < widget.columns.length; index += 1)
        SizedBox(
          width: metrics.columnWidths[index],
          child: cell(widget.columns[index]),
        ),
    ],
  );

  TextStyle? _dimStyle(ThemeData theme) =>
      theme.textTheme.labelSmall?.copyWith(color: AppColors.textDim);

  Widget _headerCells(ThemeData theme, _ImportTableMetrics metrics) {
    final dim = _dimStyle(theme);
    return _tableLine(
      metrics,
      name: EllipsisText(
        AppText.strings.commonNameField,
        style: dim,
      ),
      modified: Text(AppText.strings.imModified, style: dim, maxLines: 1),
      size: Text(
        AppText.strings.imSize,
        style: dim,
        maxLines: 1,
        textAlign: TextAlign.right,
      ),
      resolution: Text(
        AppText.strings.imResolution,
        style: dim,
        maxLines: 1,
        textAlign: TextAlign.right,
      ),
      cell: (column) => _HeaderButton(
        column: column,
        enabled: widget.enabled && widget.rows.isNotEmpty,
        paths: [for (final row in widget.rows) row.path],
      ),
    );
  }

  Widget _rowList(ThemeData theme, _ImportTableMetrics metrics) =>
      ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.zero,
        itemCount: widget.rows.length,
        itemExtent: metrics.rowHeight,
        itemBuilder: (context, index) =>
            _fileRow(theme, metrics, widget.rows[index]),
      );

  Widget _fileRow(
    ThemeData theme,
    _ImportTableMetrics metrics,
    ImportFileRow row,
  ) {
    final switched = widget.switchOf?.call(row.path);
    final on = switched?.on ?? true;
    // A row switched off reads as off in the rail's one language — its
    // name's ink at [AppColors.offAlpha], as a hidden layer's name wears it
    // ([layerRowNameStyleFor]) — and every word of the row with it.
    TextStyle? ink(TextStyle? style) =>
        style == null ? null : layerRowNameStyleFor(style, shown: on);
    final dim = ink(_dimStyle(theme));
    final isSelected = widget.selected.contains(row.path);
    final tap = widget.enabled ? () => widget.onRowTap(row.path) : null;
    return ControlPressClaim(
      onPressed: tap,
      child: InkWell(
        mouseCursor: AppCursors.press,
        key: ValueKey<String>('import-row-${row.name}${row.extension}'),
        onTap: silentPress(tap),
        child: Container(
          color: isSelected ? AppColors.accent.withValues(alpha: 0.14) : null,
          padding: const EdgeInsets.fromLTRB(
            ImportFileTable._sidePadding,
            _ImportTableMetrics.rowPadV,
            ImportFileTable._sidePadding,
            _ImportTableMetrics.rowPadV,
          ),
          child: _tableLine(
            metrics,
            toggle: switched == null ? null : _switch(row, switched, metrics),
            label: switch (widget.labelOf?.call(row.path)) {
              null => null,
              final said => _label(row, said, on: on),
            },
            name: Row(
              children: [
                Flexible(
                  child: EllipsisText(
                    row.name,
                    key: ValueKey<String>('import-name-${row.path}'),
                    maxLines: 1,
                    style: ink(
                      theme.textTheme.labelSmall?.copyWith(
                        color: isSelected ? AppColors.accent : AppColors.text,
                      ),
                    ),
                  ),
                ),
                Text(row.extension, maxLines: 1, style: dim),
              ],
            ),
            modified: Text(row.modified, style: dim, maxLines: 1),
            size: Text(
              row.size,
              style: dim,
              maxLines: 1,
              textAlign: TextAlign.right,
            ),
            resolution: Text(
              row.resolution,
              key: ValueKey<String>('import-resolution-${row.path}'),
              style: dim,
              maxLines: 1,
              textAlign: TextAlign.right,
            ),
            cell: (column) => _OptionCell(
              column: column,
              path: row.path,
              enabled: widget.enabled,
              targets: importRowsPressedWith(widget.selected, row.path),
            ),
          ),
        ),
      ),
    );
  }

  /// [row]'s switch: the app's boolean, in the box its slot promises, for
  /// every row a press on it speaks for.
  Widget _switch(
    ImportFileRow row,
    ImportRowSwitch switched,
    _ImportTableMetrics metrics,
  ) {
    final switchRows = widget.onSwitched;
    return BooleanDotButton(
      keyValue: 'import-switch-${row.path}',
      tooltip: AppText.strings.imImport,
      value: switched.on,
      size: AppIconButtonBox(
        width: ImportFileTable.switchWidth,
        height: metrics.lineHeight,
        iconSize: 14,
      ),
      onChanged: widget.enabled && !switched.locked && switchRows != null
          ? (bool on) => switchRows(
              importRowsPressedWith(widget.selected, row.path),
              on,
            )
          : null,
    );
  }

  /// [row]'s colour label: the rail's chip, for every row a press on it
  /// speaks for — off and unpressed on a row that makes no row.
  Widget _label(ImportFileRow row, ImportRowLabel said, {required bool on}) {
    final edit = widget.onLabelEdited;
    final pressable = widget.enabled && said.asked && edit != null;
    return IgnorePointer(
      ignoring: !pressable,
      child: LayerMarkChip(
        keyPrefix: 'import',
        layerId: LayerId(row.path),
        mark: said.mark,
        isVisible: on && said.asked,
        onMarkSelected: (_, change) => edit?.call(
          importRowsPressedWith(widget.selected, row.path),
          change,
        ),
      ),
    );
  }

  Widget _scrollbar(BoxConstraints constraints, _ImportTableMetrics metrics) =>
      AppScrollbar(
        axis: Axis.vertical,
        offset: _scroll.hasClients ? _scroll.offset : 0,
        viewportExtent: constraints.maxHeight,
        contentExtent: widget.rows.length * metrics.rowHeight,
        onOffsetChanged: (offset) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(offset);
          }
        },
      );
}

/// Which rows a press on [pressed]'s row speaks for: the [selected] rows
/// when it is one of them, otherwise [pressed] alone — a cell's press, and
/// a row's switch's.
Iterable<String> importRowsPressedWith(Set<String> selected, String pressed) =>
    selected.contains(pressed) ? selected : [pressed];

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
            current: null,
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
    required this.enabled,
    required this.targets,
  });

  final ImportColumn<Object?> column;
  final String path;
  final bool enabled;
  final Iterable<String> targets;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = ValueKey<String>('import-cell-${column.id}-$path');
    if (!column.appliesTo(path)) {
      // Keyed like any other cell: "this question does not apply here" is a
      // state of the cell, not the absence of one.
      return Text(
        '—',
        key: key,
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall?.copyWith(color: theme.disabledColor),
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
    final locked =
        answers.where((option) => column.enabledFor(path, option)).length <=
        1;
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
            current: value,
          );
    final wordStyle = theme.textTheme.labelSmall?.copyWith(
      color: locked ? theme.disabledColor : null,
    );
    final cell = Center(
      child: ControlPressClaim(
        onPressed: press,
        child: InkWell(
          mouseCursor: AppCursors.press,
          key: key,
          // The app's own corner, not a circular one: a cell is a well cut
          // into the row, and every well in this app wears the same shape.
          customBorder: AppShapes.container(AppShapes.wellRadius),
          onTap: silentPress(press),
          child: column.style == ImportColumnStyle.toggle
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The claim above fires the toggle; the ring is only
                    // its look (enabled, or dead when locked) — the app's
                    // one boolean, guide-sym ⑥⑧.
                    BooleanDot(
                      value: value == true,
                      enabled: !locked && enabled,
                      size: _ImportTableMetrics.dotSize,
                    ),
                    const SizedBox(width: _ImportTableMetrics.dotGap),
                    Text(column.cellWordOf(path), style: wordStyle),
                  ],
                )
              : Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _ImportTableMetrics.chipPadH,
                    vertical: _ImportTableMetrics.chipPadV,
                  ),
                  decoration: ShapeDecoration(
                    shape: AppShapes.container(
                      AppShapes.wellRadius,
                      side: BorderSide(
                        color: locked
                            ? theme.dividerColor
                            : AppColors.hairlineStrong,
                      ),
                    ),
                  ),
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
      ),
    );
    // A column that keeps a room ([ImportColumn.keepsRoomFor]) holds its
    // chip to it: a word cut to the room wears the chip the room's own word
    // would, the column's gap left around it — unheld, the cut chip would
    // run from one edge of the column to the other. ⛔Only that column: one
    // measured from its rows' words has nothing longer to hold, and a hold
    // there could only cut a word the measure came a hair short of
    // ([TextMeasure] does not carry the OS's bold-text setting, which a
    // `Text` merges in).
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: column.keepsRoomFor == null
            ? 0
            : _ImportTableMetrics.gap / 2,
      ),
      child: cell,
    );
  }
}

/// One column's [answers], anchored under whatever was pressed — each in
/// the word [wordOf] gives it: the row's, under a row's cell.
void _openColumnPopup(
  BuildContext context, {
  required ImportColumn<Object?> column,
  required List<Object?> answers,
  required Iterable<String> targets,
  required bool Function(Object? value) enabledFor,
  required String Function(Object? value) wordOf,
  required Object? current,
}) {
  final rows = answers;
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
      height: 8.0 + rows.length * rowHeight,
      builder: (context, close) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final value in rows)
            _PopupRow(
              keyValue: 'import-option-${column.id}-${_optionKey(value)}',
              label: wordOf(value),
              height: rowHeight,
              selected: value == current,
              enabled: enabledFor(value),
              onTap: () {
                column.onPick(targets, value);
                close();
              },
            ),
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
