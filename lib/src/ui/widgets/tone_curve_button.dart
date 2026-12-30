import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/tone_curve.dart';
import '../theme/app_theme.dart';
import 'pressure_curve_popup.dart'
    show CurveEditor, MiniCurvePainter, showCurvePopup;
import 'rail_glyph_button.dart' show RailPlateButton;
import 'setting_source_button.dart' show SettingSourceButton;

/// A tone's curve as a value: it is drawn as it is, and a press opens the
/// window it is drawn in ([showCurvePopup]) — in the accent once it is not
/// the straight line, as the pen's button is.
class ToneCurveButton extends StatelessWidget {
  const ToneCurveButton({
    super.key,
    required this.keyValue,
    required this.title,
    required this.curve,
    required this.onChanged,
    required this.onSettled,
    this.enabled = true,
  });

  final String keyValue;

  /// What the window is called: the value's own name.
  final String title;
  final ToneCurve curve;

  /// Every step of a hand on the graph — and [onSettled], that it let go.
  final ValueChanged<ToneCurve> onChanged;
  final VoidCallback onSettled;
  final bool enabled;

  static const double _side = 18;
  static const double _padding = 3;

  @override
  Widget build(BuildContext context) {
    final ink = curve == ToneCurve.straight
        ? SettingSourceButton.offInk
        : AppColors.accent;
    return Builder(
      builder: (anchor) => RailPlateButton(
        key: ValueKey<String>(keyValue),
        tooltip: '',
        onPressed: enabled ? () => unawaited(_open(anchor)) : null,
        shape: AppShapes.container(
          AppShapes.wellRadius,
          side: BorderSide(color: ink),
        ),
        child: SizedBox.square(
          dimension: _side,
          child: Padding(
            padding: const EdgeInsets.all(_padding),
            child: CustomPaint(
              painter: MiniCurvePainter(curve: curve, color: ink),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext anchor) => showCurvePopup(
    anchor,
    CurveEditor(
      keyValue: 'tone-curve',
      title: title,
      initialCurve: curve,
      curveOf: ToneCurve.new,
      onChanged: onChanged,
      onChangeEnd: (drawn) {
        onChanged(drawn);
        onSettled();
      },
    ),
  );
}
