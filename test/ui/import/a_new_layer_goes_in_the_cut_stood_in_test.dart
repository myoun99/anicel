import 'dart:io';

import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/an_import_window.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// 🗣️I-233 (유저 2026-12-21): 「새 레이어로 한 항목은 현재 임포트 하던 당시의
/// 컷의 새 레이어로 들어가야함. 즉 컷2에 서있는상태에서 항목들 불러오고, 컷3의
/// BG를 새 컷으로 하고, 이후 항목을 새 레이어로 하면 이후 항목은 컷2에 들어가고
/// 컷3엔 BG만 생기는게 동작의 일관성임」. ↩️A row after one sent to a new cut
/// went in that cut, the one its door had left open.
void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('anicel-stood-in'));
  tearDown(() => deleteTempQuietly(temp));

  /// The window over [names], a picture each, those in [newCuts] sent to a
  /// new cut — imported.
  Future<EditorSessionManager> imported(
    WidgetTester tester,
    List<String> names, {
    required Set<String> newCuts,
  }) async {
    final paths = (await tester.runAsync(
      () async => {
        for (final (index, name) in names.indexed)
          name: await writeSolidPng(
            temp,
            '$name.png',
            rgba: (0x10 + index) << 24 | 0x2233FF,
          ),
      },
    ))!;
    final session = await openImportWindow(
      tester,
      paths.values.toList(),
      size: const Size(1900, 1200),
    );
    await tester.pump();
    for (final name in newCuts) {
      for (final key in [
        'import-cell-into-${paths[name]}',
        'import-option-into-${ImportDestination.newCut.name}',
      ]) {
        await tester.tap(find.byKey(ValueKey<String>(key)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
    }
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await tester.pump(const Duration(milliseconds: 400));
    return session;
  }

  /// Each cut in its order, by which of [names] it has a row of.
  List<List<String>> made(EditorSessionManager session, List<String> names) => [
    for (final cut
        in session.repository.requireProject().tracks.expand(
          (track) => track.cuts,
        ))
      [
        for (final name in names)
          if (cut.layers.any((row) => row.name == name)) name,
      ],
  ];

  testWidgets('🎯the row after one sent to a new cut goes in the cut stood in '
      'as Import was pressed — in one undo step', (tester) async {
    const names = ['BG', 'effect'];
    final session = await imported(tester, names, newCuts: {'BG'});
    expect(made(session, names), [
      ['effect'],
      ['BG'],
    ]);
    session.historyManager.undo();
    expect(made(session, names), [<String>[]]);
  });

  testWidgets('and the next new cut stands after the last one made, not '
      'between the two', (tester) async {
    const names = ['BG', 'effect', 'pose'];
    final session = await imported(tester, names, newCuts: {'BG', 'pose'});
    expect(made(session, names), [
      ['effect'],
      ['BG'],
      ['pose'],
    ]);
  });
}
