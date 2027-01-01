import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/source_brackets.dart';
import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A BUTTON THAT TURNS SOMETHING ON AND OFF HAS A PICTURE TO BE ON BY
/// (`lib/src/ui/widgets/icon_while_on.dart`).
///
/// 🗣️유저 2027-01-01 (simple-icons-that-fill-when-on): 「우리 앱 버튼 컨셉은
/// 심플+채움」 — the edge of its picture while off, filled while on. The
/// buttons ask for it themselves, and what they get for an icon the table
/// does not know is the same icon in another colour: a new switch would look
/// right to whoever adds it and be the one that does not fill. So every one
/// written under `lib/src/ui` is read here, and the icon it names has to be
/// in the table, or on the list with why it is not.
void main() {
  test('every switch names an icon that has one — or says why not', () {
    final known = _iconsWithOne();
    expectSetMatchesLedger(
      {
        for (final file in dartFilesUnder('lib/src/ui'))
          for (final face in _facesOf(file.readAsStringSync()))
            if (!_saysOn(face, known))
              '${libPath(file).replaceFirst('lib/src/ui/', '')} · $face',
      },
      _without.keys,
      unledgered:
          'a switch fills while it is on: give its icon a picture in '
          'icon_while_on.dart (the user sees a new one first), or say here '
          'why it has none',
      paidOff: 'these are gone, or have one now — take them off the list',
    );
  });

  test('every entry says why', () {
    expectEveryEntrySaysWhy(_without);
  });

  test('the scan reads each way a switch is written', () {
    const planted = '''
final a = AppIconButton(icon: const Icon(Icons.one), isSelected: on);
final b = AppIconButton(icon: const Icon(Icons.two));
final c = RailButton(icon: Icon(Icons.three), selected: false);
final d = PanelFlyoutItem(icon: Icons.four, checked: now);
final e = PanelFlyoutItem(icon: Icons.five, selected: now);
final f = _bar._barIconButton(icon: Icon(Icons.six), isSelected: on);
final g = RailGlyphButton(glyph: RailIconGlyph(Icons.seven), isSelected: on);
// final h = AppIconButton(icon: const Icon(Icons.eight), isSelected: on);
''';
    expect(_facesOf(planted), [
      'const Icon(Icons.one)',
      'Icons.four',
      'Icon(Icons.six)',
      'RailIconGlyph(Icons.seven)',
    ]);
    const known = {'Icons.one', 'X.action'};
    expect(_saysOn('const Icon(Icons.one)', known), isTrue);
    expect(_saysOn('Icon(Icons.two)', known), isFalse);
    expect(_saysOn('editorActionGlyph(X.action)!', known), isTrue);
    expect(_saysOn('editorActionGlyph(X.other)!', known), isFalse);
    expect(_saysOn('Icon(on ? Icons.stop : Icons.two)', known), isTrue);
    expect(_saysOn('icon', known), isFalse);
  });
}

/// The switches whose icon has no picture to be on by, as 「file · the icon
/// as written」.
const _without = <String, String>{
  // The buttons themselves, and what builds one on its caller's word: the
  // caller's icon is read where the caller names it.
  'brush/brush_canvas_panel.dart · icon': 'the bar\'s own way to a button',
  'brush/brush_preset_panel.dart · icon':
      'the library\'s own way to a row; the ones with a tick have no icon',
  'brush/tools_panel.dart · held ? HeldToolGlyph(glyph) : glyph':
      'a tool: one chosen of several, not a switch',
  'brush/tools_panel.dart · lift?.call(SizedBox.expand(child: '
          'Center(child: icon))) ?? icon':
      'the rail\'s own way to a button',
  'menu/menu_item.dart · icon': 'the menus\' own way to a row',
  'widgets/rail_glyph_button.dart · glyph.shown(on: isSelected)':
      'the button itself, as it asks for the picture',
  // Where the icon is one of a few, each of them in the table.
  'menu/editor_top_strip.dart · entry.icon': 'a panel\'s: every one has one',
  'menu/editor_top_strip.dart · Icon(tab.icon)':
      'a panel\'s: every one has one',
  'timeline/lane_graph_toggle.dart · RailIconGlyph(icon)':
      'one of two named above it, and both have one',
  'timeline/timeline_legend_menus.dart · editorActionIcon(pin.\$2)':
      'a pin, which has one',
  'timeline/timeline_legend_menus.dart · editorActionIcon(show.\$2)':
      'the camera or the note, and both have one',
  // What the picture says is not that it is on.
  'canvas/canvas_target_pill.dart · '
          'editorActionGlyph(EditorActionIds.confirm)!':
      'not a switch: lit while there is something to apply',
  'timeline/timeline_legend_menus.dart · layerKindIcon(kind)':
      'a kind\'s own picture, which names the kind beside its tick',
  // The debug window: for measuring, and no part of the app's look.
  'debug/debug_window.dart · const Icon(Icons.flare_outlined)': 'for measuring',
  'debug/debug_window.dart · const Icon(Icons.flip_to_back)': 'for measuring',
  'debug/debug_window.dart · const Icon(Icons.grid_view)': 'for measuring',
  'debug/debug_window.dart · const Icon(Icons.science_outlined)':
      'for measuring',
  'debug/debug_window.dart · Icon(icon)': 'for measuring',
};

/// What each button that can be on calls it, and its icon.
final _buttons = RegExp(
  r'\b(AppIconButton|RailButton|RailGlyphButton|PanelFlyoutItem|menuItem|'
  r'_barIconButton)\(',
);

/// The icon of every switch written in [source], on one line.
List<String> _facesOf(String source) {
  final code = withoutComments(source.replaceAll('\r\n', '\n'));
  final faces = <String>[];
  for (final call in _buttons.allMatches(code)) {
    final open = call.end - 1;
    String? said(String name) => namedArgument(code, open, name);
    // A menu's `selected` is the one in force of several.
    final on = said('isSelected') ??
        said('checked') ??
        (call[1] == 'RailButton' ? said('selected') : null);
    final face = said('icon') ?? said('glyph');
    if (on != null && on != 'false' && face != null) {
      faces.add(face);
    }
  }
  return faces;
}

final _icon = RegExp(r'\b(?:Drawn)?Icons\.\w+');
final _action = RegExp(r'\beditorAction(?:Icon|Glyph)\((\w+\.\w+)\)');

/// Whether a button whose icon is written as [face] looks another way while
/// it is on: it names one of the [known], or two that take turns, or asks for
/// the picture itself.
bool _saysOn(String face, Set<String> known) {
  final named = [
    for (final icon in _icon.allMatches(face)) icon[0]!,
    for (final action in _action.allMatches(face)) action[1]!,
    if (face.contains('flipGlyph(')) 'DrawnIcons.flipAcross',
  ];
  return face.contains('iconWhileOn(') ||
      named.length > 1 ||
      named.any(known.contains);
}

/// The icons with a picture to be on by, and the actions that wear one of
/// them, as the app's own tables write them.
Set<String> _iconsWithOne() {
  String read(String path) =>
      withoutComments(File(path).readAsStringSync()).replaceAll('\r\n', '\n');
  final entry = RegExp(r'^\s*([\w.]+):', multiLine: true);
  Iterable<String> keysOf(String source, String table) {
    final body = bodyOf(source, table)!;
    return [for (final key in entry.allMatches(body)) key[1]!];
  }

  final icons = {
    ...keysOf(
      read('lib/src/ui/widgets/icon_while_on.dart'),
      'Map<IconData, IconData> _whileOn',
    ),
    for (final name in keysOf(
      read('lib/src/ui/widgets/drawn_icons.dart'),
      'Map<IconData, IconData> whileOn',
    ))
      'DrawnIcons.$name',
  };
  expect(icons, hasLength(greaterThan(40)), reason: '⛔premise: both are read');

  final actions = read('lib/src/ui/shortcuts/editor_action_icons.dart');
  final named = {
    for (final name in RegExp(
      r'const IconData (\w+) = ([\w.]+);',
    ).allMatches(actions))
      name[1]!: name[2]!,
  };
  return {
    ...icons,
    for (final said in RegExp(
      r'^\s*(\w+ActionIds\.\w+): ([\w.]+),$',
      multiLine: true,
    ).allMatches(actions))
      if (icons.contains(named[said[2]] ?? said[2])) said[1]!,
  };
}
