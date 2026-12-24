import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_key_funnel.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/keyboard_board.dart';

/// 🚨A KEY ASKS WHAT THE KEYBOARD IS AS IT IS PRESSED, NOT AS THE SHORTCUTS
/// WERE LAID (card a-key-stops-answering-once-the-keyboard-language-changes).
/// 🗣️유저 2026-12-24: 「솔로를 두개 지정한 이유는 일본어 키보드일때도
/// 영어키보드일때도 어떤걸로 전환하던 같은 버튼 누르면 솔로작동됬으면
/// 하는건데 … 일본어키보드로 전환해서 버튼누르면 작동하고, 영어키보드나
/// 한국어키보드등으로 전환해서 키보드의 같은버튼누르면 작동안함」.
///
/// The one key right of - : JIS's ^, which Windows hands the app as `quote`,
/// and every other board's =. Windows says another keyboard once another
/// language is chosen (관제 2026-12-24, that PC), and tells the app nothing.
void main() {
  const solo = EditorActionIds.layerVisibilitySolo;

  late EditorShortcutBindings bindings;
  late List<String> ran;

  setUp(() {
    bindings = EditorShortcutBindings()
      // CLIP STUDIO's ^, which the user took for the solo.
      ..setActivators(EditorActionIds.canvasRotateCw, const [])
      ..setActivators(solo, const [
        SingleActivator(LogicalKeyboardKey.caret),
        SingleActivator(LogicalKeyboardKey.equal),
      ]);
    ran = [];
  });
  tearDown(() {
    bindings.dispose();
    KeyboardBoard.debugOfThisMachine = null;
  });

  /// The app's keys, laid once: nothing builds them anew from here.
  Future<void> laid(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: EditorKeyFunnel(
        road: (
          bindings: bindings,
          onHoldKey: (_) => KeyEventResult.ignored,
          invoke: ran.add,
        ),
        child: const Focus(autofocus: true, child: SizedBox()),
      ),
    ),
  );

  /// The key right of - pressed on [board], as Windows hands it.
  Future<void> pressedOn(WidgetTester tester, KeyboardBoard? board) async {
    KeyboardBoard.debugOfThisMachine = board;
    final (key, types) = board == KeyboardBoard.jis
        ? (LogicalKeyboardKey.quote, '^')
        : (LogicalKeyboardKey.equal, '=');
    await tester.sendKeyDownEvent(
      key,
      platform: 'windows',
      physicalKey: PhysicalKeyboardKey.equal,
      character: types,
    );
    await tester.sendKeyUpEvent(
      key,
      platform: 'windows',
      physicalKey: PhysicalKeyboardKey.equal,
    );
  }

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  for (final (first, then) in const [
    (KeyboardBoard.jis, KeyboardBoard.korean),
    (KeyboardBoard.korean, KeyboardBoard.jis),
    (KeyboardBoard.jis, KeyboardBoard.us),
    // A layout no board here knows (`KeyboardBoard.ofWindows`).
    (KeyboardBoard.jis, null),
    (null, KeyboardBoard.jis),
  ]) {
    testWidgets('🚨laid on ${first?.name}, both keys of an action press it '
        'once the keyboard is ${then?.name}, and back', (tester) async {
      KeyboardBoard.debugOfThisMachine = first;
      await laid(tester);
      await tester.pump();

      await pressedOn(tester, first);
      expect(ran, [solo], reason: '⛔premise: where the keys were laid');

      await pressedOn(tester, then);
      expect(ran, [solo, solo]);

      await pressedOn(tester, first);
      expect(ran, [solo, solo, solo]);
    }, variant: windows);
  }

  testWidgets('🚨a key put on an action presses it from there on, and one '
      'taken off does not', (tester) async {
    KeyboardBoard.debugOfThisMachine = KeyboardBoard.korean;
    await laid(tester);
    await tester.pump();

    bindings.setActivators(solo, const [
      SingleActivator(LogicalKeyboardKey.caret),
    ]);
    await pressedOn(tester, KeyboardBoard.korean);
    expect(ran, isEmpty);

    bindings.setActivators(solo, const [
      SingleActivator(LogicalKeyboardKey.equal),
    ]);
    await pressedOn(tester, KeyboardBoard.korean);
    expect(ran, [solo]);
  }, variant: windows);
}
