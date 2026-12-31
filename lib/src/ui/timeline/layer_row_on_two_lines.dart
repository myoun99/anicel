import 'package:flutter/material.dart';

import 'axis_turn.dart' show alongBox;
import 'layer_label_controls.dart';
import 'layer_rail_columns.dart';

/// A row of the layer panel's large thumbnails: its controls on two lines,
/// gathered round its picture and its name.
///
/// 🗣️F-767 (유저 2027-01-01): 「최대한 컴팩트하게 할수있을거같은데 레이어이름
/// 바로 왼쪽에 썸네일 두고 버튼위치 정하고」, and of the drawing this is built
/// from: 「압축안 공간 잘 활용한다는 느낌이라 마음에들어」 (-Q1 a). From the
/// left: the colour label, the twirl, the sheet's button over the kind's,
/// the picture, the name with the eye and the opacity past it — and under
/// them the clip, the matte and the fx, the blend after them.
/// ↩️Every control of the one line stood on the upper half, and the blend
/// alone under them (유저 2026-12-29, -Q11).
///
/// A layer's row and the lines under it are both this, a button one has not
/// keeping its place empty: each stands under its like all down the list.
/// The label and the lines of its [depth] are the row's whole height, for
/// they run on from row to row: 「색라벨쪽도 끊기고 … 세로선도 끊겨」.
class LayerRowOnTwoLines extends StatelessWidget {
  const LayerRowOnTwoLines({
    super.key,
    required this.columns,
    required this.optionalColumns,
    required this.mark,
    required this.laneToggle,
    this.timesheet,
    this.typeButton,
    required this.picture,
    required this.depth,
    required this.name,
    required this.clip,
    this.matte,
    this.fx,
    this.onion,
    required this.visibility,
    required this.opacity,
    required this.blendStep,
    required this.blend,
  });

  final LayerRailColumnWidths columns;
  final LayerRailOptionalColumns optionalColumns;

  final Widget? mark;
  final Widget? laneToggle;
  final Widget? timesheet;
  final Widget? typeButton;
  final Widget? picture;

  /// How many folders it is in: the name gives them their room, and the
  /// lower line none — its buttons are all it holds, whatever the depth.
  final int depth;

  /// Takes what its line leaves it: an [Expanded].
  final Widget name;

  final Widget? clip;
  final Widget? matte;
  final Widget? fx;
  final Widget? onion;
  final Widget? visibility;
  final Widget? opacity;
  final Widget? blendStep;
  final Widget? blend;

  static const Axis _axis = Axis.horizontal;

  /// Where a row's picture starts, or its name where it has none.
  static const double pictureAt =
      layerSectionLabelSlotWidth +
      layerLabelSlotWidth +
      layerLaneToggleSlotWidth +
      layerTypeSlotWidth +
      layerControlChipGap;

  /// The least a row takes past its picture: its lower line, all buttons.
  static double leastPastThePicture(LayerRailColumnWidths columns) =>
      layerRailTrailingWidth(
        columns: columns,
        optionalColumns: (onion: false, blend: true),
      ) -
      layerVisibilitySlotWidth -
      columns.opacity;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      LayerSectionBandCell(axis: _axis),
      SizedBox(
        height: double.infinity,
        child: layerRailSlot(_axis, layerLabelSlotWidth, mark),
      ),
      layerRailSlot(_axis, layerLaneToggleSlotWidth, laneToggle),
      alongBox(
        _axis,
        layerTypeSlotWidth,
        child: _lines(
          Center(
            child: layerRailSlot(_axis, layerTimesheetSlotWidth, timesheet),
          ),
          Center(child: layerRailSlot(_axis, layerTypeSlotWidth, typeButton)),
        ),
      ),
      layerRailSlot(_axis, layerControlChipGap),
      ?picture,
      Expanded(
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child:
                  layerRailDepthGuides(
                    _axis,
                    depth,
                    colorScheme: Theme.of(context).colorScheme,
                  ) ??
                  const SizedBox.shrink(),
            ),
            _lines(
              Row(
                children: [
                  SizedBox(width: layerRailNameIndent(depth)),
                  name,
                  ...layerRailShownCells(
                    axis: _axis,
                    columns: columns,
                    optionalColumns: optionalColumns,
                    onion: onion,
                    visibility: visibility,
                    opacity: opacity,
                  ),
                ],
              ),
              Row(
                children: [
                  const Spacer(),
                  ...layerRailLaidCells(
                    axis: _axis,
                    clip: clip,
                    matte: matte,
                    fx: fx,
                  ),
                  if (optionalColumns.blend)
                    ...layerRailBlendCells(
                      axis: _axis,
                      columns: columns,
                      step: blendStep,
                      blend: blend,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );

  static Widget _lines(Widget upper, Widget lower) => Column(
    children: [
      Expanded(child: upper),
      Expanded(child: lower),
    ],
  );
}
