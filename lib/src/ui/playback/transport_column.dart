import 'package:flutter/material.dart';

import '../widgets/app_icon_button.dart';
import '../widgets/strip_ground.dart';
import 'audio_level_meter.dart';

/// One of a transport's buttons, in the box it is given: a bar's, or the
/// column's.
typedef TransportButton = Widget Function(AppIconButtonMetrics box);

/// A transport DOWN A PANEL'S LEFT EDGE: its [buttons] one under the other,
/// the [meter] lying under them, the lot in the middle of the column's
/// height.
///
/// 🗣️I-228 (유저 2026-12-24): 「일단 왼쪽에 재생쪽 버튼들 두고싶음.
/// 중앙정렬로?」 · -Q2 「왼쪽의 재생영역 좌우길이 줄여서 최대한 컴팩트하게」 ·
/// -Q3 「그림대로 만들자」 — a bar's glyph and three to each side of it, so
/// the bar's row holds that many more of the panel's own buttons.
///
/// A button's press is all of its room, across the column and down to the
/// next ([_tallest] at most): narrower than a bar's, taller for it. In a
/// panel at its least height they stand close enough for all of them, and
/// none is scrolled to.
class TransportColumn extends StatelessWidget {
  const TransportColumn({
    super.key,
    required this.buttons,
    required this.meter,
  });

  final List<TransportButton> buttons;

  /// The level meter, lying ([AudioLevelMeter.along]).
  final Widget? meter;

  static const double width = 24;

  static const double _glyph = 18;
  static const double _tallest = 32;
  static const double _meterGap = 3;

  double get _meterRoom => meter == null ? 0 : AudioLevelMeter.width + _meterGap;

  @override
  Widget build(BuildContext context) => StripGround(
    debugLabel: 'transport-column',
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = (constraints.maxHeight - _meterRoom) / buttons.length;
          final box = AppIconButtonBox(
            width: width,
            height: room.floorToDouble().clamp(0, _tallest),
            iconSize: _glyph,
          );
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final button in buttons) button(box),
              if (meter case final meter?) ...[
                const SizedBox(height: _meterGap),
                meter,
              ],
            ],
          );
        },
      ),
    ),
  );
}
