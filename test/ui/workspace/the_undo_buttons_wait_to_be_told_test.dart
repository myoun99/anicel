import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MouseTrackerAnnotation;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppCursors;

import '../../helpers/app_icon_button_probe.dart';

/// 🚨THE RAIL'S ↶ ↷ DO NOT BLINK FOR A STROKE THAT CHANGED NOTHING (card
/// a-stroke-told-the-same-keeps-its-undo-step): its step is filed at pen-up
/// and goes a few frames later, once the GPU has said so — and the buttons
/// stand as they stood till then. 🗣️유저 2026-08-12: 「한프레임 보이는건
/// 무조건걸리고 싫어」.
void main() {
  for (final nothing in [true, false]) {
    testWidgets('a step told it changed ${nothing ? 'nothing' : 'something'}',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: HomePage(initialProject: createDefaultProject())),
      );
      await tester.pumpAndSettle();
      final history = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session
          .historyManager;
      (bool, bool) lit() => (
        _lit(tester, 'undo-button'),
        _lit(tester, 'redo-button'),
      );
      expect(lit(), (false, false), reason: '⛔premise: nothing done yet');
      history
        ..execute(_Step())
        ..undo();
      await tester.pump();
      expect(lit(), (false, true), reason: '⛔premise: one to redo');
      final step = _Told(changedNothing: nothing);

      history.execute(step);
      await tester.pump();

      expect(history.canUndo, isTrue, reason: 'LIVENESS: a press undoes it');
      expect(lit(), (false, true), reason: 'not told yet');
      step.telling.complete();
      // One to be told, and one to show it.
      await tester.pump();
      await tester.pump();
      expect(lit(), nothing ? (false, true) : (true, false));
    });
  }

  testWidgets('🚨a press on ↶ takes a step not told yet, unlit as it is', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final history = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session
        .historyManager;
    final undo = find.byKey(const ValueKey<String>('undo-button'));
    final dead = tester.glyphInkOf(undo);
    final step = _Told(changedNothing: false);
    history.execute(step);
    await tester.pump();
    expect(tester.glyphInkOf(undo), dead, reason: '⛔premise: not lit');

    await tester.tap(undo);
    await tester.pump();

    expect(history.canUndo, isFalse);
    expect(history.canRedo, isTrue);
    step.telling.complete();
    await tester.pumpAndSettle();
    expect(tester.glyphInkOf(undo), dead);

    history.redo();
    await tester.pump();
    expect(tester.glyphInkOf(undo), isNot(dead), reason: 'LIVENESS');
  });

  testWidgets('🚨a press on ↶ or ↷ asks what there is as it comes, not as the '
      'last frame had it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final history = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session
        .historyManager;
    final undo = find.byKey(const ValueKey<String>('undo-button'));
    final redo = find.byKey(const ValueKey<String>('redo-button'));

    history.execute(_Step());
    // ⛔No frame between: the buttons stand as they did with nothing done.
    expect(_lit(tester, 'undo-button'), isFalse, reason: '⛔premise');
    await tester.tap(undo);
    expect((history.canUndo, history.canRedo), (false, true));

    expect(_lit(tester, 'redo-button'), isFalse, reason: '⛔premise');
    await tester.tap(redo);
    expect((history.canUndo, history.canRedo), (true, false));
    await tester.pumpAndSettle();
  });

  testWidgets('with nothing to undo ↶ says it is dead — to the cursor and to a '
      'screen reader too', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final history = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session
        .historyManager;
    final undo = find.byKey(const ValueKey<String>('undo-button'));
    MouseCursor cursor() =>
        (tester.renderObject(undo) as MouseTrackerAnnotation).cursor;

    expect(cursor(), AppCursors.pressWhen(live: false));
    expect(tester.getSemantics(undo), isSemantics(isEnabled: false));

    history.execute(_Step());
    await tester.pumpAndSettle();
    expect(cursor(), AppCursors.pressWhen(live: true), reason: 'LIVENESS');
    expect(tester.getSemantics(undo), isSemantics(isEnabled: true));
    semantics.dispose();
  });
}

bool _lit(WidgetTester tester, String key) =>
    !tester.appIconButton(find.byKey(ValueKey<String>(key))).looksOff;

class _Step implements Command {
  @override
  String get description => 'a step';

  @override
  void execute() {}

  @override
  void undo() {}
}

class _Told extends _Step implements TidiesOnceTold {
  _Told({required this.changedNothing});

  final Completer<void> telling = Completer();

  @override
  final bool changedNothing;

  @override
  Future<void>? get toldAfter => telling.future;

  @override
  void tidyAfter() {}
}
