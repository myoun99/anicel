import 'package:flutter/material.dart';

import '../../models/canvas_shape_kind.dart';
import '../../models/frame.dart' show InbetweenMark;
import '../../models/layer_effect.dart' show effectKindsAddedAlone;
import '../../models/app_fx_preset.dart';
import '../brush/brush_tool_state.dart' show CanvasTool, canvasToolShapes;
import '../brush/tool_glyph.dart' show FillGlyph, FillGlyphIcon;
import '../canvas/invert_glyph.dart';
import '../timeline/inbetween_mark_icon.dart';
import '../timeline/layer_kind_icon.dart';
import '../widgets/drawn_icons.dart';
import '../widgets/flip_glyph.dart';
import '../widgets/layered_glyph.dart';
import 'editor_action_registry.dart';

/// THE ICON EACH ACTION WEARS, by its id — ONE place: the action's own
/// button on screen reads it, and so does the shortcut window, its list's
/// row and its keyboard's hover. Null for an action no button of the app
/// shows an icon for, and for one whose face is more than an icon's glyph
/// ([editorActionGlyph]).
///
/// 🗣️the-shortcut-window-shows-each-actions-icon (유저 2026-12-14): 「최대한
/// 아이콘도 보여주는 컨셉 … 키보드 호버하면 툴팁뜨는것에 아이콘+이름 …
/// 아래 목록의 브러시 툴 쪽도 브러시아이콘+브러시 툴」. ⛔The same icon
/// chosen in two places (관제 12-14 01:14): a button that is an action's
/// entrance takes its icon from here, as it takes its name from the
/// registry (`editorActionLabel`). ⛔No icon drawn for this: an action no
/// button wears one for has none here.
///
/// ⚠️It imports no button: the buttons all over the app import it
/// (`no_import_cycles_test.dart`).
IconData? editorActionIcon(String actionId) => _icons[actionId];

/// The face each action's button wears, by its id — its icon
/// ([editorActionIcon]), or the glyph drawn of more than one where its
/// button wears that; sized by the [IconTheme] it stands in, as an [Icon]
/// is. Null where no button shows one.
Widget? editorActionGlyph(String actionId) =>
    _drawn[actionId] ??
    switch (_icons[actionId]) {
      final icon? => Icon(icon),
      null => null,
    };

/// Every action the tables give a face, as often as they give it one —
/// for the test that holds each to the registry, and to one place.
@visibleForTesting
List<String> get actionIdsWithAFace => [..._icons.keys, ..._drawn.keys];

/// The faces drawn of more than one glyph — each action here, and nowhere
/// in [_icons].
final Map<String, Widget> _drawn = {
  // The fill tool's cursor glyph (F-645, [FillGlyph]).
  EditorActionIds.toolFill: const FillGlyphIcon(FillGlyph.tool),
  EditorActionIds.toolFillBucket: const FillGlyphIcon(FillGlyph.tool),
  EditorActionIds.editReplaceColour: const FillGlyphIcon(FillGlyph.withBar),
  EditorActionIds.editReplaceTargetColour: const FillGlyphIcon(
    FillGlyph.withBar,
  ),
  EditorActionIds.selectionInvertInCanvas: const InvertGlyph(
    wall: Icons.crop_square,
  ),
  EditorActionIds.selectionInvert: const InvertGlyph(wall: Icons.crop_free),
  // The pill's ▲▼◀▶ (I-200): ONE triangle turned clockwise four ways.
  // ⛔Not the shut-twirl glyph for ▶: that glyph is the one twirl's
  // (`one_twirl_test`).
  for (final (id, turns) in const [
    (EditorActionIds.selectionNudgeUp, 0),
    (EditorActionIds.selectionNudgeDown, 2),
    (EditorActionIds.selectionNudgeLeft, 3),
    (EditorActionIds.selectionNudgeRight, 1),
  ])
    id: RotatedBox(quarterTurns: turns, child: const Icon(Icons.arrow_drop_up)),
  EditorActionIds.transformFlipHorizontal: flipGlyph(horizontal: true),
  EditorActionIds.transformFlipVertical: flipGlyph(horizontal: false),
  EditorActionIds.canvasFlipHorizontal: flipGlyph(horizontal: true),
  EditorActionIds.canvasFlipVertical: flipGlyph(horizontal: false),
  EditorActionIds.frameSelectRowSpan: const LayeredGlyph(DrawnIcons.rowSpan),
};

/// The icon a shape tile wears — under every tool that speaks the shape
/// (the tool library's tiles), and so every action that presses one.
IconData canvasShapeIcon(CanvasShapeKind shape) => switch (shape) {
  CanvasShapeKind.rect => Icons.crop_square,
  CanvasShapeKind.ellipse => Icons.circle_outlined,
  CanvasShapeKind.regularPolygon => Icons.pentagon_outlined,
  CanvasShapeKind.lasso => Icons.gesture,
  CanvasShapeKind.polygon => Icons.polyline_outlined,
  CanvasShapeKind.line => Icons.horizontal_rule,
};

/// The effect rows' one icon — every effect and preset the timeline's
/// effects menu adds.
const IconData _effect = DrawnIcons.effects;

/// The one glyph a column's SOLO row wears — and the rail's solo, the
/// layers' own.
///
/// 🗣️유저 2026-12-31 (icons-say-what-they-open-Q4): 「솔로는 5로하자. 3은
/// 레이어라는 인상이 너무 강해. 하나만 본다는 인상보다」 — an eye and one line.
const IconData _solo = DrawnIcons.solo;

/// The ＋ of every action that adds. Its accent (유저 2026-08-10: 「＋가있는
/// 모든곳. 공통적으로」) is the button's to paint — each button that reads
/// one of these wears AppColors.addGlyph or `accent: true`, which
/// add_glyph_accent_test holds it to. The shortcut window's list and a
/// key's tooltip name it among peers, as a menu row does, and do not.
const IconData _add = Icons.add;

final Map<String, IconData> _icons = {
  // Playback (playback_transport_controls.dart) — the resting face of the
  // ones that turn while they run.
  EditorActionIds.playbackToggle: Icons.play_arrow,
  EditorActionIds.playbackToStart: Icons.skip_previous,
  EditorActionIds.playbackLoopToggle: Icons.repeat,
  EditorActionIds.voiceRecordToggle: Icons.mic,
  // The rail (workspace_rail.dart).
  EditorActionIds.undo: Icons.undo,
  EditorActionIds.redo: Icons.redo,
  EditorActionIds.selectionDeselect: Icons.deselect,
  // 🗣️the-shortcut-window-shows-each-actions-icon-Q1 a (유저 2026-12-14):
  // 「둘 다 ✓」 — the rail wore ⏎ and the pill under a box ✓; both ✓.
  EditorActionIds.confirm: Icons.check,
  EditorActionIds.onionSkinToggle: DrawnIcons.onionSkin,
  EditorActionIds.layerVisibilitySolo: _solo,
  // Shared edit (timeline_pill_buttons.dart).
  EditorActionIds.editCut: Icons.content_cut,
  EditorActionIds.editCopy: Icons.content_copy,
  EditorActionIds.editPasteLinked: Icons.link,
  EditorActionIds.editPasteIndependent: Icons.content_paste,
  EditorActionIds.editUnlink: Icons.link_off,
  EditorActionIds.editDelete: Icons.delete_outline,
  EditorActionIds.editDuplicate: Icons.control_point_duplicate,
  EditorActionIds.editMerge: Icons.merge,
  EditorActionIds.editInstance: Icons.edit_outlined,
  EditorActionIds.editAutoName: Icons.format_list_numbered,
  // Colour edit (colour_edit_rows.dart).
  EditorActionIds.editDeleteColour: Icons.format_color_reset,
  EditorActionIds.editKeepColour: DrawnIcons.keepColour,
  EditorActionIds.editClearPixels: Icons.cleaning_services_outlined,
  EditorActionIds.editBinarize: Icons.contrast,
  EditorActionIds.editCutPixels: Icons.content_cut,
  EditorActionIds.editCopyPixels: Icons.content_copy,
  EditorActionIds.editPastePixelsAbove: Icons.flip_to_front,
  EditorActionIds.editPastePixelsBelow: Icons.flip_to_back,
  // File (editor_top_strip.dart).
  EditorActionIds.fileNew: Icons.note_add_outlined,
  EditorActionIds.fileOpen: Icons.file_open_outlined,
  EditorActionIds.fileOpenFolder: Icons.folder_open_outlined,
  EditorActionIds.fileSave: Icons.save_outlined,
  EditorActionIds.fileBackUpFailedCopy: Icons.backup_outlined,
  EditorActionIds.fileExport: Icons.save_alt,
  // The tools (tools_panel.dart).
  EditorActionIds.toolBrush: Icons.brush_outlined,
  EditorActionIds.toolEraser: DrawnIcons.eraser,
  EditorActionIds.toolEyedropper: Icons.colorize_outlined,
  EditorActionIds.toolText: Icons.title,
  EditorActionIds.toolShape: Icons.category_outlined,
  // Lines to one point: the tool sets up the guides, and the guides steer
  // the brush.
  EditorActionIds.toolGuide: DrawnIcons.guide,
  EditorActionIds.toolSelect: Icons.highlight_alt_outlined,
  EditorActionIds.toolTransform: DrawnIcons.transform,
  // Scissors: the user's own word for this tool is 잘라내기, and the glyph
  // should say that even though the source survives.
  EditorActionIds.toolCut: DrawnIcons.cutOut,
  // Their tiles (tool_library_panel.dart).
  for (final verb in CanvasTool.values)
    for (final shape in canvasToolShapes(verb))
      shapeTileActionId(verb, shape): canvasShapeIcon(shape),
  EditorActionIds.toolTransformNormal: DrawnIcons.transformNormal,
  EditorActionIds.toolTransformFree: Icons.transform,
  EditorActionIds.toolTransformMesh: Icons.grid_4x4,
  EditorActionIds.toolCutWhole: DrawnIcons.cutOutWhole,
  EditorActionIds.toolCutStamp: Icons.approval_outlined,
  // The text tool's settings (text_tool_settings.dart).
  EditorActionIds.textDeleteText: Icons.delete_outline,
  EditorActionIds.textCentreAcross: Icons.align_horizontal_center,
  EditorActionIds.textCentreDown: Icons.align_vertical_center,
  // The guide panel's adds (guide_panels.dart).
  EditorActionIds.guideAddSymmetry: _add,
  EditorActionIds.guideAddPerspective: _add,
  // The transform box's pill (canvas_target_pill.dart).
  EditorActionIds.selectionTransformCancel: Icons.close,
  // The view (viewport_bottom_bar_build.dart).
  EditorActionIds.canvasRotateCcw: Icons.rotate_left,
  EditorActionIds.canvasRotateCw: Icons.rotate_right,
  EditorActionIds.canvasStraighten: Icons.refresh,
  EditorActionIds.canvasFit: Icons.fit_screen,
  EditorActionIds.canvasResetView: Icons.crop_free,
  EditorActionIds.canvasZoomIn: Icons.zoom_in,
  EditorActionIds.canvasZoomOut: Icons.zoom_out,
  EditorActionIds.cameraViewToggle: Icons.videocam_outlined,
  // The frame pill (timeline_pill_buttons.dart).
  EditorActionIds.frameNewDrawing: _add,
  EditorActionIds.layerAdd: _add,
  EditorActionIds.layerColorToggle: Icons.tonality,
  EditorActionIds.frameBlankExposure: Icons.close,
  EditorActionIds.frameToggleMarkOne: inbetweenMarkIcon(InbetweenMark.one),
  EditorActionIds.frameToggleMarkTwo: inbetweenMarkIcon(InbetweenMark.two),
  EditorActionIds.frameMarkEvery: markEveryIcon,
  EditorActionIds.frameBlockMarker: Icons.bookmark,
  EditorActionIds.timelinePushBlocks: DrawnIcons.pushBlocks,
  EditorActionIds.timelinePullBlocks: DrawnIcons.pullBlocks,
  EditorActionIds.frameAutoCreate: DrawnIcons.autoFrame,
  // The timeline bar (timeline_view_cluster.dart · press_menu.dart ·
  // timeline_panel.dart).
  EditorActionIds.timelineZoomFit: Icons.fit_screen,
  EditorActionIds.rulerMarkerEdit: Icons.bookmark_add_outlined,
  EditorActionIds.timelineOrientationToggle: Icons.swap_horiz,
  // The cut pill (cut_command_group.dart).
  EditorActionIds.cutNew: _add,
  EditorActionIds.cutRename: Icons.drive_file_rename_outline,
  // ⚠️Mine: the row names people, where it wore the sliders of a setting.
  EditorActionIds.cutStaff: Icons.people_outline,
  // ⚠️Mine (F-633): the row wore no glyph while it was a number.
  EditorActionIds.cutEndLine: Icons.last_page,
  EditorActionIds.cutCanvasSize: Icons.aspect_ratio,
  EditorActionIds.cutCreateLinked: Icons.link,
  EditorActionIds.cutConvertLinked: Icons.add_link,
  EditorActionIds.cutSplitIntoOneProject: Icons.open_in_new,
  EditorActionIds.cutSplitEachIntoAProject: Icons.call_split,
  // The layer and frame menus (timeline_bar_menus.dart).
  EditorActionIds.layerRename: Icons.drive_file_rename_outline,
  EditorActionIds.layerDetach: Icons.link_off,
  for (final kind in addLayerKinds)
    addLayerKindActionId(kind): layerKindIcon(kind),
  EditorActionIds.layerAttachFreeAbove: DrawnIcons.attachFreeAbove,
  EditorActionIds.layerAttachFreeBelow: DrawnIcons.attachFreeBelow,
  EditorActionIds.layerAttachSyncedAbove: DrawnIcons.attachSyncedAbove,
  EditorActionIds.layerAttachSyncedBelow: DrawnIcons.attachSyncedBelow,
  EditorActionIds.frameStripLeadingZeros: Icons.exposure_zero,
  for (final preset in AppFxPreset.values)
    appFxPresetActionId(preset): _effect,
  EditorActionIds.effectPresetsManage: Icons.settings_outlined,
  EditorActionIds.effectsFromProject: Icons.file_open_outlined,
  EditorActionIds.layerColorPresetsManage: Icons.settings_outlined,
  for (final kind in effectKindsAddedAlone) addEffectActionId(kind): _effect,
  // The layer header's legend (timeline_legend_menus.dart).
  RailLegendActionIds.pinCamera: Icons.push_pin_outlined,
  RailLegendActionIds.sectionCamera: Icons.videocam_outlined,
  RailLegendActionIds.pinSe: Icons.push_pin_outlined,
  RailLegendActionIds.sectionSe: Icons.music_note_outlined,
  RailLegendActionIds.sectionConteWords: Icons.notes_outlined,
  RailLegendActionIds.sheetAllOn: DrawnIcons.timesheet,
  RailLegendActionIds.sheetAllOff: DrawnIcons.timesheet,
  RailLegendActionIds.soloSheet: _solo,
  RailLegendActionIds.markFilterClear: Icons.filter_alt_off_outlined,
  RailLegendActionIds.takeFilterClear: Icons.filter_alt_off_outlined,
  RailLegendActionIds.clipClear: Icons.layers_clear_outlined,
  RailLegendActionIds.soloClip: _solo,
  RailLegendActionIds.matteClear: Icons.layers_clear_outlined,
  RailLegendActionIds.soloMatte: _solo,
  RailLegendActionIds.soloFx: _solo,
  RailLegendActionIds.onionOnDisplayed: DrawnIcons.onionSkin,
  RailLegendActionIds.onionOpenPanel: Icons.open_in_new,
  RailLegendActionIds.eyeShowAll: Icons.visibility,
  RailLegendActionIds.eyeHideAll: Icons.visibility_off_outlined,
  // Settings (editor_top_strip.dart · project_settings_menu.dart).
  EditorActionIds.workSettings: Icons.theaters_outlined,
  EditorActionIds.projectFrameRate: Icons.speed_outlined,
  EditorActionIds.projectAudioRate: Icons.graphic_eq,
  EditorActionIds.projectCameraSize: Icons.videocam_outlined,
  EditorActionIds.projectPlaybackMode: Icons.slow_motion_video_outlined,
  EditorActionIds.projectSeLinesRead: Icons.translate,
  EditorActionIds.keyboardShortcuts: Icons.keyboard_outlined,
  EditorActionIds.preferences: DrawnIcons.toolSettings,
  EditorActionIds.about: Icons.info_outline,
  EditorActionIds.sendFeedback: Icons.feedback_outlined,
  EditorActionIds.debugWindow: Icons.query_stats_outlined,
  // Panels (editor_top_strip.dart).
  EditorActionIds.toolRailOnRight: DrawnIcons.toolRailRight,
  EditorActionIds.regionOnTop: DrawnIcons.regionOnTop,
  EditorActionIds.brushBar: DrawnIcons.brushBar,
  EditorActionIds.railToolsOnly: DrawnIcons.tools,
  EditorActionIds.fullScreen: Icons.fullscreen,
  EditorActionIds.resetLayout: Icons.restart_alt,
};

/// The face [action] wears where the shortcut window names it: the table's
/// ([editorActionGlyph]), or the one the workspace told of with it — a
/// panel's, its tab's ([EditorActionDefinition.icon]). Null where neither
/// says one.
Widget? editorActionFaceOf(EditorActionDefinition action) =>
    editorActionGlyph(action.id) ??
    switch (action.icon) {
      final icon? => Icon(icon),
      null => null,
    };

/// [action]'s face in the room of one at [size] — the room kept where it
/// has none, so every name it stands before starts at one place (the app's
/// no-UI-that-pops-into-existence rule). With no [action] — a list's
/// heading — only the room, so the heading's words start where its rows'
/// do.
class ActionIconSlot extends StatelessWidget {
  const ActionIconSlot(this.action, {super.key, this.size = 18});

  final EditorActionDefinition? action;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: IconTheme.merge(
      data: IconThemeData(size: size),
      child: switch (action) {
        final action? => editorActionFaceOf(action),
        null => null,
      } ?? const SizedBox.shrink(),
    ),
  );
}

/// [action]'s face as a letter of the line it stands in — at the
/// [IconTheme] there, which a tooltip's box sets to its words' size and
/// colour — and a space after it; nothing where it has none.
InlineSpan actionIconSpan(EditorActionDefinition action) => switch (
  editorActionFaceOf(action)
) {
  final glyph? => TextSpan(
    children: [
      WidgetSpan(alignment: PlaceholderAlignment.middle, child: glyph),
      const TextSpan(text: ' '),
    ],
  ),
  null => const TextSpan(),
};
