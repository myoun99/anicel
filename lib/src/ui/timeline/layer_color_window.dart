import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/layer_color_settings.dart';
import '../../models/layer_id.dart';
import '../editor_session_manager.dart';
import '../session/session_row_button_presses.dart';
import '../widgets/color_swatch_button.dart' show showColorPickerPopup;
import 'layer_color_dots.dart' show LayerColorOf;

/// THE WINDOW OF ONE OF A ROW'S TWO COLOURS — the app's colour window, on
/// the colour [pressed]'s row shows in or waits with: what its wheel passes
/// is shown on every row a press on it acts on, and what it rests on written
/// once it closes — nothing, where no colour was touched.
///
/// The 「레이어」 button's list opens it and so does a row's dot: one code,
/// so a colour picked by either is the same pick.
void openLayerColorWindow(
  BuildContext anchorContext,
  EditorSessionManager session,
  LayerId pressed,
  LayerColorOf ofThePair,
) {
  final presses = SessionRowButtonPresses(session);
  int? last;
  unawaited(
    showColorPickerPopup(
      anchorContext,
      color: ofThePair.read(presses.colorOf(pressed)),
      defaultColor: ofThePair.read(LayerColorSettings.settings.value.first),
      onChanged: (argb) {
        last = argb;
        final (:main, :sub) = ofThePair.picked(argb);
        presses.previewColor(pressed, main: main, sub: sub);
      },
    ).whenComplete(() {
      if (last case final argb?) {
        final (:main, :sub) = ofThePair.picked(argb);
        presses.pickColor(pressed, main: main, sub: sub);
      }
    }),
  );
}
