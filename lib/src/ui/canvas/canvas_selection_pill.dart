import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/point_bounds.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart';
import '../../services/canvas_selection.dart';
import '../../services/canvas_selection_region.dart';
import '../brush/canvas_selection_commands.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionGlyph;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../sliced_value_listenable_builder.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/panel_flyout.dart';
import 'canvas_target_pill.dart';
import 'canvas_viewport_offset.dart';

/// A menu's rows that the pill under a finished selection lays out as
/// buttons of its own ([CanvasSelectionPill.rows]): [rows] as the menu
/// builds them, [closed] told when a row's own window goes with nothing
/// chosen, and [news] with [gates] what the buttons are built again for —
/// the gates' answer, asked when the news arrives.
typedef SelectionPillRows = ({
  List<PanelFlyoutEntry> Function(BuildContext context) rows,
  VoidCallback closed,
  Listenable news,
  Object Function() gates,
});

/// The four slides of the picture inside the marquee (I-200), in the
/// pill's order — 「상 · 하 · 좌 · 우 (TVP 와 같게)」: a canvas pixel each way,
/// each an action of its own (I-40).
enum SelectionNudgeWay {
  up(0, -1, EditorActionIds.selectionNudgeUp),
  down(0, 1, EditorActionIds.selectionNudgeDown),
  left(-1, 0, EditorActionIds.selectionNudgeLeft),
  right(1, 0, EditorActionIds.selectionNudgeRight);

  const SelectionNudgeWay(this.dx, this.dy, this.actionId);

  final int dx;
  final int dy;

  final String actionId;

  /// The button's name, and the wait window's while its slide lands.
  String get label => editorActionLabel(actionId);
}

/// The picture inside the marquee slid [way], the marquee staying where it
/// is ([CanvasSelectionPill.nudge]).
typedef SelectionNudge = void Function(SelectionNudgeWay way);

/// The ▲▼◀▶ — 「상 · 하 · 좌 · 우 (TVP 와 같게)」 (I-200) — each press one undo
/// ([nudge]), each an action (I-40): the selection pill's, and the shared
/// pill's (🗣️I-239, 유저 2027-01-02: 「버튼 법 통일」). Null: refused.
///
/// Rows, as a press menu lists the shared pill's (I-188).
List<PanelFlyoutItem> selectionNudgeRows({
  required String keyPrefix,
  required SelectionNudge? nudge,
}) => [
  for (final way in SelectionNudgeWay.values)
    PanelFlyoutItem(
      keyValue: '$keyPrefix-nudge-${way.name}',
      shortcuts: [way.actionId],
      label: way.label,
      glyph: editorActionGlyph(way.actionId),
      enabled: nudge != null,
      onSelected: () => nudge?.call(way),
    ),
];

/// The pill under a finished selection: 선택 해제 · 캔버스 안 선택 반전 ·
/// 캔버스 밖도 선택 반전 · 안티앨리어스, side by side.
///
/// 🗣️I-165 (유저 2026-11-05): 「선택된 상태. 도구에서 선택도구사용해서
/// 선택이 완료된 상태에서 변형도구처럼 아래에 알약으로 버튼배치. 내용은
/// 선택해제버튼, 캔버스 안/밖 선택반전, 안티앨리어스 적용/미적용 버튼.」
///
/// Each is a door the app already had, pressed as it is there: the rail's
/// 선택 해제 and its key ([CanvasSelectionCommands.deselect]), the Select
/// tool's settings' two walls (I-108) and their keys
/// ([CanvasSelectionCommands.invertSelection]), and the settings'
/// 안티앨리어스 switch ([maskOptions]). Right of them, the rows the host hands
/// in ([rows]).
///
/// 🗣️I-200 (유저 2026-12-08, through 관제): the four that slide the
/// picture inside the marquee a pixel, LEFTMOST ([selectionNudgeRows]).
///
/// 🗣️the-selections-pill-stays-with-any-tool (유저 2026-12-25): it is up for
/// as long as something is selected, whatever tool is in hand — among the
/// Select tool's own layer (`CanvasSelectionLayer.selectionPill`), and over
/// a tool with none of its own as a control over the canvas
/// (`BrushCanvasPanel`), so a press on it never reaches that tool.
class CanvasSelectionPill extends StatelessWidget {
  const CanvasSelectionPill({
    super.key,
    required this.selection,
    required this.viewport,
    required this.pasteboard,
    this.commands,
    this.maskOptions,
    this.onMaskOptionsChanged,
    this.rows,
    this.nudge,
  });

  /// What is selected — the pill stands under it ([_target]).
  final CanvasSelectionRegion selection;

  /// The view it is shown through.
  final CanvasViewport viewport;

  /// How far 캔버스 밖도 선택 반전 reaches.
  final PasteboardWall pasteboard;

  final CanvasSelectionCommands? commands;

  /// The Select tool's mask knobs (R26 #16) — the select tile's own
  /// (I-190-Q8) — whose 안티앨리어스 the pill shows and turns through
  /// [onMaskOptionsChanged] (I-165). Null: that button is refused.
  final ValueListenable<SelectionMaskOptions>? maskOptions;

  /// Where the pill's 안티앨리어스 writes [maskOptions]. Null: refused.
  final ValueChanged<SelectionMaskOptions>? onMaskOptionsChanged;

  /// The rows the pill lays out right of its own four — the 색 편집 list's,
  /// where the host has one (I-191). Null: the pill wears its four alone.
  final SelectionPillRows? rows;

  /// What the pill's ▲▼◀▶ press (I-200) — the host's slide of the picture
  /// inside the marquee. Null: refused.
  final SelectionNudge? nudge;

  @override
  Widget build(BuildContext context) {
    final commands = this.commands;
    VoidCallback? invert(InvertReach reach) => commands == null
        ? null
        : () => commands.invertSelection(pasteboard: pasteboard, reach: reach);
    final mask = maskOptions;
    return CanvasTargetPill(
      keyValue: 'selection-pill',
      target: _target(),
      children: [
        for (final row in selectionNudgeRows(
          keyPrefix: 'selection-pill',
          nudge: nudge,
        ))
          flyoutRowButton(row),
        AppIconButton(
          keyValue: 'selection-pill-deselect',
          shortcuts: const [EditorActionIds.selectionDeselect],
          tooltip: editorActionLabel(EditorActionIds.selectionDeselect),
          icon: editorActionGlyph(EditorActionIds.selectionDeselect)!,
          onPressed: commands?.deselect,
        ),
        AppIconButton(
          keyValue: 'selection-pill-invert-in-canvas',
          shortcuts: const [EditorActionIds.selectionInvertInCanvas],
          tooltip: editorActionLabel(EditorActionIds.selectionInvertInCanvas),
          icon: editorActionGlyph(EditorActionIds.selectionInvertInCanvas)!,
          onPressed: invert(InvertReach.canvas),
        ),
        AppIconButton(
          keyValue: 'selection-pill-invert',
          shortcuts: const [EditorActionIds.selectionInvert],
          tooltip: editorActionLabel(EditorActionIds.selectionInvert),
          icon: editorActionGlyph(EditorActionIds.selectionInvert)!,
          onPressed: invert(InvertReach.pasteboard),
        ),
        if (mask == null)
          pillAntiAliasButton('selection-pill-anti-alias', on: false)
        else
          ValueListenableBuilder(
            valueListenable: mask,
            builder: (context, options, _) => pillAntiAliasButton(
              'selection-pill-anti-alias',
              on: options.antiAlias,
              onChanged: switch (onMaskOptionsChanged) {
                final turn? => (on) => turn(options.copyWith(antiAlias: on)),
                null => null,
              },
            ),
          ),
        if (rows case final rows?) _rowButtons(rows),
      ],
    );
  }

  /// What the pill stands under: [selection] on the screen — where the
  /// transform box's pill stands over the same selection.
  Rect _target() {
    final bounds = selection.selectedBounds;
    return pointsBounds([
      for (final (x, y) in [
        (bounds.left, bounds.top),
        (bounds.right, bounds.top),
        (bounds.right, bounds.bottom),
        (bounds.left, bounds.bottom),
      ])
        viewport.canvasToViewportOffset(CanvasPoint(x: x, y: y)),
    ]);
  }

  /// [rows]' items as the pill's buttons ([flyoutRowButton]): a row that runs
  /// as it is pressed runs so, and a row with a knob opens a window of that
  /// one row — its bar and preview at its end — whose going unchosen is
  /// [SelectionPillRows.closed]'s.
  ///
  /// 🗣️I-191 (유저 2026-12-03, through 관제): 「색 편집항목은 색편집버튼을
  /// 누른거마냥 팝오버를 뜨게하는게아니고, 버튼 쭉 나열하되, 추가 조작이
  /// 필요한항목만 눌러서 추가 팝오버 띄우도록」 — ⛔no button that opens the
  /// whole list. The rows and what they run are the menu's own; the canvas
  /// selection is already what their verbs work on, so nothing here aims
  /// them.
  Widget _rowButtons(SelectionPillRows rows) =>
      SlicedListenableBuilder<Object>(
        listenable: rows.news,
        slice: rows.gates,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The colour convert wears its row's barred bucket (F-645).
            for (final row in rows.rows(context).whereType<PanelFlyoutItem>())
              flyoutRowButton(
                row,
                keyValue: 'selection-pill-${row.keyValue}',
                onWindowClosed: rows.closed,
              ),
          ],
        ),
      );
}
