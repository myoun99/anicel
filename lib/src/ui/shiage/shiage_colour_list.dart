import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../../models/bitmap_surface.dart';
import '../../services/colour_census.dart';
import '../brush/tool_setting_rows.dart';
import '../color/color_hex.dart';
import '../dialogs/app_confirm_dialog.dart' show Fold;
import '../input/control_press_claim.dart';
import '../playback/playback_stillness.dart';
import '../sliced_value_listenable_builder.dart';
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/face_ink_well.dart';
import 'shiage_view.dart';

/// What the finishing panel's colour list counts: the cels its checks look
/// at ([of] — `shiageCelsOf`), what they move with ([moves]: the frame
/// stood on, the row stood on, a write to a cel), and what a count waits
/// for between its slices ([giveWay]).
typedef ShiageCels = ({
  Listenable moves,
  List<BitmapSurface> Function(ShiageView view) of,
  Future<void> Function() giveWay,
});

/// The colours of the cels [view]'s checks look at, most pixels first
/// (🗣️I-213 ⑤, 「쓰인 색 목록」): the whole pixels' each a row
/// ([ColourCensus.whole]), and under them a fold of the faint pixels'
/// colours, shut till it is opened (-Q3 3, 「불투명만 + 섞인 색 따로
/// 접기」). A row pressed picks its colour or lets it go, and the canvas
/// shows the colours picked alone (⑦, -Q4 1 — [ShiageView.picked]); a
/// colour picked stands in the list while nothing holds it, to be let go.
///
/// Counted again as the cels it looks at move — the tiles counted once
/// ([censusOf]) — and held still while a run plays ([PlaybackStillness]),
/// as everything that answers for the frame the playhead stands on is.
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
  Widget build(BuildContext context) => SlicedListenableBuilder<_CelsShown>(
    listenable: cels.moves,
    slice: () => _CelsShown(cels.of(view)),
    stillWhile: PlaybackStillness.of(context),
    builder: (context, shown) => _Counted(
      shown: shown,
      giveWay: cels.giveWay,
      picked: view.picked,
      onPicked: (picked) => onChanged(view.copyWith(picked: picked)),
    ),
  );
}

/// The cels a count is of — the same cels while each is the same surface:
/// a cel drawn on is a new one.
@immutable
final class _CelsShown {
  const _CelsShown(this.cels);

  final List<BitmapSurface> cels;

  static const _byIdentity = ListEquality<BitmapSurface>(IdentityEquality());

  @override
  bool operator ==(Object other) =>
      other is _CelsShown && _byIdentity.equals(other.cels, cels);

  @override
  int get hashCode => _byIdentity.hash(cels);
}

class _Counted extends StatefulWidget {
  const _Counted({
    required this.shown,
    required this.giveWay,
    required this.picked,
    required this.onPicked,
  });

  final _CelsShown shown;
  final Future<void> Function() giveWay;
  final Set<int> picked;
  final ValueChanged<Set<int>> onPicked;

  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  ColourCensus _census = ColourCensus.none();

  /// The count asked last — one asked before it lands for nothing.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_count());
  }

  @override
  void didUpdateWidget(_Counted oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shown != widget.shown) {
      unawaited(_count());
    }
  }

  Future<void> _count() async {
    final asked = ++_asked;
    final census = await censusOf(
      widget.shown.cels,
      // The hand first, then the frame: a slice is counted between two.
      giveWay: () async {
        await widget.giveWay();
        await Future<void>.delayed(Duration.zero);
      },
    );
    if (mounted && asked == _asked) {
      setState(() => _census = census);
    }
  }

  void _toggle(int colour) {
    final picked = widget.picked;
    widget.onPicked(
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
        picked: widget.picked.contains(colour),
        onPressed: () => _toggle(colour),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final whole = _census.whole;
    final faint = _census.faint;
    final held = {
      for (final colour in widget.picked)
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
                  decoration: ShapeDecoration(
                    color: Color(0xFF000000 | colour),
                    shape: AppShapes.container(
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
