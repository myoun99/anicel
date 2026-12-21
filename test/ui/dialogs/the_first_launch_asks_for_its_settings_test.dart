import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/services/input/wintab_pen_service.dart';
import 'package:anicel/src/services/persistence/app_input_settings_store.dart';
import 'package:anicel/src/services/persistence/app_support_path.dart';
import 'package:anicel/src/services/persistence/app_ui_scale_store.dart';
import 'package:anicel/src/ui/dialogs/first_run_settings_window.dart';
import 'package:anicel/src/ui/dialogs/pen_trial_canvas.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/layout/device_grid.dart';
import 'package:anicel/src/ui/session/editor_app_settings.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/ui_scale.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/temp_dir.dart';
import '../../helpers/the_pens_trial_paper.dart';

/// A scale kept in memory — a widget test's clock finishes no real write.
class _MemoryScaleStore extends AppUiScaleStore {
  _MemoryScaleStore() : super(filePath: 'unused');

  double? saved;

  @override
  Future<double?> load() async => saved;

  @override
  Future<void> save(double scale) async => saved = scale;
}

/// The input settings written down, in memory.
class _MemoryInputStore extends AppInputSettingsStore {
  _MemoryInputStore() : super(filePath: 'unused');

  AppInputSettings? saved;

  @override
  Future<AppInputSettings?> load() async => saved;

  @override
  Future<void> save(AppInputSettings settings) async => saved = settings;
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
  late _MemoryInputStore inputStore;
  late EditorSessionManager session;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('first_run_');
    scaleStore = _MemoryScaleStore();
    inputStore = _MemoryInputStore();
    session = EditorSessionManager(
      initialProject: createDefaultProject(),
      appSettings: EditorAppSettings(
        uiScaleStore: scaleStore,
        inputSettingsStore: inputStore,
      ),
    );
    AppUiScale.stop.value = 0.8;
  });

  tearDown(() {
    session.dispose();
    AppUiScale.stop.value = AppUiScale.defaultStop;
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    deleteTempQuietly(temp);
  });

  Future<void> pumpLaunch(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFirstRunSettings(
                context,
                session,
                paper: trialPaper(),
              ),
              child: const Text('launch'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('launch'));
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Size screen = const Size(1200, 900),
  }) async {
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpLaunch(tester);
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

  // 🗣️유저 2026-12-20 (the-first-run-window-tries-the-pen): the shape drawn
  // for the user and settled — 「좋아 그렇게하자」.
  group('🎯the pen is tried in it', () {
    final paper = find.byType(PenTrialCanvas);
    final goes = find.text(AppText.strings.firstRunPaperGoes);
    final standard = find.byKey(const ValueKey('settings-tablet-standard'));
    final wintab = find.byKey(const ValueKey('settings-tablet-wintab'));
    final graph = find.byKey(const ValueKey('settings-pressure-graph'));

    testWidgets('paper at the settings\' right as tall as they are, the line '
        'on it right under, and where they change beside Start', (
      tester,
    ) async {
      await open(tester);
      final first = tester.getRect(
        find.byKey(const ValueKey('settings-program-language')),
      );
      final last = tester.getRect(
        find.byKey(const ValueKey('settings-touch-slot-1')),
      );
      final sheet = tester.getRect(paper);
      expect(sheet.left, greaterThan(last.right));
      expect(sheet.top, lessThanOrEqualTo(first.top));
      expect(tester.getRect(goes).top, greaterThanOrEqualTo(sheet.bottom));
      expect(tester.getRect(goes).top - sheet.bottom, lessThan(12));
      expect(tester.getRect(goes).bottom, greaterThanOrEqualTo(last.bottom));
      final later = tester.getRect(
        find.text(AppText.strings.firstRunChangeLater),
      );
      final start = tester.getRect(_start);
      expect(later.right, lessThan(start.left));
      expect(later.center.dy, closeTo(start.center.dy, 1));
    });

    testWidgets('the paper goes under the settings where the window has no '
        'room for both, Start in reach', (tester) async {
      await open(tester, screen: const Size(700, 900));
      final last = find.byKey(const ValueKey('settings-touch-slot-1'));
      expect(
        tester.getRect(paper).top,
        greaterThan(tester.getRect(last).bottom),
      );
      expect(tester.getRect(goes).top, greaterThan(tester.getRect(paper).top));
      expect(_start.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a window too short for the settings scrolls them alone: the '
        'paper stays in sight', (tester) async {
      await open(tester, screen: const Size(1200, 420));
      final before = tester.getRect(paper);
      final row = find.byKey(const ValueKey('settings-touch-slot-1'));
      expect(row.hitTestable(), findsNothing);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
      expect(tester.getRect(paper), before);
      expect(before.bottom, lessThan(420));
    });

    // 🔬2026-12-20: between two device rows the paper's tiles meet in a line
    // through every stroke — at 1.6 a line a tile, in this very window.
    testWidgets('🚨the paper stands on whole device pixels, beside and under '
        'the settings, wherever they are scrolled to', (tester) async {
      for (final ratio in [1.0, 1.25, 1.35, 1.6, 1.68, 2.1]) {
        for (final (at, (screen, beside)) in const [
          (Size(1401, 901), true),
          (Size(1200, 420), true),
          (Size(701, 1001), false),
          (Size(700, 503), false),
        ].indexed) {
          tester.view.devicePixelRatio = ratio;
          tester.view.physicalSize = Size(
            (screen.width * ratio).floorToDouble(),
            (screen.height * ratio).floorToDouble(),
          );
          addTearDown(tester.view.reset);
          await pumpLaunch(tester);
          final grid = DeviceGrid(ratio);
          void standsOnTheGrid(String when) {
            final sheet = tester.getTopLeft(paper);
            expect(
              grid.isOnGrid(sheet.dx) && grid.isOnGrid(sheet.dy),
              isTrue,
              reason: '$sheet at $ratio, screen $at, $when',
            );
          }

          expect(
            tester.getTopLeft(paper).dx >
                tester
                    .getTopRight(
                      find.byKey(const ValueKey('settings-ui-scale')),
                    )
                    .dx,
            beside,
            reason: '⛔premise: which side of the settings',
          );
          standsOnTheGrid('as it opens');
          if (!beside) {
            final body = Scrollable.of(tester.element(paper)).position;
            for (final to in [0.37, 10.9]) {
              body.jumpTo(to.clamp(0, body.maxScrollExtent).toDouble());
              await tester.pump();
              standsOnTheGrid('scrolled to ${body.pixels}');
            }
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('the tablet service is picked on one two-part button, and its '
        'fallback is said here', (tester) async {
      addTearDown(() => WintabPenService.instance.autoDemoted.value = false);
      await open(tester);
      expect(
        find.descendant(
          of: standard,
          matching: find.text(AppText.strings.firstRunTabletStandard),
        ),
        findsOneWidget,
      );
      await tester.tap(wintab);
      await tester.pumpAndSettle();
      expect(AppInput.settings.value.tabletService, TabletService.wintab);
      expect(tester.widget<PillStrip>(
        find.ancestor(of: wintab, matching: find.byType(PillStrip)),
      ).items.map((item) => item.selected), [false, true]);

      final said = find.byKey(const ValueKey('settings-tablet-auto-demoted'));
      expect(said, findsNothing);
      WintabPenService.instance.autoDemoted.value = true;
      await tester.pump();
      expect(said, findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('⛔no tablet service where there is one way to read a pen', (
      tester,
    ) async {
      await open(tester);
      expect(wintab, findsNothing);
      expect(graph, findsOneWidget);
    }, variant: TargetPlatformVariant({
      ...TargetPlatform.values,
    }..remove(TargetPlatform.windows)));

    testWidgets('the graph bends the pressure curve as a hand moves it and '
        'keeps it as the hand lets go', (tester) async {
      await open(tester);
      final box = tester.getRect(graph);
      expect(box.size, const Size.square(72));
      final hand = await tester.startGesture(box.center);
      for (var i = 0; i < 4; i += 1) {
        await hand.moveBy(const Offset(0, -6));
        await tester.pump();
      }
      final followed = AppInput.settings.value.pressureCurve;
      expect(followed.points, hasLength(3));
      expect(followed.points[1].y, greaterThan(0.7));
      expect(inputStore.saved, isNull, reason: 'not while the hand moves it');
      await hand.up();
      await tester.pumpAndSettle();
      expect(inputStore.saved?.pressureCurve, followed);
    });
  });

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
