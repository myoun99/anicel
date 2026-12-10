import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../text/full_width_numerals.dart' show halfWidthDigitsOnly;
import '../text/text_measure.dart';
import '../theme/app_theme.dart';
import '../widgets/inline_edit_field.dart';
import '../widgets/number_pad.dart' show showNumberPad;
import 'color_hex.dart';
import '../input/control_press_claim.dart';

/// The colour window's bottom STATUS BAR (R10 R5, the user's layout B):
/// tabs / content / this, shared by every tab.
///
/// It is the window's one answer to "what colour am I on", so it does not
/// belong to the wheel or to the palette — switching tabs must not change
/// where you read the number.
///
/// Positions do not move as digits come and go. Each channel gets a fixed
/// three-digit cell and the numerals are tabular, so `R 226 G 75 B 74`
/// and `R 5 G 5 B 5` put their letters in the same places. A readout that
/// reflows while you drag is a readout you cannot watch.
///
/// HEX and each channel take a single TAP to type into — the app rule
/// (tap = pick or edit, double-tap = open): HEX in its place, its digits
/// running A–F; a channel on the number pad ([showNumberPad], F-683).
class ColorStatusBar extends StatefulWidget {
  const ColorStatusBar({
    super.key,
    required this.color,
    required this.onColorChanged,
  });
  final int color;
  final ValueChanged<int> onColorChanged;

  /// The bar's height as drawn, at 1×.
  static const double height = 26;

  /// The bar where it is shown: [height] plus what one readout line grows
  /// by under the OS text size.
  ///
  /// 🚨text-scale-fixed-height-bars (유저 2026-09-18, 「막대가 글자 크기를
  /// 따라 자란다」). The bar and every box that holds it — the RGB group's
  /// floor, the picker popup — ask here, so they cannot disagree about it.
  static double heightIn(BuildContext context) =>
      height + _measureIn(context).lineGrowthOf(_hexProbes.first);

  /// The width the readout takes laid out in full, padding included — what
  /// a box of a fixed width must at least give it.
  static double naturalWidthIn(BuildContext context) {
    final cells = _cellsIn(context);
    return 2 * _sidePadding +
        _swatch +
        _swatchGap +
        cells.hex +
        3 * (cells.label + cells.channel) +
        2 * _channelGap;
  }

  static const double _sidePadding = 8;
  static const double _swatch = 14;
  static const double _swatchGap = 6;
  static const double _channelGap = 4;

  /// The face a colour's numbers are read in — here, and under a palette
  /// card's place (I-131).
  static const TextStyle readout = TextStyle(
    fontSize: 10,
    // The whole point of the fixed cells: a 3 and an 8 must be the same
    // width or the letters shuffle as the drag moves.
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Each hex at its widest: one glyph six times. A mixed hex is never
  /// wider than the widest of these.
  static final List<String> _hexProbes = everyDigitIn(
    (digit) => '#${digit * 6}',
    digits: '${decimalDigits}ABCDEF',
  );
  static final List<String> _channelProbes = everyDigitIn(
    (digit) => digit * 3,
  );

  static TextMeasure _measureIn(BuildContext context) =>
      TextMeasure(context, DefaultTextStyle.of(context).style.merge(readout));

  /// The cells' widths: the width they were drawn at, or what their widest
  /// value measures in the face and at the size the bar is shown in — the
  /// larger. 🔬At 1× in BIZ UDPGothic `#000000` is 56.5 wide, so the 54
  /// drawn for it wrapped its last digit onto a line the bar cut off.
  static ({double hex, double label, double channel}) _cellsIn(
    BuildContext context,
  ) {
    final measure = _measureIn(context);
    return (
      hex: math.max(54, measure.widest(_hexProbes).ceilToDouble()),
      label: measure.widest(const ['R ', 'G ', 'B ']).ceilToDouble(),
      channel: math.max(22, measure.widest(_channelProbes).ceilToDouble()),
    );
  }

  @override
  State<ColorStatusBar> createState() => _ColorStatusBarState();
}

/// A channel of the colour, typed on the number pad.
enum _Channel { r, g, b }

class _ColorStatusBarState extends State<ColorStatusBar> {
  /// Whether the HEX readout is a text field.
  bool _typingHex = false;
  static const TextStyle _readout = ColorStatusBar.readout;
  void _commitHex(String text) {
    setState(() => _typingHex = false);
    final parsed = parseColorHex(text);
    if (parsed != null) {
      widget.onColorChanged(parsed);
    }
  }

  void _commitChannel(_Channel which, String text) {
    final typed = int.tryParse(text.trim());
    if (typed == null) {
      return;
    }
    final channels = colorChannels(widget.color);
    widget.onColorChanged(
      colorFromChannels(
        r: which == _Channel.r ? typed : channels.r,
        g: which == _Channel.g ? typed : channels.g,
        b: which == _Channel.b ? typed : channels.b,
      ),
    );
  }

  /// [which]'s number on the number pad, anchored under its readout, as
  /// every number the app types is ([showNumberPad]) — 🗣️F-683 (유저
  /// 2026-12-10): 「컬러패널의 RGB 숫자로 입력하는것도 넘버패드 띄우도록.
  /// 아무튼 숫자는 기본적으로 띄우는게 목표」. Digits alone: a channel takes
  /// no sign and no point. ↩️The readout turned into a field in its place,
  /// the keyboard up at once.
  Future<void> _typeOnThePad(
    BuildContext anchor,
    String keyValue,
    _Channel which,
    int value,
  ) => showNumberPad(
    anchor,
    keyValue: keyValue,
    initialText: '$value',
    keys: (minus: false, point: false),
    fieldKey: ValueKey<String>('$keyValue-input'),
    keyboardType: TextInputType.number,
    inputFormatters: halfWidthDigitsOnly,
    onSubmit: (text) => _commitChannel(which, text),
  );

  Widget _channel(String label, _Channel which, int value, double width) {
    final keyValue = 'color-status-${label.toLowerCase()}';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label ', style: _readout.copyWith(color: AppColors.textDim)),
        SizedBox(
          // Three digits, always — the cell holds its width at 5 and at
          // 255 so the next label never shifts.
          width: width,
          child: Builder(
            builder: (anchor) {
              void type() =>
                  unawaited(_typeOnThePad(anchor, keyValue, which, value));
              return MouseRegion(
                cursor: AppCursors.pressWhen(live: true),
                child: ControlPressClaim(
                  onPressed: type,
                  child: GestureDetector(
                    key: ValueKey<String>(keyValue),
                    behavior: HitTestBehavior.opaque,
                    onTap: silentPress(type),
                    child: Text(
                      '$value',
                      textAlign: TextAlign.right,
                      style: _readout,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final channels = colorChannels(widget.color);
    final cells = ColorStatusBar._cellsIn(context);
    return Container(
      height: ColorStatusBar.heightIn(context),
      padding: const EdgeInsets.symmetric(
        horizontal: ColorStatusBar._sidePadding,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Container(
            key: const ValueKey<String>('color-status-swatch'),
            width: ColorStatusBar._swatch,
            height: ColorStatusBar._swatch,
            // F-23: a chip that shows a colour is a circle, here as
            // everywhere ([ColorSlotPair] carries the whole reason).
            decoration: BoxDecoration(
              color: Color(widget.color),
              shape: BoxShape.circle,
              border: Border.all(color: colorScheme.outlineVariant),
            ),
          ),
          const SizedBox(width: ColorStatusBar._swatchGap),
          SizedBox(
            width: cells.hex,
            child: _typingHex
                ? InlineEditField(
                    fieldKey: const ValueKey<String>('color-status-hex-input'),
                    initialText: colorHexOf(widget.color).substring(1),
                    textStyle: _readout,
                    textAlign: TextAlign.left,
                    // A–F are digits here, so the field takes text.
                    keyboardType: TextInputType.text,
                    onSubmit: _commitHex,
                    onCancel: () => setState(() => _typingHex = false),
                  )
                : MouseRegion(
                    cursor: AppCursors.pressWhen(live: true),
                    child: ControlPressClaim(
                      onPressed: () => setState(() => _typingHex = true),
                      child: GestureDetector(
                        key: const ValueKey<String>('color-status-hex'),
                        behavior: HitTestBehavior.opaque,
                        onTap: silentPress(
                          () => setState(() => _typingHex = true),
                        ),
                        child: Text(colorHexOf(widget.color), style: _readout),
                      ),
                    ),
                  ),
          ),
          const Spacer(),
          _channel('R', _Channel.r, channels.r, cells.channel),
          const SizedBox(width: ColorStatusBar._channelGap),
          _channel('G', _Channel.g, channels.g, cells.channel),
          const SizedBox(width: ColorStatusBar._channelGap),
          _channel('B', _Channel.b, channels.b, cells.channel),
        ],
      ),
    );
  }
}
