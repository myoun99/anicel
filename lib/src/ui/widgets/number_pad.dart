import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../input/control_press_claim.dart';
import '../text/app_strings.dart';
import '../text/full_width_numerals.dart';
import '../theme/app_theme.dart' show AppCursors;
import '../theme/disabled_ink.dart';
import 'anchored_popup.dart';
import 'app_icon_button.dart';
import 'in_place_edit.dart';
import 'inline_edit_field.dart';
import 'selected_text_controller.dart';
import 'typed_numbers.dart';

/// What a typed number takes besides its digits — which of the pad's keys
/// stay lit. 🗣️I-134 (유저 2026-10-27): 「-가 존재하는 숫자라면 -넣고 그런식
/// … 입력할수있는 값에 따라 … 대응 불가능한거면 비활성화시키도록」.
typedef NumberPadKeys = ({bool minus, bool point});

/// THE NUMBER PAD a value's pencil opens, anchored under the value — the
/// number at its top, the keys under it.
///
/// 🗣️I-134 (유저 2026-10-27): 「숫자만 입력하는 값이라면 전용 숫자 앵커
/// 팝오버창 만들어서 그거로 입력가능하게 … 텍스트는 지금 바로 텍스트
/// 선택한 상태인데, 그러면 바로 키보드 올라와버리니까 선택하지 않은 상태로
/// 두고 숫자 누르면 기존 숫자 지워지고 해당 숫자 입력되는느낌. 위에 숫자
/// 텍스트 클릭하면 직접 키보드로 수정할수있게 텍스트 선택된상태 들어감 …
/// 디자인 자체는 따라하면 안되니 우리식으로 재 디자인」.
///
/// It types as the field types ([InlineEditField], whose law it keeps):
/// the number opens whole — selected, though nothing shows it and no
/// keyboard rises — so the first key replaces it; ✓ or Enter commits, a
/// press outside commits what was typed and drops an untouched number,
/// Escape abandons. Its top is that one field once pressed: the keyboard
/// rises on the number, all of it selected, and the keys still type into
/// it. [onSubmit] hears the text once, its numerals half-width; the host
/// parses and clamps, as it does a typed field's.
///
/// ↩️The pencil opened the field in the value's own place (`ValuePencil`,
/// 2026-10-10), the keyboard up at once.
Future<void> showNumberPad(
  BuildContext anchorContext, {
  required String keyValue,
  required String initialText,
  required NumberPadKeys keys,
  required ValueChanged<String> onSubmit,
  Key? fieldKey,
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,
}) => showAnchoredPopup<void>(
  anchorContext,
  label: '$keyValue-pad',
  width: _NumberPad.width,
  height: _NumberPad.height,
  builder: (context, close) => _NumberPad(
    keyValue: keyValue,
    initialText: initialText,
    keys: keys,
    onSubmit: onSubmit,
    close: close,
    fieldKey: fieldKey,
    keyboardType: keyboardType,
    inputFormatters: inputFormatters,
  ),
);

/// A number a press types on the number pad, anchored under it ([showNumberPad])
/// — its face as its host draws it: a colour channel's bare digits, a
/// window's field box ([NumberPadField]). `keyValue` is the face,
/// `<keyValue>-input` the field its pad types in.
///
/// 🗣️F-683 (유저 2026-12-10): 「컬러패널의 RGB 숫자로 입력하는것도 넘버패드
/// 띄우도록. 아무튼 숫자는 기본적으로 띄우는게 목표」 · F-683-Q1 b: 「상자
/// 칸은 그대로, 칸을 누르면 그 아래 넘버패드」 — the channels' cell, made
/// the one every such number is typed in.
class NumberPadCell extends StatelessWidget {
  const NumberPadCell({
    super.key,
    required this.keyValue,
    required this.text,
    required this.keys,
    required this.onSubmit,
    required this.child,
    this.enabled = true,
    this.onOpened,
    this.onClosed,
  });

  final String keyValue;

  /// The number the pad opens on.
  final String text;
  final NumberPadKeys keys;

  /// The text typed, its numerals half-width; the host parses and clamps.
  final ValueChanged<String> onSubmit;
  final Widget child;

  /// Whether a press opens the pad.
  final bool enabled;

  /// Told as the pad opens, and as it closes.
  final VoidCallback? onOpened;
  final VoidCallback? onClosed;

  /// A number with neither a sign nor a point takes digits alone, on the
  /// number keyboard (`DragValueLabel`'s pencil asks so too).
  bool get _digitsOnly => !keys.minus && !keys.point;

  Future<void> _open(BuildContext anchor) async {
    onOpened?.call();
    await showNumberPad(
      anchor,
      keyValue: keyValue,
      initialText: text,
      keys: keys,
      fieldKey: ValueKey<String>('$keyValue-input'),
      keyboardType: _digitsOnly ? TextInputType.number : null,
      inputFormatters: _digitsOnly ? halfWidthDigitsOnly : null,
      onSubmit: onSubmit,
    );
    onClosed?.call();
  }

  @override
  Widget build(BuildContext context) => Builder(
    builder: (anchor) {
      void open() => unawaited(_open(anchor));
      return MouseRegion(
        cursor: AppCursors.pressWhen(live: enabled),
        child: ControlPressClaim(
          onPressed: enabled ? open : null,
          child: GestureDetector(
            key: ValueKey<String>(keyValue),
            behavior: HitTestBehavior.opaque,
            onTap: silentPress(enabled ? open : null),
            child: child,
          ),
        ),
      );
    },
  );
}

/// A window's number in the field box it stood in, typed on the number pad
/// under it ([NumberPadCell], F-683-Q1 b). [controller] holds the number as
/// the field's text did: what is typed is written into it, then
/// [onChanged] hears it. The box is the theme's, as a text field draws it,
/// lit as focused while its pad is open or a digit typed in its window goes
/// to it ([TypedNumbers]); `<keyValue>-text` is its number.
class NumberPadField extends StatefulWidget {
  const NumberPadField({
    super.key,
    required this.keyValue,
    required this.controller,
    this.keys = (minus: false, point: false),
    this.enabled = true,
    this.decoration,
    this.style,
    this.textAlign = TextAlign.start,
    this.onChanged,
  });

  final String keyValue;
  final TextEditingController controller;
  final NumberPadKeys keys;
  final bool enabled;

  /// What the box wears besides the theme's — a prefix, a hint.
  final InputDecoration? decoration;

  /// What the text wears over the theme's, and where it stands — as the
  /// field it replaced set them.
  final TextStyle? style;
  final TextAlign textAlign;
  final ValueChanged<String>? onChanged;

  @override
  State<NumberPadField> createState() => _NumberPadFieldState();
}

class _NumberPadFieldState extends State<NumberPadField> {
  bool _padOpen = false;

  void _typed(String text) {
    widget.controller.text = text;
    widget.onChanged?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A text field's own face: its theme's box, its text in the style it
    // types in.
    final style =
        ((theme.useMaterial3
                    ? theme.textTheme.bodyLarge
                    : theme.textTheme.titleMedium) ??
                const TextStyle())
            .merge(widget.style);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => NumberPadCell(
        keyValue: widget.keyValue,
        text: widget.controller.text,
        keys: widget.keys,
        enabled: widget.enabled,
        onSubmit: _typed,
        onOpened: () => setState(() => _padOpen = true),
        onClosed: () {
          if (mounted) {
            setState(() => _padOpen = false);
          }
        },
        child: InputDecorator(
          decoration: (widget.decoration ?? const InputDecoration())
              .applyDefaults(theme.inputDecorationTheme)
              .copyWith(enabled: widget.enabled),
          isFocused:
              _padOpen || TypedNumbers.goesTo(context, widget.keyValue),
          isEmpty: widget.controller.text.isEmpty,
          child: Text(
            widget.controller.text,
            key: ValueKey<String>('${widget.keyValue}-text'),
            maxLines: 1,
            textAlign: widget.textAlign,
            style: style.copyWith(
              color: dimmedIfDisabled(
                style.color ?? theme.colorScheme.onSurface,
                enabled: widget.enabled,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a press of a key makes of [value]: [text] typed into its
/// selection — the whole number while the pad has just opened.
///
/// A point the number already has outside the selection is not typed
/// again, a point with no digit before it is typed after a zero, and a
/// lone leading zero gives way to the digit after it.
TextEditingValue numberPadTyped(TextEditingValue value, String text) {
  final TextSelection(:start, :end) = value.selection;
  final kept = value.text.replaceRange(start, end, '');
  if (text == '.' && kept.contains('.')) {
    return value;
  }
  final before = value.text.substring(0, start);
  final key = text == '.' && !RegExp(r'\d$').hasMatch(before) ? '0.' : text;
  var typed = value.text.replaceRange(start, end, key);
  var caret = start + key.length;
  if (RegExp(r'^-?0\d').hasMatch(typed)) {
    final zero = typed.indexOf('0');
    typed = typed.replaceRange(zero, zero + 1, '');
    caret -= 1;
  }
  return TextEditingValue(
    text: typed,
    selection: TextSelection.collapsed(offset: caret),
  );
}

/// What the minus key makes of [value]: a minus to start a number with,
/// over a number still whole in the selection — else the number's sign,
/// turned.
TextEditingValue numberPadNegated(TextEditingValue value) {
  final TextSelection(:start, :end) = value.selection;
  if (start == 0 && end == value.text.length) {
    return numberPadTyped(value, '-');
  }
  final negative = value.text.startsWith('-');
  final shift = negative ? -1 : 1;
  return TextEditingValue(
    text: negative ? value.text.substring(1) : '-${value.text}',
    selection: TextSelection(
      baseOffset: (start + shift).clamp(0, value.text.length + shift),
      extentOffset: (end + shift).clamp(0, value.text.length + shift),
    ),
  );
}

/// What the backspace key makes of [value]: the selection gone, or the
/// character before the caret.
TextEditingValue numberPadErased(TextEditingValue value) {
  final TextSelection(:start, :end) = value.selection;
  final from = start == end ? (start - 1).clamp(0, start) : start;
  return TextEditingValue(
    text: value.text.replaceRange(from, end, ''),
    selection: TextSelection.collapsed(offset: from),
  );
}

class _NumberPad extends StatefulWidget {
  const _NumberPad({
    required this.keyValue,
    required this.initialText,
    required this.keys,
    required this.onSubmit,
    required this.close,
    this.fieldKey,
    this.keyboardType,
    this.inputFormatters,
  });

  final String keyValue;
  final String initialText;
  final NumberPadKeys keys;
  final ValueChanged<String> onSubmit;
  final VoidCallback close;
  final Key? fieldKey;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  /// A key's box: a finger's, in a window the pencil opened.
  static const double _keyWidth = 40;
  static const double _keyHeight = 32;
  static const double _gap = 4;

  /// How tall the number at the top stands.
  static const double _numberHeight = 32;

  static const TextStyle _numberStyle = TextStyle(fontSize: 16);

  static const double _pad = AnchoredPopupText.bodyPaddingValue;

  static const double width = 2 * _pad + 4 * _keyWidth + 3 * _gap;
  static const double height =
      2 * _pad +
      _numberHeight +
      AnchoredPopupText.titleGap +
      4 * _keyHeight +
      3 * _gap;

  @override
  State<_NumberPad> createState() => _NumberPadState();
}

class _NumberPadState extends State<_NumberPad> {
  late final TextEditingController _controller = selectedTextController(
    widget.initialText,
  );

  /// Whether the number is typed by the keyboard: its top was pressed.
  bool _keyboard = false;

  /// Once, Escape and a press away ([InPlaceEdit]). ✓, Enter and Escape
  /// close the pad as they settle it; a press away is the pad closing
  /// already ([_closedFromOutside]).
  late final InPlaceEdit _entry = InPlaceEdit(
    seed: widget.initialText,
    read: (typed) => toHalfWidthNumerals(typed).trim(),
    onCommit: (number) => widget.onSubmit(number),
    onAbandon: () {},
  );

  /// The pad and its field are one region: a press on a key is not a
  /// press away from the field.
  final Object _region = Object();

  @override
  void dispose() {
    _controller.dispose();
    _entry.dispose();
    super.dispose();
  }

  void _edit(TextEditingValue Function(TextEditingValue) edit) =>
      setState(() => _controller.value = edit(_controller.value));

  void _commit([String? text]) {
    _entry.commit(text ?? _controller.text);
    widget.close();
  }

  void _abandon() {
    _entry.abandon();
    widget.close();
  }

  /// Closed from outside — a press away from it.
  void _closedFromOutside() => _entry.leave(_controller.text);

  void _typeByKeyboard() => setState(() {
    _keyboard = true;
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  });

  /// A hardware key while the pad types: what its keys would do.
  KeyEventResult _hardwareKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _abandon();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _commit();
    } else if (key == LogicalKeyboardKey.backspace) {
      _edit(numberPadErased);
    } else {
      final typed = toHalfWidthNumerals(event.character ?? '');
      final press = _pressOf(typed);
      if (press == null) {
        return KeyEventResult.ignored;
      }
      press();
    }
    return KeyEventResult.handled;
  }

  /// What the key that types [glyph] does, or null where it does nothing.
  VoidCallback? _pressOf(String glyph) => switch (glyph) {
    '-' when widget.keys.minus => () => _edit(numberPadNegated),
    '.' when widget.keys.point => () => _edit(
      (value) => numberPadTyped(value, '.'),
    ),
    _ when RegExp(r'^\d$').hasMatch(glyph) => () => _edit(
      (value) => numberPadTyped(value, glyph),
    ),
    _ => null,
  };

  Widget _number() {
    final style = DefaultTextStyle.of(context).style.merge(
      _NumberPad._numberStyle,
    );
    final number = _keyboard
        ? InlineEditField(
            fieldKey: widget.fieldKey,
            controller: _controller,
            groupId: _region,
            initialText: widget.initialText,
            textStyle: style,
            textAlign: TextAlign.right,
            signed: widget.keys.minus,
            keyboardType: widget.keyboardType,
            inputFormatters: widget.inputFormatters,
            onSubmit: _commit,
            onCancel: _abandon,
          )
        : ControlPressClaim(
            onPressed: _typeByKeyboard,
            child: MouseRegion(
              cursor: SystemMouseCursors.text,
              child: SizedBox.expand(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _controller.text,
                    key: ValueKey<String>('${widget.keyValue}-pad-number'),
                    maxLines: 1,
                    style: style,
                  ),
                ),
              ),
            ),
          );
    return SizedBox(height: _NumberPad._numberHeight, child: number);
  }

  Widget _key(
    String name,
    Widget glyph,
    VoidCallback? onPressed, {
    String tooltip = '',
    int rows = 1,
  }) => AppIconButton(
    keyValue: '${widget.keyValue}-pad-$name',
    tooltip: tooltip,
    outlined: true,
    size: AppIconButtonBox(
      width: _NumberPad._keyWidth,
      height: rows * _NumberPad._keyHeight + (rows - 1) * _NumberPad._gap,
      iconSize: 18,
    ),
    icon: glyph,
    onPressed: onPressed,
  );

  Widget _typing(String glyph) => _key(
    switch (glyph) {
      '-' => 'minus',
      '.' => 'point',
      _ => glyph,
    },
    glyph == '-'
        ? const Icon(Icons.remove)
        : Text(glyph, style: const TextStyle(fontSize: 16)),
    _pressOf(glyph),
  );

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox.square(dimension: _NumberPad._gap);
    Widget row(List<String> glyphs) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _NumberPad._gap,
      children: [for (final glyph in glyphs) _typing(glyph)],
    );
    final strings = AppText.strings;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closedFromOutside();
        }
      },
      child: TapRegion(
        groupId: _region,
        child: Focus(
          autofocus: true,
          onKeyEvent: _keyboard ? null : _hardwareKey,
          child: Padding(
            padding: AnchoredPopupText.bodyPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _number(),
                const SizedBox(height: AnchoredPopupText.titleGap),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: _NumberPad._gap,
                      children: [
                        row(const ['7', '8', '9']),
                        row(const ['4', '5', '6']),
                        row(const ['1', '2', '3']),
                        row(const ['-', '0', '.']),
                      ],
                    ),
                    gap,
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: _NumberPad._gap,
                      children: [
                        _key(
                          'backspace',
                          const Icon(Icons.backspace_outlined),
                          () => _edit(numberPadErased),
                          tooltip: strings.commonDelete,
                          rows: 2,
                        ),
                        _key(
                          'enter',
                          const Icon(Icons.check),
                          _commit,
                          tooltip: strings.commonApply,
                          rows: 2,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
