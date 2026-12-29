import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;

import '../../models/app_language.dart';
import '../../native/windows_keyboard_type.dart';
import '../../services/flutter_test_run.dart';
import '../text/app_strings.dart' show AppText;
import 'shortcut_activator_codec.dart'
    show
        characterNamedBy,
        isModifiersAlone,
        modifiersAloneActivator,
        singleActivatorLabel;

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

  /// The board this machine's keyboard is, where the OS says
  /// ([ofWindows]). Null where it does not — macOS, iOS and Android give
  /// the app no way to ask through Flutter (the card's Q5 facts,
  /// 2026-12-13).
  ///
  /// 🚨THE KEYS' LAW READS IT, NOT THE BOARD DRAWN (관제 2026-12-13, card
  /// on-windows-a-jis-symbol-key-is-named-by-its-us-twin): the app's
  /// shortcuts are pressed on the keyboard plugged in — US looked at in the
  /// drawing, JIS's ^ still presses what names ^ ([pressableForms]).
  ///
  /// A test asks no machine: its board is the one [debugOfThisMachine]
  /// stands in, or none.
  static KeyboardBoard? ofThisMachine() => underFlutterTest
      ? debugOfThisMachine
      : ofWindows(windowsKeyboardType(), windowsKeyboardLayout());

  /// The board Windows says a machine has: by `GetKeyboardType` [type] — 7
  /// Japanese, 8 Korean — and a 101/102-key board (ISO and ANSI answer
  /// alike: 4) the US board only where its [layout] is the US one
  /// (`GetKeyboardLayout`'s 0x0409). Null where the OS says no board: not
  /// Windows, or a 101/102-key board under another layout — its symbols
  /// stand where its country puts them, which no board here knows.
  static KeyboardBoard? ofWindows(int? type, int? layout) => switch (type) {
    null => null,
    7 => KeyboardBoard.jis,
    8 => KeyboardBoard.korean,
    _ => layout == 0x0409 ? KeyboardBoard.us : null,
  };

  /// Stands in for the machine's keyboard, in a test.
  @visibleForTesting
  static KeyboardBoard? debugOfThisMachine;

  /// The board a machine set in [language] most likely has, where the OS
  /// does not say: 日本語 JIS, 한국어 한국, the rest US.
  static KeyboardBoard ofLanguage(AppLanguage language) => switch (language) {
    AppLanguage.ja => KeyboardBoard.jis,
    AppLanguage.ko => KeyboardBoard.korean,
    _ => KeyboardBoard.us,
  };

  /// Its keys, laid out.
  List<KeyCap> get caps => _caps[this]!;

  static final Map<KeyboardBoard, List<KeyCap>> _caps = {
    for (final board in values) board: _lay(board),
  };

  /// Where [pressed] — a key as a binding names it ([KeyCap.namedOn]), or as
  /// the app heard it — is on this board, its modifiers held. Null for a
  /// key no cap of the board is.
  KeyPress? placeOf(SingleActivator pressed, TargetPlatform platform) {
    final held = Held.of(pressed);
    if (isModifiersAlone(pressed)) {
      for (final cap in caps) {
        if (cap.modifier case final modifier? when held.has(modifier)) {
          return (cap, held.without(modifier));
        }
      }
      return null;
    }
    final cap =
        _keys
            .where((cap) => cap.namedOn(platform) == pressed.trigger)
            .firstOrNull ??
        capHeardAs(pressed.trigger, platform);
    return cap == null ? null : (cap, held);
  }

  /// Its caps that are no modifier.
  Iterable<KeyCap> get _keys => caps.where((cap) => cap.modifier == null);

  /// The cap [platform] hands the app [key] for, or null.
  KeyCap? capHeardAs(LogicalKeyboardKey key, TargetPlatform platform) =>
      _keys.where((cap) => cap.heardOn(platform) == key).firstOrNull;

  /// THE key of [character] on this board: the cap that types it with no
  /// Shift — the first, where two do (JIS's ¥ before its ろ: the second is
  /// a key of its own, as the number pad's . is) — or null.
  KeyCap? capTyping(String character) =>
      _keys.where((cap) => cap.types == character).firstOrNull;

  /// The cap that types [character] under Shift, or null.
  KeyCap? capShifting(String character) =>
      _keys.where((cap) => cap.shifted == character).firstOrNull;

  /// [heard] — a key as [platform] handed it — as a binding names it: by
  /// the character it types, where it is that character's key here
  /// ([KeyCap.namedOn]).
  LogicalKeyboardKey nameOf(
    LogicalKeyboardKey heard,
    TargetPlatform platform,
  ) => capHeardAs(heard, platform)?.namedOn(platform) ?? heard;

  /// What is printed on the key some system hands the app as [key], where
  /// its own name is none of the key's: empty (無変換 is 「Key with ID
  /// 0x0160000001d」), a character the key neither types nor prints — the
  /// engine hands a virtual key on as one (かな 0xF2 is Ò, ろ 0xE2 Â;
  /// measured, [KeyCap.heard]) — or the code of a key only some boards have
  /// ([KeyCap.elsewhere]: 「Lang 1」, 「Convert」). Null for any other key —
  /// and for one that names a character (`characterNamedBy`): a binding of
  /// `quote` is the ' it names, though JIS's ^ is handed as it.
  String? printedNameOf(LogicalKeyboardKey key) => _printed[this]![key];

  static final Map<KeyboardBoard, Map<LogicalKeyboardKey, String>> _printed = {
    for (final board in values)
      board: {
        for (final cap in board._keys.toList().reversed)
          for (final key in {?cap.heard, ...cap.elsewhere.values})
            if (cap._namedByNoneOfItsOwn(key)) key: cap.label,
      },
  };

  /// The boards a key's print is looked for on, in turn: the one plugged
  /// in, the one a machine in the program's language most likely has
  /// ([ofLanguage]), and the ones with keys of their own.
  ///
  /// ↩️The one plugged in alone (card a-japanese-key-is-written-by-its-raw-
  /// name-off-windows, 2026-12-29): only Windows says which it is, so かな
  /// was 「Lang 1」 on a Mac, and on Windows itself Ò while a US keyboard was
  /// in use.
  static Iterable<KeyboardBoard> get _printsRead => [
    ?ofThisMachine(),
    ofLanguage(AppText.language),
    iso,
    jis,
    korean,
  ];

  /// What is printed on [key] on the first of the boards that has it
  /// ([printedNameOf], [_printsRead]); null where its own name is its own.
  static String? printOf(LogicalKeyboardKey key) => _printsRead
      .map((board) => board.printedNameOf(key))
      .nonNulls
      .firstOrNull;
}

/// How [key] is written on this machine: [singleActivatorLabel], its key
/// as a keyboard prints it where the platform's own name for it is none of
/// the key's ([KeyboardBoard.printOf]: かな, not Ò, nor 「Lang 1」).
///
/// The card on-windows-a-jis-symbol-key-is-named-by-its-us-twin: a key
/// recorded on 無変換 read 「Key with ID 0x0160000001d」 on its chip.
String keyLabelHere(SingleActivator key, [TargetPlatform? platform]) =>
    singleActivatorLabel(key, platform, KeyboardBoard.printOf(key.trigger));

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
    required this.elsewhere,
    required LogicalKeyboardKey? named,
    required this.types,
    required this.shifted,
    required this.modifier,
    required this.offOnWindows,
  }) : _named = named;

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
  /// 🔬Read again the same evening off the app's own key manager (a debug
  /// build, a print hot-reloaded in): ^ is the key 0x22 typing '^' — Flutter
  /// calls 0x22 `quote` and labels it ", while on Windows it is the US '
  /// key (`characterNamedBy`).
  final LogicalKeyboardKey? heard;

  /// The key the other systems hand the app for it, where theirs is not its
  /// character's: a key only some boards have, which Flutter calls by its
  /// code there (「Lang 1」, 「Intl Yen」).
  ///
  /// Read off the engine's own key maps (2026-12-29: `KeyCodeMap.g.mm` of
  /// macOS and of iOS, Android's `KeyboardMap.java`), ❔pressed on none.
  /// iOS mints 変換 and 無変換 of its own plane: its map has no word for
  /// them.
  final Map<TargetPlatform, LogicalKeyboardKey> elsewhere;

  /// The key a binding names it by on [platform]: on Windows its own
  /// ([_named]); elsewhere the very key it is heard as, no board being told
  /// there ([KeyboardBoard.ofThisMachine]) — かな is `lang1` on a Mac, the
  /// key its press hands the app.
  LogicalKeyboardKey? namedOn(TargetPlatform platform) =>
      platform == TargetPlatform.windows ? _named : heardOn(platform);

  /// Whether the name Flutter has for [key] — one a system hands the app
  /// for this cap — is none of the cap's ([KeyboardBoard.printedNameOf]).
  bool _namedByNoneOfItsOwn(LogicalKeyboardKey key) {
    final own = key.keyLabel;
    return characterNamedBy(key) == null &&
        (own.isEmpty ||
            elsewhere.containsValue(key) ||
            (own.runes.length == 1 &&
                types?.toUpperCase() != own &&
                label != own));
  }

  /// The key a binding names it by on Windows — what the app's shortcuts
  /// store, the window records and its chips write: the key named by the
  /// character it types, where it is its board's key of that character
  /// ([KeyboardBoard.capTyping]), and otherwise the one [heard] — null with
  /// it. 🚨A KEY IS THE CHARACTER IT TYPES (`pressableForms`): JIS's ^ key
  /// records as `caret`, never as the `quote` Windows hands it as — that
  /// is the US ' key, and a file carries it to a US machine as one.
  final LogicalKeyboardKey? _named;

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
  /// ([heard]); elsewhere the one its engine has for it ([elsewhere]), or
  /// the character it types, where there is one the keys are named by (❔not
  /// measured — macOS, iOS and Android name a key by its layout's
  /// character, by their documentation).
  LogicalKeyboardKey? heardOn(TargetPlatform platform) =>
      platform == TargetPlatform.windows
      ? heard
      : elsewhere[platform] ?? _keyTyping[types] ?? heard;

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

  /// The key it is pressed as with [held] held, as a binding names it
  /// ([namedOn]): a modifier's, those modifiers alone. Null where [platform]
  /// hands the app none.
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
    final key = namedOn(platform);
    return key == null || heardOn(platform) == null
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

/// A cap as a row lays it, before its place on the board is known — or a
/// gap, with no [id].
final class _Laid {
  /// A key heard as [heard] that types nothing a shortcut reads.
  const _Laid.key(
    String this.id,
    this.label,
    this.heard, {
    this.width = 1,
    this.tall = false,
    this.modifier,
    this.offOnWindows = false,
    this.elsewhere = const {},
  }) : types = null,
       shifted = null;

  /// A key that types [types], and [shifted] under Shift.
  const _Laid.typing(
    String this.id,
    String this.types,
    this.shifted,
    this.heard, {
    String? label,
    this.width = 1,
    this.elsewhere = const {},
  }) : label = label ?? types,
       tall = false,
       modifier = null,
       offOnWindows = false;

  /// A gap of [width] keys.
  const _Laid.gap(this.width)
    : id = null,
      label = '',
      tall = false,
      heard = null,
      types = null,
      shifted = null,
      modifier = null,
      offOnWindows = false,
      elsewhere = const {};

  final String? id;
  final String label;
  final double width;
  final bool tall;
  final LogicalKeyboardKey? heard;
  final String? types;
  final String? shifted;
  final CapModifier? modifier;
  final bool offOnWindows;
  final Map<TargetPlatform, LogicalKeyboardKey> elsewhere;
}

List<_Laid> _letters(String letters) => [
  for (final letter in letters.split(''))
    _Laid.typing(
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
    _Laid.typing(
      digit,
      digit,
      shifted[i] == ' ' ? null : shifted[i],
      LogicalKeyboardKey(digit.codeUnitAt(0)),
    ),
];

final List<_Laid> _functionRow = [
  const _Laid.key('Esc', 'Esc', LogicalKeyboardKey.escape),
  const _Laid.gap(1),
  for (final (i, f) in _fKeys.indexed) ...[
    if (i == 4 || i == 8) const _Laid.gap(0.5),
    _Laid.key(f.$1, f.$1, f.$2),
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

_Laid _ctrl(String side, double width) => _Laid.key(
  'Ctrl$side',
  'Ctrl',
  null,
  width: width,
  modifier: CapModifier.control,
);
_Laid _shift(String side, double width) => _Laid.key(
  'Shift$side',
  'Shift',
  null,
  width: width,
  modifier: CapModifier.shift,
);
_Laid _alt(String side) =>
    _Laid.key('Alt$side', 'Alt', null, width: 1.25, modifier: CapModifier.alt);
_Laid _win(String side) => _Laid.key(
  'Win$side',
  'Win',
  null,
  width: 1.25,
  modifier: CapModifier.meta,
  offOnWindows: true,
);
_Laid _space(double width) =>
    _Laid.key('Space', 'Space', LogicalKeyboardKey.space, width: width);
const _Laid _menu = _Laid.key(
  'Menu',
  'Menu',
  LogicalKeyboardKey.contextMenu,
  width: 1.25,
);

/// The US letters' bottom four rows, as ANSI lays them — US and 한국.
List<List<_Laid>> _ansiRows(List<_Laid> bottom) => [
  [
    const _Laid.typing('grave', '`', '~', LogicalKeyboardKey.backquote),
    ..._digits(r'!@#$%^&*()'),
    const _Laid.typing('minus', '-', '_', LogicalKeyboardKey.minus),
    const _Laid.typing('equal', '=', '+', LogicalKeyboardKey.equal),
    const _Laid.key('BS', 'Backspace', LogicalKeyboardKey.backspace, width: 2),
  ],
  [
    const _Laid.key('Tab', 'Tab', LogicalKeyboardKey.tab, width: 1.5),
    ..._letters('QWERTYUIOP'),
    const _Laid.typing('lbr', '[', '{', LogicalKeyboardKey.bracketLeft),
    const _Laid.typing('rbr', ']', '}', LogicalKeyboardKey.bracketRight),
    const _Laid.typing(
      'bsl',
      r'\',
      '|',
      LogicalKeyboardKey.backslash,
      width: 1.5,
    ),
  ],
  [
    const _Laid.key('Caps', 'Caps', LogicalKeyboardKey.capsLock, width: 1.75),
    ..._letters('ASDFGHJKL'),
    const _Laid.typing('semi', ';', ':', LogicalKeyboardKey.semicolon),
    const _Laid.typing('quote', "'", '"', LogicalKeyboardKey.quote),
    const _Laid.key('Enter', 'Enter', LogicalKeyboardKey.enter, width: 2.25),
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
  const _Laid.typing('comma', ',', '<', LogicalKeyboardKey.comma),
  const _Laid.typing('period', '.', '>', LogicalKeyboardKey.period),
  const _Laid.typing('slash', '/', '?', LogicalKeyboardKey.slash),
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

/// The two keys beside the space bar as macOS and iOS hand them: かな · 英数
/// on a Japanese keyboard, 한/영 · 한자 on a Korean one.
const Map<TargetPlatform, LogicalKeyboardKey> _lang1 = {
  TargetPlatform.macOS: LogicalKeyboardKey.lang1,
  TargetPlatform.iOS: LogicalKeyboardKey.lang1,
};
const Map<TargetPlatform, LogicalKeyboardKey> _lang2 = {
  TargetPlatform.macOS: LogicalKeyboardKey.lang2,
  TargetPlatform.iOS: LogicalKeyboardKey.lang2,
};

List<List<_Laid>> _rowsOf(KeyboardBoard board) => switch (board) {
  KeyboardBoard.us => _ansiRows(_pcBottom),
  KeyboardBoard.korean => _ansiRows(_koreanBottom),
  KeyboardBoard.jis => _jisRows,
  KeyboardBoard.iso => _isoRows,
};

// ❔한/영 · 한자 as Windows hands them on a Korean keyboard: not measured
// (the Surface's keyboard is Japanese) — the USB names of the two keys.
final List<_Laid> _koreanBottom = [
  _ctrl('L', 1.25),
  _win('L'),
  _alt('L'),
  const _Laid.key(
    'Hanja',
    '한자',
    LogicalKeyboardKey.lang2,
    width: 1.25,
    elsewhere: _lang2,
  ),
  _space(5),
  const _Laid.key(
    'HanYeong',
    '한/영',
    LogicalKeyboardKey.lang1,
    width: 1.25,
    elsewhere: _lang1,
  ),
  _alt('R'),
  _menu,
  _ctrl('R', 1.25),
];

final List<List<_Laid>> _jisRows = [
  [
    const _Laid.key(
      'Hankaku',
      '半/全',
      null,
      offOnWindows: true,
      elsewhere: {TargetPlatform.android: LogicalKeyboardKey.zenkakuHankaku},
    ),
    ..._digits('!"#\$%&\'() '),
    const _Laid.typing('minus', '-', '=', LogicalKeyboardKey.minus),
    const _Laid.typing('caret', '^', '~', LogicalKeyboardKey.quote),
    const _Laid.typing(
      'yen',
      r'\',
      '|',
      LogicalKeyboardKey.backslash,
      label: '¥',
      elsewhere: {
        TargetPlatform.macOS: LogicalKeyboardKey.intlYen,
        TargetPlatform.iOS: LogicalKeyboardKey.intlYen,
        TargetPlatform.android: LogicalKeyboardKey.intlYen,
      },
    ),
    const _Laid.key('BS', 'BS', LogicalKeyboardKey.backspace),
  ],
  [
    const _Laid.key('Tab', 'Tab', LogicalKeyboardKey.tab, width: 1.5),
    ..._letters('QWERTYUIOP'),
    const _Laid.typing('at', '@', '`', LogicalKeyboardKey.backquote),
    const _Laid.typing('lbr', '[', '{', LogicalKeyboardKey.bracketLeft),
    const _Laid.key(
      'Enter',
      'Enter',
      LogicalKeyboardKey.enter,
      width: 1.5,
      tall: true,
    ),
  ],
  [
    const _Laid.key(
      'Eisu',
      '英数',
      null,
      width: 1.5,
      offOnWindows: true,
      elsewhere: {..._lang2, TargetPlatform.android: LogicalKeyboardKey.eisu},
    ),
    ..._letters('ASDFGHJKL'),
    const _Laid.typing('semi', ';', '+', LogicalKeyboardKey.equal),
    const _Laid.typing('colon', ':', '*', LogicalKeyboardKey.semicolon),
    const _Laid.typing('rbr', ']', '}', LogicalKeyboardKey.bracketRight),
  ],
  [
    _shift('L', 2.25),
    ..._letters('ZXCVBNM'),
    ..._usComma,
    const _Laid.typing(
      'ro',
      r'\',
      '_',
      _oem102,
      label: 'ろ',
      elsewhere: {
        TargetPlatform.macOS: LogicalKeyboardKey.intlRo,
        TargetPlatform.iOS: LogicalKeyboardKey.intlRo,
        TargetPlatform.android: LogicalKeyboardKey.intlRo,
      },
    ),
    _shift('R', 1.75),
  ],
  [
    _ctrl('L', 1.25),
    _win('L'),
    _alt('L'),
    const _Laid.key(
      'Muhenkan',
      '無変換',
      LogicalKeyboardKey(0x0160000001d),
      width: 1.25,
      elsewhere: {
        TargetPlatform.iOS: LogicalKeyboardKey(0x0130000008b),
        TargetPlatform.android: LogicalKeyboardKey.nonConvert,
      },
    ),
    _space(4),
    const _Laid.key(
      'Henkan',
      '変換',
      LogicalKeyboardKey.convert,
      width: 1.25,
      elsewhere: {
        TargetPlatform.iOS: LogicalKeyboardKey(0x0130000008a),
        TargetPlatform.android: LogicalKeyboardKey.convert,
      },
    ),
    const _Laid.key(
      'Kana',
      'かな',
      LogicalKeyboardKey(0xF2),
      width: 1.25,
      elsewhere: {
        ..._lang1,
        TargetPlatform.android: LogicalKeyboardKey.hiraganaKatakana,
      },
    ),
    _alt('R'),
    _menu,
    _ctrl('R', 1),
  ],
];

final List<List<_Laid>> _isoRows = [
  _ansiRows(_pcBottom).first,
  [
    const _Laid.key('Tab', 'Tab', LogicalKeyboardKey.tab, width: 1.5),
    ..._letters('QWERTYUIOP'),
    const _Laid.typing('lbr', '[', '{', LogicalKeyboardKey.bracketLeft),
    const _Laid.typing('rbr', ']', '}', LogicalKeyboardKey.bracketRight),
    const _Laid.key(
      'Enter',
      'Enter',
      LogicalKeyboardKey.enter,
      width: 1.5,
      tall: true,
    ),
  ],
  [
    const _Laid.key('Caps', 'Caps', LogicalKeyboardKey.capsLock, width: 1.5),
    ..._letters('ASDFGHJKL'),
    const _Laid.typing('semi', ';', ':', LogicalKeyboardKey.semicolon),
    const _Laid.typing('quote', "'", '"', LogicalKeyboardKey.quote),
    const _Laid.typing('bsl', r'\', '|', LogicalKeyboardKey.backslash),
  ],
  [
    _shift('L', 1.25),
    const _Laid.typing('intl', r'\', '|', _oem102),
    ..._letters('ZXCVBNM'),
    ..._usComma,
    _shift('R', 2.75),
  ],
  _pcBottom,
];


/// The cluster right of the letters, and the number pad right of that.
final List<List<_Laid>> _navigation = [
  const [],
  [
    const _Laid.key('Ins', 'Ins', LogicalKeyboardKey.insert),
    const _Laid.key('Home', 'Home', LogicalKeyboardKey.home),
    const _Laid.key('PgUp', 'PgUp', LogicalKeyboardKey.pageUp),
  ],
  [
    const _Laid.key('Del', 'Del', LogicalKeyboardKey.delete),
    const _Laid.key('End', 'End', LogicalKeyboardKey.end),
    const _Laid.key('PgDn', 'PgDn', LogicalKeyboardKey.pageDown),
  ],
  const [],
  [const _Laid.gap(1), const _Laid.key('Up', '↑', LogicalKeyboardKey.arrowUp)],
  [
    const _Laid.key('Left', '←', LogicalKeyboardKey.arrowLeft),
    const _Laid.key('Down', '↓', LogicalKeyboardKey.arrowDown),
    const _Laid.key('Right', '→', LogicalKeyboardKey.arrowRight),
  ],
];

final List<List<_Laid>> _numberPad = [
  const [],
  [
    const _Laid.key('NumLk', 'Num', LogicalKeyboardKey.numLock),
    const _Laid.key('Ndiv', '/', LogicalKeyboardKey.numpadDivide),
    const _Laid.key('Nmul', '*', LogicalKeyboardKey.numpadMultiply),
    const _Laid.key('Nsub', '-', LogicalKeyboardKey.numpadSubtract),
  ],
  [
    const _Laid.key('N7', '7', LogicalKeyboardKey.numpad7),
    const _Laid.key('N8', '8', LogicalKeyboardKey.numpad8),
    const _Laid.key('N9', '9', LogicalKeyboardKey.numpad9),
    const _Laid.key('Nadd', '+', LogicalKeyboardKey.numpadAdd, tall: true),
  ],
  [
    const _Laid.key('N4', '4', LogicalKeyboardKey.numpad4),
    const _Laid.key('N5', '5', LogicalKeyboardKey.numpad5),
    const _Laid.key('N6', '6', LogicalKeyboardKey.numpad6),
  ],
  [
    const _Laid.key('N1', '1', LogicalKeyboardKey.numpad1),
    const _Laid.key('N2', '2', LogicalKeyboardKey.numpad2),
    const _Laid.key('N3', '3', LogicalKeyboardKey.numpad3),
    const _Laid.key('Nent', 'Ent', LogicalKeyboardKey.numpadEnter, tall: true),
  ],
  [
    const _Laid.key('N0', '0', LogicalKeyboardKey.numpad0, width: 2),
    const _Laid.key('Ndot', '.', LogicalKeyboardKey.numpadDecimal),
  ],
];

/// Where the navigation cluster and the number pad start, in keys.
const double _navigationLeft = 15.4;
const double _numberPadLeft = 18.8;

/// How wide the board is, in keys.
const double boardWidthInKeys = _numberPadLeft + 4;

List<KeyCap> _lay(KeyboardBoard board) {
  final placed = <({_Laid cap, String id, double x, int row})>[];
  void lay(List<List<_Laid>> rows, double left) {
    for (final (row, laid) in rows.indexed) {
      var x = left;
      for (final cap in laid) {
        if (cap.id case final id?) {
          placed.add((cap: cap, id: id, x: x, row: row));
        }
        x += cap.width;
      }
    }
  }

  lay([_functionRow, ..._rowsOf(board)], 0);
  lay(_navigation, _navigationLeft);
  lay(_numberPad, _numberPadLeft);
  final keyOf = <String, String>{};
  for (final (:cap, :id, x: _, row: _) in placed) {
    if (cap.types case final types?) {
      keyOf.putIfAbsent(types, () => id);
    }
  }
  return [
    for (final (:cap, :id, :x, :row) in placed)
      KeyCap._(
        id,
        cap.label,
        x: x,
        row: row,
        width: cap.width,
        tall: cap.tall,
        heard: cap.heard,
        elsewhere: cap.elsewhere,
        named: cap.heard == null
            ? null
            : keyOf[cap.types] == id
            ? _keyTyping[cap.types] ?? cap.heard
            : cap.heard,
        types: cap.types,
        shifted: cap.shifted,
        modifier: cap.modifier,
        offOnWindows: cap.offOnWindows,
      ),
  ];
}
