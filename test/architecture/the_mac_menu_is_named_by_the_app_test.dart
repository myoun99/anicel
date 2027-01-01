import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/mac_menu_names.dart';

import '../helpers/source_body.dart';

/// The Mac's menu items AppKit answers itself are copied off the runner's
/// xib by their actions, and named there by what Dart says of each
/// ([MacMenuNames]).
///
/// A CHANNEL HAS NO COMPILER (`one_channel_dialect_test`), and an item the
/// xib does not hold is no error either: Flutter's menu leaves it out. So
/// this reads the three that must agree — the widget that asks and names,
/// the runner that hears, the xib that holds.
void main() {
  final runner = File(
    'macos/Runner/MainFlutterWindow.swift',
  ).readAsStringSync();
  final xib = File(
    'macos/Runner/Base.lproj/MainMenu.xib',
  ).readAsStringSync();
  final bar = File('lib/src/ui/menu/mac_menu_bar.dart').readAsStringSync();

  final held = {
    for (final action in RegExp('<action selector="([^"]+)"').allMatches(xib))
      action[1]!,
  };
  final named = {
    for (final name in RegExp(r"'(\w+:)': strings\.").allMatches(bar)) name[1]!,
  };

  test('the runner hears the names from the window\'s making, and puts each '
      'on the xib\'s own item', () {
    final names = sourceBodyOf(runner, 'final class MenuNames');
    expect(names, contains('name: "${MacMenuNames.channel.name}"'));
    expect(names, contains('call.method == "${MacMenuNames.sayMethod}"'));
    expect(
      sourceBodyOf(names, 'private func say('),
      contains('NSApp.mainMenu?.items'),
    );
    expect(
      sourceBodyOf(runner, 'override func awakeFromNib()'),
      contains('MenuNames('),
    );
  });

  test('the xib holds what is named and nothing else — it stands in the '
      'bar till the app\'s own takes its place', () {
    expect(named, {'hide:', 'terminate:'});
    expect(held, named);
    expect(
      RegExp('<menu ').allMatches(xib),
      hasLength(2),
      reason: 'the bar, and the one menu on it',
    );
    expect(
      xib,
      isNot(contains('<menuItem title="Preferences')),
      reason: 'an item with no action is one that does nothing',
    );
  });

  // 🗣️유저 2026-12-19 「「Anicel」 하나만 남긴다」, and 검증/맥 2026-12-29: ⌘M
  // and ⌃⌘F did nothing, since a Mac app has them off menus this one has not.
  test('minimizing and the full screen have their keys and no item: the '
      'window hears what Dart leaves', () {
    final heard = sourceBodyOf(runner, 'override func keyDown(with event:');
    expect(heard, contains('case ("m", [.command]):'));
    expect(heard, contains('performMiniaturize(nil)'));
    expect(heard, contains('case ("f", [.command, .control]):'));
    expect(heard, contains('toggleFullScreen(nil)'));
    expect(heard, contains('super.keyDown(with: event)'));
  });

  // 검증/맥 2027-01-01: ⌘A did nothing in the save window's name.
  test('the save and open windows have the keys a name is written with, by '
      'items nobody sees — lent while such a window has the keys', () {
    final lent = sourceBodyOf(runner, 'final class FileWindowKeys');
    for (final (action, key) in const [
      ('undo:', 'z'),
      ('cut:', 'x'),
      ('copy:', 'c'),
      ('paste:', 'v'),
      ('selectAll:', 'a'),
    ]) {
      expect(lent, contains('("$action", "$key")'));
    }
    expect(lent, contains('item.isHidden = true'));
    expect(lent, contains('item.allowsKeyEquivalentWhenHidden = true'));
    expect(lent, contains('if note.object is NSSavePanel { self?.lend() }'));
    expect(
      lent,
      contains('if note.object is NSSavePanel { self?.takeBack() }'),
    );
    expect(runner, contains('fileWindowKeys = FileWindowKeys()'));
  });

  // 검증/맥 2027-01-01, in the app: lent to the menu that stood, they went
  // with it as Flutter hung a new one behind the window coming up.
  test('the keys lent go to the menu hung in that one\'s place, till the '
      'window gives the keys up', () {
    final lent = sourceBodyOf(runner, 'final class FileWindowKeys');
    final lend = sourceBodyOf(lent, 'private func lend()');
    expect(lend, contains(r'menuChanges = NSApp.observe(\.mainMenu)'));
    expect('putInTheMenu()'.allMatches(lend), hasLength(2));
    final back = sourceBodyOf(lent, 'private func takeBack()');
    expect(back, contains('menuChanges = nil'));
    expect(back, contains('takeOut()'));
  });

  test('every item asked of AppKit is one the xib holds', () {
    const actions = {'hide': 'hide:', 'quit': 'terminate:'};
    final asked = {
      for (final type in RegExp(
        r'PlatformProvidedMenuItemType\.(\w+)',
      ).allMatches(bar))
        actions[type[1]!] ?? 'none known for ${type[1]}',
    };
    expect(asked, named);
  });
}
