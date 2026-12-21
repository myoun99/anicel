import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/glyph_text_button.dart';

/// 유저 2026-08-10: 「+의 강조색은 +라는 아이콘에만 있는건 좋다고 생각해.
/// ＋가있는 모든곳. 공통적으로.」 — a quiet button of words that says it adds
/// wears the add's colour on its glyph, dimmed with the button; one that
/// does not wears the button's own.
void main() {
  Future<Color?> glyphOf(
    WidgetTester tester, {
    required bool adds,
    required bool enabled,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: GlyphTextButton(
            keyValue: 'add',
            glyph: Icons.add,
            label: 'Add',
            adds: adds,
            onPressed: enabled ? () {} : null,
          ),
        ),
      ),
    );
    return tester.widget<Icon>(find.byIcon(Icons.add)).color;
  }

  testWidgets('a button that adds wears the add on its glyph, dimmed with '
      'it; one that does not, its own', (tester) async {
    expect(
      await glyphOf(tester, adds: true, enabled: true),
      AppColors.addGlyph(enabled: true),
    );
    expect(
      await glyphOf(tester, adds: true, enabled: false),
      AppColors.addGlyph(enabled: false),
    );
    expect(await glyphOf(tester, adds: false, enabled: true), isNull);
  });
}
