// 🗣️the-shortcut-window-reads-like-the-pros-Q2 a · Q5 a (유저 2026-12-13):
// a keyboard drawing always over the list, laid as the real one is — US ·
// JIS · 한국 · ISO switched in its head — and a key the OS keeps from the
// app dim. 관제 (12-13 18:11): 「그림은 법의 함수를 불러 칠하게」 — the drawing
// asks the keys' own law what a key presses, so these pins turn red where
// it answers by itself.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show actionLabelOf;
import 'package:anicel/src/ui/shortcuts/keyboard_board.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart'
    show singleActivatorLabel;
import 'package:anicel/src/ui/shortcuts/shortcut_keyboard.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_shelf.dart';

const save = EditorActionIds.fileSave;
const brush = EditorActionIds.toolBrush;
const undo = EditorActionIds.undo;

KeyCap capOf(KeyboardBoard board, String id) =>
    board.caps.singleWhere((cap) => cap.id == id);

const ctrl = Held(control: true);

void main() {
  group('the reading: what a key presses is the law\'s answer', () {
    late EditorShortcutBindings bindings;
    setUp(() => bindings = EditorShortcutBindings());
    tearDown(() => bindings.dispose());

    List<String> holders(
      KeyboardBoard board,
      String cap, {
      Held held = Held.none,
      TargetPlatform platform = TargetPlatform.windows,
    }) => [
      for (final definition in BoardReading(
        bindings,
        platform,
        board,
      ).at((capOf(board, cap), held)))
        definition.id,
    ];

    test('a key holds what it presses alone, and with Ctrl what Ctrl and '
        'it press', () {
      bindings
        ..setActivators(brush, const [
          SingleActivator(LogicalKeyboardKey.keyB),
        ])
        ..setActivators(save, const [
          SingleActivator(LogicalKeyboardKey.keyS, control: true),
        ]);
      expect(holders(KeyboardBoard.us, 'B'), contains(brush));
      expect(holders(KeyboardBoard.us, 'S'), isNot(contains(save)));
      expect(holders(KeyboardBoard.us, 'S', held: ctrl), contains(save));
      expect(
        holders(KeyboardBoard.us, 'B', held: ctrl),
        isNot(contains(brush)),
      );
    });

    // 🔬MEASURED on the Surface (2026-12-13, Windows JIS): the engine names
    // JIS's @ key by its US twin, ` — and its : key by ;. ↩️This pinned the
    // drawing holding what Windows hears (` on JIS's @) — the law's answer
    // till the card on-windows-a-jis-symbol-key-is-named-by-its-us-twin
    // pressed it on the Surface and found ^ and Ctrl+@ dead: a key is the
    // character it types on the board drawn (`pressableForms`).
    test('on JIS a symbol key holds what names the character it types — '
        'whatever Windows hands it as', () {
      bindings
        ..setActivators(save, const [
          SingleActivator(LogicalKeyboardKey.at),
        ])
        ..setActivators(undo, const [
          SingleActivator(LogicalKeyboardKey.colon),
        ]);
      expect(holders(KeyboardBoard.jis, 'at'), contains(save));
      expect(holders(KeyboardBoard.jis, 'colon'), contains(undo));
      expect(
        holders(KeyboardBoard.us, '2', held: const Held(shift: true)),
        contains(save),
        reason: 'US types @ on Shift+2',
      );
      expect(
        holders(KeyboardBoard.jis, 'at', platform: TargetPlatform.macOS),
        contains(save),
        reason: 'macOS names it @',
      );

      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.backquote),
      ]);
      expect(
        holders(KeyboardBoard.jis, 'at'),
        isNot(contains(save)),
        reason: 'Windows hands JIS\'s @ as `, but it types @',
      );
      expect(
        holders(KeyboardBoard.jis, 'at', held: const Held(shift: true)),
        contains(save),
        reason: 'JIS types ` on Shift+@',
      );
      expect(holders(KeyboardBoard.us, 'grave'), contains(save));
    });

    test('a modifier\'s key holds what that modifier alone presses '
        '(F-603)', () {
      bindings.setPreset(ShortcutPreset.anicel);
      expect(
        holders(KeyboardBoard.us, 'AltL'),
        contains(EditorActionIds.eyedropperHold),
      );
    });

    test('two actions on one key clash on its cap, as the banner says', () {
      bindings
        ..setActivators(save, const [SingleActivator(LogicalKeyboardKey.f9)])
        ..setActivators(undo, const [SingleActivator(LogicalKeyboardKey.f9)]);
      bool clashesAt(String cap) => BoardReading(
        bindings,
        TargetPlatform.windows,
        KeyboardBoard.us,
      ).clashesAt((capOf(KeyboardBoard.us, cap), Held.none));
      expect(clashesAt('F9'), isTrue);
      expect(clashesAt('F8'), isFalse);

      bindings.setActivators(undo, const []);
      expect(clashesAt('F9'), isFalse);
    });
  });

  group('the drawing in the window', () {
    tearDown(() => KeyboardBoard.debugOfThisMachine = null);

    Future<EditorShortcutBindings> pump(
      WidgetTester tester, {
      KeyboardBoard? machine,
    }) async {
      KeyboardBoard.debugOfThisMachine = machine;
      final bindings = EditorShortcutBindings();
      addTearDown(bindings.dispose);
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ShortcutSettingsDialog(bindings: bindings)),
        ),
      );
      await tester.pump();
      return bindings;
    }

    Finder capFinder(String id) =>
        find.byKey(ValueKey<String>('shortcut-keycap-$id'));
    Finder boardOf(KeyboardBoard board) =>
        find.byKey(ValueKey<String>('shortcut-board-${board.name}'));

    Color? fillOf(WidgetTester tester, String id) => tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: capFinder(id),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => box.decoration)
        .whereType<ShapeDecoration>()
        .first
        .color;

    /// How much of its fill a cap lays — a dim one dims its own colours,
    /// with no layer (`disabled_ink.dart`).
    double alphaOf(WidgetTester tester, String id) => fillOf(tester, id)!.a;

    /// [id]'s row dragged by its name and let go on [cap] (🗣️Q2 a: 「목록에서
    /// 동작을 키 위로 끌어 놓아 지정」).
    Future<void> dragRowOnto(
      WidgetTester tester,
      EditorShortcutBindings bindings,
      String id,
      String cap,
    ) async {
      final name = find.descendant(
        of: find.byKey(ValueKey<String>('shortcut-row-$id')),
        matching: find.text(actionLabelOf(bindings.definitionFor(id)!)),
      );
      final onto = tester.getCenter(capFinder(cap));
      final drag = await tester.startGesture(tester.getCenter(name));
      await tester.pump();
      await drag.moveTo(onto);
      await tester.pump();
      await drag.moveTo(onto + const Offset(1, 0));
      await tester.pump();
      await drag.up();
      await tester.pump();
    }

    String heading(WidgetTester tester) => tester
        .widget<Text>(
          find.byKey(const ValueKey<String>('shortcut-list-heading')),
        )
        .data!;

    testWidgets('it opens on this machine\'s board, and the one picked in its '
        'head is the one drawn', (tester) async {
      await pump(tester, machine: KeyboardBoard.jis);
      expect(boardOf(KeyboardBoard.jis), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('shortcut-board-pick-korean')),
      );
      await tester.pump();
      expect(boardOf(KeyboardBoard.korean), findsOneWidget);
      expect(boardOf(KeyboardBoard.jis), findsNothing);
    });

    // 유저 2026-12-24 records a key in each of two languages with the window
    // open (card a-key-stops-answering-once-the-keyboard-language-changes).
    testWidgets('🚨the language changed with it open, the next key has the '
        'machine\'s board drawn and read — not over one picked in its head',
        (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.jis);
      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.equal),
      ]);
      await tester.pump();

      KeyboardBoard.debugOfThisMachine = KeyboardBoard.korean;
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(boardOf(KeyboardBoard.korean), findsOneWidget);
      expect(
        fillOf(tester, 'equal'),
        placeColoursOf(ShortcutShelf.file).fill,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('shortcut-board-pick-us')),
      );
      await tester.pump();
      KeyboardBoard.debugOfThisMachine = KeyboardBoard.jis;
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(boardOf(KeyboardBoard.us), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    // 관제 (12-13, card on-windows-a-jis-symbol-key-is-named-by-its-us-twin):
    // 「그림은 고른 배열로 법에 묻기」 — the keys of the board switched to are
    // read on it, not on the one drawn before.
    testWidgets('a board switched to is read on its own keys — US\'s \' key '
        'is no ^, though JIS\'s ^ arrives under its name', (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.jis);
      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.caret),
      ]);
      await tester.pump();
      final file = placeColoursOf(ShortcutShelf.file).fill;
      expect(fillOf(tester, 'caret'), file);

      await tester.tap(
        find.byKey(const ValueKey<String>('shortcut-board-pick-us')),
      );
      await tester.pump();
      expect(fillOf(tester, 'quote'), isNot(file));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a key\'s face is the colour of the place what it presses '
        'stands in', (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.us);
      bindings
        ..setActivators(brush, const [SingleActivator(LogicalKeyboardKey.f9)])
        ..setActivators(EditorActionIds.framePrevious, const [
          SingleActivator(LogicalKeyboardKey.f10),
        ]);
      await tester.pump();
      expect(fillOf(tester, 'F9'), placeColoursOf(ShortcutShelf.tools).fill);
      expect(fillOf(tester, 'F10'), placeColoursOf(ShortcutShelf.moves).fill);
      expect(
        placeColoursOf(ShortcutShelf.tools).fill,
        isNot(placeColoursOf(ShortcutShelf.moves).fill),
        reason: '⛔premise: the canvas and the timeline are two colours',
      );
    });

    testWidgets('Ctrl pressed on the drawing is held: the keys show what they '
        'press with it — pressed again, let go', (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.us);
      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.f9, control: true),
      ]);
      await tester.pump();
      final file = placeColoursOf(ShortcutShelf.file).fill;
      expect(fillOf(tester, 'F9'), isNot(file));

      await tester.tap(capFinder('CtrlL'));
      await tester.pump();
      expect(fillOf(tester, 'F9'), file);

      await tester.tap(capFinder('CtrlL'));
      await tester.pump();
      expect(fillOf(tester, 'F9'), isNot(file));
    });

    testWidgets('a key pressed searches the list by it — pressed again, lets '
        'it go', (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.us);
      bindings.setActivators(save, const [
        SingleActivator(LogicalKeyboardKey.f9),
      ]);
      await tester.pump();
      final shelf = heading(tester);

      await tester.tap(capFinder('F9'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('shortcut-row-$save')),
        findsOneWidget,
      );
      expect(heading(tester), isNot(shelf));

      await tester.tap(capFinder('F9'));
      await tester.pump();
      expect(heading(tester), shelf);
    });

    // The card on-windows-a-jis-symbol-key-is-named-by-its-us-twin: a key
    // of the drawing is the key a binding names — JIS's ^ is `caret`, not
    // the `quote` Windows hands it as.
    testWidgets('on JIS the ^ key is ^: a row dropped on it takes ^, and it '
        'pressed again lets the search by ^ go', (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.jis);
      final shelf = heading(tester);

      await dragRowOnto(tester, bindings, brush, 'caret');
      expect(
        bindings.activatorsFor(brush).map(singleActivatorLabel),
        contains('^'),
      );
      expect(heading(tester), contains('^'));

      await tester.tap(capFinder('caret'));
      await tester.pump();
      expect(heading(tester), shelf);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a row dropped on a key takes that key, one more of its own, '
        'and the list shows what holds it', (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.us);
      final before = bindings.activatorsFor(brush);
      expect(before, isNotEmpty, reason: '⛔premise: a key of its own');

      await dragRowOnto(tester, bindings, brush, 'F9');
      // An activator has no value equality: read by the keys it names.
      List<String> labels(Iterable<ShortcutActivator> keys) => [
        for (final key in keys) singleActivatorLabel(key as SingleActivator),
      ];
      expect(labels(bindings.activatorsFor(brush)), [
        ...labels(before),
        singleActivatorLabel(const SingleActivator(LogicalKeyboardKey.f9)),
      ]);
      expect(
        heading(tester),
        contains(
          singleActivatorLabel(const SingleActivator(LogicalKeyboardKey.f9)),
        ),
        reason: 'the list searched by the key',
      );
    });

    testWidgets('🗣️Q5 a: a key Windows keeps from the app stands dim there, '
        'and takes no press and no drop', (tester) async {
      final bindings = await pump(tester, machine: KeyboardBoard.us);
      final windows = defaultTargetPlatform == TargetPlatform.windows;
      expect(alphaOf(tester, 'F9'), 1, reason: '⛔premise: a well is opaque');
      expect(alphaOf(tester, 'WinL'), windows ? lessThan(1) : 1);
      expect(
        find.descendant(of: capFinder('WinL'), matching: find.byType(InkWell)),
        windows ? findsNothing : findsOneWidget,
      );

      final before = bindings.activatorsFor(brush);
      await dragRowOnto(tester, bindings, brush, 'WinL');
      expect(
        bindings.activatorsFor(brush),
        windows ? before : hasLength(before.length + 1),
      );
    }, variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }));
  });
}
