import 'package:flutter/material.dart';

import '../input/control_press_claim.dart';
import '../theme/app_theme.dart' show AppShapes;
import 'face_well.dart';

/// A LIST'S ROW THAT IS A BUTTON — [tile] laid out as it is, its press, its
/// hover, its focus and its chosen ground a well's ([FaceWell]): a whole
/// row, square at its corners, the ground reading [selected] by colour
/// alone. Null [onPressed] is a dead row.
///
/// ⛔[tile] takes no tap of its own and wears no ground: a [ListTile]'s ink
/// has the [Material] under it paint again, which is the dock's own picture
/// — 🔬a pointer going down a tool's list took the dock's image again at
/// every row (`a_pointer_over_any_control_takes_no_image_test`,
/// 2027-01-02) — and a ground it painted itself would lie over the hover.
class TileWell extends StatelessWidget {
  TileWell({
    super.key,
    required this.selected,
    required this.onPressed,
    required this.tile,
  }) : assert(
         tile.onTap == null && tile.selectedTileColor == null,
         'the well presses the row and paints its ground',
       );

  final bool selected;
  final VoidCallback? onPressed;
  final ListTile tile;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onPressed != null,
    child: ControlPressClaim(
      onPressed: onPressed,
      child: FaceWell(
        edge: AppShapes.container(0),
        fill: selected
            ? Theme.of(context).colorScheme.surfaceContainerHigh
            : null,
        onTap: silentPress(onPressed),
        // What a tile asks for, drawn by nothing here — and no pointer of
        // its own over the well's.
        child: Material(
          type: MaterialType.transparency,
          child: ListTileTheme.merge(
            mouseCursor: const WidgetStatePropertyAll(MouseCursor.defer),
            child: tile,
          ),
        ),
      ),
    ),
  );
}
