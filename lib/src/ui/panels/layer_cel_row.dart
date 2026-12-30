import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart' show CelNodePlace;
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_kind.dart';
import '../input/held_press.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import '../theme/app_theme.dart' show AppColors;
import '../timeline/axis_turn.dart' show alongBox;
import '../timeline/layer_label_controls.dart';
import '../timeline/layer_opacity_field.dart' show layerRailBarHeightIn;
import '../timeline/layer_rail_columns.dart';
import '../timeline/layer_row_cel.dart';
import '../timeline/rail_eyes.dart';
import '../timeline/row_picture.dart';
import '../timeline/timeline_layer_controls_row.dart'
    show LayerBlendSteps, layerRowPlate;
import '../widgets/clip_button.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/field_slider.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/named.dart';
import '../widgets/press_menu_region.dart';
import '../widgets/tick_layer.dart';
import 'inner_layer_carry.dart' show InnerLayerGrip;

/// How a row under a layer reads now: whether the layer's row stands on its
/// cel — the others are quiet — and whether it is the one stood on, so the
/// canvas draws on this very picture.
typedef LayerCelStand = ({bool current, bool stood});

/// What stands on a row under a layer: a [cel] of it, or what stands [at] a
/// place in that cel.
typedef LayerCelFace = ({
  Layer layer,
  CelFirstShown cel,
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

  /// Whether the layers' rows stand on two lines ([LayerRowCel.twoLines]):
  /// the blend column's cells on the lower one, as theirs are.
  bool twoLines,
  LayerRailColumnWidths columns,
  LayerRailOptionalColumns optionalColumns,

  /// What says the name and the stand may answer another way.
  Listenable moves,
});

/// What a press on the row does.
typedef LayerCelHands = ({
  VoidCallback pick,
  VoidCallback? settled,
  bool Function(BuildContext context, HeldPress held) menu,

  /// Lays it as said of how it is laid now: [show] while the hand is still
  /// on it, [lay] for good.
  void Function(CelLaying Function(CelLaying now) laid) show,
  void Function(CelLaying Function(CelLaying now) laid) lay,
});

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
  String get _id => [face.layer.id, face.cel.cel, ...face.at].join('-');

  @override
  Widget build(BuildContext context) => TickLayer(
    child: PressMenuRegion(
      onMenu: hands.menu,
      child: InstantTapRegion(
        // The press picks, as a layer's row does (T10).
        pressSeeksFor: AppInput.timelineCellPressSeeks,
        behavior: HitTestBehavior.opaque,
        onTap: (_) => hands.pick(),
        onSettledTap: hands.settled == null ? null : (_) => hands.settled!(),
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
  );

  Widget _row(
    BuildContext context,
    LayerCelStand stand,
    String name,
    RailEye eye,
  ) {
    final colours = Theme.of(context).colorScheme;
    // Its lines take their room, as the layer row's do: the columns stand
    // under its own.
    final plate = layerRowPlate(colours, active: stand.stood);
    final leading = Row(
      mainAxisSize: MainAxisSize.min,
      children: layerRailLeadingCells(mark: _mark(eye), laneToggle: _twirl()),
    );
    final upper = [
      ?layerRailDepthGuides(
        Axis.horizontal,
        face.at.length,
        colorScheme: colours,
      ),
      Expanded(
        child: switch (face.node) {
          null => _name(context, stand, name),
          _ => InnerLayerGrip(
            held: (row: face.layer.id, cel: face.cel.cel, at: face.at),
            chip: (
              icon: layerKindIcon(
                _isGroup ? LayerKind.folder : face.layer.kind,
              ),
              label: name,
            ),
            child: _name(context, stand, name),
          ),
        },
      ),
      ..._trailing(eye),
    ];
    return DecoratedBox(
      decoration: plate,
      child: Padding(
        padding: plate.padding.add(
          const EdgeInsets.only(right: layerRailEndPadding),
        ),
        child: Row(
          children: [
            if (look.twoLines) _upperLine(leading) else leading,
            ?_picture(colours, quiet: !stand.current),
            Expanded(
              child: look.twoLines
                  ? Column(
                      children: [
                        Expanded(child: Row(children: upper)),
                        Expanded(
                          child: Row(
                            children: [const Spacer(), ..._blendCells()],
                          ),
                        ),
                      ],
                    )
                  : Row(children: upper),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _upperLine(Widget child) => Align(
    alignment: Alignment.topLeft,
    child: FractionallySizedBox(heightFactor: 0.5, child: child),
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

  Widget? _twirl() => switch (face.twirl) {
    null => null,
    (:final open, :final turn) => LayerFoldTwirl(
      name: 'layers-cel-twirl-$_id',
      axis: Axis.horizontal,
      expanded: open,
      tooltip: layerCelTwirlTooltip(expanded: open),
      onToggle: turn,
    ),
  };

  Widget _name(BuildContext context, LayerCelStand stand, String name) {
    final style = layerRowNameStyleFor(
      layerRowNameStyle(context),
      shown: stand.current,
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: EllipsisText(
        name,
        style: stand.current
            ? style.copyWith(color: Theme.of(context).colorScheme.primary)
            : style,
      ),
    );
  }

  List<Widget> _trailing(RailEye eye) => layerRailTrailingCells(
    columns: look.columns,
    optionalColumns: (
      onion: look.optionalColumns.onion,
      blend: look.optionalColumns.blend && !look.twoLines,
    ),
    // A cel clips to nothing: its row does.
    clip: face.node == null
        ? null
        : ClipButton(
            name: 'layers-cel-clip-$_id',
            isOn: face.laying.clipsToBelow,
            size: railSlotBox(
              Axis.horizontal,
              slot: layerClipSlotWidth,
              across: layerRailCellAcross,
              iconSize: 16,
            ),
            onPressed: () => hands.lay(
              (now) => _with(now, clipsToBelow: !now.clipsToBelow),
            ),
          ),
    visibility: LayerVisibilityToggleButton(
      name: 'layers-cel-visibility-$_id',
      isVisible: face.laying.isVisible,
      hiddenAbove: face.hiddenAbove || !eye.shown,
      onToggle: () =>
          hands.lay((now) => _with(now, isVisible: !now.isVisible)),
    ),
    opacity: Builder(
      builder: (context) => FieldSlider.opacity(
        name: 'layers-cel-opacity-$_id',
        value: face.laying.opacity,
        height: layerRailBarHeightIn(context),
        typesOnDoubleClick: true,
        onChanged: (opacity) =>
            hands.show((now) => _with(now, opacity: opacity)),
        onChangeEnd: (opacity) =>
            hands.lay((now) => _with(now, opacity: opacity)),
      ),
    ),
    blendStep: _blendSteps(),
    blend: _blendChip(),
  );

  List<Widget> _blendCells() => layerRailBlendCells(
    axis: Axis.horizontal,
    columns: look.columns,
    step: _blendSteps(),
    blend: _blendChip(),
  );

  bool get _isGroup => face.node is CelFolder;

  void _blend(LayerBlendMode mode) =>
      hands.lay((now) => _with(now, blendMode: mode));

  Widget _blendSteps() => LayerBlendSteps(
    axis: Axis.horizontal,
    nameOf: (way) => 'layers-cel-blend-step-$way-$_id',
    now: (mode: face.laying.blendMode, isGroup: _isGroup),
    onSelected: (_, mode) => _blend(mode),
  );

  Widget _blendChip() => LayerBlendModeChip(
    name: 'layers-cel-blend-$_id',
    optionKeyPrefix: 'layers-cel-blend-option-',
    blendMode: face.laying.blendMode,
    isGroup: _isGroup,
    passes: face.passes,
    onBlendModeSelected: _blend,
  );

  /// A cel's picture waits on no playhead.
  static final Listenable _still = Listenable.merge(const []);

  /// The row's picture — a [quiet] one under a wash of the row's ground,
  /// which takes no layer of its own — and a folder's glyph in its place.
  Widget? _picture(ColorScheme colours, {required bool quiet}) {
    final height = look.pictureHeight;
    if (height <= 0) return null;
    final pictures = look.pictures;
    return alongBox(
      Axis.horizontal,
      layerRowPictureSlot(height),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: layerRowPictureSlot(height) - rowPictureInset,
          height: height,
          foregroundDecoration: quiet
              ? BoxDecoration(color: colours.surface.withValues(alpha: 0.45))
              : null,
          child: _isGroup
              ? Icon(Icons.folder_outlined, color: colours.onSurfaceVariant)
              : pictures == null
              ? null
              : RowPicture(
                  layer: face.layer.id,
                  pictures: (
                    // This cel's picture, wherever the playhead stands.
                    standsAt: (_) => face.cel.at,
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

CelLaying _with(
  CelLaying now, {
  double? opacity,
  LayerBlendMode? blendMode,
  bool? isVisible,
  bool? clipsToBelow,
}) => (
  opacity: opacity ?? now.opacity,
  blendMode: blendMode ?? now.blendMode,
  isVisible: isVisible ?? now.isVisible,
  clipsToBelow: clipsToBelow ?? now.clipsToBelow,
  layerColor: now.layerColor,
);
