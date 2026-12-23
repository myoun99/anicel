import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/input/modifier_keys.dart';
import '../text/full_width_numerals.dart';

/// One of the numbers a window is typed into ([TypedNumbers]): its box's key
/// base, what a number typed makes of it, and what it starts at as Enter
/// comes on to it — null where it stays as it stood.
typedef TypedNumber = ({
  String keyValue,
  ValueChanged<int> onTyped,
  int? startsAt,
});

/// A WINDOW THAT IS FOR A NUMBER, or for two that are one answer, typed into
/// from the keyboard as it stands: a digit goes to its first number, in
/// place of what stood there; Enter goes on to the next, and from the last
/// it does what the window asks.
///
/// 🗣️I-238 (유저 2026-12-22): 「대상이 확실한 곳에선 키보드 숫자입력으로 바로
/// 대상 숫자 바뀌게. 프레임에서는 60누르면 60으로 바뀌고 엔터누르면 적용.
/// 초+코마같은 2개있는곳에선 60누르고 엔터누르면 60+0되고 20누르면 60+20되고
/// 다음엔터에서 적용됨 … 아무튼 규칙 단순하게.」 The windows a number is one
/// of many things in (a marker's length, the settings) are not this.
///
/// The window still opens with the keyboard on its yes (F-638), so an Enter
/// with nothing typed answers as it did. The first digit takes the keyboard
/// to the numbers, and it is theirs until a Tab or a press takes it away:
/// Enter on a button is that button's.
class TypedNumbers extends StatefulWidget {
  const TypedNumbers({
    super.key,
    required this.numbers,
    required this.onEnter,
    required this.child,
  });

  /// The window's numbers in the order they are typed, asked as each key
  /// comes: two can come before the window is built again.
  final List<TypedNumber> Function() numbers;

  /// What the window's yes does, null while it stands off.
  final VoidCallback? onEnter;
  final Widget child;

  /// Whether the number whose box is [keyValue] is the one a digit goes to.
  static bool goesTo(BuildContext context, String keyValue) =>
      context.dependOnInheritedWidgetOfExactType<_TypedInto>()?.keyValue ==
      keyValue;

  @override
  State<TypedNumbers> createState() => _TypedNumbersState();
}

class _TypedNumbersState extends State<TypedNumbers> {
  final FocusNode _node = FocusNode(
    debugLabel: 'the window\'s numbers',
    skipTraversal: true,
  );

  /// The number Enter came on to, by its box — the first until then, and
  /// where the window no longer has it.
  String? _at;

  /// The digits typed so far, and the number they go to as it was when the
  /// first of them came: a koma past the rate has counted on into the
  /// seconds by the third.
  ({TypedNumber number, String digits})? _typing;

  int _indexIn(List<TypedNumber> numbers) {
    final at = numbers.indexWhere((number) => number.keyValue == _at);
    return at < 0 ? 0 : at;
  }

  /// What is typed into [number], or null where nothing is.
  ({TypedNumber number, String digits})? _typingInto(TypedNumber number) =>
      _typing?.number.keyValue == number.keyValue ? _typing : null;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final numbers = widget.numbers();
    if (event is KeyUpEvent ||
        numbers.isEmpty ||
        ModifierKeys.isControlOrCommandPressed ||
        ModifierKeys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final index = _indexIn(numbers);
    final typing = _typingInto(numbers[index]);
    return switch (event.logicalKey) {
      // Held down, it is one Enter: the next number is not passed by.
      LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when _node.hasPrimaryFocus =>
        event is KeyRepeatEvent
            ? KeyEventResult.handled
            : _enter(
                typing == null ? null : numbers.elementAtOrNull(index + 1),
              ),
      LogicalKeyboardKey.backspace when typing != null => _type(
        typing.number,
        typing.digits.isEmpty
            ? ''
            : typing.digits.substring(0, typing.digits.length - 1),
      ),
      _ => switch (toHalfWidthNumerals(event.character ?? '')) {
        final digit when _digit.hasMatch(digit) => _type(
          typing?.number ?? numbers[index],
          '${typing?.digits ?? ''}$digit',
        ),
        _ => KeyEventResult.ignored,
      },
    };
  }

  static final RegExp _digit = RegExp(r'^\d$');

  KeyEventResult _type(TypedNumber number, String digits) {
    final typed = digits.isEmpty ? 0 : int.tryParse(digits);
    // More digits than a number holds are none of it.
    if (typed != null) {
      _node.requestFocus();
      _typing = (number: number, digits: digits);
      number.onTyped(typed);
    }
    return KeyEventResult.handled;
  }

  /// Enter with the keyboard on the numbers: on to [next], or with none the
  /// window's yes.
  KeyEventResult _enter(TypedNumber? next) {
    _typing = null;
    if (next == null) {
      widget.onEnter?.call();
    } else {
      setState(() => _at = next.keyValue);
      if (next.startsAt case final start?) {
        next.onTyped(start);
      }
    }
    return KeyEventResult.handled;
  }

  /// A press in the window may set a number itself: the digits after it are
  /// a new number's.
  void _pressed(PointerDownEvent _) => _typing = null;

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final numbers = widget.numbers();
    return _TypedInto(
      keyValue: numbers.isEmpty ? null : numbers[_indexIn(numbers)].keyValue,
      child: Focus(
        focusNode: _node,
        onKeyEvent: _key,
        child: Listener(
          onPointerDown: _pressed,
          child: widget.child,
        ),
      ),
    );
  }
}

class _TypedInto extends InheritedWidget {
  const _TypedInto({required this.keyValue, required super.child});

  final String? keyValue;

  @override
  bool updateShouldNotify(_TypedInto oldWidget) =>
      oldWidget.keyValue != keyValue;
}
