// THE ACCENT PALETTE: A PRESET TAP APPLIES THAT ACCENT AT ONCE, AND THE
// PALETTE MARKS IT.
//
// No test named this section (audit 2026-09-03). This pin drives it as a
// user does — one tap on a preset — and reads the palette back. Since
// F-480 it is a row of the display tab (유저 2026-10-26: 「강조색상 탭 …
// 화면탭에 넣도록」).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/dialogs/accent_settings_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/models/app_accents.dart';
import 'package:anicel/src/ui/theme/app_theme.dart'
    show AppColors, buildAppTheme;
import 'package:anicel/src/ui/widgets/face_ink_well.dart';

void main() {
  testWidgets('a preset tap applies the accent and the palette marks it', (
    tester,
  ) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final before = AppColors.accentSettings.value;
    addTearDown(() => session.setAccentSettings(before));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AccentSettingsRow(session: session)),
      ),
    );
    Finder presetOf(Color color) => find.byKey(
      ValueKey<String>(
        'settings-accent1-preset-${color.toARGB32().toRadixString(16)}',
      ),
    );
    // The swatch's face is its well's (a-live-dock-frame-costs-a-whole-
    // draw-Q12): its edge, and its colour inside.
    BorderSide edgeOf(Color color) =>
        tester.widget<FaceInkWell>(presetOf(color)).edge!.side;

    const preset = Color(0xFF5B9BD5);
    expect(edgeOf(preset), isNot(edgeOf(before.accent)), reason: '⛔전제');
    await tester.tap(presetOf(preset));
    await tester.pumpAndSettle();
    expect(AppColors.accentSettings.value.accent, preset);
    expect(
      edgeOf(preset),
      isNot(edgeOf(before.accent)),
      reason: 'the one picked wears the mark, the one before lets it go',
    );
    final marked = edgeOf(preset);
    await tester.tap(presetOf(before.accent));
    await tester.pumpAndSettle();
    expect(edgeOf(before.accent), marked);
  });

  /// 🗣️I-198 (유저 2026-12-07): 「앱 강조색, 흰색, 검정색도 추가」 — and
  /// what is written on the accent reads on every swatch, in either
  /// palette. ↩️The ink went by the palette alone: black on a black accent.
  testWidgets('white and black are swatches, and the accent\'s ink reads on '
      'every swatch in either palette', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final before = AppColors.accentSettings.value;
    addTearDown(() => session.setAccentSettings(before));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AccentSettingsRow(session: session)),
      ),
    );
    final swatches = tester
        .widgetList<FaceInkWell>(find.byType(FaceInkWell))
        .toList();
    final fills = [for (final swatch in swatches) swatch.fill!];
    expect(fills, containsAll(const [Color(0xFFFFFFFF), Color(0xFF000000)]));

    double contrast(Color a, Color b) {
      final (light, dark) = a.computeLuminance() > b.computeLuminance()
          ? (a, b)
          : (b, a);
      return (light.computeLuminance() + 0.05) /
          (dark.computeLuminance() + 0.05);
    }

    for (final mode in AppColorMode.values) {
      session.setAccentSettings(
        AppColors.accentSettings.value.copyWith(mode: mode),
      );
      for (final swatch in swatches) {
        await tester.tap(find.byKey(swatch.key!));
        await tester.pumpAndSettle();
        final scheme = buildAppTheme().colorScheme;
        expect(
          contrast(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(3),
          reason: '${swatch.fill} in $mode',
        );
      }
    }
  });
}
