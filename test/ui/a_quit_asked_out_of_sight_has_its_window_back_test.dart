import 'dart:async' show unawaited;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/mac_quit_question.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

/// A quit the Mac asks for with its window hidden or in the Dock has the
/// window back where the user is asked something, and not where nothing is
/// (card a-mac-app-out-of-sight-asks-about-saving-where-nobody-sees, seen on
/// the Mac 2027-01-01: 「창을 꺼내 보면 그제야 저장을 묻는 창이 떠 있다」).
void main() {
  const exitWindow = ValueKey<String>('system-exit-dialog');
  final told = <String>[];

  setUp(() {
    told.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(MacQuitQuestion.channel, (call) async {
            told.add(call.method);
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(MacQuitQuestion.channel, null),
    );
  });

  Future<EditorSessionManager> up(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    return tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
  }

  /// A quit the Mac asks for, as the app's binding answers one
  /// (`AnicelBinding.handleRequestAppExit`): its answer — none while a hand is
  /// waited for.
  Future<AppExitResponse?> quit(WidgetTester tester) async {
    AppExitResponse? answered;
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      unawaited(
        MacQuitQuestion.answering(
          tester.binding.handleRequestAppExit,
        ).then((it) => answered = it),
      );
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    return answered;
  }

  testWidgets('with work to lose the window is back as the question comes', (
    tester,
  ) async {
    final session = await up(tester);
    session.projectFile.markDirty();

    expect(await quit(tester), isNull, reason: 'it waits for the hand');
    expect(told, [MacQuitQuestion.askedMethod]);
    expect(find.byKey(exitWindow), findsOneWidget);
  });

  testWidgets('🚨with nothing to lose it goes, and no window comes up for it', (
    tester,
  ) async {
    await up(tester);

    expect(await quit(tester), AppExitResponse.exit);
    expect(told, [MacQuitQuestion.answeredMethod]);
  });

  testWidgets('a tab closed by hand is no quit', (tester) async {
    final session = await up(tester);
    session.projectFile.markDirty();
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await tester.tap(
        find.byKey(const ValueKey<String>('project-tab-close-0')),
      );
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(find.byKey(exitWindow), findsOneWidget, reason: '⛔premise: asked');
    expect(told, isEmpty);
  });
}
