import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_kind.dart';
import '../input/held_press.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import '../theme/app_theme.dart' show AppColors;
import '../timeline/axis_turn.dart' show alongBox;
import '../timeline/layer_color_dots.dart' show LayerColorDots, LayerColorOf;
import '../timeline/layer_label_controls.dart';
import '../timeline/layer_opacity_field.dart' show layerRailBarHeightIn;
import '../timeline/layer_rail_columns.dart';
import '../timeline/layer_row_cel.dart';
import '../timeline/layer_row_on_two_lines.dart';
import '../timeline/rail_eyes.dart';
import '../timeline/rail_row_presses.dart';
import '../timeline/row_picture.dart';
import '../timeline/timeline_block_look.dart'
    show timelineBlockLook, timelineBlockStateOf;
import '../timeline/timeline_double_tap.dart'
    show timelineLabelDoubleTapDetector;
import '../timeline/timeline_layer_controls_row.dart'
    show LayerBlendSteps, chipsStandOn, layerRowPlate, layerRowSays;
import '../widgets/clip_button.dart';
import '../widgets/drag_chip.dart' show DragChipItem;
import '../widgets/ellipsis_text.dart';
import '../widgets/field_slider.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/named.dart';
import '../widgets/row_plate.dart';
import '../widgets/tick_layer.dart';

/// How a row under a layer reads now: whether it is the one stood on, so the
/// canvas draws on this very picture; and whether a picture is [drawn] in
/// it, as the timeline says of the cel's block.
typedef LayerCelStand = ({bool drawn, bool stood});

/// What stands on a row under a layer: a [cel] of it, or what stands [at] a
/// place in that cel.
typedef LayerCelFace = ({
  Layer layer,
  /// Null for the place of the one the row stands on, where it has none.
  CelFirstShown? cel,
  CelNodePlace at,

  /// What is inside the cel there — null on the cel's own row.
  CelLayerNode? node,

  /// The name written now: the cel's as its block writes it, or what the
  /// layer inside it is called.
  String Function() nameOf,

  /// How it is laid, and whether what it stands in is shut.
  CelLaying laying,
  bool hiddenAbove,

  /// Whether what the cel holds passes through ([LayerBlendModeChip.passes]).
  bool passes,

  /// Its twirl — null where it holds nothing to list.
  ({bool open, VoidCallback turn})? twirl,
});

/// How the panel stands every row under a layer.
typedef LayerCelLook = ({
  /// The pictures drawn beside the names — the row's own.
  RowPictures? pictures,
  double pictureHeight,

  /// Whether the layers' rows stand on two lines ([LayerRowCel.twoLines]),
  /// and this with them.
  bool twoLines,
  Size size,
  LayerRailColumnWidths columns,
  LayerRailOptionalColumns optionalColumns,

  /// What says the name and the stand may answer another way.
  Listenable moves,

  /// Whether it is its contents and no ground, as every row of a folded
  /// panel over the artwork is (`TimelineLayerControlsRow.chromeless`).
  bool chromeless,
});

/// What a press on the row does.
typedef LayerCelHands = ({
  VoidCallback pick,
  VoidCallback? settled,
  bool Function(BuildContext context, HeldPress held) menu,

  /// What a double click on it does, asked at the first press.
  VoidCallback Function(BuildContext context) doubleClick,

  /// Opens the window of one of the two colours it shows in.
  void Function(BuildContext anchorContext, LayerColorOf ofThePair) openColor,

  /// Lays it as said of how it is laid now: [show] while the hand is still
  /// on it, [lay] for good.
  void Function(CelLaying Function(CelLaying now) laid) show,
  void Function(CelLaying Function(CelLaying now) laid) lay,
});

/// The button a line of [face] has in [column] — whether it is on and what a
/// press turns, the line laid by [lay] — or null where it has none: the row's
/// own, and what a sweep down the column turns.
({bool on, VoidCallback turn})? layerCelButtonIn(
  RailSwipeColumn column,
  LayerCelFace face,
  void Function(CelLaying Function(CelLaying now) laid) lay,
) => switch (column) {
  RailSwipeColumn.laneToggle => switch (face.twirl) {
    (:final open, :final turn) => (on: open, turn: turn),
    null => null,
  },
  // A cel clips to nothing: its row does.
  RailSwipeColumn.clip when face.node != null => (
    on: face.laying.clipsToBelow,
    turn: () => lay(
      (now) => now.withClip(clips: !face.laying.clipsToBelow),
    ),
  ),
  RailSwipeColumn.visibility when face.cel != null => (
    on: face.laying.isVisible,
    turn: () => lay(
      (now) => now.withEye(isVisible: !face.laying.isVisible),
    ),
  ),
  _ => null,
};

/// One row under a layer, in the layer panel — a cel, 🗣️유저 2026-12-29:
/// 「모든 장이 보이게하는 모드 … A라는 큰 셀이 젤 위에 있고, A1 A2 이렇게
/// 클튜처럼 각 셀들 있고」, or a layer inside one, the same day: 「이너레이어에도
/// 눈,불투명도,합성 다 존재하게 하고싶음. 그러고 셀에도 있게」.
///
/// It stands in the layer row's columns ([layerRailLeadingCells],
/// [layerRailTrailingCells]) and wears its very controls. What only a row
/// of the timeline has — fx, a matte, onion skin, a sheet column — keeps its
/// place empty.
class LayerCelRow extends StatelessWidget {
  const LayerCelRow({
    super.key,
    required this.face,
    required this.look,
    required this.standOf,
    required this.hands,
  });

  final LayerCelFace face;
  final LayerCelLook look;
  final LayerCelStand Function() standOf;
  final LayerCelHands hands;

  /// `…-<layer>-<cel>`, and the place in the cel after it.
  String get _id =>
      [face.layer.id, face.cel?.cel ?? 'none', ...face.at].join('-');

  /// Whether there is anything here to lay.
  bool get _live => face.cel != null;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: look.size,
    child: TickLayer(
      child: railRowPresses(
        onMenu: hands.menu,
        child: InstantTapRegion(
          // The press picks, as a layer's row does (T10).
          pressSeeksFor: AppInput.timelineCellPressSeeks,
          behavior: HitTestBehavior.opaque,
          onTap: (_) => hands.pick(),
          onSettledTap: hands.settled == null ? null : (_) => hands.settled!(),
          child: timelineLabelDoubleTapDetector<String>(
            layerId: () => _id,
            doubleClick: (_) => hands.doubleClick(context),
            child: Named(
              'layers-cel-row-$_id',
              child: SlicedListenableBuilder<(LayerCelStand, String)>(
                listenable: look.moves,
                slice: () => (standOf(), face.nameOf()),
                builder: (context, now) => RailEyeBuilder(
                  layer: face.layer,
                  builder: (context, eye) => _row(context, now.$1, now.$2, eye),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _row(
    BuildContext context,
    LayerCelStand stand,
    String name,
    RailEye eye,
  ) {
    final colours = Theme.of(context).colorScheme;
    final named = Expanded(child: _name(context, stand, name, eye));
    return chipsStandOn(
      context,
      RowPlate(
        width: look.size.width,
        height: look.size.height,
        padding: const EdgeInsets.only(right: layerRailEndPadding),
        decoration: look.chromeless
            ? null
            : layerRowPlate(colours, active: stand.stood),
        label: layerRowSays(stood: stand.stood),
        child: look.twoLines
            ? LayerRowOnTwoLines(
                columns: look.columns,
                optionalColumns: look.optionalColumns,
                mark: _mark(eye),
                laneToggle: _twirl(),
                typeButton: _colorDots(),
                picture: _picture(colours),
                depth: face.at.length,
                name: named,
                clip: _clip(),
                visibility: _eye(eye),
                opacity: _opacity(),
                blendStep: _blendSteps(),
                blend: _blendChip(),
              )
            : Row(
                children: [
                  ...layerRailLeadingCells(
                    includeBigRowSlot: false,
                    mark: _mark(eye),
                    laneToggle: _twirl(),
                    typeButton: _colorDots(),
                  ),
                  ?_picture(colours),
                  ?layerRailDepthGuides(
                    Axis.horizontal,
                    face.at.length,
                    colorScheme: colours,
                  ),
                  named,
                  ...layerRailTrailingCells(
                    columns: look.columns,
                    optionalColumns: look.optionalColumns,
                    clip: _clip(),
                    visibility: _eye(eye),
                    opacity: _opacity(),
                    blendStep: _blendSteps(),
                    blend: _blendChip(),
                  ),
                ],
              ),
      ),
    );
  }

  /// What it is drawn as in the hand that carries it.
  static DragChipItem chipOf(LayerCelFace face) => (
    icon: Icon(
      layerKindIcon(
        face.node is CelFolder ? LayerKind.folder : face.layer.kind,
      ),
    ),
    label: face.nameOf(),
  );

  /// The layer's colour, run on beside its rows as one plate.
  Widget _mark(RailEye eye) => Align(
    alignment: Alignment.centerLeft,
    child: SizedBox(
      width: layerMarkSlotWidth,
      height: double.infinity,
      child: switch (layerMarkSwatch(face.layer.mark)) {
        null => const SizedBox.shrink(),
        final colour => ColoredBox(
          color: colour.withValues(alpha: eye.shown ? 1 : AppColors.offAlpha),
        ),
      },
    ),
  );

  /// The button of [column], which owns the drag that starts on it: a sweep
  /// down the column, as a layer row's is. Null where the line has none.
  Widget? _inColumn(
    RailSwipeColumn column,
    Widget Function({required bool on, required VoidCallback turn}) button,
  ) => switch (layerCelButtonIn(column, face, hands.lay)) {
    (:final on, :final turn) => RailSwipeColumnPointer(
      column: column,
      child: button(on: on, turn: turn),
    ),
    null => null,
  };

  Widget? _twirl() => _inColumn(
    RailSwipeColumn.laneToggle,
    ({required on, required turn}) => LayerFoldTwirl(
      name: 'layers-cel-twirl-$_id',
      axis: Axis.horizontal,
      expanded: on,
      tooltip: layerCelTwirlTooltip(expanded: on),
      onToggle: turn,
    ),
  );

  /// The [name] — a layer's as a row's is, dim while an eye over it is shut;
  /// a cel's in the ink of its block on the timeline ([timelineBlockLook]),
  /// grey while nothing is drawn in it — 🗣️F-764 (유저 2027-01-01): 「블록 법
  /// 그대로 통일사용해서 그림있으면 글자 흰색, 없으면 회색 되도록 … 지금
  /// 서있다고 글자색을 강조색으로 만들지는 않잖아」.
  Widget _name(
    BuildContext context,
    LayerCelStand stand,
    String name,
    RailEye eye,
  ) {
    final style = layerRowNameStyle(context);
    final shown = eye.shown && !face.hiddenAbove && face.laying.isVisible;
    return Align(
      alignment: Alignment.centerLeft,
      child: EllipsisText(
        name,
        style: face.node == null
            ? style.copyWith(
                color: timelineBlockLook(
                  timelineBlockStateOf(shown: shown, drawn: stand.drawn),
                  paper: const Color(0x00000000),
                  ink: style.color ?? Theme.of(context).colorScheme.onSurface,
                ).ink,
              )
            : layerRowNameStyleFor(style, shown: shown),
      ),
    );
  }

  Widget? _clip() => _inColumn(
    RailSwipeColumn.clip,
    ({required on, required turn}) => ClipButton(
      name: 'layers-cel-clip-$_id',
      isOn: on,
      size: railSlotBox(
        Axis.horizontal,
        slot: layerClipSlotWidth,
        across: layerRailCellAcross,
        iconSize: 16,
      ),
      onPressed: turn,
    ),
  );

  Widget? _eye(RailEye eye) {
    Widget eyeOf({required bool on, VoidCallback? turn}) =>
        LayerVisibilityToggleButton(
          name: 'layers-cel-visibility-$_id',
          isVisible: on,
          hiddenAbove: face.hiddenAbove || !eye.shown,
          onToggle: turn,
        );
    return _live
        ? _inColumn(RailSwipeColumn.visibility, eyeOf)
        : eyeOf(on: true);
  }

  Widget _opacity() => Builder(
    builder: (context) => FieldSlider.opacity(
      name: 'layers-cel-opacity-$_id',
      value: face.laying.opacity,
      height: layerRailBarHeightIn(context),
      typesOnDoubleClick: true,
      onChanged: _live
          ? (opacity) => hands.show((now) => now.withOpacity(opacity))
          : null,
      onChangeEnd: (opacity) => hands.lay((now) => now.withOpacity(opacity)),
    ),
  );

  /// The two colours it shows in, where a layer's row wears its own.
  Widget? _colorDots() => switch (face.laying.layerColor) {
    final color? when color.isOn => LayerColorDots(
      axis: Axis.horizontal,
      keyPrefix: 'layers-cel',
      idValue: _id,
      color: color,
      onOpen: hands.openColor,
      child: const SizedBox.shrink(),
    ),
    _ => null,
  };

  bool get _isGroup => face.node is CelFolder;

  void _blend(LayerBlendMode mode) =>
      hands.lay((now) => now.withBlend(mode));

  Widget _blendSteps() => LayerBlendSteps(
    axis: Axis.horizontal,
    nameOf: (way) => 'layers-cel-blend-step-$way-$_id',
    now: (mode: face.laying.blendMode, isGroup: _isGroup),
    onSelected: _live ? (_, mode) => _blend(mode) : null,
  );

  Widget _blendChip() => LayerBlendModeChip(
    name: 'layers-cel-blend-$_id',
    optionKeyPrefix: 'layers-cel-blend-option-',
    blendMode: face.laying.blendMode,
    isGroup: _isGroup,
    passes: face.passes,
    onBlendModeSelected: _live ? _blend : null,
  );

  /// A cel's picture waits on no playhead.
  static final Listenable _still = Listenable.merge(const []);

  /// The row's picture, and a folder's glyph in its place.
  Widget? _picture(ColorScheme colours) {
    final cel = face.cel;
    final height = look.pictureHeight;
    if (height <= 0) return null;
    final pictures = look.pictures;
    return alongBox(
      Axis.horizontal,
      layerRowPictureSlot(height),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: layerRowPictureSlot(height) - rowPictureInset,
          height: height,
          child: _isGroup
              ? Icon(Icons.folder_outlined, color: colours.onSurfaceVariant)
              : pictures == null
              ? null
              : RowPicture(
                  layer: face.layer.id,
                  // This cel's picture, wherever the playhead stands — and
                  // where it stands on none, the row's own, the bare paper.
                  pictures: cel == null
                      ? pictures
                      : (
                          standsAt: (_) => cel.at,
                          at: pictures.at,
                          noticesFor: pictures.noticesFor,
                          cursor: _still,
                        ),
                ),
        ),
      ),
    );
  }
}
