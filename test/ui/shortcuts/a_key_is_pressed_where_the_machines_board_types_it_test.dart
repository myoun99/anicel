// 🚨A KEY IS THE CHARACTER IT TYPES — on the keyboard the machine has (card
// on-windows-a-jis-symbol-key-is-named-by-its-us-twin, 2026-12-13): pressed
// on the Surface, CLIP STUDIO's ^ (turn right) and Ctrl+@ (straighten) did
// nothing on JIS — Windows hands JIS's ^ key as `quote`, its @ as
// `backquote` (measured, `KeyCap.heard`; the ^ re-read off the app's own key
// manager the same evening). These drive the app's own
// shortcut map with the key-downs Windows sends for each key.
//
// 관제 (12-13): 「법이 읽는 배열은 기계의 실제 배열 … 그림은 고른 배열로,
// 단축키 맵은 실제 배열로 법에 묻기 … OS 가 배열을 말 못 하는 기계에서
// 어떻게 할지도 핀으로」.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show actionLabelOf;
import 'package:anicel/src/ui/shortcuts/keyboard_board.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_keyboard.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

const save = EditorActionIds.fileSave;
const turnRight = EditorActionIds.canvasRotateCw;
const straighten = EditorActionIds.canvasStraighten;
const zoomIn = EditorActionIds.canvasZoomIn;

/// The key-down Windows sends for [key], typing [character].
KeyDownEvent down(LogicalKeyboardKey key, [String? character]) =>
    KeyDownEvent(
      physicalKey: const PhysicalKeyboardKey(0),
      logicalKey: key,
      character: character,
      timeStamp: Duration.zero,
    );

const ctrl = Held(control: true);
const shift = Held(shift: true);

void main() {
  group('the law', law);

  testWidgetsRecording();
}

void law() {
  late EditorShortcutBindings bindings;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    KeyboardBoard.debugOfThisMachine = KeyboardBoard.jis;
    bindings = EditorShortcutBindings();
  });
  tearDown(() {
    bindings.dispose();
    KeyboardBoard.debugOfThisMachine = null;
    debugDefaultTargetPlatformOverride = null;
  });

  /// The actions the app's shortcuts press at [event], [held] held.
  List<String> pressedAt(KeyDownEvent event, [Held held = Held.none]) => [
    for (final MapEntry(:key, :value) in bindings.shortcuts.entries)
      if (key.accepts(event, PictureKeyboard(held)))
        (value as EditorActionIntent).actionId,
  ];

  group('on a JIS machine', () {
    test('CLIP STUDIO\'s ^ and Ctrl+@ press on JIS\'s own ^ and @ — the '
        'keys Windows hands as \' and `', () {
      bindings.setPreset(ShortcutPreset.clipStudio);
      expect(
        pressedAt(down(LogicalKeyboardKey.minus, '-')),
        contains(EditorActionIds.canvasRotateCcw),
        reason: '⛔premise: - is - on both boards',
      );
      expect(
        pressedAt(down(LogicalKeyboardKey.quote, '^')),
        contains(turnRight),
      );
      expect(
        pressedAt(down(LogicalKeyboardKey.backquote), ctrl),
        contains(straighten),
        reason: 'under Ctrl Windows types nothing: the key alone tells',
      );
    });

    test('Ctrl+; is JIS\'s ; key — handed as `=` — and not its : key, '
        'handed as `;`', () {
      bindings.setPreset(ShortcutPreset.clipStudio);
      expect(
        pressedAt(down(LogicalKeyboardKey.equal), ctrl),
        contains(zoomIn),
      );
      expect(
        pressedAt(down(LogicalKeyboardKey.semicolon), ctrl),
        isNot(contains(zoomIn)),
      );
    });

    test('⛔a binding naming a US character is not the JIS key Windows '
        'names so — \' is Shift+7 there, = is Shift+-', () {
      // Both name ' — `quote` is the US ' key in Flutter's own maps.
      for (final quote in const [
        LogicalKeyboardKey.quote,
        LogicalKeyboardKey.quoteSingle,
      ]) {
        bindings.setActivators(save, [SingleActivator(quote)]);
        expect(
          pressedAt(down(LogicalKeyboardKey.quote, '^')),
          isNot(contains(save)),
          reason: '$quote',
        );
        expect(
          pressedAt(down(LogicalKeyboardKey.digit7, "'"), shift),
          contains(save),
          reason: '$quote',
        );
      }

      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.equal),
      ]);
      expect(
        pressedAt(down(LogicalKeyboardKey.equal, ';')),
        isNot(contains(save)),
      );
      expect(
        pressedAt(down(LogicalKeyboardKey.minus, '='), shift),
        contains(save),
      );
      expect(
        pressedAt(down(LogicalKeyboardKey.minus), const Held(
          control: true,
          shift: true,
        )),
        isNot(contains(save)),
        reason: '⛔premise: Ctrl+= is a binding of its own',
      );
    });

    test('Ctrl+= is Ctrl+Shift+- — where Windows types no character — and '
        'a key bound to that very press wins over it', () {
      const both = Held(control: true, shift: true);
      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.equal, control: true),
      ]);
      expect(pressedAt(down(LogicalKeyboardKey.minus), both), contains(save));
      final shifted = pressableForms(
        const SingleActivator(LogicalKeyboardKey.equal, control: true),
        board: KeyboardBoard.jis,
        platform: TargetPlatform.windows,
      ).whereType<ShiftedOnBoardActivator>().single;
      expect(
        shifted.triggers,
        isNull,
        reason: 'unkeyed — the Shortcuts manager tries a keyed one first',
      );
    });

    test('⛔ONLY THE BOARD\'S ONE KEY of a character: ろ is no ¥, the number '
        'pad\'s . no .', () {
      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.backslash),
      ]);
      expect(
        pressedAt(down(LogicalKeyboardKey.backslash, r'\')),
        contains(save),
      );
      expect(
        pressedAt(down(const LogicalKeyboardKey(0xE2), r'\')),
        isNot(contains(save)),
      );
      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.period),
      ]);
      expect(pressedAt(down(LogicalKeyboardKey.period, '.')), contains(save));
      expect(
        pressedAt(down(LogicalKeyboardKey.numpadDecimal, '.')),
        isNot(contains(save)),
      );
    });
  });

  group('where the OS says no board', () {
    test('Windows says one by its keyboard\'s type, and a 101/102-key '
        'board\'s layout', () {
      expect(KeyboardBoard.ofWindows(7, 0x0411), KeyboardBoard.jis);
      expect(KeyboardBoard.ofWindows(7, 0x0409), KeyboardBoard.jis);
      expect(KeyboardBoard.ofWindows(8, 0x0412), KeyboardBoard.korean);
      expect(KeyboardBoard.ofWindows(4, 0x0409), KeyboardBoard.us);
      expect(
        KeyboardBoard.ofWindows(4, 0x0407),
        isNull,
        reason: 'a German layout\'s symbols stand where no board here has '
            'them',
      );
      expect(KeyboardBoard.ofWindows(4, 0xE001), isNull, reason: 'an IME');
      expect(KeyboardBoard.ofWindows(null, null), isNull);
    });

    test('a key is pressed as it is named, and the character typed under '
        'Shift', () {
      KeyboardBoard.debugOfThisMachine = null;
      // The preset gives = to Solo — a key two actions hold is the last's
      // in the map — so Solo lets it go first.
      bindings
        ..setActivators(EditorActionIds.layerVisibilitySolo, const [])
        ..setActivators(save, const [
          SingleActivator(LogicalKeyboardKey.equal),
        ]);
      expect(pressedAt(down(LogicalKeyboardKey.equal, '=')), contains(save));
      expect(
        pressedAt(down(LogicalKeyboardKey.minus, '='), shift),
        contains(save),
      );
      expect(
        pressedAt(down(LogicalKeyboardKey.minus), const Held(
          control: true,
          shift: true,
        )),
        isNot(contains(save)),
        reason: 'no board says where = is under Ctrl',
      );
      bindings.setPreset(ShortcutPreset.clipStudio);
      expect(
        pressedAt(down(LogicalKeyboardKey.quote, '^')),
        isNot(contains(turnRight)),
        reason: 'no board says the key handed as \' types ^',
      );
    });
  });

  test('the drawing asks of the board drawn — US looked at on a JIS '
      'machine — while the app presses on the machine\'s', () {
    bindings.setPreset(ShortcutPreset.clipStudio);
    KeyCap capOf(KeyboardBoard board, String id) =>
        board.caps.singleWhere((cap) => cap.id == id);
    List<String> drawnAt(KeyboardBoard board, String cap, Held held) => [
      for (final definition in BoardReading(
        bindings,
        TargetPlatform.windows,
        board,
      ).at((capOf(board, cap), held)))
        definition.id,
    ];
    expect(drawnAt(KeyboardBoard.us, '6', shift), contains(turnRight));
    expect(
      drawnAt(KeyboardBoard.us, '2', const Held(control: true, shift: true)),
      contains(straighten),
      reason: 'US types @ on Shift+2 — under Ctrl no character tells it: '
          'the board drawn does',
    );
    expect(
      drawnAt(KeyboardBoard.jis, 'caret', Held.none),
      contains(turnRight),
    );
    expect(
      pressedAt(down(LogicalKeyboardKey.digit6, '&'), shift),
      isNot(contains(turnRight)),
      reason: 'JIS\'s Shift+6 is &',
    );
    expect(
      pressedAt(down(LogicalKeyboardKey.quote, '^')),
      contains(turnRight),
    );
  });

  group('a key is written as the machine\'s keyboard prints it', () {
    test('where Windows names it by none of its own', () {
      expect(
        keyLabelHere(const SingleActivator(LogicalKeyboardKey(0xF2))),
        'かな',
      );
      expect(
        keyLabelHere(
          const SingleActivator(LogicalKeyboardKey(0x0160000001d)),
        ),
        '無変換',
      );
      expect(
        keyLabelHere(
          const SingleActivator(LogicalKeyboardKey(0xE2), control: true),
        ),
        'Ctrl+ろ',
      );
      expect(
        keyLabelHere(const SingleActivator(LogicalKeyboardKey.caret)),
        '^',
      );
      expect(
        keyLabelHere(const SingleActivator(LogicalKeyboardKey.quote)),
        "'",
        reason: "a binding of ' is ', though JIS's ^ is handed as its key",
      );
    });

    test('⛔and as it always was where its own name is its own', () {
      for (final key in const [
        SingleActivator(LogicalKeyboardKey.backslash),
        SingleActivator(LogicalKeyboardKey.f13),
        SingleActivator(LogicalKeyboardKey.insert),
        SingleActivator(LogicalKeyboardKey.numpad7),
        SingleActivator(LogicalKeyboardKey.keyA, control: true),
        SingleActivator(LogicalKeyboardKey.backspace),
      ]) {
        expect(keyLabelHere(key), singleActivatorLabel(key));
      }
    });

    test('🚨and as a keyboard that has it prints it, where the machine says '
        'no board or another one', () {
      for (final machine in [null, KeyboardBoard.us, KeyboardBoard.korean]) {
        KeyboardBoard.debugOfThisMachine = machine;
        expect(
          keyLabelHere(const SingleActivator(LogicalKeyboardKey(0xF2))),
          'かな',
          reason: '$machine',
        );
      }
    });

    test('🚨on a Mac, an iPad and Android too, whose engines call the keys '
        'only a Japanese keyboard has by their codes', () {
      KeyboardBoard.debugOfThisMachine = null;
      final printed = {
        TargetPlatform.macOS: {
          LogicalKeyboardKey.lang1: '⌘かな',
          LogicalKeyboardKey.lang2: '⌘英数',
          LogicalKeyboardKey.intlYen: '⌘¥',
          LogicalKeyboardKey.intlRo: '⌘ろ',
        },
        TargetPlatform.iOS: {
          LogicalKeyboardKey.lang1: '⌘かな',
          const LogicalKeyboardKey(0x0130000008a): '⌘変換',
          const LogicalKeyboardKey(0x0130000008b): '⌘無変換',
        },
        TargetPlatform.android: {
          LogicalKeyboardKey.hiraganaKatakana: 'Meta+かな',
          LogicalKeyboardKey.eisu: 'Meta+英数',
          LogicalKeyboardKey.zenkakuHankaku: 'Meta+半/全',
          LogicalKeyboardKey.convert: 'Meta+変換',
          LogicalKeyboardKey.nonConvert: 'Meta+無変換',
          LogicalKeyboardKey.intlYen: 'Meta+¥',
        },
      };
      for (final MapEntry(key: platform, value: keys) in printed.entries) {
        for (final MapEntry(:key, :value) in keys.entries) {
          expect(
            keyLabelHere(SingleActivator(key, meta: true), platform),
            value,
          );
        }
      }
    });

    test('the two keys beside a Mac\'s space bar are a Korean keyboard\'s '
        'where the program speaks Korean', () {
      KeyboardBoard.debugOfThisMachine = null;
      final was = AppText.settings.value;
      addTearDown(() => AppText.settings.value = was);
      AppText.settings.value = was.copyWith(programLanguage: AppLanguage.ko);
      String on(LogicalKeyboardKey key) =>
          keyLabelHere(SingleActivator(key), TargetPlatform.macOS);
      expect(on(LogicalKeyboardKey.lang1), '한/영');
      expect(on(LogicalKeyboardKey.lang2), '한자');
      expect(on(LogicalKeyboardKey.intlRo), 'ろ');
    });

    test('a key the drawing takes on a Mac is the one its press hands the '
        'app', () {
      const board = KeyboardBoard.jis;
      final kana = board.caps.singleWhere((cap) => cap.id == 'Kana');
      LogicalKeyboardKey? taken(TargetPlatform on) =>
          kana.pressedWith(Held.none, on)?.trigger;
      expect(taken(TargetPlatform.macOS), LogicalKeyboardKey.lang1);
      expect(taken(TargetPlatform.windows), const LogicalKeyboardKey(0xF2));
      expect(
        board
            .placeOf(
              const SingleActivator(LogicalKeyboardKey.lang1),
              TargetPlatform.macOS,
            )
            ?.$1,
        kana,
      );
    });
  });

}

void testWidgetsRecording() {
  testWidgets('a key recorded on JIS is the character it types — ^, not '
      'the \' Windows hands it as', (tester) async {
    KeyboardBoard.debugOfThisMachine = KeyboardBoard.jis;
    addTearDown(() => KeyboardBoard.debugOfThisMachine = null);
    final held = EditorShortcutBindings();
    addTearDown(held.dispose);
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ShortcutSettingsDialog(bindings: held)),
      ),
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('shortcut-search-field')),
      actionLabelOf(held.definitionFor(save)!),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('shortcut-record-$save')),
    );
    await tester.pump();
    // The key-down Windows sends for JIS's ^ (scan code 0x0d, where US has
    // =).
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.quote,
      platform: 'windows',
      physicalKey: PhysicalKeyboardKey.equal,
      character: '^',
    );
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.quote,
      platform: 'windows',
      physicalKey: PhysicalKeyboardKey.equal,
    );
    await tester.pump();
    expect(
      held.activatorsFor(save).map(singleActivatorLabel),
      contains('^'),
    );
    expect(
      held.activatorsFor(save).map((key) => key.trigger),
      isNot(contains(LogicalKeyboardKey.quote)),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
