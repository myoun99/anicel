import 'dart:async';

import 'package:flutter/material.dart';

import '../text/full_width_numerals.dart';
import 'app_window.dart' show AppWindow, AppWindowTextField;
import 'number_pad.dart';
import 'typed_numbers.dart';
import 'value_hands.dart' show ValuePencil;

/// A window's number: the window's own text field ([AppWindowTextField]) —
/// a press sets the caret, a drag selects, and it is typed as any text is
/// — with a pencil at its right ([ValuePencil]) that opens the number pad
/// under it ([typeOnTheNumberPad]). [controller] holds the number; what is
/// typed is written into it, by the keyboard or the pad, and [onChanged]
/// hears it.
///
/// 🗣️F-746 (유저 2026-12-23): 「지금 너비 변경 ui 자체가 버튼되서 넘버패드
/// 열리는데, 그게아니라 pc유저 편의를 위해 그냥 일반 텍스트창이랑 똑같이
/// 하되, 해당위젯 오른쪽에 연필버튼만들어서 그걸로도 조절할수있게하는느낌.
/// 공용창 다른곳도 손보도록」. ↩️The box was a button that opened the pad
/// (F-683-Q1 b, 2026-12-10).
///
/// The box is lit as focused while the keyboard or its pad is on it, or a
/// digit typed in its window goes to it ([TypedNumbers]). Where the number
/// is fixed (not [enabled]) the pencil keeps its place, dead.
///
/// Keyed `<keyValue>` the field, `<keyValue>-edit` the pencil and
/// `<keyValue>-input` the field its pad types in.
class NumberPadField extends StatefulWidget {
  const NumberPadField({
    super.key,
    required this.keyValue,
    required this.controller,
    this.keyboard,
    this.keys = (minus: false, point: false),
    this.enabled = true,
    this.prefixText,
    this.style,
    this.textAlign = TextAlign.start,
    this.onChanged,
    this.onSettled,
  });

  final String keyValue;
  final TextEditingController controller;

  /// Its place at the keyboard, where its window hands it the keyboard
  /// ([TypedNumber.keyboard]).
  final FocusNode? keyboard;

  final NumberPadKeys keys;
  final bool enabled;

  /// What stands before the number inside the box.
  final String? prefixText;
  final TextStyle? style;
  final TextAlign textAlign;

  /// Hears the text at every change of it.
  final ValueChanged<String>? onChanged;

  /// Hears the text once it is the number meant: Enter, the keyboard gone
  /// from it, the pad's ✓ — for a number that takes effect as it is typed,
  /// which a lone minus is not yet.
  final ValueChanged<String>? onSettled;

  @override
  State<NumberPadField> createState() => _NumberPadFieldState();
}

class _NumberPadFieldState extends State<NumberPadField> {
  late final FocusNode _keyboard = widget.keyboard ?? FocusNode();
  bool _padOpen = false;

  @override
  void initState() {
    super.initState();
    _keyboard.addListener(_keyboardMoved);
  }

  @override
  void dispose() {
    _keyboard.removeListener(_keyboardMoved);
    if (widget.keyboard == null) {
      _keyboard.dispose();
    }
    super.dispose();
  }

  void _keyboardMoved() {
    if (!_keyboard.hasFocus) {
      _settle();
    }
  }

  void _settle() => widget.onSettled?.call(widget.controller.text);

  /// The keyboard leaves the box for the pad and does not come back to it: a
  /// tablet's would come up again as the pad closes.
  Future<void> _openPad(BuildContext box) async {
    _keyboard.unfocus();
    setState(() => _padOpen = true);
    await typeOnTheNumberPad(
      box,
      keyValue: widget.keyValue,
      text: widget.controller.text,
      keys: widget.keys,
      onSubmit: (text) {
        widget.controller.text = text;
        widget.onChanged?.call(text);
        _settle();
      },
    );
    if (mounted) {
      setState(() => _padOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final goOn =
        TypedNumbers.enterOf(context, widget.keyValue) ??
        AppWindow.enterOf(context);
    final digitsOnly = widget.keys.digitsOnly;
    return Builder(
      builder: (box) => Row(
        children: [
          Expanded(
            child: AppWindowTextField(
              label: null,
              fieldKey: ValueKey<String>(widget.keyValue),
              controller: widget.controller,
              focusNode: _keyboard,
              enabled: widget.enabled,
              lit: _padOpen || TypedNumbers.goesTo(context, widget.keyValue),
              prefixText: widget.prefixText,
              style: widget.style,
              textAlign: widget.textAlign,
              keyboardType: digitsOnly
                  ? TextInputType.number
                  : TextInputType.numberWithOptions(
                      signed: widget.keys.minus,
                      decimal: widget.keys.point,
                    ),
              formatters: digitsOnly ? halfWidthDigitsOnly : halfWidthNumerals,
              // Come to by Enter, a number is typed anew on a tablet too.
              selectAllOnFocus: true,
              onChanged: widget.onChanged,
              onEnter: () {
                _settle();
                goOn?.call();
              },
            ),
          ),
          // Tab goes past it to the next field, as from any text field: the
          // hand on the keyboard has the number under it already.
          ExcludeFocusTraversal(
            child: ValuePencil(
              keyValue: '${widget.keyValue}-edit',
              height: _pencilHeight,
              enabled: widget.enabled,
              onPressed: () => unawaited(_openPad(box)),
            ),
          ),
        ],
      ),
    );
  }

  /// The pencil's height beside a window's field.
  static const double _pencilHeight = 32;
}
