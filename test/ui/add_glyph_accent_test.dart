import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../helpers/dart_sources.dart';

/// EVERY `＋` IN THE APP WEARS THE ACCENT, AND THIS IS WHAT MAKES THAT TRUE.
///
/// 유저 확정 (2026-08-10): *"+의 강조색은 +라는 아이콘에만 있는건 좋다고
/// 생각해. ＋가있는 모든곳. 공통적으로."*
///
/// The 「모든 곳」 is the whole point, and it is the half that cannot be
/// checked by pumping a widget: a test that mounts the timeline bar proves
/// three plus signs and says nothing about the sixth one, in the media
/// browser, that a later round adds without ever reading this sentence. The
/// bar round shipped exactly that — three accented, six plain — and the gap
/// was invisible from inside any single panel's test.
///
/// So this is a CONTRACT over the source: a `＋` glyph must take its colour
/// from [AppColors.addGlyph], or argue for itself in [_allowed].
void main() {
  test('every ＋ glyph in the app takes its colour from AppColors.addGlyph', () {
    final offenders = <String>[];
    final readsOfThePlus = _readsOfThePlus();
    for (final file in dartFilesUnder('lib')) {
      final path = file.path.replaceAll(r'\', '/');
      final source = file.readAsStringSync();
      for (final match in [
        ..._plusGlyph.allMatches(source),
        ...readsOfThePlus.allMatches(source),
      ]) {
        // The colour is rarely on the same line as the glyph — it is an
        // argument two or three lines down — so the unit here is a window of
        // source, not a line.
        final window = source.substring(
          (match.start - _window).clamp(0, source.length),
          (match.end + _window).clamp(0, source.length),
        );
        if (window.contains('addGlyph') ||
            window.contains('accent: true') ||
            window.contains(_aFlyoutCommandThatAdds) ||
            window.contains(_aGlyphButtonThatAdds)) {
          continue;
        }
        if (_allowed.any(window.contains)) {
          continue;
        }
        final line = '\n'.allMatches(source.substring(0, match.start)).length + 1;
        offenders.add('$path:$line');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'A ＋ was added without the accent. Colour the GLYPH with '
          'AppColors.addGlyph(enabled: ...) — never the border, never a '
          'caret, never the label beside it. If the plus is a row in a menu '
          'rather than a button, add it to _allowed with the reason.\n'
          '${offenders.join('\n')}',
    );
  });
}

/// A FLYOUT'S OWN COMMAND THAT ADDS. A row or a header of the app's one
/// picker can carry a small command (`PanelFlyoutRowAction`), and it is the
/// flyout that colours the command's glyph — by what the command says it
/// DOES: one that adds wears [AppColors.addGlyph] there
/// (`PanelFlyoutRowAction.glyphColor`, pinned by
/// `a_flyout_header_command_and_row_warning_test`). Saying so IS taking
/// the colour from the law, at the one place the flyout reads it — so it
/// is read here as the accent it is, and is not an exception in [_allowed].
const String _aFlyoutCommandThatAdds = 'does: PanelFlyoutActionDoes.adds';

/// A QUIET BUTTON OF WORDS THAT ADDS. The app's one glyph-and-words button
/// (`GlyphTextButton`) colours its own glyph with [AppColors.addGlyph] when
/// it says it adds — and its glyph only, its words its own (pinned by
/// `a_glyph_button_that_adds_wears_the_add_test`). Saying so is taking the
/// colour from the law, as a flyout's command does.
const String _aGlyphButtonThatAdds = 'adds: true';

/// `\b` keeps `Icons.add_box_outlined` and friends out: they are their own
/// glyphs, and the law is about the bare plus.
final RegExp _plusGlyph = RegExp(r'Icons\.add\b');

/// The ＋ an action's button reads from the one 「동작 → 아이콘」 table
/// (🗣️the-shortcut-window-shows-each-actions-icon, 유저 2026-12-14) — the
/// table names it once, as `_add`, and the buttons of the actions it gives
/// it to are where the accent is painted, so those reads are pluses too.
RegExp _readsOfThePlus() {
  final table = File(
    'lib/src/ui/shortcuts/editor_action_icons.dart',
  ).readAsStringSync();
  final ids = [
    for (final entry in RegExp(
      r'EditorActionIds\.(\w+): _add,',
    ).allMatches(table))
      entry.group(1)!,
  ];
  expect(ids, isNotEmpty, reason: '⛔premise: the table gives a ＋');
  return RegExp(
    'editorAction(?:Icon|Glyph)\\(EditorActionIds\\.(?:${ids.join('|')})\\)',
  );
}

const int _window = 320;

/// Where a plus is NOT an add affordance wearing the accent.
///
/// Each entry is the same shape: a plus that is already inside something
/// that says what it does, where an accent would be shouting a second time.
const List<String> _allowed = [
  // A LEADING GLYPH IN A MENU ROW. The row's label is right there — "Same
  // as selected" — and accenting one row of a flyout picks a winner among
  // items that are peers. (↩️"New Cut" was the other, until F-455 took the
  // cut ＋'s band away.)
  "keyValue: 'add-layer-kind-same'",
  // The ⋮'s rows that make a palette and save the brush (I-212: they were
  // their panels' ＋ buttons, accented, until the ⋮ took them) — menu rows
  // whose labels say what they add, among peers, as the row above.
  "keyValue: 'palette-new'",
  "'brush-preset-save-button'",
  // The layer panel's ＋ opens the list of what it makes in a cel (F-762),
  // and its row for a layer stands beside the folder's — a menu row, named,
  // as the kind rows above are. The ＋ itself wears the accent.
  "'layers-inner-add-layer'",
  // THE EMPTY GROUP'S PLACEHOLDER. Not a button that adds anything: it is
  // what a rail button shows when its group holds no panels yet, standing
  // in for the icon of the first tab that lands there.
  'tabs.isEmpty ? Icons.add',
  // THE TABLE'S ONE ＋ (the-shortcut-window-shows-each-actions-icon). It
  // names the glyph; the buttons that read it are scanned above as pluses
  // of their own, and the shortcut window lists it among peers, as a menu
  // row does.
  'const IconData _add = Icons.add',
];
