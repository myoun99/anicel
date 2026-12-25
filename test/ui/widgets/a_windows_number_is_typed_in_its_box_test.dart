import 'package:flutter/gestures.dart' show PointerDeviceKind, kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/dialogs/camera_size_dialog.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/number_pad_field.dart';
import 'package:anicel/src/ui/widgets/value_hands.dart';

import '../../helpers/number_box.dart';
import '../../helpers/number_pad_keyboard.dart';

/// 🗣️F-746 (유저 2026-12-23): 「지금 너비 변경 ui 자체가 버튼되서 넘버패드
/// 열리는데, 그게아니라 pc유저 편의를 위해 그냥 일반 텍스트창이랑 똑같이
/// 하되, 해당위젯 오른쪽에 연필버튼만들어서 그걸로도 조절할수있게하는느낌」 —
/// `NumberPadField`, the box of every window that asks for a number in one.
void main() {
  const box = ValueKey<String>('n');
  const pencil = ValueKey<String>('n-edit');

  /// The box on [text]; the answers read what it told, changes and settled.
  Future<({List<String> changed, List<String> settled})> pump(
    WidgetTester tester, {
    String text = '1920',
    bool enabled = true,
  }) async {
    final told = (changed: <String>[], settled: <String>[]);
    final controller = TextEditingController(text: text);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 160,
              child: NumberPadField(
                keyValue: 'n',
                controller: controller,
                enabled: enabled,
                onChanged: told.changed.add,
                onSettled: told.settled.add,
              ),
            ),
          ),
        ),
      ),
    );
    return told;
  }

  TextEditingValue value(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(box)).controller!.value;

  testWidgets('🎯a press sets the caret in it and a drag selects, as in any '
      'text field', (tester) async {
    await pump(tester);
    final text = tester.getRect(
      find.descendant(of: find.byKey(box), matching: find.byType(EditableText)),
    );
    await tester.tapAt(
      text.centerRight - const Offset(1, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(
      (value(tester).selection.isCollapsed, value(tester).selection.start),
      (true, 4),
    );
    expect(tester.testTextInput.isVisible, isTrue);
    expect(theNumberPadsNumber, findsNothing);

    await tester.pump(kDoubleTapTimeout);
    await tester.dragFrom(
      text.centerLeft + const Offset(1, 0),
      Offset(text.width, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(
      value(tester).selection,
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
  });

  testWidgets('its pencil, at its right, opens the pad on the number: the '
      'box is lit under it, and ✓ writes it', (tester) async {
    final told = await pump(tester);
    expect(
      tester.getTopLeft(find.byKey(pencil)).dx,
      greaterThanOrEqualTo(tester.getTopRight(find.byKey(box)).dx),
    );
    expect(theBoxIsLit(tester, 'n'), isFalse);

    await tester.tap(find.byKey(pencil));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(theNumberPadsNumber).data, '1920');
    expect(thePadsLitKeys(tester), (minus: false, point: false));
    expect(theBoxIsLit(tester, 'n'), isTrue);

    await pressThePadsKey(tester, '7');
    expect(theBoxsNumber(tester, 'n'), '1920', reason: 'the pad types it yet');
    await pressThePadsKey(tester, 'enter');
    expect(theBoxsNumber(tester, 'n'), '7');
    expect(theBoxIsLit(tester, 'n'), isFalse);
    expect(told.changed, ['7']);
    expect(told.settled, ['7']);
  });

  testWidgets(
    'the pencil pressed with the keyboard up puts it away, and the pad '
    'closing does not bring it back',
    (tester) async {
      await pump(tester);
      await pressTheBox(tester, 'n');
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tap(find.byKey(pencil));
      await tester.pumpAndSettle();
      expect(theNumberPadsNumber, findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);

      await pressThePadsKey(tester, '7');
      await pressThePadsKey(tester, 'enter');
      expect(tester.testTextInput.isVisible, isFalse);
      expect(theBoxsNumber(tester, 'n'), '7');
    },
    // A tablet's press leaves a field its keyboard; a desktop's takes it off.
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('Tab goes from one number to the next, and Shift+Tab back, '
      'past the pencils — as between any two text fields', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCameraSizeDialog(
              context,
              initialSize: const CanvasSize(width: 1920, height: 1080),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    const width = 'camera-size-width-field';
    const height = 'camera-size-height-field';
    bool typedInto(String keyValue) => tester
        .widget<TextField>(find.byKey(ValueKey<String>(keyValue)))
        .focusNode!
        .hasFocus;

    await pressTheBox(tester, width);
    expect((typedInto(width), typedInto(height)), (true, false));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect((typedInto(width), typedInto(height)), (false, true));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect((typedInto(width), typedInto(height)), (true, false));
  });

  testWidgets('a number that is fixed takes no press, and its pencil stands '
      'dead in its place', (tester) async {
    await pump(tester);
    final place = tester.getRect(find.byKey(pencil));
    await pump(tester, enabled: false);
    expect(tester.getRect(find.byKey(pencil)), place);
    expect(tester.widget<ValuePencil>(find.byType(ValuePencil)).enabled, false);

    await tester.tap(find.byKey(box), warnIfMissed: false);
    await tester.tap(find.byKey(pencil), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(theNumberPadsNumber, findsNothing);
  });

  testWidgets('it takes digits alone, full-width ones as half-width', (
    tester,
  ) async {
    final told = await pump(tester);
    await typeInTheBox(tester, 'n', '-１2.5a');
    expect(theBoxsNumber(tester, 'n'), '125');
    expect(told.changed, ['125']);
    expect(told.settled, isEmpty, reason: 'still being typed');
  });

  testWidgets('it is settled by Enter, which leaves the keyboard on it, and '
      'by the keyboard gone from it', (tester) async {
    final told = await pump(tester);
    await typeInTheBox(tester, 'n', '7');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(told.settled, ['7']);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.enterText(find.byKey(box), '8');
    await tester.tapAt(const Offset(4, 4), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(told.settled, ['7', '8']);
  });

  testWidgets(
    'a tablet\'s keyboard brings up the digits, and the window moves out of '
    'its way',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(900, 560);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCameraSizeDialog(
                context,
                initialSize: const CanvasSize(width: 1920, height: 1080),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse, reason: 'not by itself');

      const height = 'camera-size-height-field';
      await pressTheBox(tester, height);
      expect(
        (tester.testTextInput.setClientArgs!['inputType']
            as Map<String, dynamic>)['name'],
        'TextInputType.number',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const ValueKey<String>(height))).bottom,
        lessThanOrEqualTo(560 - 320),
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
