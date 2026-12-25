import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;

import 'ime_draft.dart';

/// A window's number box (`NumberPadField`), found by its key: a text field
/// typed into as any is, its pencil `<keyValue>-edit` beside it — which
/// `typeOnThePad` (`number_pad_keyboard.dart`) types by.
Finder _box(String keyValue) => find.byKey(ValueKey<String>(keyValue));

/// Presses the box [keyValue], scrolled into sight: the keyboard is on it.
Future<void> pressTheBox(WidgetTester tester, String keyValue) async {
  await tester.ensureVisible(_box(keyValue));
  await tester.pumpAndSettle();
  await tester.tap(_box(keyValue));
  await tester.pump();
}

/// Types [text] into the box [keyValue] as a hand does — the box pressed,
/// the text in place of what stood there — and leaves the keyboard on it.
Future<void> typeInTheBox(
  WidgetTester tester,
  String keyValue,
  String text,
) async {
  await pressTheBox(tester, keyValue);
  await tester.enterText(_box(keyValue), text);
  await tester.pump();
}

/// Composes [draft] in the box [keyValue] as a 全角 IME does, and leaves it
/// uncommitted (🐛F-355).
Future<void> draftInTheBox(
  WidgetTester tester,
  String keyValue,
  String draft,
) async {
  await pressTheBox(tester, keyValue);
  await composeDraft(tester, _box(keyValue), draft);
}

/// The number the box [keyValue] shows.
String theBoxsNumber(WidgetTester tester, String keyValue) =>
    tester.widget<TextField>(_box(keyValue)).controller!.text;

/// Whether the box [keyValue] takes a press.
bool theBoxIsLive(WidgetTester tester, String keyValue) =>
    tester.widget<TextField>(_box(keyValue)).enabled!;

/// Whether the box [keyValue] is drawn as the one typed into: the keyboard
/// on it, or the border it has then. Wants the app's theme.
bool theBoxIsLit(WidgetTester tester, String keyValue) {
  final box = tester.widget<InputDecorator>(
    find.descendant(
      of: _box(keyValue),
      matching: find.byType(InputDecorator),
    ),
  );
  final border = box.decoration.enabledBorder! as OutlineInputBorder;
  return box.isFocused || border.borderSide.color == AppColors.accent;
}
