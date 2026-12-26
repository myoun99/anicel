import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// iPadOS reads a Pencil's quick marks as handwriting wherever a view says
/// it may, and Flutter's text input plugin says so of its whole view: the
/// app says so of the field being typed in alone. ⛔Not what makes the
/// Pencil's quick presses late on the iPad (F-748), which it was written
/// for; kept by the user's word (유저 2026-12-25).
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is an iPad: it can
/// say what the app answers, and no more.
void main() {
  String source() => File('ios/Runner/AppDelegate.swift').readAsStringSync();

  test("Flutter's hunt for a text field at each touch of the Pencil is off "
      "the app's view, and the app answers in its place", () {
    final loaded = sourceBodyOf(
      source(),
      RegExp(r'class AnicelViewController\b'),
    );
    final viewDidLoad = sourceBodyOf(loaded, 'override func viewDidLoad(');
    final flutters = viewDidLoad.indexOf('super.viewDidLoad()');
    final ours = viewDidLoad.indexOf(
      'thePencilWritesInTheFieldInHandAlone()',
    );
    expect(flutters, isNonNegative);
    expect(
      ours,
      greaterThan(flutters),
      reason: "it is Flutter's viewDidLoad that puts the hunt on the view",
    );

    final answer = sourceBodyOf(
      source(),
      'private func thePencilWritesInTheFieldInHandAlone(',
    );
    expect(
      answer,
      contains('NSClassFromString("UIIndirectScribbleInteraction")'),
    );
    expect(answer, contains('view.removeInteraction(interaction)'));
    expect(
      answer,
      contains('view.addInteraction(UIScribbleInteraction(delegate: self))'),
    );
  });

  test('writing begins in the field that holds the keyboard, and nowhere '
      'else', () {
    final begins = sourceBodyOf(source(), 'func scribbleInteraction(');
    expect(
      begins,
      contains(
        'guard let field = Self.fieldInHand(within: view) else '
        '{ return false }',
      ),
    );
    expect(
      begins,
      contains('field.convert(field.bounds, to: view).contains(location)'),
    );
    expect(
      sourceBodyOf(source(), 'private static func fieldInHand('),
      contains('if view.isFirstResponder && view is UITextInput'),
      reason: 'the whole view holding the keyboard is no field to write in',
    );
  });
}
