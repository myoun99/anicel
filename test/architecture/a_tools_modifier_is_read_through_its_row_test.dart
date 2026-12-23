import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A TOOL READS ITS MODIFIER THROUGH THE MODIFIER'S ROW
/// (`ToolModifierHeld`), never by asking Shift, Alt or Ctrl itself.
///
/// 🗣️F-714-Q4 a (유저 2026-12-16 「뜻마다 한 줄」): the constraint, the
/// selection's add and subtract, the far corner, the centre and the text
/// box's grab are rows of the shortcut window, and moving one moves it for
/// every tool that reads it. A tool that still asked its key would keep
/// the old key under a rebound row — and with the row on its default key a
/// behaviour test cannot tell it apart, so this SCANS SOURCE: every file of
/// lib that asks `ModifierKeys` whether a modifier is held says here why
/// what it reads is no tool's modifier.
void main() {
  test('nothing in lib asks a modifier held but the files that read no '
      'tool\'s modifier', () {
    expectSetMatchesLedger(
      [
        for (final file in dartFilesUnder('lib'))
          if (file.readAsLinesSync().any(_asksAModifier)) libPath(file),
      ],
      _readsNoToolsModifier.keys,
      unledgered:
          'a tool\'s modifier is read through its row — '
          '`ToolModifier.x.isHeld` (F-714-Q4 a). A key that is no tool\'s '
          'modifier goes in the ledger, with what it is',
      paidOff: 'these no longer ask a modifier — take them off the ledger',
    );
  });

  test('every file of the ledger says why', () {
    expectEveryEntrySaysWhy(_readsNoToolsModifier);
  });

  // The law card's modifier table (2026-11-01 — 유저 「표로 묶은게
  // 중요했어」), in code: which tool reads which meaning. A meaning read in
  // the place of another keeps every test on the default keys green where
  // the two share one (the constraint and the add on Shift; the subtract,
  // the far corner and the centre on Alt) — so the reads are counted.
  test('each tool reads the meanings of the table, as many times as it '
      'says', () {
    expectSetMatchesLedger(
      [
        for (final file in dartFilesUnder('lib'))
          for (final MapEntry(key: meaning, value: count) in _readsIn(
            file.readAsLinesSync(),
          ).entries)
            (libPath(file), meaning, count),
      ],
      [
        for (final MapEntry(key: (file, meaning), value: (count, _))
            in _theTable.entries)
          (file, meaning, count),
      ],
      unledgered:
          'a tool reads a meaning the table does not say it does — put it '
          'in the table with what the tool is, and on the law card',
      paidOff: 'the table says a tool reads what it no longer does',
    );
  });

  test('every row of the table says which tool', () {
    expectEveryEntrySaysWhy({
      for (final MapEntry(:key, value: (_, why)) in _theTable.entries)
        key: why,
    });
  });

  test('the scan sees a planted ask, and not a comment', () {
    const planted = [
      'final held = ModifierKeys.isShiftPressed ||',
      '  fromCenter: options.fromCenter != ModifierKeys.isAltPressed,',
      'if (ModifierKeys.isControlOrCommandPressed) {',
      '/// Asked of [ModifierKeys.isShiftPressed] once.',
      '// ↩️It was ModifierKeys.isAltPressed.',
      'final held = ToolModifier.constrain.isHeld;',
    ];
    expect(planted.where(_asksAModifier), planted.take(3));
    expect(
      _readsIn([
        ...planted,
        'if (ToolModifier.addToSelection.isHeld && '
            'ToolModifier.constrain.isHeld) {',
      ]),
      {'constrain': 2, 'addToSelection': 1},
    );
  });
}

/// How many times [lines] read each meaning — comments skipped.
Map<String, int> _readsIn(List<String> lines) {
  final reads = <String, int>{};
  for (final line in lines) {
    if (line.trimLeft().startsWith('//')) {
      continue;
    }
    for (final read in _read.allMatches(line)) {
      reads.update(read[1]!, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  return reads;
}

final _read = RegExp(r'\bToolModifier\.(\w+)\.isHeld\b');

/// Which tool reads which meaning, and how many times (F-714-Q4 a).
const _theTable = <(String, String), (int, String)>{
  ('lib/src/ui/canvas/brush_edit/brush_edit_press.dart', 'constrain'): (
    1,
    'a stroke\'s lock, one way · 45° (and the line a press starts on)',
  ),
  ('lib/src/ui/canvas/canvas_touch_contacts.dart', 'constrain'): (
    1,
    'the line Shift holds past a stroke and the canvas line\'s ratio',
  ),
  ('lib/src/ui/brush/canvas_panel/canvas_panel_tap.dart', 'constrain'): (
    1,
    'the stamp\'s trail kept one way',
  ),
  ('lib/src/ui/canvas/canvas_selection_layer.dart', 'constrain'): (
    2,
    'a selection moved one way, a shape\'s ratio, an anchor and a warp '
        'point — and the line a marquee\'s press starts on',
  ),
  ('lib/src/ui/canvas/canvas_selection_layer.dart', 'addToSelection'): (
    3,
    'an outline\'s add at its press, a drag\'s and a polygon\'s',
  ),
  ('lib/src/ui/canvas/canvas_selection_layer.dart', 'subtractFromSelection'):
      (2, 'an outline\'s subtract at its press and as the hand comes up'),
  ('lib/src/ui/canvas/canvas_selection_layer.dart', 'farCorner'): (
    1,
    'a transform handle\'s scale about the far corner',
  ),
  ('lib/src/ui/canvas/canvas_selection_layer.dart', 'fromCentre'): (
    1,
    'a shape drawn out from its middle',
  ),
  ('lib/src/ui/canvas/guide_overlay.dart', 'constrain'): (
    1,
    'a guide\'s point moved one way',
  ),
  ('lib/src/ui/canvas/row_transform_box.dart', 'constrain'): (
    1,
    'the row box\'s inside, cross or tangent moved one way',
  ),
  ('lib/src/ui/canvas/text/cel_text_press.dart', 'constrain'): (
    1,
    'the text box carried one way',
  ),
  ('lib/src/ui/canvas/text/cel_text_press.dart', 'grabTextBox'): (
    1,
    'the text box taken while typing',
  ),
};

bool _asksAModifier(String line) =>
    !line.trimLeft().startsWith('//') && _ask.hasMatch(line);

final _ask = RegExp(r'\bModifierKeys\.is\w+Pressed\b');

/// The files of lib that ask a modifier held, each with why what it reads
/// is no tool's modifier (-Q4's why: 「슬라이더 미세 · 캐럿 범위 · 휠 축 같은
/// Shift 는 도구 수정자가 아니라 안 올린다. 타임라인 그래프의 수정자는 그래프
/// 줄에 따로」).
const _readsNoToolsModifier = <String, String>{
  'lib/src/services/input/modifier_keys.dart':
      'the one place a modifier is asked — the record put back where '
      'Windows still holds the key',
  'lib/src/ui/shortcuts/tool_modifier_held.dart':
      'the tool modifiers\' own reader: whether a row\'s key is held',
  'lib/src/ui/shortcuts/shortcut_activator_codec.dart':
      'whether a held key\'s own modifier is still held — the holds\' and '
      'the shortcuts\' law, no tool\'s',
  'lib/src/ui/shortcuts/lone_modifiers.dart':
      'the modifiers pressed alone a key of modifiers alone is '
      '(F-603-Q1)',
  'lib/src/ui/shortcuts/shortcut_settings_dialog.dart':
      'the modifiers held as a key is recorded, written onto the key',
  'lib/src/ui/canvas/text/cel_text_field.dart':
      'the caret\'s own keys: Ctrl\'s word jump left to the field, Shift\'s '
      'range of letters',
  'lib/src/ui/input/shift_press.dart':
      'Shift\'s range from where you stand on a rail or a sheet (I-182)',
  'lib/src/ui/input/wheel_law.dart':
      'Alt turning the wheel over a sheet into its zoom (I-155)',
  'lib/src/ui/timeline/timeline_lane_graph.dart':
      'the timeline graph\'s own keys — a row of their own if ever '
      '(F-714-Q4\'s why)',
  'lib/src/ui/widgets/field_slider.dart':
      'a slider\'s fine step under Shift',
  'lib/src/ui/widgets/typed_numbers.dart':
      'a digit under Ctrl or Alt is a shortcut\'s, and not typed into the '
      'window\'s number (I-238)',
};
