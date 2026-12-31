import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/layer_color.dart';
import '../../models/layer_color_settings.dart';
import '../../models/layer_id.dart';
import '../session/session_row_button_presses.dart';
import '../widgets/color_swatch_button.dart' show showColorPickerPopup;
import 'layer_color_dots.dart' show LayerColorOf;

/// A hand on the one colour something shows in — a row, or a layer inside a
/// cel (F-765-Q6, 유저 2027-01-01: 「추천대로」, a row's own button there).
typedef LayerColorHand = ({
  /// The colour it shows in, or waits with.
  LayerColor color,
  bool isOn,
  VoidCallback toggle,

  /// Shown in the colours, not written.
  void Function({int? main, int? sub}) preview,
  void Function({int? main, int? sub}) pick,
});

/// The hand on [pressed]'s row, and on all a press on it acts on.
LayerColorHand layerColorHandOnRow(
  SessionRowButtonPresses presses,
  LayerId pressed,
) => (
  color: presses.colorOf(pressed),
  isOn: presses.showsInItsColor(pressed),
  toggle: () => presses.toggleColor(pressed),
  preview: ({main, sub}) => presses.previewColor(pressed, main: main, sub: sub),
  pick: ({main, sub}) => presses.pickColor(pressed, main: main, sub: sub),
);

/// THE WINDOW OF ONE OF THE TWO COLOURS [hand] is on — the app's colour
/// window: what its wheel passes is shown on all the hand acts on, and what
/// it rests on written once it closes — nothing, where no colour was touched.
///
/// The 「레이어」 button's list opens it and so does a row's dot: one code,
/// so a colour picked by either is the same pick.
void openLayerColorWindow(
  BuildContext anchorContext,
  LayerColorHand hand,
  LayerColorOf ofThePair,
) {
  int? last;
  unawaited(
    showColorPickerPopup(
      anchorContext,
      color: ofThePair.read(hand.color),
      defaultColor: ofThePair.read(LayerColorSettings.settings.value.first),
      onChanged: (argb) {
        last = argb;
        final (:main, :sub) = ofThePair.picked(argb);
        hand.preview(main: main, sub: sub);
      },
    ).whenComplete(() {
      if (last case final argb?) {
        final (:main, :sub) = ofThePair.picked(argb);
        hand.pick(main: main, sub: sub);
      }
    }),
  );
}
