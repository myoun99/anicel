// 🚨F-722 (유저 2026-12-18): 「키보드 단축키창에서 단축키 보려고 쉬프트누른채로
// 키보드 그림 위에 호버하니 렉이 엄청심함」 — a held key repeats, and every
// repeat built the whole window again (🔬2934 widgets, ~100 ms each in the
// test VM) while what is held had not changed. 관제 (12-18): 「수식키 상태가
// 바뀌거나 호버가 옮겨도 다시 그릴 것은 바뀐 칸뿐 — 키보드 전체를 다시 짓지
// 않는다」.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/keyboard_board.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_keyboard.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_shelf.dart';

import '../../helpers/frame_census.dart';

const save = EditorActionIds.fileSave;
const shift = Held(shift: true);

void main() {
  late FocusHighlightStrategy strategy;
  setUp(() {
    // The desktop's, where the window is used with keys: a key pressed
    // turns no InkWell's highlight (the test's own platform is a touch
    // one, where the first key down would rebuild every one of them).
    strategy = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    FocusManager.instance.highlightStrategy = strategy;
    KeyboardBoard.debugOfThisMachine = null;
  });

  /// The window on the US board, Shift+F9 saving.
  Future<EditorShortcutBindings> pump(WidgetTester tester) async {
    KeyboardBoard.debugOfThisMachine = KeyboardBoard.us;
    final bindings = EditorShortcutBindings();
    addTearDown(bindings.dispose);
    bindings.setActivators(save, const [
      SingleActivator(LogicalKeyboardKey.f9, shift: true),
    ]);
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

  Color? fillOf(WidgetTester tester, String id) => tester
      .widgetList<DecoratedBox>(
        find.descendant(
          of: find.byKey(ValueKey<String>('shortcut-keycap-$id')),
          matching: find.byType(DecoratedBox),
        ),
      )
      .map((box) => box.decoration)
      .whereType<ShapeDecoration>()
      .first
      .color;

  /// The caps Shift changes the look of: what they press, or Shift's own,
  /// drawn held — read off the law the drawing asks ([BoardReading]).
  int capsShiftChanges(EditorShortcutBindings bindings) {
    const board = KeyboardBoard.us;
    final reading = BoardReading(bindings, TargetPlatform.windows, board);
    return board.caps
        .where(
          (cap) =>
              cap.modifier == CapModifier.shift ||
              !listEquals(
                reading.at((cap, Held.none)),
                reading.at((cap, shift)),
              ),
        )
        .length;
  }

  testWidgets('Shift held on the keyboard: the drawing shows what each key '
      'presses with it — let go, without', (tester) async {
    await pump(tester);
    final file = placeColoursOf(ShortcutShelf.file).fill;
    expect(fillOf(tester, 'F9'), isNot(file));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(fillOf(tester, 'F9'), file);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(fillOf(tester, 'F9'), isNot(file));
  });

  testWidgets('a held key repeating builds nothing', (tester) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.shiftLeft);
    final census = await frameCensus(tester, () {});
    expect(census.rebuilt, isEmpty);
  });

  testWidgets('Shift down builds again the caps it changes, and nothing else '
      'of the window', (tester) async {
    final bindings = await pump(tester);
    final changed = capsShiftChanges(bindings);
    expect(
      changed,
      allOf(greaterThan(1), lessThan(KeyboardBoard.us.caps.length)),
      reason: '⛔premise: Shift changes some caps and leaves others',
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final census = await frameCensus(tester, () {});
    // A cap's face is built under its drop target, one a cap.
    expect(
      census.rebuilt.where((type) => type == DragTarget<String>).length,
      changed,
    );
    expect(census.rebuilt, isNot(contains(ShortcutSettingsDialog)));
  });
}
