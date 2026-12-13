import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/native/app_gpu_engine.dart'
    show debugAppGpuVideoMemory;
import 'package:gpu_engine/gpu_engine.dart' show GpuVideoMemory;
import 'package:anicel/src/ui/diagnostics/memory_census.dart';
import 'package:anicel/src/ui/dialogs/memory_settings_section.dart';
import 'package:anicel/src/ui/dialogs/preferences_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/cache_budgets.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/services/persistence/app_memory_settings.dart';
import 'package:anicel/src/models/app_language.dart';

import '../../helpers/census_where_textures_are_ram.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

/// Preferences ▸ Memory (유저 2026-08-28): 「이 앱이 쓰는 메모리의 총합.
/// 그리고 추가적으로 거기서 어떤항목이 얼만큼 차지하는지도 보여주고」.
///
/// The user's own question decided the shape: 「os합이랑 우리가 쓰는 합이랑
/// 다르다면 os합 보여주고 우리가쓰는 합 보여주고 그 합 안에서 항목 나눠서
/// 보여줌」. They differ by construction, so the panel shows both.
void main() {
  EditorSessionManager newSession() =>
      EditorSessionManager(initialProject: createDefaultProject());

  /// A GPU of its own, as the OS says it on Windows.
  const discrete = (
    integrated: false,
    used: 860 << 20,
    budget: 12800 << 20,
    inSystem: 93 << 20,
    total: 16376 << 20,
  );

  /// A GPU that shares the RAM, as the OS says it on Windows.
  const integrated = (
    integrated: true,
    used: 3000 << 20,
    budget: 16000 << 20,
    inSystem: 0,
    total: 128 << 20,
  );

  /// Where the OS says nothing of the GPU's memory (Android, Linux).
  const unsaid = (
    integrated: false,
    used: null,
    budget: null,
    inSystem: null,
    total: null,
  );

  /// The section on its own, in a dialog's width.
  Future<void> showTheSection(WidgetTester tester) async {
    final session = newSession();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 688,
              child: MemorySettingsSection(
                session: session,
                openSessions: [session],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The cells of the column [column] names — `memory-ram`, `memory-vram`.
  Finder cellsOf(String column) => find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> && key.value.startsWith('$column-cell-');
  });

  /// The figure a row writes beside [label] — the last words on its line —
  /// in the column [column] names.
  String figureIn(WidgetTester tester, String column, String label) => tester
      .widgetList<Text>(
        find.descendant(
          of: find
              .ancestor(
                of: find.descendant(
                  of: cellsOf(column),
                  matching: find.text(label),
                ),
                matching: find.byType(Row),
              )
              .first,
          matching: find.anyText(),
        ),
      )
      .last
      .data!;

  void readsTheGpuAs(GpuVideoMemory gpu) {
    debugAppGpuVideoMemory = gpu;
    addTearDown(() => debugAppGpuVideoMemory = null);
  }

  test('the census reports the process, not just our caches', () {
    final session = newSession();
    addTearDown(session.dispose);
    final census = collectMemoryCensus([session]);

    // 🚨THE WHOLE POINT OF TWO TOTALS. A fresh session holds almost
    // nothing, but the PROCESS holds the Dart heap, Skia's arenas and the
    // engine's own allocations. If these were ever equal, the panel would
    // be lying about one of them.
    expect(
      census.footprintBytes,
      greaterThan(census.trackedBytes),
      reason:
          'the process is always larger than what we can enumerate — '
          'that gap is the engine and the framework, not a leak',
    );
    expect(
      census.untrackedBytes,
      census.footprintBytes - census.trackedBytes,
      reason: 'the gap is named rather than left as arithmetic',
    );
  });

  test('the process number is answered on THIS platform', () {
    final session = newSession();
    addTearDown(session.dispose);
    // ⛔THE BUG THIS REPLACED, TWICE. First the System row asked the engine
    // for `processFootprintBytes` when ABI v29 answered only on Apple, so
    // Windows and Linux printed "not measured here". The census then used
    // `ProcessInfo.currentRss`, which answers everywhere but counts pages
    // SHARED with other processes, so it never matched the task manager
    // the user was looking at. The engine answers on every platform now
    // and RSS is only the no-engine fallback — either way this is a real
    // number, which is what the row exists to show.
    expect(collectMemoryCensus([session]).footprintBytes, greaterThan(0));
  });

  test('🚨F-226-Q1: where the GPU keeps its own memory, its pictures are not '
      'RAM and the census leaves them out — 「GPU에 들어가는 메모리는 계산에서 '
      '싹 빼고 RAM만 집계」 — and lists them as the VRAM\'s (유저 2026-11-16, '
      'vram-in-use-shown-in-the-memory-tab-Q3: 「칸마다 내역」)', () {
    final session = newSession();
    addTearDown(session.dispose);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    readsTheGpuAs(discrete);

    final census = collectMemoryCensus([session]);

    expect(census.items.map((i) => i.id).toSet(), {
      'drawings',
      'sheetInk',
      'undo',
      'brushTips',
      'moviePictures',
      'movieDecoders',
      'engineScratch',
      'gpuInSystem',
    });
    expect(census.gpuMemoryIsRam, isFalse);
    expect(census.videoItems.map((i) => i.id).toSet(), {
      'framePictures',
      'tileImages',
      'imageCache',
      'panelRasters',
      'viewerPages',
      'storyboardThumbnails',
      'sheetImages',
      'textImages',
      'strokePreviews',
      'timelineTiles',
    });
    final bytes = census.videoItems.map((i) => i.bytes).toList();
    final largestFirst = [...bytes]..sort((a, b) => b.compareTo(a));
    expect(bytes, orderedEquals(largestFirst));
    expect(
      census.videoUntrackedBytes,
      (860 << 20) - census.videoTrackedBytes,
      reason: 'what the OS says this app uses there, less what rows name',
    );
  });

  test('🚨what the GPU holds in the RAM is RAM where its own memory is '
      'apart: the non-local use is a row of its own, its local use and '
      'budget the VRAM line, in no row (관제 2026-11-07, '
      'census-counts-integrated-gpu-textures-as-ram)', () {
    final session = newSession();
    addTearDown(session.dispose);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    readsTheGpuAs(discrete);

    final census = collectMemoryCensus([session]);

    expect(
      census.items.singleWhere((item) => item.id == 'gpuInSystem').bytes,
      93 << 20,
    );
    expect(census.videoMemory, (
      used: 860 << 20,
      budget: 12800 << 20,
      total: 16376 << 20,
    ));
  });

  test('🗣️census-counts-integrated-gpu-textures-as-ram-Q1 (유저 '
      '2026-11-07): a Windows GPU that shares the RAM keeps its pictures '
      'there — the census counts them, as it does on Apple', () {
    final session = newSession();
    addTearDown(session.dispose);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    readsTheGpuAs(integrated);

    final census = collectMemoryCensus([session]);

    expect(census.gpuMemoryIsRam, isTrue);
    expect(census.videoItems, isEmpty, reason: 'its pictures are the RAM\'s');
    expect(
      census.items.map((i) => i.id),
      isNot(contains('gpuInSystem')),
      reason:
          'a GPU that shares the RAM has no memory of its own for a part '
          'of it to lie in the RAM — its pictures are the rows',
    );
    expect(
      census.items.map((i) => i.id).toSet(),
      collectMemoryCensusWhereTexturesAreRam([
        session,
      ]).items.map((i) => i.id).toSet(),
    );
  });

  test('which GPU it is decides on Windows alone: Apple counts the '
      "pictures whatever it is, and Android and Linux, whose GPU's memory "
      'is billed apart from their number, count them for none', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final counted = <TargetPlatform, List<bool>>{};
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      counted[platform] = [
        for (final gpu in [discrete, integrated, unsaid, null])
          texturesAreInTheRamFigure(gpu),
      ];
    }

    expect(counted, {
      TargetPlatform.android: [false, false, false, false],
      TargetPlatform.fuchsia: [false, false, false, false],
      TargetPlatform.iOS: [true, true, true, true],
      TargetPlatform.linux: [false, false, false, false],
      TargetPlatform.macOS: [true, true, true, true],
      TargetPlatform.windows: [false, true, false, false],
    });
  });

  test('every item carries a label, and the ids are the census ids', () {
    final session = newSession();
    addTearDown(session.dispose);
    // Where the GPU shares the RAM every picture row is counted, and
    // where it has its own memory what of it lies in the RAM — the whole
    // list between them.
    final ids = collectMemoryCensusWhereTexturesAreRam([
      session,
    ]).items.map((i) => i.id).toSet();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    readsTheGpuAs(discrete);
    ids.addAll(collectMemoryCensus([session]).items.map((i) => i.id));
    // A new cache added to the census with no label would render its raw
    // id — `panelRasters` in front of an animator. This is the list the
    // section switches on; the two must not drift.
    expect(ids, {
      'drawings',
      'sheetInk',
      'undo',
      'framePictures',
      'brushTips',
      'panelRasters',
      'viewerPages',
      'imageCache',
      'storyboardThumbnails',
      'sheetImages',
      'textImages',
      'strokePreviews',
      'timelineTiles',
      'moviePictures',
      'movieDecoders',
      'tileImages',
      'engineScratch',
      'gpuInSystem',
    });
  });

  test('items come back largest first', () {
    final session = newSession();
    addTearDown(session.dispose);
    final bytes = collectMemoryCensus([session]).items.map((i) => i.bytes);
    expect(
      bytes.toList(),
      orderedEquals(bytes.toList()..sort((a, b) => b.compareTo(a))),
      reason:
          'the panel is read top-down; the biggest holding is the one '
          'somebody opened this to find',
    );
  });

  testWidgets('the section reserves its layout before a sample lands', (
    tester,
  ) async {
    // ⛔NO UI THAT POPS INTO EXISTENCE. The bar and the totals are mounted
    // from the first frame; only the numbers change when the timer fires.
    final session = newSession();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MemorySettingsSection(
            session: session,
            openSessions: [session],
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('memory-settings-section')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('memory-live-bar')),
      findsOneWidget,
    );
    // The timer is periodic; let one tick land and confirm nothing throws
    // and the layout is unchanged in shape.
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.byKey(const ValueKey<String>('memory-live-bar')),
      findsOneWidget,
    );
  });

  test('Memory is a preferences section', () {
    expect(PreferencesSection.values, contains(PreferencesSection.memory));
  });

  test('ONE census — the System row does not count for itself', () {
    // 🚨SOURCE SCAN, because behaviour cannot see this. Two counters that
    // agree today both pass; they part company the first time either one
    // learns about a cache. That is exactly how the conte and envelope ink
    // controllers drifted, and the fix there was the same: one
    // implementation, nothing to keep in sync.
    final system = File(
      'lib/src/ui/dialogs/system_status_section.dart',
    ).readAsStringSync();
    expect(
      system.contains('collectMemoryCensus'),
      isTrue,
      reason: 'the System row reads the shared census',
    );
    expect(
      system.contains('processFootprintBytes'),
      isFalse,
      reason:
          'that call returns 0 on Windows and Linux — the census owns '
          'the platform question now',
    );
  });

  test('🚨the storyboard thumbnails are a census row — pushed by the '
      'workspace, read here (2026-09-11)', () {
    final session = newSession();
    addTearDown(session.dispose);
    session.renderCaches.storyboardThumbnailBytes = 12345;
    final row = collectMemoryCensusWhereTexturesAreRam(
      [session],
    ).items.singleWhere((item) => item.id == 'storyboardThumbnails');
    expect(row.bytes, 12345);
  });

  test('the sheets\' media images are a census row — pushed by the '
      'workspace, read here (I-97)', () {
    final session = newSession();
    addTearDown(session.dispose);
    session.renderCaches.sheetImageBytes = 6789;
    final row = collectMemoryCensusWhereTexturesAreRam(
      [session],
    ).items.singleWhere((item) => item.id == 'sheetImages');
    expect(row.bytes, 6789);
  });
  group('🗣️RAM on the left, VRAM on the right, where the GPU has memory of '
      'its own — one column where it shares the RAM (유저 2026-11-16, '
      'vram-in-use-shown-in-the-memory-tab: 「외장gpu면 영역 제대로 나눠서 '
      '왼쪽에 RAM, 오른쪽에 VRAM」, Q3 C, Q4, Q5 C-1)', () {
    const ram = 'memory-ram';
    const vram = 'memory-vram';
    Finder headOf(String column) =>
        find.byKey(ValueKey<String>('$column-cell-0'));

    testWidgets('a GPU of its own: what this app uses of it, the budget the '
        'OS gives it and the whole of it, in a column of its own', (
      tester,
    ) async {
      readsTheGpuAs(discrete);
      await showTheSection(tester);
      final strings = AppText.strings;

      expect(
        find.descendant(
          of: headOf(ram),
          matching: find.text(strings.memoryRam),
        ),
        findsOne,
      );
      expect(
        find.descendant(
          of: headOf(vram),
          matching: find.text(strings.memoryVram),
        ),
        findsOne,
      );
      expect(
        tester.getCenter(headOf(ram)).dx,
        lessThan(tester.getCenter(headOf(vram)).dx),
        reason: 'RAM on the left',
      );
      expect(figureIn(tester, vram, strings.memoryDeviceVram), '16376.0MB');
      expect(figureIn(tester, vram, strings.memoryGpuTotal), '860.0MB');
      expect(figureIn(tester, vram, strings.memoryAvailable), '11940.0MB');
      // 「기기 메모리는 그리고 RAM 설정이니까 제대로 RAM 항목안에」.
      expect(
        find.descendant(
          of: cellsOf(ram),
          matching: find.text(strings.memoryDeviceTotal),
        ),
        findsOneWidget,
      );
      final budget = tester.widget<FieldSlider>(
        find.byKey(const ValueKey<String>('memory-budget-bar')),
      );
      expect(budget.value, 12800, reason: 'the budget, outlined');
      expect(budget.max, 16376, reason: 'on the scale of the whole of it');
      expect(budget.onChanged, isNull, reason: 'the OS sets it, not a hand');
      expect(budget.setElsewhere, isTrue, reason: 'and it is not dimmed');
      await tester.pump(const Duration(milliseconds: 600));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('🗣️ONE SHAPE, ROW FOR ROW: the budget\'s bar stands where '
        'the allowance\'s does, as long, and the live bars alike — 「ram의 '
        '앱 허용치랑 vram의 os 예산 중 … 너무 다르잖아 … 최대한 통일감」', (
      tester,
    ) async {
      readsTheGpuAs(discrete);
      await showTheSection(tester);
      Rect rectOf(String key) =>
          tester.getRect(find.byKey(ValueKey<String>(key)));
      Rect inColumn(String key, String column) =>
          rectOf(key).shift(-tester.getRect(headOf(column)).topLeft);

      expect(
        inColumn('memory-budget-bar', vram),
        inColumn('memory-allowance-slider', ram),
      );
      expect(
        inColumn('memory-vram-live-bar', vram),
        inColumn('memory-live-bar', ram),
      );
      expect(
        rectOf('memory-budget-bar').right,
        rectOf('memory-vram-live-bar').right,
        reason: 'the bars end together, the button\'s slot kept on both',
      );
      await tester.pump(const Duration(milliseconds: 600));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    for (final (name, gpu, platform) in [
      ('a GPU that shares the RAM', integrated, TargetPlatform.windows),
      ('Apple, whatever the GPU', discrete, TargetPlatform.macOS),
    ]) {
      testWidgets('$name: one column, the RAM, the GPU\'s too', (
        tester,
      ) async {
        readsTheGpuAs(gpu);
        await showTheSection(tester);

        expect(cellsOf(vram), findsNothing);
        expect(find.text(AppText.strings.memoryVram), findsNothing);
        expect(
          find.text(AppText.strings.memoryRamSharedWithGpu),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 600));
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('Q4 — where the OS says nothing of it: the VRAM column '
        'stands, its OS figures 「—」 and its rows what the app counts', (
      tester,
    ) async {
      readsTheGpuAs(unsaid);
      await showTheSection(tester);
      final strings = AppText.strings;

      for (final label in [
        strings.memoryDeviceVram,
        strings.memoryGpuTotal,
        strings.memoryVramUntracked,
        strings.memoryAvailable,
      ]) {
        expect(figureIn(tester, vram, label), '—', reason: label);
      }
      expect(
        tester
            .widget<FieldSlider>(
              find.byKey(const ValueKey<String>('memory-budget-bar')),
            )
            .restingText,
        '—',
      );
      expect(
        find.descendant(
          of: cellsOf(vram),
          matching: find.text(strings.memoryItemTileImages),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 600));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('three tiers (유저 2026-09-11)', () {
    tearDown(() => AppMemory.settings.value = const AppMemorySettings());

    testWidgets('the device, the allowance and the use are on screen from '
        'the first frame, each with its legend mark', (tester) async {
      final session = newSession();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MemorySettingsSection(
              session: session,
              openSessions: [session],
            ),
          ),
        ),
      );
      for (final key in [
        'memory-allowance-slider',
        'memory-live-bar',
        'memory-legend-tracked',
        'memory-legend-untracked',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
      }
      // ↩️The allowance wore a ring before its name, its outline's legend,
      // till the RAM's and the VRAM's columns were made one shape (유저
      // 2026-11-16: 「앱 허용치앞엔 동그라미있고」 — Q5 C-1 has none).
      expect(
        find.byKey(const ValueKey<String>('memory-legend-allowance')),
        findsNothing,
      );
      expect(find.text(AppText.strings.memoryDeviceTotal), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('🗣️F-480: ONE bar — the allowance is set on the device\'s '
        'own scale, outlined over what the process uses', (tester) async {
      // 「비율이 고정슬라이더가 아니라 변동슬라이더 … 고정값으로. 그렇게 하고
      // 밑, 두번째 슬라이더랑 내용적으로 같아지니 내용 서로 합쳐서 통합」.
      final session = newSession();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MemorySettingsSection(
              session: session,
              openSessions: [session],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      final bar = tester.widget<FieldSlider>(
        find.byKey(const ValueKey<String>('memory-allowance-slider')),
      );
      const mb = 1024 * 1024;
      // The figure a total row of the RAM's writes beside its label — the
      // same sample the bar was handed.
      String figureOf(String label) =>
          figureIn(tester, 'memory-ram', label);

      expect(bar.min, 0, reason: 'the bar is the device, from nothing');
      expect(bar.scale, FieldSliderScale.linear);
      expect(bar.floor, CacheBudgets.floors.total / mb);
      expect(
        [for (final level in bar.levels!) level.color],
        [AppColors.hairline, AppColors.accent],
        reason: 'the whole process, then the part we can name over it — the '
            'legend\'s marks',
      );
      expect(
        '${bar.levels!.first.value.toStringAsFixed(1)}MB',
        figureOf(AppText.strings.memoryProcessTotal),
      );
      expect(
        '${bar.levels!.last.value.toStringAsFixed(1)}MB',
        figureOf(AppText.strings.memoryTracked),
      );
      expect(bar.color, AppColors.textDim, reason: 'the outline');
    });

    // 유저 2026-09-16 (memory-allowance-Q2): 「셀 수 없는게 밖에 있으니 그
    // 부분을 문장으로 제대로 알기쉽게 간략하게 설명해두기」 — and (chat, the
    // same day) 「낡지않을구조로」: read off [CacheBudgetLine.covers], never
    // written by hand. ↩️A sentence till the holdings were grouped by it
    // (vram-in-use-shown-in-the-memory-tab-Q3, 2026-11-16: 「C · 칸마다
    // 내역, 허용치로 묶음」) — the names stand in the group they head.
    for (final (column, platform, gpu, under, outside) in [
      // Where the GPU shares the RAM, so the pictures are the RAM's
      // ([texturesAreInTheRamFigure], F-226-Q1).
      (
        'memory',
        TargetPlatform.macOS,
        discrete,
        // The tile pictures moved inside on 2026-09-16 (render round): a
        // ceiling the session sets ([CacheBudgetLine.tileImages]).
        ['캔버스 타일 이미지', '이미지 캐시', '그림 원본'],
        [
          '그리기 엔진 작업 버퍼',
          '패널 래스터',
          '그 밖(엔진·Dart·글꼴)',
          // Held by how many, not by bytes (card census-misses-bake-once-
          // images): counted, and no budget line is their ceiling.
          '글자 이미지',
          '스트로크 미리보기',
          '타임라인 타일 이미지',
        ],
      ),
      // Where it has memory of its own: the allowance ceilings its
      // pictures there as well.
      (
        'memory-vram',
        TargetPlatform.windows,
        discrete,
        ['캔버스 타일 이미지', '그림 캐시', '이미지 캐시'],
        ['패널 래스터', '그 밖(엔진·드라이버)', '글자 이미지', '타임라인 타일 이미지'],
      ),
    ]) {
      testWidgets('the $column column groups its holdings by the allowance: '
          'what it ceilings, and what lies outside it', (tester) async {
        AppText.settings.value = const AppLanguageSettings(
          programLanguage: AppLanguage.ko,
        );
        addTearDown(
          () => AppText.settings.value = const AppLanguageSettings(),
        );
        readsTheGpuAs(gpu);
        await showTheSection(tester);
        Finder named(String group, String name) => find.descendant(
          of: find.byKey(ValueKey<String>('$column-$group-allowance')),
          matching: find.text(name),
        );

        expect(named('under', '앱 허용치 안'), findsOneWidget);
        expect(named('outside', '앱 허용치 밖'), findsOneWidget);
        for (final name in under) {
          expect(named('under', name), findsOneWidget, reason: name);
          expect(named('outside', name), findsNothing, reason: name);
        }
        for (final name in outside) {
          expect(named('outside', name), findsOneWidget, reason: name);
          expect(named('under', name), findsNothing, reason: name);
        }
        await tester.pump(const Duration(milliseconds: 600));
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('the automatic button puts a chosen allowance back, and '
        'is inert when there is nothing to put back', (tester) async {
      final session = newSession();
      addTearDown(session.dispose);
      AppMemory.settings.value = AppMemorySettings(
        allowanceBytes: session.deviceCacheBudgets.total ~/ 2,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MemorySettingsSection(
              session: session,
              openSessions: [session],
            ),
          ),
        ),
      );
      AppIconButton automatic() => tester.widget<AppIconButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppIconButton &&
              widget.keyValue == 'memory-allowance-automatic',
        ),
      );
      expect(automatic().onPressed, isNotNull, reason: 'fixture: chosen');

      automatic().onPressed!();
      await tester.pump();

      expect(AppMemory.settings.value.allowanceBytes, isNull);
      expect(automatic().onPressed, isNull, reason: 'nothing to put back');
      await tester.pump(const Duration(milliseconds: 600));
    });
  });

  /// The section on [session], a sample landed — what a row's bar is read on.
  Future<void> showOn(WidgetTester tester, EditorSessionManager session) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MemorySettingsSection(
            session: session,
            openSessions: [session],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }

  /// 🗣️memory-tab-moves-undo-and-playback-cache-to-a-top-row (유저
  /// 2026-12-05): 「실행취소랑 재생캐시랑 이 메모리쪽 상단에 새롭게 줄
  /// 만들어서 거기다 두도록. 아래쪽 메모리항목은 그냥 메모리 얼마나 쓰는지
  /// 보는곳임」 · 「재생캐시 10초 이런식」 · 「둘다 드래그가능한 숫자ui에, +랑
  /// - 말고 연필버튼만 딱 두도록. 물론 연필로 수정할땐 최소/최대치 클램핑」.
  group('the top row: the undo steps and the playback cache', () {
    tearDown(() => AppMemory.settings.value = const AppMemorySettings());
    const steps = 'memory-undo-steps';
    const cache = 'memory-playback-cache';

    /// What the number keyed [key] says — its face wears the key.
    String said(WidgetTester tester, String key) => tester
        .widget<DragValueLabel>(
          find.byWidgetPredicate(
            (widget) => widget is DragValueLabel && widget.keyValue == key,
          ),
        )
        .text;

    // 🗣️F-696 (유저 2026-12-12): 「메모리의 재생캐시에 호버하면 뭔지 뜨게.
    // 설명이 툴팁으로 없으니 뭔지 모르겠음」 — and F-696-Q1 (유저 2026-12-14,
    // 「툴팁도 a로」): every name of the tab says what it counts.
    group('every name on the tab says what it counts on its hover', () {
      /// Each name the section writes — every text but a figure and the two
      /// columns' headings — and what its hover says, as often as it stands:
      /// the nearest tooltip over it, none where there is none.
      Map<String, Set<String?>> saidOnHover(WidgetTester tester) {
        final said = <String, Set<String?>>{};
        final texts = find.descendant(
          of: find.byType(MemorySettingsSection),
          matching: find.byType(Text),
        );
        for (final element in texts.evaluate()) {
          final name = (element.widget as Text).data;
          final figure = name == null || name.contains(RegExp(r'\d|—'));
          final heading = {
            AppText.strings.memoryRam,
            AppText.strings.memoryVram,
          }.contains(name);
          if (figure || heading) {
            continue;
          }
          final tooltips = tester.widgetList<AppTooltip>(
            find.ancestor(
              of: find.byWidget(element.widget),
              matching: find.byType(AppTooltip),
            ),
          );
          (said[name] ??= {}).add(tooltips.firstOrNull?.message);
        }
        return said;
      }

      /// What every column has, the RAM's ([availableHelps] for 「still
      /// available」 in each column there is).
      Map<String, Set<String?>> everyColumns(Set<String?> availableHelps) {
        final s = AppText.strings;
        return {
          s.memoryItemUndo: {s.memoryUndoStepsHelp, s.memoryItemUndoHelp},
          s.memoryPlaybackCache: {s.memoryPlaybackCacheHelp},
          s.memoryDeviceTotal: {s.memoryDeviceTotalHelp},
          s.memoryAllowance: {s.memoryAllowanceHelp},
          s.memoryProcessTotal: {s.memoryProcessTotalHelp},
          s.memoryTracked: {s.memoryTrackedHelp},
          s.memoryUntracked: {s.memoryUntrackedHelp},
          s.memoryAvailable: availableHelps,
          s.memoryUnderAllowance: {s.memoryUnderAllowanceHelp},
          s.memoryOutsideAllowance: {s.memoryOutsideAllowanceHelp},
          s.memoryItemDrawings: {s.memoryItemDrawingsHelp},
          s.memoryItemSheetInk: {s.memoryItemSheetInkHelp},
          s.memoryItemBrushTips: {s.memoryItemBrushTipsHelp},
          s.memoryItemEngineScratch: {s.memoryItemEngineScratchHelp},
          s.memoryItemMoviePictures: {s.memoryItemMoviePicturesHelp},
          s.memoryItemMovieDecoders: {s.memoryItemMovieDecodersHelp},
          s.memoryItemFramePictures: {s.memoryItemFramePicturesHelp},
          s.memoryItemTileImages: {s.memoryItemTileImagesHelp},
          s.memoryItemImageCache: {s.memoryItemImageCacheHelp},
          s.memoryItemPanelRasters: {s.memoryItemPanelRastersHelp},
          s.memoryItemViewerPages: {s.memoryItemViewerPagesHelp},
          s.memoryItemStoryboardThumbnails: {
            s.memoryItemStoryboardThumbnailsHelp,
          },
          s.memoryItemSheetImages: {s.memoryItemSheetImagesHelp},
          s.memoryItemTextImages: {s.memoryItemTextImagesHelp},
          s.memoryItemStrokePreviews: {s.memoryItemStrokePreviewsHelp},
          s.memoryItemTimelineTiles: {s.memoryItemTimelineTilesHelp},
        };
      }

      testWidgets('a GPU of its own: the RAM\'s names and the VRAM\'s, '
          '「still available」 said as each column\'s OS says it', (
        tester,
      ) async {
        readsTheGpuAs(discrete);
        await showTheSection(tester);
        final s = AppText.strings;

        expect(saidOnHover(tester), {
          ...everyColumns({s.memoryAvailableHelp, s.memoryVramAvailableHelp}),
          s.memoryItemGpuInSystem: {s.memoryItemGpuInSystemHelp},
          s.memoryDeviceVram: {s.memoryDeviceVramHelp},
          s.memoryBudget: {s.memoryBudgetHelp},
          s.memoryGpuTotal: {s.memoryGpuTotalHelp},
          s.memoryVramUntracked: {s.memoryVramUntrackedHelp},
        });
        await tester.pump(const Duration(milliseconds: 600));
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets('a GPU that shares the RAM: one column, and that it shares '
          'it', (tester) async {
        readsTheGpuAs(integrated);
        await showTheSection(tester);
        final s = AppText.strings;

        expect(saidOnHover(tester), {
          ...everyColumns({s.memoryAvailableHelp}),
          s.memoryRamSharedWithGpu: {s.memoryRamSharedWithGpuHelp},
        });
        await tester.pump(const Duration(milliseconds: 600));
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    });

    testWidgets('above the columns, each its name and its number with the '
        'unit beside it — 200 steps and 10 s to start — dragged, or typed on '
        'its pencil, and no ± ', (tester) async {
      final session = newSession();
      addTearDown(session.dispose);
      await showOn(tester, session);
      final strings = AppText.strings;

      expect(
        said(tester, steps),
        strings.memoryUndoStepsTemplate.replaceAll('{n}', '200'),
      );
      expect(
        said(tester, cache),
        strings.memoryPlaybackCacheTemplate.replaceAll('{n}', '10'),
      );
      for (final (key, name) in [
        (steps, strings.memoryItemUndo),
        (cache, strings.memoryPlaybackCache),
      ]) {
        expect(
          find.ancestor(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.ancestor(
              of: find.text(name),
              matching: find.byType(Row),
            ),
          ),
          findsWidgets,
          reason: '$key: its name and its number, one row',
        );
        expect(
          tester.getTopLeft(find.byKey(ValueKey<String>(key))).dy,
          lessThan(tester.getTopLeft(find.text(strings.memoryRam)).dy),
          reason: '$key: 「상단에 새롭게 줄」',
        );
        expect(find.byKey(ValueKey<String>('$key-edit')), findsOneWidget);
        expect(find.byKey(ValueKey<String>('$key-step-up')), findsNothing);
        expect(find.byKey(ValueKey<String>('$key-step-down')), findsNothing);
      }
      expect(session.historyManager.maxEntries, 200);
    });

    testWidgets('🗣️the holdings below only say what each holds — no row '
        'carries a control', (tester) async {
      final session = newSession();
      addTearDown(session.dispose);
      await showOn(tester, session);

      for (final column in ['memory', 'memory-vram']) {
        for (final group in ['under', 'outside']) {
          final rows = find.byKey(ValueKey<String>('$column-$group-allowance'));
          for (final control in [FieldSlider, DragValueLabel]) {
            expect(
              find.descendant(of: rows, matching: find.byType(control)),
              findsNothing,
              reason: '$column-$group: $control',
            );
          }
        }
      }
      expect(
        find.byKey(const ValueKey<String>('memory-under-allowance')),
        findsOneWidget,
        reason: '⛔premise: the holdings are drawn',
      );
    });

    testWidgets('a number typed on its pencil is held to the range and kept '
        '— and the allowance beside it stands', (tester) async {
      final session = newSession();
      addTearDown(session.dispose);
      final allowance = session.deviceCacheBudgets.total ~/ 2;
      AppMemory.settings.value = AppMemorySettings(allowanceBytes: allowance);
      await showOn(tester, session);

      await typeOnThePad(tester, steps, '37');
      expect(
        AppMemory.settings.value,
        AppMemorySettings(allowanceBytes: allowance, undoSteps: 37),
      );
      expect(session.historyManager.maxEntries, 37);

      await typeOnThePad(tester, steps, '5000');
      expect(
        AppMemory.settings.value.undoSteps,
        AppMemorySettings.mostUndoSteps,
        reason: 'the most it takes',
      );
      await typeOnThePad(tester, cache, '0');
      expect(
        AppMemory.settings.value,
        AppMemorySettings(
          allowanceBytes: allowance,
          undoSteps: AppMemorySettings.mostUndoSteps,
          aheadSeconds: AppMemorySettings.fewestAheadSeconds,
        ),
        reason: 'the fewest seconds it takes',
      );
      expect(
        said(tester, cache),
        AppText.strings.memoryPlaybackCacheTemplate.replaceAll('{n}', '1'),
        reason: 'it shows what is kept',
      );
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('the allowance moved, or put back, leaves the steps as they '
        'are', (tester) async {
      final session = newSession();
      addTearDown(session.dispose);
      AppMemory.settings.value = AppMemorySettings(
        allowanceBytes: session.deviceCacheBudgets.total ~/ 2,
        undoSteps: 50,
      );
      await showOn(tester, session);

      tester
          .widget<FieldSlider>(
            find.byKey(const ValueKey<String>('memory-allowance-slider')),
          )
          .onChangeEnd!(1024);
      await tester.pump();
      expect(AppMemory.settings.value.undoSteps, 50, reason: 'moved');

      await tester.tap(
        find.byKey(const ValueKey<String>('memory-allowance-automatic')),
      );
      await tester.pump();
      expect(
        AppMemory.settings.value.allowanceBytes,
        isNull,
        reason: '⛔premise',
      );
      expect(AppMemory.settings.value.undoSteps, 50, reason: 'put back');
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('a drag lands on release — mid-drag the number shows where it '
        'is and nothing has landed, so a drag down and back loses no step', (
      tester,
    ) async {
      final session = newSession();
      addTearDown(session.dispose);
      await showOn(tester, session);

      final finger = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey<String>(steps))),
      );
      for (var step = 0; step < 3; step += 1) {
        await finger.moveBy(const Offset(-10, 0));
        await tester.pump();
      }
      await tester.pump();
      final shown = said(tester, steps);
      expect(
        shown,
        isNot(AppText.strings.memoryUndoStepsTemplate.replaceAll('{n}', '200')),
        reason: '⛔premise: the drag moved it',
      );
      expect(
        (AppMemory.settings.value.undoSteps, session.historyManager.maxEntries),
        (200, 200),
        reason: 'mid-drag, nothing has landed',
      );

      await finger.up();
      await tester.pump();
      final landed = AppMemory.settings.value.undoSteps;
      expect(
        AppText.strings.memoryUndoStepsTemplate.replaceAll('{n}', '$landed'),
        shown,
        reason: 'what it showed is what landed',
      );
      expect(session.historyManager.maxEntries, landed, reason: 'released');
      await tester.pump(const Duration(milliseconds: 600));
    });
  });
}
