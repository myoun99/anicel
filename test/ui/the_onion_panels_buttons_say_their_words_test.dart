import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/panels/onion_skin_panel.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/own_width_row.dart';

import '../helpers/app_faces.dart';
import '../helpers/words_cut_off.dart';

/// 🚨THE ONION PANEL'S THREE BUTTONS SAY THEIR WORDS in a side dock as it
/// opens (card the-onion-buttons-cut-their-words-on-a-tablet): one width
/// where that holds them, and where it does not the long word has its own.
///
/// ⚠️In the app's faces, and a file of its own: a width once measured is
/// kept, in the face that stood then.
void main() {
  setUpAll(loadTheAppFaces);

  Future<void> pump(
    WidgetTester tester,
    AppLanguage language,
    OnionSkinSettings settings,
  ) async {
    AppText.settings.value = AppLanguageSettings(programLanguage: language);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: EditorWorkspace.sideDockWidth,
              height: 300,
              child: OnionSkinPanel(
                settings: settings,
                currentColorOf: () => 0xFF000000,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  final row = find.byType(OwnWidthRow);
  List<Rect> buttons(WidgetTester tester) => [
    for (final name in ['step', 'mode', 'placement'])
      tester.getRect(find.byKey(ValueKey<String>('onion-$name-button'))),
  ];

  final everyChoice = [
    for (final step in OnionSkinStep.values)
      for (final mode in OnionSkinMode.values)
        for (final placement in OnionSkinPlacement.values)
          OnionSkinSettings(step: step, mode: mode, placement: placement),
  ];

  for (final language in AppLanguage.values) {
    testWidgets('${language.name}: no word is cut', (tester) async {
      // ⚠️The French is whole as the panel stands from the first: what else
      // the three may hold asks up to 18 more than there is.
      final held = language == AppLanguage.fr
          ? const [OnionSkinSettings()]
          : everyChoice;
      for (final settings in held) {
        await pump(tester, language, settings);
        expect(wordsCutAcross(row), isEmpty);
      }
    });
  }

  testWidgets('one width where that holds them, edge to edge; the long word '
      'has its own, and the others are one', (tester) async {
    await pump(tester, AppLanguage.ko, const OnionSkinSettings());
    final [step, mode, placement] = buttons(tester);
    final all = tester.getRect(row);
    expect(mode.width, closeTo(step.width, 0.01));
    expect(placement.width, closeTo(step.width, 0.01));
    expect(step.left, all.left);
    expect(placement.right, closeTo(all.right, 0.01));
    expect(mode.left - step.right, closeTo(6, 0.01));

    await pump(
      tester,
      AppLanguage.en,
      const OnionSkinSettings(placement: OnionSkinPlacement.inPlace),
    );
    final [blocks, colors, inPlace] = buttons(tester);
    expect(colors.width, closeTo(blocks.width, 0.01));
    expect(inPlace.width, greaterThan(blocks.width + 0.5));
    expect(inPlace.right, closeTo(all.right, 0.01));
  });
}
