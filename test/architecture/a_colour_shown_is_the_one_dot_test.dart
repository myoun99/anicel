import 'package:flutter_test/flutter_test.dart';

import '../../tool/source_brackets.dart';
import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A COLOUR SHOWN IS A `SwatchDot` (`lib/src/ui/widgets/swatch_dot.dart`):
/// a circle of the colour and nothing round it.
///
/// 🗣️F-23 (유저 2026-08-24): 「색 보여주는건 싹 다 일반 동그라미로」, and
/// 2026-12-26: 「컬러 아이콘이 전체적으로 테두리있는거 발견했거든? … 다른
/// 모든 공통적인부분에서? 그래서 그거도 테두리없이 심플하게」. Eight places
/// drew that circle each for itself, five of them with a line round it in
/// three colours of line, and one was still a rounded square. A behaviour
/// test of the eight cannot hold 「모든」: the ninth draws its own ring. So
/// every circle the app shapes is on the list, with what it is that is no
/// colour shown.
void main() {
  test('every circle under lib/ but the one dot is on the list — and every '
      'entry still is', () {
    expectSetMatchesLedger(
      [
        for (final file in dartFilesUnder('lib'))
          ..._circles(libPath(file), file.readAsStringSync()),
      ],
      _noColourShown.keys,
      unledgered:
          'a colour shown is a `SwatchDot`. A circle that shows none goes '
          'on the list, with what it is',
      paidOff: 'these are gone — take them off the list',
    );
  });

  test('every entry says what it is', () {
    expectEveryEntrySaysWhy(_noColourShown);
  });

  test('the scan sees each way a circle is shaped, and none in a comment', () {
    const planted = '''
final a = BoxDecoration(shape: BoxShape.circle, color: colour);
final b = ShapeDecoration(color: colour, shape: const CircleBorder());
final c = Material(type: MaterialType.circle, color: colour);
// final d = BoxDecoration(shape: BoxShape.circle, color: colour);
''';
    expect(_circles('planted.dart', planted), [
      'planted.dart #1',
      'planted.dart #2',
      'planted.dart #3',
    ]);
  });
}

/// The circles that show no colour, by `path #k` — the k-th in its file.
const _noColourShown = <String, String>{
  'lib/src/ui/color/color_palettes.dart #1':
      'a place with no colour in it — the ring of what a press fills',
  'lib/src/ui/color/color_palettes.dart #2':
      'where a colour in hand would land: the drop target\'s accent',
  'lib/src/ui/color/color_palettes.dart #3':
      'the colour in hand, lifted off the panel by its shadow',
  'lib/src/ui/dialogs/audio_settings_section.dart #1':
      'the lamp that says a voice clips',
  'lib/src/ui/dialogs/canvas_size_dialog.dart #1':
      'an anchor of the nine a canvas grows from',
  'lib/src/ui/dialogs/instruction_set_editor_dialog.dart #1':
      'no tint at all: the ring round the glyph that takes it off',
  'lib/src/ui/dialogs/instruction_set_editor_dialog.dart #2':
      'the mark of the tint picked, over its dot',
  'lib/src/ui/dialogs/memory_settings_section.dart #1':
      'a legend\'s mark: which bar a row of figures speaks of',
  'lib/src/ui/panels/tool_size_preset_panel.dart #1':
      'a size: the tip as wide as it draws, in the text\'s ink',
  'lib/src/ui/shortcuts/shortcut_settings_dialog.dart #1':
      'a legend\'s mark: the place whose keys the board tints so',
  'lib/src/ui/theme/app_theme.dart #1':
      'the shape of an icon button (`AppShapes.iconButton`)',
  'lib/src/ui/widgets/drag_chip.dart #1':
      'the badge that says a thing in hand may not land here',
};

/// Where the one dot is drawn.
const _theDot = 'lib/src/ui/widgets/swatch_dot.dart';

/// Each circle [source] shapes, by `path #k`, the k-th in the file.
List<String> _circles(String path, String source) {
  if (path == _theDot) {
    return const [];
  }
  final found = RegExp(
    r'\b(?:BoxShape\.circle\b|MaterialType\.circle\b|CircleBorder\()',
  ).allMatches(withoutComments(source));
  return [for (var k = 1; k <= found.length; k += 1) '$path #$k'];
}
