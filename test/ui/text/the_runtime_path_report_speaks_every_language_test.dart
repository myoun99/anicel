import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/services/diagnostics/memory_black_box.dart';
import 'package:anicel/src/services/runtime_path_report.dart';
import 'package:anicel/src/ui/dialogs/system_status_section.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

/// 검증/맥 2026-12-29: Preferences ▸ System of a Japanese app read its rows
/// and its memory line in English.
///
/// ⚠️THE ROWS' STATES ARE READ OUT OF THE SOURCE: a run takes one of each
/// row's, so the report itself shows a test no other machine's words.
void main() {
  const untabled = ' ';
  final translated = [
    for (final language in AppLanguage.values)
      if (language != AppLanguage.en) language,
  ];

  test('every row, and every state it can be in, has its words', () {
    final source = File(
      'lib/src/services/runtime_path_report.dart',
    ).readAsStringSync();
    final rows = <String, Map<String, bool>>{
      for (final row in RegExp(
        r"  key: '(\w+)',.*?activeKey: (.*?),\s+activeWords:(.*?)"
        'isPrimary:',
        dotAll: true,
      ).allMatches(source))
        row[1]!: {
          for (final state in RegExp(r"'(\w+)'").allMatches(row[2]!))
            state[1]!: row[3]!.contains('{host}'),
        },
    };
    final entries = collectRuntimePathReport();
    expect(rows.keys, entries.map((entry) => entry.key), reason: '⛔premise');
    expect(
      rows.values.map((states) => states.length),
      [1, 2, 2, 2, 3],
      reason: '⛔premise: the states the source names',
    );
    for (final entry in entries) {
      expect(rows[entry.key], contains(entry.activeKey));
    }
    for (final language in translated) {
      final strings = AppStrings.of(language);
      for (final MapEntry(key: row, value: states) in rows.entries) {
        final said = '$row in ${language.name}';
        expect(
          strings.runtimePathName(row, untabled),
          isNot(untabled),
          reason: said,
        );
        expect(
          strings.runtimePathDetail(row, untabled),
          isNot(untabled),
          reason: said,
        );
        for (final state in states.keys) {
          expect(
            strings.runtimePathActive(row, state, untabled),
            isNot(untabled),
            reason: '$state of $said',
          );
        }
      }
      for (final (row, state) in [
        ('audioImport', 'native'),
        ('videoExport', 'os'),
      ]) {
        expect(
          strings.runtimePathActive(row, state, untabled),
          contains('{host}'),
          reason: 'the system\'s own name, $row in ${language.name}',
        );
      }
    }
  });

  testWidgets('the section says them, and its memory line, in the '
      'program\'s language', (tester) async {
    final before = AppText.settings.value;
    addTearDown(() => AppText.settings.value = before);
    MemoryBlackBox.lastUnfinished = 'save';
    addTearDown(() => MemoryBlackBox.lastUnfinished = null);
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.ja,
      notationLanguage: AppLanguage.ja,
    );
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SystemStatusSection(
              openSessions: [session],
              appSettings: session.appSettings,
            ),
          ),
        ),
      ),
    );
    final strings = AppStrings.of(AppLanguage.ja);
    for (final entry in collectRuntimePathReport()) {
      expect(find.text(entry.subsystem), findsNothing);
      expect(find.text(entry.detail), findsNothing, reason: entry.key);
      expect(
        find.text(strings.runtimePathName(entry.key, untabled)),
        findsOneWidget,
      );
      expect(
        find.text(
          entry.activeIn(
            strings.runtimePathActive(entry.key, entry.activeKey, untabled),
          ),
        ),
        findsOneWidget,
        reason: entry.key,
      );
    }
    expect(find.textContaining('{host}'), findsNothing);
    expect(
      find.textContaining(strings.memoryProcessTotal),
      findsOneWidget,
    );
    expect(find.text(strings.systemLastRunStopped('save')), findsOneWidget);
    expect(find.textContaining('Last run'), findsNothing);
  });
}
