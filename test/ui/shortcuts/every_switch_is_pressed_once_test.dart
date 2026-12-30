import 'dart:io';

import 'package:anicel/main.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/panel_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/source_brackets.dart';
import '../../helpers/app_shortcuts.dart';
import '../../helpers/menu_rows_without_an_action.dart';

/// 🗣️유저 2026-12-30 (card a-key-let-go-under-load-repeats-for-ever):
/// 「솔로같은건 한번만 바뀌게하자」 — an action that takes back what the press
/// before it did is pressed once, however long its key is held
/// ([EditorActionDefinition.switches]).
///
/// What makes an action one is written where it is run: a menu row that
/// wears a check, a verb of the shell's that toggles. These hold the word on
/// the action to that, so a switch made tomorrow is asked for here.
void main() {
  /// Each action id by the name the source calls it.
  final ids = {
    for (final (:owner, :body) in _idsWritten('lib/src/ui/shortcuts'))
      for (final id in RegExp(
        r"static const (\w+) =\s*'([^']+)'",
      ).allMatches(body))
        '$owner.${id[1]}': id[2]!,
  };
  final switches = {
    for (final action in editorActionDefinitions)
      if (action.switches) action.id,
  };

  test('🎯a menu row that wears a check names a switch', () {
    // A row named by a word handed to it, not in its own text.
    const handed = {
      r'[pin.$2]': [
        'RailLegendActionIds.pinSe',
        'RailLegendActionIds.pinCamera',
      ],
      r'[show.$2]': [
        'RailLegendActionIds.sectionSe',
        'RailLegendActionIds.sectionCamera',
      ],
      // The workspace's panels — their own test, below.
      '[panelActionId(entry.tabId)]': <String>[],
      // A maker of rows, handing on what its caller wrote — read there.
      'shortcuts': <String>[],
    };
    final worn = <String>{};
    for (final call in [
      ...callsUnder('lib/src/ui', 'PanelFlyoutItem'),
      ...callsUnder('lib/src/ui', 'menuItem'),
    ]) {
      final open = call.indexOf('(');
      final names = namedArgument(call, open, 'shortcuts');
      if (names == null || namedArgument(call, open, 'checked') == null) {
        continue;
      }
      final written = names.replaceFirst('const ', '');
      final named = handed[written] ??
          [
            for (final name in RegExp(
              r'\b\w*ActionIds\.\w+',
            ).allMatches(written))
              name[0]!,
          ];
      if (!handed.containsKey(written)) {
        expect(named, isNotEmpty, reason: 'which action is $written?');
      }
      worn.addAll([for (final name in named) ids[name]!]);
    }
    expect(worn.length, greaterThan(15), reason: '⛔전제: they were read');
    expect(worn.difference(switches), isEmpty);
  });

  test('🎯a verb of the shell\'s that toggles is a switch\'s', () {
    final shell = File(
      'lib/src/ui/home_page.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final cases = RegExp(
      r'case EditorActionIds\.(\w+):\n((?:(?!      case |    })[^\n]*\n)+)',
    ).allMatches(shell);
    final toggles = {
      for (final said in cases)
        if (RegExp(
          r'\btoggle\w*\(|playOrStop\(|_invertSelection\(',
        ).hasMatch(said[2]!))
          ids['EditorActionIds.${said[1]}']!,
    };
    expect(toggles.length, greaterThan(10), reason: '⛔전제: they were read');
    expect(toggles.difference(switches), isEmpty);
  });

  testWidgets('🎯the solo\'s key held turns it once, and a step\'s goes on; '
      'a panel\'s is a switch', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AnicelApp());
    await tester.pumpAndSettle();
    final bindings = appShortcuts(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;

    var turned = 0;
    var on = session.visibilitySolo.layerVisibilitySoloEnabled;
    Future<void> hold(String actionId) async {
      bindings.setActivators(actionId, const [
        SingleActivator(LogicalKeyboardKey.keyK),
      ]);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      for (var frame = 0; frame < 60; frame += 1) {
        await tester.pump(const Duration(milliseconds: 33));
        final now = session.visibilitySolo.layerVisibilitySoloEnabled;
        if (now != on) {
          turned += 1;
          on = now;
        }
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      bindings.setActivators(actionId, const []);
      await tester.pumpAndSettle();
    }

    await hold(EditorActionIds.layerVisibilitySolo);
    expect(on, isTrue);
    expect(turned, 1);

    final before = session.currentFrameIndex;
    await hold(EditorActionIds.frameNext);
    expect(session.currentFrameIndex, greaterThan(before + 1));

    final panels = bindings.definitions.where((a) => isPanelActionId(a.id));
    expect(panels, isNotEmpty, reason: '⛔전제: the workspace told of them');
    expect(panels.every((panel) => panel.switches), isTrue);
  });
}

/// Every class of action ids written under [dir], with its body.
Iterable<({String owner, String body})> _idsWritten(String dir) sync* {
  for (final file in Directory(dir).listSync().whereType<File>()) {
    final text = file.readAsStringSync().replaceAll('\r\n', '\n');
    for (final owner in RegExp(r'class (\w*ActionIds) \{').allMatches(text)) {
      final open = owner.end - 1;
      final close = matchingClose(text, open);
      yield (owner: owner[1]!, body: text.substring(open, close));
    }
  }
}
