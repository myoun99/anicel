// A pen set down on the canvas of a window behind another one brings it to
// the front, and coming to the front the app asks whether the project's file
// is still there (HomePage.didChangeAppLifecycleState). The project may lie
// on a drive that answers when it can — a cloud's folder, a share —, and the
// stroke begun by that very press waits for no such answer.
import 'dart:async';
import 'dart:io';

import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('🚨 the window back in front asks after its project\'s file with '
      'nothing standing for the answer, and says it once it comes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    const path = 'Z:/a-drive-that-answers-late/project.anicel';
    session.projectFile.bindToSavedFile(
      path,
      mediaInFile: {},
      fontsInFile: {},
      cleanAsOf: 0,
    );
    final drive = _LateDrive(path, IOOverrides.current);
    addTearDown(() => IOOverrides.global = drive.others);
    IOOverrides.global = drive;

    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(drive.stoodFor, isEmpty);
    expect(drive.asked, hasLength(1), reason: 'LIVENESS — it is asked after');
    const notice = ValueKey<String>('project-file-vanished-notice');
    expect(find.byKey(notice), findsNothing);

    drive.asked.single.complete(false);
    await tester.pumpAndSettle();
    expect(find.byKey(notice), findsOneWidget);
  });
}

/// A drive that says whether the file at [path] is there when the test says
/// so. Every other file is as before.
final class _LateDrive extends IOOverrides {
  _LateDrive(this.path, this.others);

  final String path;
  final IOOverrides? others;

  final List<Completer<bool>> asked = [];

  /// What of it an isolate stood for.
  final List<Symbol> stoodFor = [];

  @override
  File createFile(String path) => path == this.path
      ? _FileOnIt(this)
      : others?.createFile(path) ?? super.createFile(path);
}

class _FileOnIt extends Fake implements File {
  _FileOnIt(this._drive);

  final _LateDrive _drive;

  @override
  Future<bool> exists() {
    final answer = Completer<bool>();
    _drive.asked.add(answer);
    return answer.future;
  }

  @override
  bool existsSync() {
    _drive.stoodFor.add(#existsSync);
    return true;
  }
}
