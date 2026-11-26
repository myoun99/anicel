import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart'
    show MovieParts;
import 'package:anicel/src/ui/import/movie_rate_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';

import '../../helpers/text_finders.dart';

/// the-movie-rate-window-buttons-overflow-their-words (검증 11-26 11:3x,
/// 윈도 · 일본어): the movie rate window's four answers broke onto two and
/// three lines — 「24 fps のまま」 lost its last 「ま」 to a second line.
/// The footer splits its width EVENLY ([AppWindow]), so a window handed a
/// width is as wide as its widest action's words times its actions — on
/// one line each — and as wide as it was handed where they fit already.
void main() {
  tearDown(() => AppText.settings.value = const AppLanguageSettings());

  /// Each action's words in the window on screen, by the lines they take.
  Map<String, int> linesOf(WidgetTester tester, Iterable<String> keys) => {
    for (final key in keys)
      key: () {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.anyRichText(),
          ),
        );
        final line = paragraph.getMinIntrinsicHeight(double.infinity);
        return (paragraph.size.height / line).round();
      }(),
  };

  /// The window [open] shows, from a button pressed on a [screen].
  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext context) open, {
    Size screen = const Size(1600, 1000),
  }) async {
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, WidgetBuilder window) => open(
    tester,
    (context) =>
        unawaited(showDialog<void>(context: context, builder: window)),
  );

  const movieKeys = [
    'import-movie-rate-cancel',
    'import-movie-rate-keep',
    'import-movie-rate-fit',
    'import-movie-rate-take',
  ];

  for (final language in AppLanguage.values) {
    testWidgets('🎯the movie rate window says each answer on one line — '
        '${language.name}', (tester) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      await open(
        tester,
        (context) => unawaited(
          showMovieRateDialog(
            context,
            project: (
              rate: ProjectFrameRate.fps24,
              speed: (numerator: 1, denominator: 1),
            ),
            movie: const ProjectFrameRate.ntsc(24),
            fit: (can: true, brings: MovieParts.pictureAndSound),
          ),
        ),
        // The suite's font draws every letter an em wide, about twice the
        // app's: a screen as wide again holds what a desktop one does.
        screen: const Size(3200, 1000),
      );
      expect(linesOf(tester, movieKeys), {for (final k in movieKeys) k: 1});
    });
  }

  AppWindowAction action(String key, String label) => AppWindowAction(
    label: label,
    actionKey: ValueKey<String>(key),
    onPressed: () {},
  );

  /// The window's own width: what the dialog draws, not the screen the
  /// dialog route covers.
  double widthOf(WidgetTester tester, String window) => tester
      .getSize(
        find
            .descendant(
              of: find.byKey(ValueKey<String>(window)),
              matching: find.byType(Material),
            )
            .first,
      )
      .width;

  testWidgets('a window whose actions say their words in the width it was '
      'handed keeps that width', (tester) async {
    await show(
      tester,
      (_) => AppConfirmDialog(
        windowKey: const ValueKey<String>('short'),
        title: 'T',
        message: 'M',
        actions: [action('a', 'No'), action('b', 'Yes')],
      ),
    );
    expect(widthOf(tester, 'short'), 380);
    expect(linesOf(tester, ['a', 'b']), {'a': 1, 'b': 1});
  });

  testWidgets('what the window says in its sentence, its title or the note '
      'above its actions asks no width of it — they wrap where the actions '
      'stand', (tester) async {
    final sentence = 'Words ' * 60;
    await show(
      tester,
      (_) => AppWindow(
        windowKey: const ValueKey<String>('said'),
        title: sentence,
        width: 380,
        body: Text(sentence),
        footerNote: Text(sentence),
        actions: [action('a', 'No'), action('b', 'Yes')],
      ),
    );
    expect(widthOf(tester, 'said'), 380);
  });

  testWidgets('a window too narrow for its widest words widens to them, '
      'every action as wide as the widest', (tester) async {
    final long = 'W' * 24;
    await show(
      tester,
      (_) => AppConfirmDialog(
        windowKey: const ValueKey<String>('long'),
        title: 'T',
        message: 'M',
        actions: [action('a', 'No'), action('b', long), action('c', 'Yes')],
      ),
    );
    expect(widthOf(tester, 'long'), greaterThan(480));
    expect(linesOf(tester, ['a', 'b', 'c']), {'a': 1, 'b': 1, 'c': 1});
    final widths = {
      for (final key in ['a', 'b', 'c'])
        tester.getSize(find.byKey(ValueKey<String>(key))).width,
    };
    expect(widths, hasLength(1), reason: 'the footer still splits evenly');
  });

  testWidgets('a screen too narrow for the words gives all the room it has, '
      'and the words wrap there', (tester) async {
    final long = 'W' * 80;
    await show(
      tester,
      (_) => AppConfirmDialog(
        windowKey: const ValueKey<String>('cramped'),
        title: 'T',
        message: 'M',
        actions: [action('a', long), action('b', long)],
      ),
    );
    await tester.binding.setSurfaceSize(const Size(900, 700));
    await tester.pumpAndSettle();
    expect(widthOf(tester, 'cramped'), lessThanOrEqualTo(900 - 80));
    expect(tester.takeException(), isNull, reason: 'nothing overflows');
  });
}
