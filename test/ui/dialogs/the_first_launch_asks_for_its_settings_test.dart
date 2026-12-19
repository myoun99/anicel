import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/services/persistence/app_support_path.dart';
import 'package:anicel/src/services/persistence/app_ui_scale_store.dart';
import 'package:anicel/src/ui/dialogs/first_run_settings_window.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/editor_app_settings.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/ui_scale.dart';

import '../../helpers/temp_dir.dart';

/// A scale kept in memory — a widget test's clock finishes no real write.
class _MemoryScaleStore extends AppUiScaleStore {
  _MemoryScaleStore() : super(filePath: 'unused');

  double? saved;

  @override
  Future<double?> load() async => saved;

  @override
  Future<void> save(double scale) async => saved = scale;
}

final _window = find.byKey(const ValueKey<String>('first-run-settings'));
final _start = find.byKey(const ValueKey<String>('first-run-settings-start'));

/// 🗣️유저 2026-10-29 (I-144): 「초기실행시 게임처럼 ui배율 강조색 커서
/// 골라서 정할수있게」 — one window (Q3: 「한 창에서 한번에 보여주고
/// (나중에 바꿀수있다고 알림)」), the languages in it too, on the machine's
/// first launch only (Q4: 「진짜 기계에서 처음 실행됬을때만」).
void main() {
  late Directory temp;
  late _MemoryScaleStore scaleStore;
  late EditorSessionManager session;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('first_run_');
    scaleStore = _MemoryScaleStore();
    session = EditorSessionManager(
      initialProject: createDefaultProject(),
      appSettings: EditorAppSettings(uiScaleStore: scaleStore),
    );
    AppUiScale.value.value = 0.8;
  });

  tearDown(() {
    session.dispose();
    AppUiScale.value.value = AppUiScale.defaultScale;
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    deleteTempQuietly(temp);
  });

  Future<void> open(
    WidgetTester tester, {
    Size screen = const Size(1200, 900),
  }) async {
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFirstRunSettings(context, session),
              child: const Text('launch'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('launch'));
    await tester.pumpAndSettle();
  }

  testWidgets('🎯one window: the languages, the scale, the palette, the '
      'accent, the cursor and the one-finger drag — Preferences\' own rows — '
      'and where they change later', (tester) async {
    await open(tester);
    expect(_window, findsOneWidget);
    for (final row in [
      'settings-program-language',
      'settings-notation-language',
      'settings-ui-scale',
      'settings-color-mode',
      'settings-drawing-cursor',
      'settings-cursor-hand',
      'settings-touch-slot-1',
    ]) {
      expect(
        find.descendant(of: _window, matching: find.byKey(ValueKey(row))),
        findsOneWidget,
        reason: row,
      );
    }
    expect(
      find.descendant(
        of: _window,
        matching: find.text(AppText.strings.prefsAccent),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _window,
        matching: find.text(AppText.strings.firstRunChangeLater),
      ),
      findsOneWidget,
    );
    // The languages above the rest, so the rest is read in the one picked.
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey('settings-program-language')))
          .dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('settings-ui-scale'))).dy,
      ),
    );
    // 🗣️I-146: the palette right above the accent, as in Preferences.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('settings-color-mode'))).dy,
      lessThan(
        tester
            .getTopLeft(
              find.descendant(
                of: _window,
                matching: find.text(AppText.strings.prefsAccent),
              ),
            )
            .dy,
      ),
    );
  });

  // 🗣️유저 2026-12-19: 「터치묘화는 폰인데 펜있는지 뭐 그런거 알기힘드니까
  // 처음 앱 켰을때 뜨는 첫 설정창에 항목 넣자」.
  testWidgets('🎯a finger that draws is picked here, on every device, down to '
      'a small phone on its side — its Start in reach all the while', (
    tester,
  ) async {
    AppInput.settings.value = const AppInputSettings();
    const phone = Size(667, 375);
    await open(tester, screen: phone);
    void startIsInReach() {
      expect(_start.hitTestable(), findsOneWidget);
      expect(
        (Offset.zero & phone).expandToInclude(tester.getRect(_start)),
        Offset.zero & phone,
      );
    }

    startIsInReach();
    final row = find.byKey(const ValueKey('settings-touch-slot-1'));
    await tester.scrollUntilVisible(
      row,
      60,
      scrollable: find
          .descendant(of: _window, matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    startIsInReach();
    // Its heading stands right over it: the row alone does not say whose
    // drag it is.
    final heading = find.descendant(
      of: _window,
      matching: find.text(AppText.strings.inputCanvasTouchHeading),
    );
    expect(tester.getRect(heading).bottom, lessThan(tester.getRect(row).top));
    expect(
      find.descendant(
        of: row,
        matching: find.text(AppText.strings.dragActionFlip),
      ),
      findsOneWidget,
      reason: 'it opens on the default, which did not change',
    );

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-touch-slot-1-draw')));
    await tester.pumpAndSettle();
    expect(
      AppInput.settings.value.touchDragOneFinger,
      CanvasTouchDragAction.draw,
    );
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(_window, findsNothing);
  }, variant: TargetPlatformVariant.all());

  testWidgets('🎯the scale it closes on is kept — the device\'s default a '
      'person saw and went on with', (tester) async {
    expect(scaleStore.saved, isNull);
    await open(tester);
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(_window, findsNothing);
    expect(scaleStore.saved, 0.8);
  });

  group('🎯the machine\'s first launch is an empty settings room', () {
    test('no room, or a room with nothing in it, is a first launch', () {
      expect(settingsRoomIsEmpty(containerRoot: temp.path), isTrue);
      Directory('${temp.path}/$settingsRoom').createSync(recursive: true);
      expect(settingsRoomIsEmpty(containerRoot: temp.path), isTrue);
    });

    test('⛔a room with anything in it is not — an update never is', () {
      Directory('${temp.path}/$settingsRoom').createSync(recursive: true);
      File('${temp.path}/$settingsRoom/window.json').writeAsStringSync('{}');
      expect(settingsRoomIsEmpty(containerRoot: temp.path), isFalse);
    });
  });
}
