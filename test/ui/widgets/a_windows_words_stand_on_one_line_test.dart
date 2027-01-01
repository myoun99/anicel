import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart'
    show ExportIntoFolder;
import 'package:anicel/src/ui/export/export_job.dart';
import 'package:anicel/src/ui/export/export_queue_column.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/text_finders.dart';

/// 🗣️korean-tab-names-without-a-space-stand-a-hair-higher (검증/서피스
/// 2026-12-22): a name of Hangul alone is measured in 나눔고딕, and one with
/// a space, a 「·」 or a Latin letter in BIZ UDPGothic too, whose lines are
/// not as tall below the letters. A row that lays its words at its foot
/// stood the two kinds a pixel or two apart.
///
/// ⚠️In the app's faces or not at all ([loadTheAppFaces]): the test font has
/// one line for every letter.
void main() {
  setUpAll(loadTheAppFaces);

  /// Where the letters of [label] are painted to stand, down the window.
  double lineOf(WidgetTester tester, String label) {
    final words = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(label), matching: find.anyRichText()),
    );
    // Flutter paints a line's letters on a whole px of its layout.
    return words.localToGlobal(Offset.zero).dy +
        words
            .getDryBaseline(words.constraints, TextBaseline.alphabetic)!
            .roundToDouble();
  }

  Future<void> pump(WidgetTester tester, AppLanguage language, Widget body, {
    List<String> tabs = const [],
  }) async {
    AppText.settings.value = AppLanguageSettings(programLanguage: language);
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Center(
          child: AppWindow(
            title: 'w',
            width: 640,
            tabs: [
              for (final label in tabs)
                AppWindowTab(label: label, onSelected: () {}),
            ],
            body: body,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a queued export is as tall with nothing to say as with a '
      'letter only the last face has', (tester) async {
    final queue = ExportQueueModel();
    addTearDown(queue.dispose);
    final ids = [
      for (var i = 0; i < 2; i += 1)
        queue
            .enqueue(
              spec: const ImageExportSpec(),
              destination: const ExportIntoFolder('/out'),
              ofFilm: (typedName: null, trim: untrimmedExport),
            )
            .id,
    ];
    queue.update(ids.last, (job) => job.copyWith(message: '们'));
    await pump(
      tester,
      AppLanguage.ja,
      SizedBox(
        height: 300,
        child: ExportQueueColumn(queue: queue, enabled: true),
      ),
    );
    expect(find.text('们'), findsOneWidget, reason: '⛔premise');
    final [empty, told] = [
      for (final id in ids)
        tester.getSize(find.byKey(ValueKey<String>('export-queue-job-$id'))),
    ];
    expect(told.height, empty.height);
  });

  /// A word each language's own face draws whole.
  String ownWord(AppLanguage language) => switch (language) {
    AppLanguage.zhHans => '序列',
    AppLanguage.zhHant => '序列',
    _ => 'AE 作画',
  };

  for (final language in AppLanguage.values) {
    testWidgets('$language: a line the face in front draws alone is as tall '
        'as it was', (tester) async {
      await pump(tester, language, const SizedBox(height: 40));
      final theme = Theme.of(tester.element(find.byType(AppWindow)));
      for (final style in [
        theme.textTheme.labelMedium!,
        theme.textTheme.labelSmall!,
        theme.textTheme.bodySmall!.copyWith(fontSize: 9.5),
      ]) {
        ({double height, double baseline}) laid(StrutStyle? strut) {
          final painter = TextPainter(
            text: TextSpan(text: ownWord(language), style: style),
            strutStyle: strut,
            textDirection: TextDirection.ltr,
          )..layout();
          addTearDown(painter.dispose);
          return (
            height: painter.height,
            baseline: painter.computeLineMetrics().single.baseline,
          );
        }

        final (:height, :baseline) = laid(AppTypography.oneLineOf(style));
        expect(height, moreOrLessEquals(laid(null).height));
        expect(baseline, moreOrLessEquals(laid(null).baseline));
      }
    });

    testWidgets('$language: a window\'s tabs stand their names on one line', (
      tester,
    ) async {
      // Hangul alone, and with a space, a dot and Latin letters: what the
      // export window's row holds.
      const names = ['셀', '심플 셀', '이미지·셀', 'AE 스크립트', '시퀀스', 'AE', '作画'];
      await pump(tester, language, const SizedBox(height: 40), tabs: names);
      final lines = {for (final name in names) name: lineOf(tester, name)};
      expect(lines.values.toSet(), hasLength(1), reason: '$lines');
    });

    testWidgets('$language: fields side by side stand their caps on one line', (
      tester,
    ) async {
      const caps = ['이름', '접두사 (앞)', 'px', '幅'];
      await pump(
        tester,
        language,
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final cap in caps)
              Expanded(
                child: AppWindowField(
                  label: cap,
                  child: const SizedBox(height: 28),
                ),
              ),
          ],
        ),
      );
      final lines = {for (final cap in caps) cap: lineOf(tester, cap)};
      expect(lines.values.toSet(), hasLength(1), reason: '$lines');
    });
  }
}
