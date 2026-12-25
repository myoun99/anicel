import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_frame_count_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/dialogs/camera_size_dialog.dart';
import 'package:anicel/src/ui/dialogs/canvas_size_dialog.dart';
import 'package:anicel/src/ui/dialogs/start_number_window.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/frame_count_window.dart';

import '../../helpers/number_box.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

/// 🗣️I-238 (유저 2026-12-22): 「대상이 확실한 곳에선 키보드 숫자입력으로 바로
/// 대상 숫자 바뀌게. 프레임에서는 60누르면 60으로 바뀌고 엔터누르면 적용.
/// 초+코마같은 2개있는곳에선 60누르고 엔터누르면 60+0되고 20누르면 60+20되고
/// 다음엔터에서 적용됨. 즉 대상이 확실하고 마지막 동작에서의 엔터는
/// 적용」 — every window a number is what it is for (`TypedNumbers`).
void main() {
  void resetEntry() =>
      AppFrameCountSettings.settings.value = const AppFrameCountSettings();
  setUp(resetEntry);
  tearDown(resetEntry);

  /// [ask]'s window, open; the answers read what it gave, once it closed.
  Future<List<Object?>> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) ask,
  ) async {
    final answers = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(await ask(context)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answers;
  }

  /// The count window on [count] frames at 24 fps.
  Future<List<Object?>> openCount(
    WidgetTester tester, {
    int? count = 30,
    FrameCountEntry entry = FrameCountEntry.secondsPlusFrames,
  }) {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    AppFrameCountSettings.settings.value = AppFrameCountSettings(
      lastEntry: entry,
    );
    return open(
      tester,
      (context) => askFrameCount(
        context,
        session,
        keyPrefix: 'n',
        title: 'Length',
        titleIcon: Icons.timelapse_outlined,
        initialCount: count,
      ),
    );
  }

  Text textOf(WidgetTester tester, String key) => tester.widget<Text>(
    find.descendant(
      of: find.byKey(ValueKey<String>(key)),
      matching: find.anyText(),
    ),
  );

  String shown(WidgetTester tester, String key) => textOf(tester, key).data!;

  (String, String) split(WidgetTester tester) =>
      (shown(tester, 'n-seconds-field'), shown(tester, 'n-koma-field'));

  /// [keys] typed one after another, a frame after each.
  Future<void> type(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
    for (final key in keys) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
  }

  /// Enter with the keyboard on a field: the window leaves the key to it,
  /// and the field's own action answers.
  Future<void> enterInAField(WidgetTester tester) async {
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  Future<void> shiftTab(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await type(tester, [LogicalKeyboardKey.tab]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
  }

  Rect keyboardAt() => FocusManager.instance.primaryFocus!.rect;

  bool onCancel(WidgetTester tester) =>
      Focus.of(tester.element(find.text('Cancel'))).hasPrimaryFocus;

  const tab = LogicalKeyboardKey.tab;
  const enter = LogicalKeyboardKey.enter;
  const zero = LogicalKeyboardKey.digit0;
  const two = LogicalKeyboardKey.digit2;
  const three = LogicalKeyboardKey.digit3;
  const six = LogicalKeyboardKey.digit6;

  testWidgets('🎯a count of frames: 6 0 is 60 in place of what stood there, '
      'and Enter applies it', (tester) async {
    final answers = await openCount(tester, entry: FrameCountEntry.frames);
    await type(tester, [six]);
    expect(shown(tester, 'n-field'), '6');
    await type(tester, [zero]);
    expect(shown(tester, 'n-field'), '60');
    expect(answers, isEmpty);

    await type(tester, [enter]);
    await tester.pumpAndSettle();
    expect(answers, [60]);
  });

  testWidgets('🎯seconds and koma: 6 0, Enter is 60+0, 2 0 is 60+20, and the '
      'next Enter applies', (tester) async {
    final answers = await openCount(tester);
    expect(split(tester), ('1', '6'));

    await type(tester, [six, zero]);
    expect(split(tester), ('60', '6'));
    await type(tester, [enter]);
    expect(split(tester), ('60', '0'));
    await type(tester, [two, zero]);
    expect(split(tester), ('60', '20'));
    expect(answers, isEmpty);

    await type(tester, [enter]);
    await tester.pumpAndSettle();
    expect(answers, [60 * 24 + 20]);
  });

  testWidgets('all of it before the window is built again is the same count, '
      'and a last Enter more is nobody\'s', (tester) async {
    final answers = await openCount(tester);
    for (final key in [six, zero, enter, two, zero, enter, enter]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pumpAndSettle();
    expect(answers, [60 * 24 + 20]);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('seconds alone: 6 0, Enter, Enter', (tester) async {
    final answers = await openCount(tester);
    await type(tester, [six, zero, enter, enter]);
    await tester.pumpAndSettle();
    expect(answers, [60 * 24]);
  });

  testWidgets('nothing typed, Enter applies what stands — F-638', (
    tester,
  ) async {
    final answers = await openCount(tester);
    await type(tester, [enter]);
    await tester.pumpAndSettle();
    expect(answers, [30]);
  });

  testWidgets('a window with no count is typed into as one with is', (
    tester,
  ) async {
    final answers = await openCount(tester, count: null);
    expect(split(tester), ('—', '—'));
    await type(tester, [two, enter, three, enter]);
    await tester.pumpAndSettle();
    expect(answers, [2 * 24 + 3]);
  });

  testWidgets('a koma past the rate is typed to its end on the seconds it was '
      'begun at', (tester) async {
    await openCount(tester);
    await type(tester, [two, enter, three]);
    expect(split(tester), ('2', '3'));
    await type(tester, [zero]);
    expect(split(tester), ('3', '6'), reason: '2 seconds and 30');
    await type(tester, [zero]);
    expect(split(tester), ('14', '12'), reason: '2 seconds and 300');
  });

  testWidgets('an Enter held down goes on one number, not on through the '
      'window', (tester) async {
    final answers = await openCount(tester);
    await type(tester, [six]);
    await tester.sendKeyDownEvent(enter);
    await tester.sendKeyRepeatEvent(enter);
    await tester.sendKeyRepeatEvent(enter);
    await tester.sendKeyUpEvent(enter);
    await tester.pumpAndSettle();
    expect(split(tester), ('6', '0'));
    expect(answers, isEmpty);
  });

  testWidgets('Backspace takes the last digit off, and types nothing over a '
      'number nothing is typed into', (tester) async {
    await openCount(tester, entry: FrameCountEntry.frames);
    await type(tester, [LogicalKeyboardKey.backspace]);
    expect(shown(tester, 'n-field'), '30');
    await type(tester, [six, zero, LogicalKeyboardKey.backspace]);
    expect(shown(tester, 'n-field'), '6');
    await type(tester, [LogicalKeyboardKey.backspace]);
    expect(shown(tester, 'n-field'), '0');
    await type(tester, [two]);
    expect(shown(tester, 'n-field'), '2');
  });

  testWidgets('a digit with Ctrl down is a shortcut\'s, no number', (
    tester,
  ) async {
    await openCount(tester, entry: FrameCountEntry.frames);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await type(tester, [six]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(shown(tester, 'n-field'), '30');
  });

  testWidgets('a number moved by the hand between two digits is typed anew', (
    tester,
  ) async {
    await openCount(tester, entry: FrameCountEntry.frames);
    await type(tester, [six]);
    await tester.tap(find.byKey(const ValueKey<String>('n-field-step-up')));
    await tester.pump();
    expect(shown(tester, 'n-field'), '7');
    await type(tester, [two]);
    expect(shown(tester, 'n-field'), '2');
  });

  testWidgets('the switch to frames mid-way types into the frames', (
    tester,
  ) async {
    await openCount(tester);
    await type(tester, [two, enter]);
    await tester.tap(find.byKey(const ValueKey<String>('n-entry-frames')));
    await tester.pump();
    expect(shown(tester, 'n-field'), '48');
    await type(tester, [six]);
    expect(shown(tester, 'n-field'), '6');
    expect(
      AppFrameCountSettings.settings.value.lastEntry,
      FrameCountEntry.frames,
      reason: 'the switch is still remembered',
    );
  });

  testWidgets('a Tab takes the keyboard off the numbers: Enter is the '
      'button\'s it is on', (tester) async {
    final answers = await openCount(tester);
    await type(tester, [six]);
    final cancel = find.widgetWithText(TextButton, 'Cancel');
    for (var tabs = 0; tabs < 20; tabs += 1) {
      if (Focus.of(tester.element(find.text('Cancel'))).hasPrimaryFocus) {
        break;
      }
      await type(tester, [LogicalKeyboardKey.tab]);
    }
    expect(cancel, findsOneWidget);
    expect(
      Focus.of(tester.element(find.text('Cancel'))).hasPrimaryFocus,
      isTrue,
      reason: '⛔fixture: the keyboard is on Cancel',
    );
    await type(tester, [enter]);
    await tester.pumpAndSettle();
    expect(answers, [null]);
  });

  // F-746 (검증/메인PC 2026-12-24, the app): 「너비 2560 탭 1440 →
  // 25601440」 — the Tab was on the window's ✕, and an Enter there lost it.
  testWidgets('🚨seconds, Tab, koma: on to the next number, and off the last '
      'to what stands after it', (tester) async {
    final answers = await openCount(tester);
    await type(tester, [six, tab]);
    expect(split(tester), ('6', '0'), reason: 'as Enter comes to it');
    await type(tester, [two, zero]);
    expect(split(tester), ('6', '20'));

    await shiftTab(tester);
    await type(tester, [three]);
    expect(split(tester), ('3', '20'), reason: 'typed anew');

    await type(tester, [tab, two, tab]);
    expect(split(tester), ('3', '2'));
    expect(onCancel(tester), isTrue);
    await type(tester, [enter]);
    await tester.pumpAndSettle();
    expect(answers, [null], reason: 'Enter on a button is the button\'s');
  });

  testWidgets('🚨a window of one number: Tab goes off it to what stands after '
      'it, and with Shift to what stands before', (tester) async {
    await openCount(tester, entry: FrameCountEntry.frames);
    await type(tester, [six, tab]);
    expect(onCancel(tester), isTrue);
    await type(tester, [two]);
    expect(shown(tester, 'n-field'), '2', reason: 'the keyboard is back');
    await shiftTab(tester);
    expect(onCancel(tester), isFalse);
    expect(
      keyboardAt().bottom,
      lessThan(
        tester.getRect(find.byKey(const ValueKey<String>('n-field'))).top,
      ),
    );
  });

  testWidgets('the number a digit goes to wears the accent, as the window '
      'opens and as Enter comes on', (tester) async {
    await openCount(tester);
    bool lit(String key) =>
        textOf(tester, key).style?.color == AppColors.accent;
    (bool, bool) which() => (lit('n-seconds-field'), lit('n-koma-field'));

    expect(which(), (true, false));
    await type(tester, [six]);
    expect(which(), (true, false));
    await type(tester, [enter]);
    expect(which(), (false, true));
  });

  testWidgets('the start number is typed as it stands', (tester) async {
    final answers = await open(
      tester,
      (context) => showDialog<int>(
        context: context,
        builder: (_) => const StartNumberWindow(target: 'Frame'),
      ),
    );
    await type(tester, [two, three, enter]);
    await tester.pumpAndSettle();
    expect(answers, [23]);
  });

  group('a size\'s width and height', () {
    const opened = CanvasSize(width: 1920, height: 1080);
    const typed = [
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit0,
    ];

    for (final (prefix, ask) in [
      (
        'camera-size',
        (BuildContext context) =>
            showCameraSizeDialog(context, initialSize: opened),
      ),
      (
        'canvas-size',
        (BuildContext context) async => (await showDialog<CanvasResizeRequest>(
          context: context,
          builder: (_) => const CanvasSizeDialog(initialSize: opened),
        ))?.size,
      ),
    ]) {
      String side(WidgetTester tester, String which) =>
          theBoxsNumber(tester, '$prefix-$which-field');
      (bool, bool) lit(WidgetTester tester) => (
        theBoxIsLit(tester, '$prefix-width-field'),
        theBoxIsLit(tester, '$prefix-height-field'),
      );
      bool typedInto(WidgetTester tester, String which) => tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(ValueKey<String>('$prefix-$which-field')),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus;

      testWidgets('🎯$prefix: the width, Enter, and the height as it stood '
          'until it is typed', (tester) async {
        final answers = await open(tester, ask);
        expect(lit(tester), (true, false));
        await type(tester, [...typed, enter]);
        expect(
          (side(tester, 'width'), side(tester, 'height')),
          ('640', '1080'),
        );
        expect(lit(tester), (false, true));
        await type(tester, [three, six, zero, enter]);
        await tester.pumpAndSettle();
        expect(answers, [const CanvasSize(width: 640, height: 360)]);
      });

      testWidgets('🚨$prefix: the width, Tab, the height, Tab, and it is off '
          'them, both as typed', (tester) async {
        final answers = await open(tester, ask);
        await type(tester, [...typed, tab]);
        expect(lit(tester), (false, true));
        await type(tester, [three, six, zero, tab]);
        expect(
          (side(tester, 'width'), side(tester, 'height')),
          ('640', '360'),
        );
        expect(lit(tester), (false, true), reason: 'where a digit goes');
        expect(
          keyboardAt().top,
          greaterThan(
            tester
                .getRect(find.byKey(ValueKey<String>('$prefix-height-field')))
                .bottom,
          ),
        );
        expect(answers, isEmpty);
      });

      testWidgets('$prefix: no size on the way to one takes the keyboard '
          'off, and none is applied', (tester) async {
        final answers = await open(tester, ask);
        await type(tester, [zero, enter, enter]);
        await tester.pumpAndSettle();
        expect(answers, isEmpty, reason: '0 × 1080 is no size');
        expect(side(tester, 'width'), '0');

        await typeInTheBox(tester, '$prefix-width-field', '640');
        await enterInAField(tester);
        await enterInAField(tester);
        await tester.pumpAndSettle();
        expect(answers, [const CanvasSize(width: 640, height: 1080)]);
      });

      testWidgets('🎯$prefix: typed in its boxes, Enter hands the keyboard on '
          'to the height, all of it selected, and from there applies', (
        tester,
      ) async {
        final answers = await open(tester, ask);
        await typeInTheBox(tester, '$prefix-width-field', '640');
        expect(typedInto(tester, 'width'), isTrue);
        expect(lit(tester), (true, false));

        await enterInAField(tester);
        await tester.pump();
        expect(answers, isEmpty);
        expect(typedInto(tester, 'height'), isTrue);
        expect(lit(tester), (false, true));
        final height = tester.widget<TextField>(
          find.byKey(ValueKey<String>('$prefix-height-field')),
        );
        expect(
          height.controller!.selection,
          const TextSelection(baseOffset: 0, extentOffset: 4),
        );

        await tester.enterText(
          find.byKey(ValueKey<String>('$prefix-height-field')),
          '360',
        );
        await enterInAField(tester);
        await tester.pumpAndSettle();
        expect(answers, [const CanvasSize(width: 640, height: 360)]);
      });

      testWidgets('$prefix: with the keyboard on a box a digit is the box\'s '
          'alone, and an Enter held in it goes on to no other', (
        tester,
      ) async {
        final answers = await open(tester, ask);
        await pressTheBox(tester, '$prefix-width-field');
        expect(await tester.sendKeyEvent(six), isFalse);
        expect(side(tester, 'width'), '1920', reason: 'no window typed it');

        await tester.sendKeyDownEvent(enter);
        expect(await tester.sendKeyRepeatEvent(enter), isTrue);
        await tester.sendKeyUpEvent(enter);
        await tester.pump();
        expect(typedInto(tester, 'width'), isTrue);
        expect(answers, isEmpty);
      });

      testWidgets('$prefix: the height typed on its pad is the one box lit '
          'under it', (tester) async {
        final answers = await open(tester, ask);
        await tester.tap(
          find.byKey(ValueKey<String>('$prefix-height-field-edit')),
        );
        await tester.pumpAndSettle();
        expect(lit(tester), (false, true));
        await pressThePadsKey(tester, '7');
        await pressThePadsKey(tester, 'enter');
        expect(side(tester, 'height'), '7');
        expect(answers, isEmpty, reason: 'the ✓ is the pad\'s');
      });

      testWidgets('$prefix: a press beside the boxes gives the keyboard back '
          'to the window — its digits go to the box last typed into', (
        tester,
      ) async {
        final answers = await open(tester, ask);
        await typeInTheBox(tester, '$prefix-height-field', '360');
        final window = tester.getRect(
          find.byKey(ValueKey<String>('$prefix-dialog')),
        );
        final body = tester.getRect(
          find.byKey(ValueKey<String>('$prefix-width-field')),
        );
        await tester.tapAt(
          Offset(window.center.dx, body.top - 6),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(typedInto(tester, 'height'), isFalse);
        expect(lit(tester), (false, true));

        await type(tester, [two, zero, enter]);
        await tester.pumpAndSettle();
        expect(answers, [const CanvasSize(width: 1920, height: 20)]);
      });
    }
  });
}
