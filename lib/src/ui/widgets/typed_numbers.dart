import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/input/modifier_keys.dart';
import '../shortcuts/focused_text_field.dart';
import '../text/full_width_numerals.dart';

/// One of the numbers a window is typed into ([TypedNumbers]): its box's key
/// base, what a number typed makes of it, what it starts at as Enter comes
/// on to it — null where it stays as it stood — and its field's place at the
/// keyboard, null where it is a readout.
typedef TypedNumber = ({
  String keyValue,
  ValueChanged<int> onTyped,
  int? startsAt,
  FocusNode? keyboard,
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
/// to the numbers, and it is theirs until a press takes it away, or a Tab
/// past the last of them: Enter on a button is that button's.
///
/// 🚨TAB GOES ON FROM THE NUMBER BEING TYPED, as from a field of its own: to
/// the next number as Enter does, and from the last to what stands after it
/// — with Shift the other way (F-746, 검증/메인PC 2026-12-24). ↩️From the
/// node round the whole window, whose first is its ✕: 「2560 Tab 1440」 was
/// 25601440 wide, and an Enter after the Tab closed the window with it lost.
///
/// A NUMBER IN A FIELD OF ITS OWN (`NumberPadField`, F-746) is typed by the
/// field while the keyboard is on it, as any text is; Enter in it goes on to
/// the next number's field, and from the last it does what the window asks
/// ([enterOf]). Left by a press on nothing, the keyboard is the window's
/// again.
///
/// ⛔A digit typed with the keyboard on no field does not open the field: it
/// is one road for a readout and a field alike, and a field takes the IME
/// back with the keyboard (`KeyboardImeSwitch`) — on a Japanese one left on,
/// the digits after the first would be its draft, and Enter the draft's.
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

  /// What the window's yes does — nothing while it stands off.
  final VoidCallback? onEnter;
  final Widget child;

  /// Whether the number whose box is [keyValue] is the one a digit goes to.
  static bool goesTo(BuildContext context, String keyValue) =>
      _of(context)?.keyValue == keyValue;

  /// What Enter does in the field of the number whose box is [keyValue]:
  /// null where its window is not one of numbers.
  static VoidCallback? enterOf(BuildContext context, String keyValue) {
    final enterIn = _of(context)?.enterIn;
    return enterIn == null ? null : () => enterIn(keyValue);
  }

  /// The readout of the number whose box is [keyValue], in its place among
  /// what the keyboard goes through: no stop of its own, nor are its hands
  /// ([NumberPadField] passes its pencil by too) — a Tab off it goes on
  /// from there. [readout] itself where its window is not one of numbers.
  static Widget placed(
    BuildContext context,
    String keyValue, {
    required Widget readout,
  }) {
    final placeOf = _of(context)?.placeOf;
    return placeOf == null
        ? readout
        : Focus(
            focusNode: placeOf(keyValue),
            skipTraversal: true,
            descendantsAreTraversable: false,
            includeSemantics: false,
            child: readout,
          );
  }

  static _TypedInto? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TypedInto>();

  @override
  State<TypedNumbers> createState() => _TypedNumbersState();
}

class _TypedNumbersState extends State<TypedNumbers> {
  final FocusNode _node = FocusNode(
    debugLabel: 'the window\'s numbers',
    skipTraversal: true,
  );

  /// The places of the numbers that are readouts, by their boxes
  /// ([TypedNumbers.placed]).
  final Map<String, FocusNode> _places = {};

  FocusNode _placeOf(String keyValue) => _places.putIfAbsent(
    keyValue,
    () => FocusNode(debugLabel: keyValue, skipTraversal: true),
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

  static bool _isEnter(KeyEvent event) =>
      event.logicalKey == LogicalKeyboardKey.enter ||
      event.logicalKey == LogicalKeyboardKey.numpadEnter;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final numbers = widget.numbers();
    if (event is KeyUpEvent ||
        numbers.isEmpty ||
        ModifierKeys.isControlOrCommandPressed ||
        ModifierKeys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final inAField = focusedTextField() != null;
    // Held down, it is one Enter: the next number is not passed by.
    if (event is KeyRepeatEvent &&
        _isEnter(event) &&
        (inAField || _node.hasPrimaryFocus)) {
      return KeyEventResult.handled;
    }
    return inAField ? KeyEventResult.ignored : _keyToTheNumbers(numbers, event);
  }

  /// A key with the keyboard on no field: its digit goes to the number the
  /// window is at.
  KeyEventResult _keyToTheNumbers(List<TypedNumber> numbers, KeyEvent event) {
    final index = _indexIn(numbers);
    final typing = _typingInto(numbers[index]);
    return switch (event.logicalKey) {
      _ when _isEnter(event) && _node.hasPrimaryFocus => _enter(
        typing == null ? null : numbers.elementAtOrNull(index + 1),
      ),
      LogicalKeyboardKey.tab when _node.hasPrimaryFocus => _tab(
        numbers,
        index,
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
      _comeTo(next);
    }
    return KeyEventResult.handled;
  }

  void _comeTo(TypedNumber number) {
    setState(() => _at = number.keyValue);
    if (number.startsAt case final start?) {
      number.onTyped(start);
    }
  }

  /// Tab with the keyboard on the numbers, at the one at [index]: on to the
  /// one after it, or with none to what the keyboard finds after its place —
  /// with Shift, before.
  KeyEventResult _tab(List<TypedNumber> numbers, int index) {
    _typing = null;
    final back = ModifierKeys.isShiftPressed;
    final to = back ? index - 1 : index + 1;
    if (to >= 0 && to < numbers.length) {
      _comeTo(numbers[to]);
      return KeyEventResult.handled;
    }
    final (:keyValue, onTyped: _, startsAt: _, :keyboard) = numbers[index];
    final place = (keyboard ?? _placeOf(keyValue))..requestFocus();
    back ? place.previousFocus() : place.nextFocus();
    return KeyEventResult.handled;
  }

  /// Enter in the field of the number whose box is [keyValue]: the next
  /// number's field is handed the keyboard ([_enter]).
  void _enterIn(String keyValue) {
    final numbers = widget.numbers();
    final at = numbers.indexWhere((number) => number.keyValue == keyValue);
    final next = numbers.elementAtOrNull(at + 1);
    _enter(next);
    next?.keyboard?.requestFocus();
  }

  /// The keyboard gone from everything in the window and taken by nothing —
  /// a press beside a field lets go of it — is the numbers' again.
  void _keyboardMoved(bool isInTheWindow) {
    if (!isInTheWindow && (_node.enclosingScope?.hasPrimaryFocus ?? false)) {
      _node.requestFocus();
    }
  }

  /// A press in the window may set a number itself: the digits after it are
  /// a new number's.
  void _pressed(PointerDownEvent _) => _typing = null;

  @override
  void dispose() {
    _node.dispose();
    for (final place in _places.values) {
      place.dispose();
    }
    super.dispose();
  }

  /// The box a digit goes to: of the field the keyboard is on, which the
  /// window is at from then on, else of the number it is at — and none while
  /// something lies over the window, a pad or a list.
  String? _goesTo(BuildContext context) {
    final numbers = widget.numbers();
    if (numbers.isEmpty || ModalRoute.isCurrentOf(context) == false) {
      return null;
    }
    final typed = numbers
        .where((number) => number.keyboard?.hasFocus ?? false)
        .firstOrNull;
    if (typed != null) {
      _at = typed.keyValue;
    }
    return numbers[_indexIn(numbers)].keyValue;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      for (final number in widget.numbers()) number.keyboard,
    ]),
    builder: (context, child) => _TypedInto(
      keyValue: _goesTo(context),
      enterIn: _enterIn,
      placeOf: _placeOf,
      child: child!,
    ),
    child: Focus(
      focusNode: _node,
      onKeyEvent: _key,
      onFocusChange: _keyboardMoved,
      child: Listener(
        onPointerDown: _pressed,
        child: widget.child,
      ),
    ),
  );
}

class _TypedInto extends InheritedWidget {
  const _TypedInto({
    required this.keyValue,
    required this.enterIn,
    required this.placeOf,
    required super.child,
  });

  final String? keyValue;

  /// Enter in the field of a number, by its box.
  final ValueChanged<String> enterIn;

  /// The place of a number that is a readout, by its box.
  final FocusNode Function(String keyValue) placeOf;

  @override
  bool updateShouldNotify(_TypedInto oldWidget) =>
      oldWidget.keyValue != keyValue;
}
