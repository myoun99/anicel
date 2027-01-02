import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨**AN ACTION'S BUTTON READS ITS ICON FROM THE ONE TABLE** —
/// `editor_action_icons.dart` (`editorActionIcon` · `editorActionGlyph`).
///
/// 🗣️the-shortcut-window-shows-each-actions-icon (유저 2026-12-14, 관제
/// 12-14 01:14): the shortcut window shows each action's icon, and ⛔the
/// same icon is not chosen in two places — the button that is an action's
/// entrance (it names the action for its key: `shortcuts:`) takes its icon
/// where the window does. A button that spells one out beside the table
/// shows the same today and drifts tomorrow, each copy passing on its own,
/// so the ratchet is a source scan, and it proves it can see what it
/// forbids.
void main() {
  const ui = 'lib/src/ui';

  // A face on its argument's line, or on the line after its `Icon(` —
  // `icon: Icon(⏎ Icons.add, color: …)` — Material's or the app's own
  // drawing.
  final spelled = RegExp(
    r'(?:\b(?:icon|glyph): (?:const )?(?:Icon\(|LayeredGlyph\()?|^\s*)'
    r'((?:Drawn)?Icons\.\w+)',
  );
  final namesAnAction = RegExp(r'\bshortcuts: (?:const )?\[');

  /// The icons [source] spells on a button that names an action — the
  /// action named within the few lines either side of the face, as the
  /// button's arguments stand.
  List<String> spelledBesideAnAction(String source) {
    final lines = source.split('\n');
    return [
      for (var i = 0; i < lines.length; i += 1)
        if (spelled.firstMatch(lines[i]) case final face?)
          if ([
            for (var j = i - 6; j <= i + 4; j += 1)
              if (j >= 0 && j < lines.length && j != i) lines[j],
          ].any(namesAnAction.hasMatch))
            face[1]!,
    ];
  }

  test('the scan sees what it forbids', () {
    expect(
      spelledBesideAnAction('''
        AppIconButton(
          shortcuts: const [EditorActionIds.undo],
          icon: const Icon(Icons.undo),
        ),'''),
      ['Icons.undo'],
    );
    expect(
      spelledBesideAnAction('''
        PanelFlyoutItem(
          shortcuts: [actionId],
          icon: Icons.tune,
        ),'''),
      ['Icons.tune'],
    );
    expect(
      spelledBesideAnAction('''
        AppIconButton(
          shortcuts: const [EditorActionIds.textDeleteText],
          icon: Icon(
            Icons.delete_outline,
            color: AppColors.deleteGlyph(enabled: true),
          ),
        ),'''),
      ['Icons.delete_outline'],
    );
    for (final (face, said) in [
      ('Icon(DrawnIcons.solo)', 'DrawnIcons.solo'),
      ('LayeredGlyph(DrawnIcons.onionSkin)', 'DrawnIcons.onionSkin'),
    ]) {
      expect(
        spelledBesideAnAction('''
        AppIconButton(
          shortcuts: const [EditorActionIds.visibilitySolo],
          icon: const $face,
        ),'''),
        [said],
      );
    }
    expect(
      spelledBesideAnAction('''
        AppIconButton(
          shortcuts: const [EditorActionIds.playbackToggle],
          icon: Icon(
            playing
                ? Icons.stop
                : editorActionIcon(EditorActionIds.playbackToggle),
          ),
        ),'''),
      isEmpty,
      reason: 'a face its action\'s turns to while it runs is the button\'s',
    );
    expect(
      spelledBesideAnAction('''
        AppIconButton(
          shortcuts: const [EditorActionIds.undo],
          icon: editorActionGlyph(EditorActionIds.undo)!,
        ),'''),
      isEmpty,
    );
    expect(
      spelledBesideAnAction('''
        AppIconButton(
          tooltip: AppText.strings.close,
          icon: const Icon(Icons.close),
        ),'''),
      isEmpty,
    );
  });

  test('no button that names an action spells its icon out itself', () {
    expect(
      [
        for (final file in dartFilesUnder(ui))
          for (final face in spelledBesideAnAction(file.readAsStringSync()))
            '${file.path.replaceAll(r'\', '/')}: $face',
      ],
      isEmpty,
      reason: 'wear `editorActionGlyph(id)` / `editorActionIcon(id)`, and '
          'give the table the icon where it has none',
    );
  });
}
