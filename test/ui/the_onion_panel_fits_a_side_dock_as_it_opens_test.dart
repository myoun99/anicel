import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/panels/onion_skin_panel.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../helpers/app_faces.dart';

/// The floor the onion panel names (`OnionSkinPanel.minContentWidthIn`, the-
/// onion-skin-count-is-there-but-not-found) is for a rail too narrow to hold
/// its bars: in one as it opens the panel has nothing to scroll, whatever
/// language its counts are named in. In the app's own faces, so in a file of
/// its own — the widths are measured once.
void main() {
  setUpAll(loadTheAppFaces);
  tearDown(() => AppText.settings.value = const AppLanguageSettings());

  for (final language in AppLanguage.values) {
    testWidgets('a side dock as it opens holds the panel in $language', (
      tester,
    ) async {
      AppText.settings.value = AppLanguageSettings(
        programLanguage: language,
        notationLanguage: language,
      );
      late double floor;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) {
              floor = OnionSkinPanel.minContentWidthIn(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(floor, lessThanOrEqualTo(EditorWorkspace.sideDockWidth));
    });
  }
}
