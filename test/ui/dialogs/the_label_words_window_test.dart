import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/label_words.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/services/label_words_file.dart';
import 'package:anicel/src/ui/dialogs/label_words_window.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart';
import 'package:anicel/src/ui/timeline/layer_plate_words.dart'
    show RenderLabelPlate;

import '../../helpers/app_faces.dart';

/// 🗣️each-labels-short-form-and-suffix-are-set-from-its-list (유저
/// 2026-12-20): 「색라벨리스트팝오버에서 설정버튼 만들고, 거기서 라벨마다
/// 축약어,접미사 설정가능」, drawn as -Q1 ⓐ — a language picked at the top.
void main() {
  Future<EditorSessionManager> openWindow(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LayerMarkPlate).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('layer-mark-settings')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('label-words-window')),
      findsOneWidget,
    );
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(find.byKey(ValueKey<String>(field)), text);
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pumpAndSettle();
  }

  List<String> written(WidgetTester tester) => [
    for (final plate in tester.renderObjectList<RenderLabelPlate>(
      find.byType(LayerMarkPlate),
    ))
      ...plate.words.map((word) => word.text),
  ];

  testWidgets('the gear of the label list opens it; what is typed there is '
      'saved into the work as one undo step, and every chip writes it', (
    tester,
  ) async {
    final session = await openWindow(tester);
    await type(tester, 'label-words-short-form-stage-layout', 'LYT');
    // Several, a comma between two — a Japanese keyboard's too.
    await type(
      tester,
      'label-words-suffix-correction-direction',
      ' EN, dir、en ,',
    );
    expect(session.projectSettings.labelWords, LabelWords.none,
        reason: 'nothing is the work\'s before it is saved');
    await press(tester, 'label-words-save');

    final words = session.projectSettings.labelWords;
    expect(words.shortFormOf(LayerProcess.layout, AppText.language), 'LYT');
    expect(words.letters.allOf(LayerRevise.direction), ['en', 'dir']);
    expect(written(tester), contains('LYT'));

    session.undo();
    await tester.pumpAndSettle();
    expect(session.projectSettings.labelWords, LabelWords.none);
    expect(written(tester), isNot(contains('LYT')));
  });

  testWidgets('a row stands on one line: its name, its fields and its reset, '
      'and a warning under a field moves none of them', (tester) async {
    await openWindow(tester);
    double middle(Finder of) => tester.getCenter(of).dy;
    final field = find.byKey(
      const ValueKey<String>('label-words-suffix-correction-direction'),
    );
    final reset = find.byKey(
      const ValueKey<String>('label-words-reset-correction-direction'),
    );
    expect(middle(reset), closeTo(middle(field), 1));
    // From the field, not the screen: the window stands in its middle, and a
    // line more moves the whole of it.
    Offset fromTheField() =>
        tester.getTopLeft(reset) - tester.getTopLeft(field);
    final stood = fromTheField();
    await type(tester, 'label-words-suffix-correction-direction', 's');
    await tester.pumpAndSettle();
    expect(
      tester.getSize(field).height,
      greaterThan(40),
      reason: '⛔premise: the warning stands under it',
    );
    expect(fromTheField(), stood);
  });

  testWidgets('a language picked at the top has short forms of its own, the '
      'others left as they were', (tester) async {
    final session = await openWindow(tester);
    final first = AppText.language;
    final other = AppLanguage.values.firstWhere((l) => l != first);
    await type(tester, 'label-words-short-form-stage-layout', 'A');
    await press(tester, 'label-words-language');
    await press(tester, 'label-words-language-${other.name}');
    expect(
      tester
          .widget<TextField>(
            find.byKey(
              const ValueKey<String>('label-words-short-form-stage-layout'),
            ),
          )
          .controller!
          .text,
      isEmpty,
      reason: 'the other language has none of its own yet',
    );
    await type(tester, 'label-words-short-form-stage-layout', 'B');
    await press(tester, 'label-words-save');

    final words = session.projectSettings.labelWords;
    expect(words.shortFormOf(LayerProcess.layout, first), 'A');
    expect(words.shortFormOf(LayerProcess.layout, other), 'B');
  });

  testWidgets('a suffix another correction files under is warned of and '
      'cannot be saved; a row\'s reset and 「모두 초기화」 put the app\'s '
      'back', (tester) async {
    final session = await openWindow(tester);
    // 작감's — the trade's letters of another correction than 연출, the
    // second of them as the first, and beside one of 연출's own.
    final taken = LabelWords.none.letters.allOf(LayerRevise.animationDirector);
    expect(taken, hasLength(greaterThan(1)), reason: '⛔premise');
    for (final each in taken) {
      await type(
        tester,
        'label-words-suffix-correction-direction',
        'e, $each',
      );
      expect(
        find.text(AppText.strings.labelWordsSuffixTaken),
        findsWidgets,
        reason: each,
      );
    }
    await press(tester, 'label-words-save');
    expect(
      find.byKey(const ValueKey<String>('label-words-window')),
      findsOneWidget,
      reason: 'the window stays: nothing to save yet',
    );

    await press(tester, 'label-words-reset-correction-direction');
    expect(find.text(AppText.strings.labelWordsSuffixTaken), findsNothing);
    await type(tester, 'label-words-suffix-correction-direction', 'e, 2');
    expect(
      find.text(AppText.strings.labelWordsSuffixLettersOnly),
      findsOneWidget,
      reason: 'one of several that no name can be read by',
    );
    await type(tester, 'label-words-short-form-stage-layout', 'LYT');
    await press(tester, 'label-words-reset-all');
    await press(tester, 'label-words-save');
    expect(session.projectSettings.labelWords, LabelWords.none);
  });

  testWidgets('a file of them brought in goes into the work on screen as one '
      'undo step', (tester) async {
    final session = await openWindow(tester);
    await press(tester, 'label-words-cancel');
    final words = LabelWords.none
        .withShortForm(AppLanguage.ko, LayerProcess.key, '원')
        .withSuffixes(LayerRevise.direction, const ['en', 'dir']);
    final said = await bringPresetFile(
      [labelWordsShelf(session.projectSettings)],
      'words.anipreset',
      utf8.encode(labelWordsSettingsFile(words)),
    );
    expect(said, AppText.strings.labelWordsBrought);
    expect(session.projectSettings.labelWords, words);
    session.undo();
    await tester.pumpAndSettle();
    expect(session.projectSettings.labelWords, LabelWords.none);
  });

  // As the app's scales lay them out: a desktop's window, and phones 411 and
  // 375 wide held upright, at 80 %.
  for (final (screen, sideBySide) in const [
    (Size(1600, 1000), true),
    (Size(514, 1154), false),
    (Size(469, 834), false),
  ]) {
    testWidgets('a field shows a list of three suffixes whole in a window '
        '${screen.width} wide, the corrections ${sideBySide ? 'beside' : 'under'} '
        'the processes', (tester) async {
      await tester.runAsync(loadTheAppFaces);
      await tester.binding.setSurfaceSize(screen);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showLabelWordsWindow(
                  context,
                  settings: session.projectSettings,
                  workName: 'p',
                  shelves: () => [],
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      Finder field(String key) => find.byKey(ValueKey<String>(key));
      const suffixes = 'label-words-suffix-correction-animation-director';
      const layout = 'label-words-short-form-stage-layout';

      await tester.ensureVisible(field(suffixes));
      await type(tester, suffixes, 's, sk, zz');
      final written = tester
          .state<EditableTextState>(
            find.descendant(
              of: field(suffixes),
              matching: find.byType(EditableText),
            ),
          )
          .renderEditable;
      expect(written.maxScrollExtent, 0, reason: 'nothing of it is cut');
      expect(
        tester.getRect(field(suffixes)).left > tester.getRect(field(layout)).right,
        sideBySide,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
