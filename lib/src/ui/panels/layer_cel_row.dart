import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../../models/layer.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import '../theme/app_theme.dart' show AppColors;
import '../timeline/layer_label_controls.dart'
    show
        layerMarkSlotWidth,
        layerMarkSwatch,
        layerRowNameStyle,
        layerRowNameStyleFor;
import '../timeline/layer_rail_columns.dart';
import '../timeline/layer_row_cel.dart';
import '../timeline/rail_eyes.dart';
import '../timeline/row_picture.dart';
import '../timeline/timeline_layer_controls_row.dart' show layerRowPlate;
import '../widgets/ellipsis_text.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/named.dart';
import '../widgets/tick_layer.dart';

/// How a cel's row reads now: whether its layer's row stands on the cel —
/// the others are quiet — and whether the layer is the one stood on too,
/// so the canvas draws on this very cel.
typedef LayerCelStand = ({bool current, bool stood});

/// One cel's row under its layer, in the layer panel — 🗣️유저 2026-12-29:
/// 「모든 장이 보이게하는 모드 … A라는 큰 셀이 젤 위에 있고, A1 A2 이렇게
/// 클튜처럼 각 셀들 있고」.
///
/// Its picture and its name, and nothing to press but itself: a cel has no
/// eye, opacity or blend of its own — those are its layer's, on the row
/// above. It stands in the layer row's columns ([layerRailLeadingCells]).
class LayerCelRow extends StatelessWidget {
  const LayerCelRow({
    super.key,
    required this.layer,
    required this.cel,
    required this.wordOf,
    required this.pictures,
    required this.pictureHeight,
    required this.twoLines,
    required this.moves,
    required this.standOf,
    required this.onPressed,
    required this.onSettledPress,
  });

  final Layer layer;
  final CelFirstShown cel;

  /// The cel's own name, as its block writes it.
  final String Function() wordOf;
  final RowPictures? pictures;
  final double pictureHeight;

  /// Whether the layers' rows stand on two lines ([LayerRowCel.twoLines]):
  /// the name is on the upper one, as theirs are.
  final bool twoLines;

  /// What says [wordOf] and [standOf] may answer another way.
  final Listenable moves;
  final LayerCelStand Function() standOf;
  final VoidCallback onPressed;
  final VoidCallback? onSettledPress;

  @override
  Widget build(BuildContext context) => TickLayer(
    child: InstantTapRegion(
      // The press picks, as a layer's row does (T10).
      pressSeeksFor: AppInput.timelineCellPressSeeks,
      behavior: HitTestBehavior.opaque,
      onTap: (_) => onPressed(),
      onSettledTap: onSettledPress == null ? null : (_) => onSettledPress!(),
      child: Named(
        'layers-cel-row-${layer.id}-${cel.cel}',
        child: SlicedListenableBuilder<(LayerCelStand, String)>(
          listenable: moves,
          slice: () => (standOf(), wordOf()),
          builder: (context, now) => _row(context, now.$1, now.$2),
        ),
      ),
    ),
  );

  /// A cel's picture waits on no playhead.
  static final Listenable _still = Listenable.merge(const []);

  Widget _row(BuildContext context, LayerCelStand stand, String word) {
    final colours = Theme.of(context).colorScheme;
    final style = layerRowNameStyleFor(
      layerRowNameStyle(context),
      shown: stand.current,
    );
    // Its lines take their room, as the layer row's do: the columns stand
    // under its own.
    final plate = layerRowPlate(colours, active: stand.stood);
    return DecoratedBox(
      decoration: plate,
      child: Padding(
        padding: plate.padding,
        child: Row(
          children: [
            ...layerRailLeadingCells(
              mark: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: layerMarkSlotWidth,
                  height: double.infinity,
                  child: RailEyeBuilder(
                    layer: layer,
                    builder: (context, eye) =>
                        switch (layerMarkSwatch(layer.mark)) {
                          null => const SizedBox.shrink(),
                          final colour => ColoredBox(
                            color: colour.withValues(
                              alpha: eye.shown ? 1 : AppColors.offAlpha,
                            ),
                          ),
                        },
                  ),
                ),
              ),
            ),
            ?_picture(colours, quiet: !stand.current),
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: FractionallySizedBox(
                  heightFactor: twoLines ? 0.5 : 1,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: EllipsisText(
                      '${layer.name}$word',
                      style: stand.current
                          ? style.copyWith(color: colours.primary)
                          : style,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The cel's picture — a [quiet] one under a wash of the row's ground,
  /// which takes no layer of its own.
  Widget? _picture(ColorScheme colours, {required bool quiet}) {
    final pictures = this.pictures;
    if (pictures == null || pictureHeight <= 0) return null;
    return SizedBox(
      width: layerRowPictureSlot(pictureHeight),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: layerRowPictureSlot(pictureHeight) - rowPictureInset,
          height: pictureHeight,
          foregroundDecoration: quiet
              ? BoxDecoration(color: colours.surface.withValues(alpha: 0.45))
              : null,
          child: RowPicture(
            layer: layer.id,
            pictures: (
              // This cel's picture, wherever the playhead stands.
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
