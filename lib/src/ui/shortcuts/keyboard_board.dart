import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;

import '../../native/windows_keyboard_type.dart';
import '../../services/flutter_test_run.dart';
import 'shortcut_activator_codec.dart'
    show isModifiersAlone, modifiersAloneActivator;

/// The keyboards the shortcut window draws — a physical arrangement and
/// the letters printed on it.
///
/// 🗣️the-shortcut-window-reads-like-the-pros-Q5 a (유저 2026-12-13, 「Q5는
/// 추천대로」): 「실제 키보드를 따르고, 그림 머리에서 바꿀 수도」 — the
/// board the OS says is plugged in ([KeyboardBoard.ofThisMachine]), and
/// US · JIS · 한국 · ISO to switch to; a key only one board has (変換 · ¥ ·
/// 한/영 …) is drawn on it, and one the app is never handed is dimmed.
///
/// ⚠️MY READING (ISO): the ISO shape wears the US letters. ISO is a shape
/// many countries print their own letters on, and Windows names a symbol
/// key by its US twin whatever is printed on it (measured below) — so the
/// US letters are the ones the keys answer to under the US layout on an ISO
/// keyboard, and no country's set is right for the rest.
enum KeyboardBoard {
  us('US'),
  jis('JIS'),
  korean(null),
  iso('ISO');

  const KeyboardBoard(this.shortName);

  /// What its switch says in every language, or null for the one whose
  /// name the program language writes (`shortcutBoardKorean`).
  final String? shortName;

  /// The board this machine's keyboard is, where the OS says: Windows'
  /// `GetKeyboardType` — 7 Japanese, 8 Korean, any other a 101/102-key
  /// board, which is US (ISO and ANSI answer alike: 4). Null where the OS
  /// is not asked — macOS, iOS and Android give the app no way to ask
  /// through Flutter (the card's Q5 facts, 2026-12-13).
  ///
  /// A test asks no machine: its board is the one [debugOfThisMachine]
  /// stands in, or none.
  static KeyboardBoard? ofThisMachine() {
    if (underFlutterTest) {
      return debugOfThisMachine;
    }
    return switch (windowsKeyboardType()) {
      null => null,
      7 => KeyboardBoard.jis,
      8 => KeyboardBoard.korean,
      _ => KeyboardBoard.us,
    };
  }

  /// Stands in for the machine's keyboard, in a test.
  @visibleForTesting
  static KeyboardBoard? debugOfThisMachine;

  /// Its keys, laid out.
  List<KeyCap> get caps => _caps[this]!;

  static final Map<KeyboardBoard, List<KeyCap>> _caps = {
    for (final board in values) board: _lay(board),
  };

  /// Where [pressed] — a key as the app heard it — is on this board: the
  /// cap the app hears it at, its modifiers held. Null for a key no cap of
  /// the board is heard as.
  KeyPress? placeOf(SingleActivator pressed, TargetPlatform platform) {
    final held = Held.of(pressed);
    for (final cap in caps) {
      if (isModifiersAlone(pressed)
          ? cap.modifier != null && held.has(cap.modifier!)
          : cap.heardOn(platform) == pressed.trigger) {
        return (
          cap,
          cap.modifier == null ? held : held.without(cap.modifier!),
        );
      }
    }
    return null;
  }
}

/// The keyboard as a shortcut's activator reads it (`accepts`) while a cap
/// is pressed in the drawing: [held] held, and nothing else — the drawing's
/// own, never the engine's record.
final class PictureKeyboard extends HardwareKeyboard {
  PictureKeyboard(this.held);

  final Held held;

  @override
  Set<LogicalKeyboardKey> get logicalKeysPressed => {
    if (held.control) LogicalKeyboardKey.controlLeft,
    if (held.shift) LogicalKeyboardKey.shiftLeft,
    if (held.alt) LogicalKeyboardKey.altLeft,
    if (held.meta) LogicalKeyboardKey.metaLeft,
  };

  @override
  bool isLogicalKeyPressed(LogicalKeyboardKey key) =>
      logicalKeysPressed.contains(key);

  @override
  Set<PhysicalKeyboardKey> get physicalKeysPressed => const {};

  @override
  bool isPhysicalKeyPressed(PhysicalKeyboardKey key) => false;

  @override
  Set<KeyboardLockMode> get lockModesEnabled => const {};
}

/// A modifier a key cap is.
enum CapModifier { control, shift, alt, meta }

/// The modifiers held as a key goes down.
@immutable
final class Held {
  const Held({
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  /// [key]'s own modifiers.
  Held.of(SingleActivator key)
    : control = key.control,
      shift = key.shift,
      alt = key.alt,
      meta = key.meta;

  static const none = Held();

  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  bool has(CapModifier modifier) => switch (modifier) {
    CapModifier.control => control,
    CapModifier.shift => shift,
    CapModifier.alt => alt,
    CapModifier.meta => meta,
  };

  /// These, with [modifier] held or let go as [down] says.
  Held set(CapModifier modifier, {required bool down}) => Held(
    control: modifier == CapModifier.control ? down : control,
    shift: modifier == CapModifier.shift ? down : shift,
    alt: modifier == CapModifier.alt ? down : alt,
    meta: modifier == CapModifier.meta ? down : meta,
  );

  Held without(CapModifier modifier) => set(modifier, down: false);

  /// What is held in either.
  Held or(Held other) => Held(
    control: control || other.control,
    shift: shift || other.shift,
    alt: alt || other.alt,
    meta: meta || other.meta,
  );

  @override
  bool operator ==(Object other) =>
      other is Held &&
      other.control == control &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(control, shift, alt, meta);
}

/// A cap pressed with [held] held.
typedef KeyPress = (KeyCap cap, Held held);

/// One key of a [KeyboardBoard]: where it stands, what is printed on it,
/// and what the app hears when it goes down.
@immutable
final class KeyCap {
  const KeyCap._(
    this.id,
    this.label, {
    required this.x,
    required this.row,
    required this.width,
    required this.tall,
    required this.heard,
    required this.types,
    required this.shifted,
    required this.modifier,
    required this.offOnWindows,
  });

  /// Its name in the window's keys (`shortcut-keycap-<id>`).
  final String id;

  /// What is printed on it.
  final String label;

  /// Where it stands, in keys from the board's left; its [row] from the
  /// function keys' (0) down.
  final double x;
  final int row;

  /// How wide it is, in keys; [tall] stands it in the row under too.
  final double width;
  final bool tall;

  /// The key Windows hands the app for it — null where it hands none.
  ///
  /// 🔬MEASURED (2026-12-13, the Surface, a Japanese keyboard, scan codes
  /// through `SendInput` into the shortcut window's search by key): the
  /// engine names a symbol key by its virtual key's US meaning, not by the
  /// character the layout prints on it — on JIS the ^ key is `quote`, @ is
  /// `backquote`, : is `semicolon` and ; is `equal`; ろ is the key 0xE2,
  /// かな 0xF2, 無変換 the Windows key 0x1D, and 変換 `convert`.
  final LogicalKeyboardKey? heard;

  /// The characters it types, and typed under Shift.
  final String? types;
  final String? shifted;

  /// The modifier it is, if it is one.
  final CapModifier? modifier;

  /// Whether Windows keeps it from the app: 英数 — no key comes — 半/全 —
  /// a different key each press, 0xF3 then 0xF4 (measured as [heard]) —
  /// and the Windows keys, the Start menu's (⚠️MY READING: not pressed).
  final bool offOnWindows;

  /// The key the app hears for it on [platform]: Windows' as measured
  /// ([heard]); elsewhere the character it types, where there is one the
  /// keys are named by (❔not measured — macOS, iOS and Android name a
  /// key by its layout's character, by their documentation).
  LogicalKeyboardKey? heardOn(TargetPlatform platform) =>
      platform == TargetPlatform.windows
      ? heard
      : _keyTyping[types] ?? heard;

  /// Whether the app can be handed it on [platform].
  bool reachesOn(TargetPlatform platform) =>
      !(offOnWindows && platform == TargetPlatform.windows) &&
      (modifier != null || heardOn(platform) != null);

  /// The key-down [platform] hands the app as it goes down with [held]
  /// held — what a shortcut is asked to accept — or null for a modifier,
  /// or a key it hands none of. The character is the one the cap types,
  /// under Shift where Shift is held; ⚠️Windows types none under Ctrl
  /// (`pressableForms`' note).
  KeyDownEvent? downWith(Held held, TargetPlatform platform) {
    final key = heardOn(platform);
    if (modifier != null || key == null) {
      return null;
    }
    final typesNone = held.control && platform == TargetPlatform.windows;
    return KeyDownEvent(
      physicalKey: const PhysicalKeyboardKey(0),
      logicalKey: key,
      character: typesNone ? null : (held.shift ? shifted : types),
      timeStamp: Duration.zero,
    );
  }

  /// The key it is pressed as with [held] held: a modifier's, those
  /// modifiers alone.
  SingleActivator? pressedWith(Held held, TargetPlatform platform) {
    if (modifier case final modifier?) {
      final all = held.set(modifier, down: true);
      return modifiersAloneActivator(
        control: all.control,
        shift: all.shift,
        alt: all.alt,
        meta: all.meta,
      );
    }
    final key = heardOn(platform);
    return key == null
        ? null
        : SingleActivator(
            key,
            control: held.control,
            shift: held.shift,
            alt: held.alt,
            meta: held.meta,
          );
  }
}

/// The key named by a character a cap types, off Windows.
const Map<String?, LogicalKeyboardKey> _keyTyping = {
  '-': LogicalKeyboardKey.minus,
  '=': LogicalKeyboardKey.equal,
  '[': LogicalKeyboardKey.bracketLeft,
  ']': LogicalKeyboardKey.bracketRight,
  '\\': LogicalKeyboardKey.backslash,
  ';': LogicalKeyboardKey.semicolon,
  "'": LogicalKeyboardKey.quote,
  ',': LogicalKeyboardKey.comma,
  '.': LogicalKeyboardKey.period,
  '/': LogicalKeyboardKey.slash,
  '`': LogicalKeyboardKey.backquote,
  '^': LogicalKeyboardKey.caret,
  '@': LogicalKeyboardKey.at,
  ':': LogicalKeyboardKey.colon,
};

/// A cap as a row lays it, before its place on the board is known.
typedef _Laid = ({
  String? id,
  String label,
  double width,
  bool tall,
  LogicalKeyboardKey? heard,
  String? types,
  String? shifted,
  CapModifier? modifier,
  bool offOnWindows,
});

_Laid _key(
  String id,
  String label,
  LogicalKeyboardKey? heard, {
  double width = 1,
  bool tall = false,
  CapModifier? modifier,
  bool offOnWindows = false,
}) => (
  id: id,
  label: label,
  width: width,
  tall: tall,
  heard: heard,
  types: null,
  shifted: null,
  modifier: modifier,
  offOnWindows: offOnWindows,
);

/// A key that types [types], and [shifted] under Shift.
_Laid _typing(
  String id,
  String types,
  String? shifted,
  LogicalKeyboardKey? heard, {
  String? label,
}) => (
  id: id,
  label: label ?? types,
  width: 1,
  tall: false,
  heard: heard,
  types: types,
  shifted: shifted,
  modifier: null,
  offOnWindows: false,
);

/// A gap of [width] keys.
_Laid _gap(double width) => (
  id: null,
  label: '',
  width: width,
  tall: false,
  heard: null,
  types: null,
  shifted: null,
  modifier: null,
  offOnWindows: false,
);

List<_Laid> _letters(String letters) => [
  for (final letter in letters.split(''))
    _typing(
      letter,
      letter.toLowerCase(),
      letter,
      LogicalKeyboardKey(letter.toLowerCase().codeUnitAt(0)),
      label: letter,
    ),
];

/// The digits 1 … 0, each with what [shifted] puts on it.
List<_Laid> _digits(String shifted) => [
  for (final (i, digit) in '1234567890'.split('').indexed)
    _typing(
      digit,
      digit,
      shifted[i] == ' ' ? null : shifted[i],
      LogicalKeyboardKey(digit.codeUnitAt(0)),
    ),
];

final List<_Laid> _functionRow = [
  _key('Esc', 'Esc', LogicalKeyboardKey.escape),
  _gap(1),
  for (final (i, f) in _fKeys.indexed) ...[
    if (i == 4 || i == 8) _gap(0.5),
    _key(f.$1, f.$1, f.$2),
  ],
];

const _fKeys = [
  ('F1', LogicalKeyboardKey.f1),
  ('F2', LogicalKeyboardKey.f2),
  ('F3', LogicalKeyboardKey.f3),
  ('F4', LogicalKeyboardKey.f4),
  ('F5', LogicalKeyboardKey.f5),
  ('F6', LogicalKeyboardKey.f6),
  ('F7', LogicalKeyboardKey.f7),
  ('F8', LogicalKeyboardKey.f8),
  ('F9', LogicalKeyboardKey.f9),
  ('F10', LogicalKeyboardKey.f10),
  ('F11', LogicalKeyboardKey.f11),
  ('F12', LogicalKeyboardKey.f12),
];

_Laid _ctrl(String side, double width) => _key(
  'Ctrl$side',
  'Ctrl',
  null,
  width: width,
  modifier: CapModifier.control,
);
_Laid _shift(String side, double width) => _key(
  'Shift$side',
  'Shift',
  null,
  width: width,
  modifier: CapModifier.shift,
);
_Laid _alt(String side) =>
    _key('Alt$side', 'Alt', null, width: 1.25, modifier: CapModifier.alt);
_Laid _win(String side) => _key(
  'Win$side',
  'Win',
  null,
  width: 1.25,
  modifier: CapModifier.meta,
  offOnWindows: true,
);
_Laid _space(double width) =>
    _key('Space', 'Space', LogicalKeyboardKey.space, width: width);
final _Laid _menu = _key(
  'Menu',
  'Menu',
  LogicalKeyboardKey.contextMenu,
  width: 1.25,
);

/// The US letters' bottom four rows, as ANSI lays them — US and 한국.
List<List<_Laid>> _ansiRows(List<_Laid> bottom) => [
  [
    _typing('grave', '`', '~', LogicalKeyboardKey.backquote),
    ..._digits(r'!@#$%^&*()'),
    _typing('minus', '-', '_', LogicalKeyboardKey.minus),
    _typing('equal', '=', '+', LogicalKeyboardKey.equal),
    _key('BS', 'Backspace', LogicalKeyboardKey.backspace, width: 2),
  ],
  [
    _key('Tab', 'Tab', LogicalKeyboardKey.tab, width: 1.5),
    ..._letters('QWERTYUIOP'),
    _typing('lbr', '[', '{', LogicalKeyboardKey.bracketLeft),
    _typing('rbr', ']', '}', LogicalKeyboardKey.bracketRight),
    (
      id: 'bsl',
      label: r'\',
      width: 1.5,
      tall: false,
      heard: LogicalKeyboardKey.backslash,
      types: r'\',
      shifted: '|',
      modifier: null,
      offOnWindows: false,
    ),
  ],
  [
    _key('Caps', 'Caps', LogicalKeyboardKey.capsLock, width: 1.75),
    ..._letters('ASDFGHJKL'),
    _typing('semi', ';', ':', LogicalKeyboardKey.semicolon),
    _typing('quote', "'", '"', LogicalKeyboardKey.quote),
    _key('Enter', 'Enter', LogicalKeyboardKey.enter, width: 2.25),
  ],
  [
    _shift('L', 2.25),
    ..._letters('ZXCVBNM'),
    ..._usComma,
    _shift('R', 2.75),
  ],
  bottom,
];

final List<_Laid> _usComma = [
  _typing('comma', ',', '<', LogicalKeyboardKey.comma),
  _typing('period', '.', '>', LogicalKeyboardKey.period),
  _typing('slash', '/', '?', LogicalKeyboardKey.slash),
];

final List<_Laid> _pcBottom = [
  _ctrl('L', 1.25),
  _win('L'),
  _alt('L'),
  _space(6.25),
  _alt('R'),
  _win('R'),
  _menu,
  _ctrl('R', 1.25),
];

/// The key Windows names 0xE2 — VK_OEM_102, the key left of Z on ISO and
/// ろ on JIS: the engine hands its virtual key on as a character (measured
/// on ろ).
const LogicalKeyboardKey _oem102 = LogicalKeyboardKey(0xE2);

List<List<_Laid>> _rowsOf(KeyboardBoard board) => switch (board) {
  KeyboardBoard.us => _ansiRows(_pcBottom),
  // ❔한/영 · 한자 as Windows hands them on a Korean keyboard: not measured
  // (the Surface's keyboard is Japanese) — the USB names of the two keys.
  KeyboardBoard.korean => _ansiRows([
    _ctrl('L', 1.25),
    _win('L'),
    _alt('L'),
    _key('Hanja', '한자', LogicalKeyboardKey.lang2, width: 1.25),
    _space(5),
    _key('HanYeong', '한/영', LogicalKeyboardKey.lang1, width: 1.25),
    _alt('R'),
    _menu,
    _ctrl('R', 1.25),
  ]),
  KeyboardBoard.jis => [
    [
      _key('Hankaku', '半/全', null, offOnWindows: true),
      ..._digits('!"#\$%&\'() '),
      _typing('minus', '-', '=', LogicalKeyboardKey.minus),
      _typing('caret', '^', '~', LogicalKeyboardKey.quote),
      _typing('yen', r'\', '|', LogicalKeyboardKey.backslash, label: '¥'),
      _key('BS', 'BS', LogicalKeyboardKey.backspace),
    ],
    [
      _key('Tab', 'Tab', LogicalKeyboardKey.tab, width: 1.5),
      ..._letters('QWERTYUIOP'),
      _typing('at', '@', '`', LogicalKeyboardKey.backquote),
      _typing('lbr', '[', '{', LogicalKeyboardKey.bracketLeft),
      _key('Enter', 'Enter', LogicalKeyboardKey.enter, width: 1.5, tall: true),
    ],
    [
      _key('Eisu', '英数', null, width: 1.5, offOnWindows: true),
      ..._letters('ASDFGHJKL'),
      _typing('semi', ';', '+', LogicalKeyboardKey.equal),
      _typing('colon', ':', '*', LogicalKeyboardKey.semicolon),
      _typing('rbr', ']', '}', LogicalKeyboardKey.bracketRight),
    ],
    [
      _shift('L', 2.25),
      ..._letters('ZXCVBNM'),
      ..._usComma,
      _typing('ro', r'\', '_', _oem102, label: 'ろ'),
      _shift('R', 1.75),
    ],
    [
      _ctrl('L', 1.25),
      _win('L'),
      _alt('L'),
      _key(
        'Muhenkan',
        '無変換',
        const LogicalKeyboardKey(0x0160000001d),
        width: 1.25,
      ),
      _space(4),
      _key('Henkan', '変換', LogicalKeyboardKey.convert, width: 1.25),
      _key('Kana', 'かな', const LogicalKeyboardKey(0xF2), width: 1.25),
      _alt('R'),
      _menu,
      _ctrl('R', 1),
    ],
  ],
  KeyboardBoard.iso => [
    _ansiRows(_pcBottom).first,
    [
      _key('Tab', 'Tab', LogicalKeyboardKey.tab, width: 1.5),
      ..._letters('QWERTYUIOP'),
      _typing('lbr', '[', '{', LogicalKeyboardKey.bracketLeft),
      _typing('rbr', ']', '}', LogicalKeyboardKey.bracketRight),
      _key('Enter', 'Enter', LogicalKeyboardKey.enter, width: 1.5, tall: true),
    ],
    [
      _key('Caps', 'Caps', LogicalKeyboardKey.capsLock, width: 1.5),
      ..._letters('ASDFGHJKL'),
      _typing('semi', ';', ':', LogicalKeyboardKey.semicolon),
      _typing('quote', "'", '"', LogicalKeyboardKey.quote),
      _typing('bsl', r'\', '|', LogicalKeyboardKey.backslash),
    ],
    [
      _shift('L', 1.25),
      _typing('intl', r'\', '|', _oem102),
      ..._letters('ZXCVBNM'),
      ..._usComma,
      _shift('R', 2.75),
    ],
    _pcBottom,
  ],
};

/// The cluster right of the letters, and the number pad right of that.
final List<List<_Laid>> _navigation = [
  const [],
  [
    _key('Ins', 'Ins', LogicalKeyboardKey.insert),
    _key('Home', 'Home', LogicalKeyboardKey.home),
    _key('PgUp', 'PgUp', LogicalKeyboardKey.pageUp),
  ],
  [
    _key('Del', 'Del', LogicalKeyboardKey.delete),
    _key('End', 'End', LogicalKeyboardKey.end),
    _key('PgDn', 'PgDn', LogicalKeyboardKey.pageDown),
  ],
  const [],
  [_gap(1), _key('Up', '↑', LogicalKeyboardKey.arrowUp)],
  [
    _key('Left', '←', LogicalKeyboardKey.arrowLeft),
    _key('Down', '↓', LogicalKeyboardKey.arrowDown),
    _key('Right', '→', LogicalKeyboardKey.arrowRight),
  ],
];

final List<List<_Laid>> _numberPad = [
  const [],
  [
    _key('NumLk', 'Num', LogicalKeyboardKey.numLock),
    _key('Ndiv', '/', LogicalKeyboardKey.numpadDivide),
    _key('Nmul', '*', LogicalKeyboardKey.numpadMultiply),
    _key('Nsub', '-', LogicalKeyboardKey.numpadSubtract),
  ],
  [
    _key('N7', '7', LogicalKeyboardKey.numpad7),
    _key('N8', '8', LogicalKeyboardKey.numpad8),
    _key('N9', '9', LogicalKeyboardKey.numpad9),
    _key('Nadd', '+', LogicalKeyboardKey.numpadAdd, tall: true),
  ],
  [
    _key('N4', '4', LogicalKeyboardKey.numpad4),
    _key('N5', '5', LogicalKeyboardKey.numpad5),
    _key('N6', '6', LogicalKeyboardKey.numpad6),
  ],
  [
    _key('N1', '1', LogicalKeyboardKey.numpad1),
    _key('N2', '2', LogicalKeyboardKey.numpad2),
    _key('N3', '3', LogicalKeyboardKey.numpad3),
    _key('Nent', 'Ent', LogicalKeyboardKey.numpadEnter, tall: true),
  ],
  [
    _key('N0', '0', LogicalKeyboardKey.numpad0, width: 2),
    _key('Ndot', '.', LogicalKeyboardKey.numpadDecimal),
  ],
];

/// Where the navigation cluster and the number pad start, in keys.
const double _navigationLeft = 15.4;
const double _numberPadLeft = 18.8;

/// How wide the board is, in keys.
const double boardWidthInKeys = _numberPadLeft + 4;

List<KeyCap> _lay(KeyboardBoard board) {
  final caps = <KeyCap>[];
  void lay(List<List<_Laid>> rows, double left) {
    for (final (row, laid) in rows.indexed) {
      var x = left;
      for (final cap in laid) {
        if (cap.id case final id?) {
          caps.add(
            KeyCap._(
              id,
              cap.label,
              x: x,
              row: row,
              width: cap.width,
              tall: cap.tall,
              heard: cap.heard,
              types: cap.types,
              shifted: cap.shifted,
              modifier: cap.modifier,
              offOnWindows: cap.offOnWindows,
            ),
          );
        }
        x += cap.width;
      }
    }
  }

  lay([_functionRow, ..._rowsOf(board)], 0);
  lay(_navigation, _navigationLeft);
  lay(_numberPad, _numberPadLeft);
  return caps;
}
