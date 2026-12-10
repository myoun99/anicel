import 'package:flutter/material.dart';

import '../input/control_press_claim.dart' show PressFire, PressFireScope;
import '../text/app_strings.dart';
import '../theme/app_theme.dart' show AppCursors;
import '../timeline/layer_label_controls.dart' show RailSwipeColumnPointer;
import '../timeline/rail_column_swipe.dart'
    show RailColumnSwipe, railRowsAlong;
import '../timeline/timeline_frame_scrub.dart'
    show TimelineFrameScrub, TimelineFrameScrubArea;
import '../timeline/timeline_row_edges.dart' show TimelineRowEdges;
import '../timeline/timeline_visible_range.dart' show TimelineVisibleRange;
import '../widgets/app_icon_button.dart';
import '../widgets/boolean_dot.dart';
import 'export_list_sheet.dart';

/// A switch's cell over its block: [width] by [height], with [hairline]
/// under its button where the cell is a line of a list.
typedef ExportCelsSwitchCell = ({
  double width,
  double height,
  Border? hairline,
});

/// THE SWITCHES OF A ROW'S FILES (F-688) — [sheets] of row [rowId] along
/// [axis], a [cell] each: a press turns its file off or back on at once,
/// and a drag from it paints the files it crosses to match — the layer
/// rail's sweep ([RailColumnSwipe]), the import window's switches' too. A
/// row's files are its rows: one sweep runs along one row.
///
/// 🗣️F-688 (유저 2026-12-10): 「위에는 불리언 버튼 넣어서 그게 기존 블록
/// 출력/비출력을 전환하는버튼 … 윗줄의 출력 전환버튼은누르고 드래그로
/// 레이어 버튼 일괄조작처럼 통일해서 일괄로 비출력전환같은거 가능하게」.
class ExportCelsSheetSwitches extends StatelessWidget {
  const ExportCelsSheetSwitches({
    super.key,
    required this.rowId,
    required this.sheets,
    required this.axis,
    required this.cell,
    required this.sheetNow,
    required this.onSwitched,
  });

  final String rowId;
  final List<ExportListSheet> sheets;
  final Axis axis;
  final ExportCelsSwitchCell cell;

  /// The row's file [sheetId] as things stand NOW — what a drag from a
  /// switch reads as it paints: a quick hand's press and first step come in
  /// one frame, the press has written by then, and [sheets] are still what
  /// the row was built with (`RailColumnSwipe`'s live columns).
  final ExportListSheet? Function(String sheetId) sheetNow;

  /// A file's switch pressed, or painted by a drag from another: its file
  /// turned off, or back on, or told why it can be none. Null while an
  /// export runs.
  final ValueChanged<ExportListSheet>? onSwitched;

  @override
  Widget build(BuildContext context) {
    final switched = onSwitched;
    final ids = [for (final sheet in sheets) sheet.idValue];
    return RailColumnSwipe<String>(
      axis: axis,
      columns: [
        if (switched != null)
          (
            column: _switchColumn,
            valueOf: (id) => switch (sheetNow(id)) {
              final sheet? when sheet.planned => sheet.written,
              _ => null,
            },
            toggle: (id) {
              if (sheetNow(id) case final sheet?) {
                switched(sheet);
              }
            },
          ),
      ],
      rowsIn: (from, to) => railRowsAlong<String>(
        from: from,
        to: to,
        edges: TimelineRowEdges.uniform(
          ids.length,
          axis == Axis.horizontal ? cell.width : cell.height,
        ),
        built: TimelineVisibleRange(
          startIndex: 0,
          endIndexExclusive: ids.length,
        ),
        rowAt: (index) => (row: ids[index], id: ids[index]),
      ),
      // 「레이어 쪽 버튼은 탭다운」: a switch a sweep starts from acts on the
      // press, so the press has written what the sweep spreads.
      child: PressFireScope(
        fireOn: PressFire.down,
        child: Flex(
          direction: axis,
          mainAxisSize: MainAxisSize.min,
          children: [for (final sheet in sheets) _cell(sheet, switched)],
        ),
      ),
    );
  }

  /// [sheet]'s switch: the app's boolean over whether its file is written
  /// — a file that can be none says why, as its block did when it was the
  /// press.
  Widget _cell(ExportListSheet sheet, ValueChanged<ExportListSheet>? switched) {
    final hairline = cell.hairline;
    return Container(
      height: cell.height,
      decoration: hairline == null ? null : BoxDecoration(border: hairline),
      child: RailSwipeColumnPointer(
        column: _switchColumn,
        child: BooleanDotButton(
          keyValue: 'export-cels-output-$rowId-${sheet.idValue}',
          tooltip: AppText.strings.exExport,
          value: sheet.written,
          size: AppIconButtonBox(
            width: cell.width,
            height: cell.height - (hairline?.dimensions.vertical ?? 0),
            iconSize: 12,
          ),
          onChanged: switched == null ? null : (_) => switched(sheet),
        ),
      ),
    );
  }
}

/// The column a file's switch stands in — what a drag from one sweeps.
const Object _switchColumn = #exportCelsOutput;

/// THE BLOCKS OF A ROW (F-688) — [count] of them along [axis], a
/// [cellExtent] each, in the [viewportKey] box that [scroll] scrolls:
/// pressed and dragged as a ruler is, by its scrub ([TimelineFrameScrub]),
/// the press showing the block under it at once ([onShown]) and a drag
/// each block it comes to. The strip's end does not grow: an edge pan
/// holds to the blocks there are.
///
/// 🗣️F-688 (유저 2026-12-10): 「아래는 기존블럭이랑 같은디자인에,
/// 누르면 해당 블럭위치 이동같은것 … 아랫줄 블럭 추가기능으로 룰러
/// 드래그하듯이 드래그하면 여러블럭 이동하는느낌」.
class ExportCelsSheetBar extends StatefulWidget {
  const ExportCelsSheetBar({
    super.key,
    required this.axis,
    required this.viewportKey,
    required this.scroll,
    required this.cellExtent,
    required this.count,
    required this.onShown,
    required this.child,
  });

  final Axis axis;
  final GlobalKey viewportKey;
  final ScrollController scroll;
  final double cellExtent;
  final int count;

  /// The block at an index shown — an index the scrub holds to [count].
  /// Null while an export runs: the strip takes no press.
  final ValueChanged<int>? onShown;

  final Widget child;

  @override
  State<ExportCelsSheetBar> createState() => _ExportCelsSheetBarState();
}

class _ExportCelsSheetBarState extends State<ExportCelsSheetBar> {
  late final TimelineFrameScrub _scrub = TimelineFrameScrub(
    axis: widget.axis,
    viewportKey: widget.viewportKey,
    controller: widget.scroll,
    sinks: () => (selected: _show, scrubbed: _show, ended: null, pressed: null),
    frameCellExtent: () => widget.cellExtent,
    renderedFrameCount: () => widget.count,
    scrolledFrameOffset: () =>
        widget.scroll.hasClients ? widget.scroll.offset : 0,
    runway: null,
    // What moves the blocks under a still pointer: their scroll.
    hoverMoves: widget.scroll,
  );

  void _show(int index) => widget.onShown?.call(index);

  @override
  void dispose() {
    _scrub.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onShown == null) {
      return widget.child;
    }
    return MouseRegion(
      cursor: AppCursors.press,
      child: TimelineFrameScrubArea(scrub: _scrub, child: widget.child),
    );
  }
}
