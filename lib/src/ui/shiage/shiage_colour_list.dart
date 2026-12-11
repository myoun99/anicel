import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../../services/colour_census.dart';
import '../brush/tool_setting_rows.dart';
import '../color/color_hex.dart';
import '../dialogs/app_confirm_dialog.dart' show Fold;
import '../input/control_press_claim.dart';
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/face_ink_well.dart';
import 'shiage_cels.dart';
import 'shiage_view.dart';

/// The colours of the cels [view]'s checks look at, most pixels first
/// (🗣️I-213 ⑤, 「쓰인 색 목록」): the whole pixels' each a row
/// ([ColourCensus.whole]), and under them a fold of the faint pixels'
/// colours, shut till it is opened (-Q3 3, 「불투명만 + 섞인 색 따로
/// 접기」). A row pressed picks its colour or lets it go, and the canvas
/// shows the colours picked alone (⑦, -Q4 1 — [ShiageView.picked]); a
/// colour picked stands in the list while nothing holds it, to be let go.
///
/// Counted again as the cels it looks at move — the tiles counted once
/// ([censusOf]) — and held still while a run plays ([ShiageCelsRead]).
class ShiageColourList extends StatelessWidget {
  const ShiageColourList({
    super.key,
    required this.view,
    required this.cels,
    required this.onChanged,
  });

  final ShiageView view;
  final ShiageCels cels;
  final ValueChanged<ShiageView> onChanged;

  @override
  Widget build(BuildContext context) => ShiageCelsRead<ColourCensus>(
    view: view,
    cels: cels,
    read: (cels, giveWay) => censusOf(cels, giveWay: giveWay),
    none: ColourCensus.none(),
    builder: (context, census) => _Counted(
      census: census,
      picked: view.picked,
      onPicked: (picked) => onChanged(view.copyWith(picked: picked)),
    ),
  );
}

class _Counted extends StatelessWidget {
  const _Counted({
    required this.census,
    required this.picked,
    required this.onPicked,
  });

  final ColourCensus census;
  final Set<int> picked;
  final ValueChanged<Set<int>> onPicked;

  void _toggle(int colour) {
    onPicked(
      picked.contains(colour)
          ? (Set.of(picked)..remove(colour))
          : {...picked, colour},
    );
  }

  /// [counts] as rows, most first, each pressed by [keyOf] its colour.
  List<Widget> _rowsOf(
    Map<int, int> counts,
    String Function(String hex) keyOf,
  ) => [
    for (final MapEntry(key: colour, value: count) in counts.entries.sorted(
      (a, b) => b.value.compareTo(a.value),
    ))
      _ColourRow(
        key: ValueKey<String>(keyOf(colorHexOf(colour))),
        colour: colour,
        count: count,
        picked: picked.contains(colour),
        onPressed: () => _toggle(colour),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final whole = census.whole;
    final faint = census.faint;
    final held = {
      for (final colour in picked)
        if (!whole.containsKey(colour) && !faint.containsKey(colour))
          colour: 0,
    };
    return Column(
      key: const ValueKey<String>('shiage-colours'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ..._rowsOf(whole, (hex) => 'shiage-colour-$hex'),
        ..._rowsOf(held, (hex) => 'shiage-colour-$hex'),
        Fold(
          toggleKey: const ValueKey<String>('shiage-faint-colours'),
          startsOpen: false,
          heading: Flexible(
            child: Text(
              AppText.strings.shiageFaintColours(faint.length),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: _rowsOf(faint, (hex) => 'shiage-faint-colour-$hex'),
          ),
        ),
      ],
    );
  }
}

/// [colour]'s row: its hex, a swatch and its [count] of pixels — its face
/// a chosen cell's while [picked], as every selection is told, colour
/// alone ([chosenCellFace]).
class _ColourRow extends StatelessWidget {
  const _ColourRow({
    super.key,
    required this.colour,
    required this.count,
    required this.picked,
    required this.onPressed,
  });

  final int colour;
  final int count;
  final bool picked;
  final VoidCallback onPressed;

  static const double _swatch = 16;

  @override
  Widget build(BuildContext context) {
    final (:edge, :fill) = chosenCellFace(
      Theme.of(context).colorScheme,
      selected: picked,
    );
    return ControlPressClaim(
      onPressed: onPressed,
      child: FaceInkWell(
        edge: edge,
        fill: fill,
        onTap: silentPress(onPressed),
        child: ToolSettingRow(
          label: colorHexOf(colour),
          child: Row(
            children: [
              SizedBox.square(
                dimension: _swatch,
                child: DecoratedBox(
                  decoration: SuperellipseFace(
                    color: Color(0xFF000000 | colour),
                    edge: AppShapes.container(
                      AppShapes.wellRadius,
                      side: BorderSide(color: AppColors.hairline),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  '$count',
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
