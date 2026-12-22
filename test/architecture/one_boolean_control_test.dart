import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨★★★THE APP HAS ONE BOOLEAN — the ring, dotted when on
/// (`lib/src/ui/widgets/boolean_dot.dart`).
///
/// 유저 (guide-sym ⑥⑧, 2026-08-31): 「이 on off 버튼, 공용화시켜서
/// 다른곳에도 쓸수있게. 앞으로 이런 불리언값 바꾸는 버튼은 이걸 공통적으로
/// 사용」 — and then 「좀 더 적용범위 넓혀서 진짜 불리언값 모든곳에 적용 …
/// 동일한 on off 버튼 전수조사해서 적용」.
///
/// ⛔SO THIS SCANS SOURCE. 「앞으로」 is the part no behaviour test can
/// hold: a new row that reaches for Material's `Switch` passes every test it
/// brings along. When this landed (2026-09-23) the settings rows, the
/// compact export/import switches, the hand-written `SwitchListTile`s, the
/// tablet-service radio pair, the timesheet's box chips, the flyout's toggle
/// check, the fx lane's check box and the guide row's hand-drawn ring all
/// became this one control.
void main() {
  test('no Material or Cupertino boolean control anywhere in lib', () {
    final hits = [
      for (final file in dartFilesUnder('lib'))
        ..._hits(libPath(file), file.readAsStringSync(), _materialBoolean),
    ];
    expect(
      hits,
      isEmpty,
      reason:
          'a boolean here is the app\'s ring: `SettingsSwitchRow` for a '
          'labelled row, `BooleanDotButton` for a control of its own, '
          '`BooleanDot` where the surrounding row keeps the press. '
          '(Material\'s `Switch` also wraps itself in an `Opacity`, which '
          'keeps its whole panel from ever baking.)\n${hits.join('\n')}',
    );
  });

  test('the ring is drawn in one file', () {
    expectSetMatchesLedger(
      [
        for (final file in dartFilesUnder('lib'))
          if (_hits(libPath(file), file.readAsStringSync(), _ringGlyph)
              .isNotEmpty)
            libPath(file),
      ],
      const ['lib/src/ui/widgets/boolean_dot.dart'],
      unledgered:
          'a file that draws the ring itself is a second boolean — the '
          'guide row had one, and its colours had already drifted from the '
          'rule 유저 gave',
      paidOff:
          'the one boolean no longer draws the ring here — name the file it '
          'moved to',
    );
  });

  test('a check mark is a verb, never a state', () {
    expectSetMatchesLedger(
      [
        for (final file in dartFilesUnder('lib'))
          if (_hits(libPath(file), file.readAsStringSync(), _checkGlyph)
              .isNotEmpty)
            libPath(file),
      ],
      _checkMarkVerbs.keys,
      unledgered:
          'a check that says 「on」 is the mark 「선택 표시는 색상만」 names — '
          'use the ring. A button whose job is to APPLY may wear one; add a '
          'line to _checkMarkVerbs saying which',
      paidOff: 'these no longer wear a check — take them off _checkMarkVerbs',
    );
    expectEveryEntrySaysWhy(_checkMarkVerbs);
  });

  test('a ring beside a label is the settings row', () {
    expectSetMatchesLedger(
      [
        for (final file in dartFilesUnder('lib'))
          if (!_ringsMade.contains(libPath(file)) &&
              _hits(libPath(file), file.readAsStringSync(), _ringButton)
                  .isNotEmpty)
            libPath(file),
      ],
      _ringsOfTheirOwn.keys,
      unledgered:
          'a labelled boolean is ONE row — the ring on the right presses '
          'and the label is words: `SettingsSwitchRow`. A ring is a button '
          'of its own only where the row around it already means something '
          'else; add a line to _ringsOfTheirOwn saying what',
      paidOff:
          'these no longer build a ring button of their own — take them off '
          '_ringsOfTheirOwn',
    );
    expectEveryEntrySaysWhy(_ringsOfTheirOwn);
  });

  test('the scan sees a planted control, and not the app\'s own names or a '
      'comment', () {
    // ⛔A WALL THAT FINDS NOTHING PROVES NOTHING until it has found
    // something: the three walls above are green on an empty scan too.
    const planted = '''
Widget a() => Switch(value: true, onChanged: null);
Widget b() => RadioGroup<int>(groupValue: 1, onChanged: (_) {}, child: c);
// ↩️It was a SwitchListTile( once.
Widget d() => SettingsSwitchRow(label: 'x', value: true, onChanged: null);
Widget e() => Icon(on ? Icons.check_box : Icons.check_box_outline_blank);
Widget f() => Icon(Icons.indeterminate_check_box_outlined);
Widget g() => BooleanDotButton(keyValue: 'k', value: on, onChanged: null);
Widget h() => BooleanMixDotButton(keyValue: 'k', value: mix, onChanged: null);
''';
    List<String> lines(RegExp pattern) => [
      for (final hit in _hits('planted.dart', planted, pattern))
        hit.split('  ').first,
    ];
    expect(lines(_materialBoolean), ['planted.dart:1', 'planted.dart:2']);
    expect(lines(_checkGlyph), ['planted.dart:5']);
    expect(lines(_ringButton), ['planted.dart:7', 'planted.dart:8']);
  });
}

/// The app's ring glyphs — the pair [BooleanDot] draws.
final _ringGlyph = RegExp(r'Icons\.radio_button_(un)?checked\b');

/// A check that could stand for 「on」. `indeterminate_check_box` is not
/// one: it is the SUBTRACT selection mode's picture.
final _checkGlyph = RegExp(
  r'Icons\.(check|check_box\w*|check_circle\w*|done\w*|task_alt|'
  r'toggle_on|toggle_off)\b',
);

final _materialBoolean = RegExp(
  r'\b(Switch|SwitchListTile|CupertinoSwitch|Checkbox|CheckboxListTile|'
  'CupertinoCheckbox|Radio|RadioListTile|RadioGroup|CupertinoRadio|'
  'FilterChip|ChoiceChip|CheckboxMenuButton|RadioMenuButton|'
  r'CheckedPopupMenuItem)(\.adaptive)?(<[^>()]*>)?\(',
);

/// The ring as a button of its own — the boolean's, and the one a switch
/// over several things wears (`BooleanMixDotButton`, F-289-Q13).
final _ringButton = RegExp(r'\bBoolean(Mix)?DotButton\(');

/// Where the ring is made a button: its own file, and the settings row —
/// whose ring is the row's one control, its label words (유저 2026-10-23,
/// board `F-439-Q1`: 「링만 컨트롤, 라벨은 글자」).
const _ringsMade = {
  'lib/src/ui/widgets/boolean_dot.dart',
  'lib/src/ui/widgets/settings_rows.dart',
};

/// 🚨THE RINGS THAT ARE BUTTONS OF THEIR OWN, and why the row around each
/// cannot be the control.
///
/// 유저 2026-09-24 (board `one-boolean-row-shape-Q1`): 「설정 줄 하나로」 —
/// the brush settings panel's switches and the export and import windows'
/// switches were a ring beside a label that pressed only at the ring, and
/// they became the settings row: the whole row presses, the ring on the
/// right, 「라벨을 눌러도 켜지고 꺼진다」. Measured that day: one file keeps
/// a ring of its own. ↩️10-23 (F-439-Q1): the settings row presses at its
/// ring alone and its label is words — what sets these rows apart is a row
/// that MEANS something when pressed.
const _ringsOfTheirOwn = <String, String>{
  'lib/src/ui/brush/guide_panels.dart':
      'a guide row: a press on the row SELECTS that guide, so the ring '
      'beside its name (acting on / off) cannot be the whole row',
  'lib/src/ui/export/export_cels_board.dart':
      'a row of the export window\'s Cels list: a press on its name STANDS '
      'the list on it (what the preview shows), so the ring that says '
      'whether the row is written leads the row as the rail\'s first cell',
  'lib/src/ui/export/export_cels_sheet_strips.dart':
      'a file of a row of the export window\'s Cels list (F-688): a press on '
      'its block SHOWS that drawing in the preview, so the ring that says '
      'whether the file is written stands over the block, a strip of its '
      'own',
  'lib/src/ui/import/import_file_table.dart':
      'a row of the import window (F-595 ②): a press on its name SELECTS '
      'the row, so the ring that says whether it comes in leads the row in '
      'the rail\'s section slot, as the export window\'s Cels list wears its '
      'own',
  'lib/src/ui/import/suffix_memory_row.dart':
      'a row of the import window\'s label LIST, whose every row leads with '
      'its mark — a stage\'s colour, this one\'s ring in the same column: the '
      'drawing 유저 chose 2026-12-22 '
      '(a-correction-is-known-by-more-than-one-suffix-Q1). The ring alone '
      'presses, as the settings row\'s does',
  'lib/src/ui/timeline/colour_edit_rows.dart':
      'a colour edit row: a press on its name RUNS the row and closes the '
      'list, so the ring right of its bar that previews it (I-164) cannot '
      'be the whole row',
};

/// 🚨THE LEDGER. Measured 2026-09-23: one file wears a check, and it is a
/// verb.
///
/// ↩️2026-10-08: the transform box's pill, the canvas adjusted on the
/// canvas (I-79) and the camera frame adjusted on the canvas (I-80) each
/// wore one; the pill's pair is written once now (`targetPillVerbs`), so
/// one file wears it again.
const _checkMarkVerbs = <String, String>{
  'lib/src/ui/shortcuts/editor_action_icons.dart':
      '확정\'s face — the APPLY button of the pill a canvas verb wears (a '
      'move/transform session, a canvas or the camera frame adjusted on '
      'the canvas: it lands what the pill stands under) and the rail\'s '
      'confirm, both ✓ (the-shortcut-window-shows-each-actions-icon-Q1 a, '
      '유저 2026-12-14). ↩️The pill drew it itself',
  'lib/src/ui/widgets/number_pad.dart':
      'the APPLY key of the number pad a value\'s pencil opens (I-134): it '
      'hands the typed number on and closes the pad, as Enter does',
};

/// Every line of [source] (named [path]) where [pattern] matches CODE — a
/// `//` comment is cut off first, so a history note may name what it
/// replaced.
List<String> _hits(String path, String source, RegExp pattern) => [
  for (final (index, line) in source.split('\n').indexed)
    if (pattern.hasMatch(codeOf(line))) '$path:${index + 1}  ${line.trim()}',
];
