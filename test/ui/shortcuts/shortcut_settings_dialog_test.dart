// THE SHORTCUTS EDITOR: THE SEARCH NARROWS THE LIST, THE ⌨ RECORDS ONE KEY
// MORE AND A KEY'S PILL ONE IN ITS PLACE (I-204), AND THE PRESET'S RESET PUTS
// ITS KEYS BACK.
//
// No test named this dialog (audit 2026-09-03). These pins drive it as a
// user does, on bindings with no store behind them.
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/native/windows_key_state.dart' show vkControl;
import 'package:anicel/src/services/input/modifier_keys.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart';
import 'package:anicel/src/ui/panels/panel_scrollbar.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/brush/tool_library_panel.dart'
    show subToolTilesOf;
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show actionLabelOf, labelWithKeys;
import 'package:anicel/src/ui/shortcuts/keyboard_board.dart'
    show KeyboardBoard;
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart'
    show activatorKey, isModifiersAlone, singleActivatorLabel;
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_shelf.dart';
import 'package:anicel/src/ui/shortcuts/touch_shortcuts.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/theme/app_theme.dart'
    show AppColors, AppTypography, buildAppTheme;
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show LayerFoldTwirl;
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/ellipsis_text.dart' show EllipsisText;
import 'package:anicel/src/ui/widgets/overflow_scrollers.dart'
    show OverflowScrollers;
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/text_finders.dart';

void main() {
  setUpAll(loadTheAppFaces);

  /// The window, alone on a 900 × 700 screen — [inTheAppsFaces], in the
  /// app's theme and faces, as a test that lays one language against
  /// another must measure it.
  ///
  /// a-built-in-preset-resets-from-its-row (2026-12-13): the test font
  /// draws every glyph an em square — the French recording hint beside the
  /// search came to 468 wide, past the 496 the window's least width holds
  /// with its buttons and the field. The app's faces lay it at 301, the
  /// field keeping 119 (measured the same day). ↩️The language loops passed
  /// in the test font only while the foot's 「Réinitialiser le préréglage
  /// actuel」 widened the French window, till that reset went to the
  /// preset rows (-Q3 a).
  Future<EditorShortcutBindings> pump(
    WidgetTester tester, {
    EditorShortcutBindings? bindings,
    ScrollBehavior? scrollBehavior,
    bool inTheAppsFaces = false,
  }) async {
    final held = bindings ?? EditorShortcutBindings();
    addTearDown(held.dispose);
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: inTheAppsFaces ? buildAppTheme() : null,
        scrollBehavior: scrollBehavior,
        home: Scaffold(body: ShortcutSettingsDialog(bindings: held)),
      ),
    );
    await tester.pump();
    return held;
  }

  Finder recordButtons() => find.byWidgetPredicate(
    (widget) =>
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith('shortcut-record-'),
  );
  /// The keys of the rows the list holds, in order — built or not: the list
  /// is lazy, so they are read off the children it was handed.
  List<String> listed(WidgetTester tester) => [
    for (final child
        in (tester
                    .widget<ListView>(
                      find.byKey(const ValueKey<String>('shortcut-action-list')),
                    )
                    .childrenDelegate
                as SliverChildListDelegate)
            .children)
      if (child.key case ValueKey<String>(:final value)) value,
  ];

  String headingKeyOf(ShortcutShelf shelf) => 'shortcut-shelf-${shelf.name}';

  /// The rows the list holds, in order.
  List<String> rowsListed(WidgetTester tester) => [
    for (final key in listed(tester))
      if (key.startsWith('shortcut-row-')) key,
  ];
  final search = find.byKey(const ValueKey<String>('shortcut-search-field'));
  Finder twirlOf(ShortcutShelf shelf) =>
      find.named('shortcut-bundle-shelf-${shelf.name}');
  ShortcutShelf shelfOf(EditorShortcutBindings bindings, String id) =>
      bindings.definitions.singleWhere((row) => row.id == id).shelf;

  /// Wheels the list keyed [listKey] from its top until [row] is in it — a
  /// drag started on a shelf of the column of places, or on a row's name,
  /// is that shelf's or that row's (`control_press_claim.dart`).
  Future<void> wheelTo(WidgetTester tester, String listKey, Finder row) async {
    final list = find.byKey(ValueKey<String>(listKey));
    void wheel(double by) => tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getCenter(list),
        scrollDelta: Offset(0, by),
      ),
    );
    wheel(-100000);
    await tester.pump();
    for (var turn = 0; row.evaluate().isEmpty && turn < 80; turn += 1) {
      wheel(40);
      await tester.pump();
    }
    await tester.ensureVisible(row);
    await tester.pump();
  }

  /// [row] wheeled into the column of places (Q4 a).
  Future<void> bringIntoColumn(WidgetTester tester, Finder row) =>
      wheelTo(tester, 'shortcut-place-list', row);

  /// The window as it is laid out — the box inside the Material `Dialog`
  /// its key is on, as the import window's pin reads it.
  Size windowSize(WidgetTester tester) => tester.getSize(
    find
        .descendant(
          of: find.byKey(const ValueKey<String>('shortcut-settings-dialog')),
          matching: find.byType(ConstrainedBox),
        )
        .first,
  );

  /// How many lines [name] stands in.
  int linesOf(RenderParagraph name) {
    final oneLine = (TextPainter(
      text: name.text,
      textDirection: TextDirection.ltr,
      textScaler: name.textScaler,
      maxLines: 1,
    )..layout()).height;
    return (name.size.height / oneLine).round();
  }

  /// [shelf] pressed in the column of places (Q4 a).
  Future<void> pick(WidgetTester tester, ShortcutShelf shelf) async {
    final row = find.byKey(
      ValueKey<String>('shortcut-shelf-pick-${shelf.name}'),
    );
    await bringIntoColumn(tester, row);
    await tester.tap(row);
    await tester.pump();
  }

  /// Shows [id]'s row: the shelf it stands under picked in the column — a
  /// tool's own shelf stands open under its tool's row already (Q4 a).
  Future<void> openShelvesOf(
    WidgetTester tester,
    EditorShortcutBindings bindings,
    String id,
  ) => pick(tester, shelfOf(bindings, id).path[1]);

  testWidgets('the search narrows the list to matching actions, each with '
      'where it stands under its name', (tester) async {
    final bindings = await pump(tester);
    final shown = rowsListed(tester);
    expect(shown, isNotEmpty, reason: '⛔premise: the picked shelf\'s rows');
    await tester.enterText(search, 'zzzz-no-such-action');
    await tester.pump();
    expect(rowsListed(tester), isEmpty);
    expect(recordButtons(), findsNothing);

    final first = bindings.definitions.first;
    await tester.enterText(search, first.label);
    await tester.pump();
    expect(
      find.byKey(ValueKey<String>('shortcut-record-${first.id}')),
      findsOneWidget,
    );
    // 🗣️Q4: 「검색 · 키로 찾은 줄마다 「타임라인 · 콘티 › 레이어 머리」처럼
    // 자리를 함께 적는다」.
    expect(
      find.descendant(
        of: find.byKey(ValueKey<String>('shortcut-row-${first.id}')),
        matching: find.text(
          [
            for (final shelf in first.shelf.path)
              AppText.strings.shortcutShelfName(shelf.name, shelf.label),
          ].join(' › '),
        ),
      ),
      findsOneWidget,
    );

    await tester.enterText(search, '');
    await tester.pump();
    expect(rowsListed(tester), shown);
  });

  // 🗣️F-580 (유저 2026-11-10): 「키보드 단축키 창 좀 더 커도될듯. 너무작음」
  // — the import and export windows' share of the screen (F-337), and never
  // smaller than the 520 × 520 it stood at.
  group('the window', () {
    /// The window as it is laid out — the box inside the Material `Dialog`
    /// its key is on, as the import window's pin reads it.
    ///
    /// In the app's faces: the window is as wide as its rows need where
    /// that is more than its share (-Q3 b), and the test font sets every
    /// key's pill an em a letter — 687 wide where the app's faces set 568.
    Future<Size> windowOn(WidgetTester tester, Size screen) async {
      await pump(tester, inTheAppsFaces: true);
      await tester.binding.setSurfaceSize(screen);
      await tester.pump();
      return windowSize(tester);
    }

    // 🗣️F-644 (유저 2026-12-03): 「이 창만 좀 더 작게. 가로는 지금의 절반이
    // 되고, 세로는 지금의 2/3가 되도록」. ↩️The import window's share whole
    // (1306.4 × 816.5 here) until then.
    testWidgets('takes half the import window\'s width and two thirds of its '
        'height', (tester) async {
      final size = await windowOn(tester, const Size(1600, 1000));
      expect(size.width, closeTo(1306.4 / 2, 0.1));
      expect(size.height, closeTo(816.5 * 2 / 3, 0.1));
    });

    testWidgets('never smaller than the 520 it stood at', (tester) async {
      final size = await windowOn(tester, const Size(700, 600));
      expect(size.height, 520);
    });

    // 🗣️two-chips-fold-a-shortcut-name-into-three-lines-Q3 b (유저
    // 2026-12-15 「결정대로 추천대로하고」): 「창이 520 대신 「모든 줄이 이름
    // 64 · 키 · 버튼을 세우는 폭」 아래로 안 좁아진다」 — and is the 520 where
    // its rows need no more. How tight it is where they do: every row of
    // every preset, measured (`a row's name keeps 64`).
    testWidgets('is wider than 520 only where its rows need it', (
      tester,
    ) async {
      final widths = <String, double>{};
      Future<void> widthWith(
        String held,
        EditorShortcutBindings bindings,
      ) async {
        await tester.pumpWidget(const SizedBox());
        await pump(tester, bindings: bindings, inTheAppsFaces: true);
        await tester.binding.setSurfaceSize(const Size(878, 700));
        await tester.pump();
        widths[held] = windowSize(tester).width;
      }

      for (final preset in ShortcutPreset.values) {
        await widthWith(
          preset.name,
          EditorShortcutBindings()..setPreset(preset),
        );
      }
      final bare = EditorShortcutBindings();
      for (final row in bare.definitions) {
        bare
          ..setActivators(row.id, const [])
          ..setTouchGesture(row.id, null);
      }
      await widthWith('no key', bare);
      expect(widths['no key'], 520, reason: '$widths');
      expect(
        widths[ShortcutPreset.clipStudio.name],
        greaterThan(520),
        reason: '⛔premise: a Clip Studio row needs more — its 「Ctrl+Numpad '
            'Subtract」 ($widths)',
      );
    });

    // -Q3 b's least is what every row the list can show needs, a shut
    // fold's too ([_everyRow] lays them all open): the window asks it on
    // every build, so were it only what the folds leave showing, shutting
    // the fold over the widest row would narrow the window under the hand
    // and opening it widen it again. ⚠️Measured 2026-12-15 (Clip Studio,
    // English, the app 878): the widest row is Zoom Out on View, a shelf of
    // the column that no fold holds — so a row on the text tool's own shelf
    // is given a key wider than Zoom Out's.
    testWidgets('as wide with a fold shut as open: its least is every row '
        'the list can show', (tester) async {
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      AppText.settings.value = const AppLanguageSettings(
        programLanguage: AppLanguage.en,
      );
      final bindings = await pump(
        tester,
        bindings: EditorShortcutBindings()
          ..setPreset(ShortcutPreset.clipStudio),
        inTheAppsFaces: true,
      );
      await tester.binding.setSurfaceSize(const Size(878, 700));
      await tester.pump();
      final stock = windowSize(tester).width;
      const folded = EditorActionIds.textDeleteText;
      bindings.setActivators(folded, const [
        SingleActivator(
          LogicalKeyboardKey.numpadSubtract,
          control: true,
          shift: true,
          alt: true,
        ),
      ]);
      await tester.pump();
      final open = windowSize(tester).width;
      expect(
        open,
        greaterThan(stock),
        reason: '⛔premise: the row under the fold is the widest now',
      );
      final heading = find.byKey(
        ValueKey<String>(headingKeyOf(ShortcutShelf.texts)),
      );
      for (final shut in [true, false]) {
        await wheelTo(tester, 'shortcut-action-list', heading);
        await tester.tap(
          find.descendant(of: heading, matching: find.anyText()),
        );
        await tester.pump();
        expect(
          listed(tester).contains('shortcut-row-$folded'),
          !shut,
          reason: '⛔premise: the fold ${shut ? 'shut' : 'open again'}',
        );
        expect(
          windowSize(tester).width,
          open,
          reason: shut ? 'the fold shut' : 'the fold open again',
        );
      }
    });
  });

  // 🗣️I-168 (유저 2026-11-10): 「동작검색 말고 단축키검색도 생성. 키보드
  // 단축키 지정하는거 재사용해서 버튼누르고 단축키입력하면 그 키의 단축키
  // 보이게. 리셋버튼으로 리셋」. 🗣️the-shortcut-window-reads-like-the-pros-
  // Q6 a (유저 2026-12-16, 「시안대로 칩 하나」): one chip — the ⌨ and its
  // words, or the key sought and ✕, which pressed lets it go (the reset).
  group('🗣️I-168: the search by key', () {
    final seekButton = find.byKey(
      const ValueKey<String>('shortcut-search-by-key'),
    );
    final soughtKey = find.byKey(
      const ValueKey<String>('shortcut-search-by-key-sought'),
    );
    const f9 = LogicalKeyboardKey.f9;
    const save = EditorActionIds.fileSave;
    const undo = EditorActionIds.undo;

    /// Presses the chip beside the search — letting go of a key sought
    /// first, as a press on it does — then [key], Ctrl held where
    /// [control] says.
    Future<void> seek(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool control = false,
    }) async {
      if (soughtKey.evaluate().isNotEmpty) {
        await tester.tap(seekButton);
        await tester.pump();
      }
      await tester.tap(seekButton);
      await tester.pump();
      if (control) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(key);
      if (control) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.pump();
    }

    testWidgets('the ⌨ beside the search takes the next key, and the list '
        'keeps the actions that hold it — wherever they stand', (
      tester,
    ) async {
      final bindings = await pump(tester);
      expect(
        [
          for (final row in bindings.definitions)
            if (bindings.holds(row.id, const SingleActivator(f9))) row.id,
        ],
        isEmpty,
        reason: '⛔premise: no one holds F9 out of the box',
      );
      bindings
        ..setActivators(save, const [SingleActivator(f9)])
        ..setActivators(undo, const [SingleActivator(f9)]);
      await tester.pump();
      expect(
        rowsListed(tester),
        isNot(contains('shortcut-row-$save')),
        reason: '⛔premise: the picked shelf is not the file\'s',
      );

      await seek(tester, f9);
      expect(rowsListed(tester), ['shortcut-row-$undo', 'shortcut-row-$save']);
      expect(bindings.activatorsFor(save), hasLength(1), reason: 'nothing '
          'was recorded on a row');
    });

    testWidgets('a key is its modifiers too: Ctrl+F9 is not F9', (
      tester,
    ) async {
      final bindings = await pump(tester);
      bindings
        ..setActivators(save, const [SingleActivator(f9)])
        ..setActivators(undo, const [SingleActivator(f9, control: true)]);
      await tester.pump();

      await seek(tester, f9);
      expect(rowsListed(tester), ['shortcut-row-$save']);
      await seek(tester, f9, control: true);
      expect(rowsListed(tester), ['shortcut-row-$undo']);
    });


    testWidgets('a key that is modifiers alone is sought as any other: Alt '
        'pressed and let go finds what Alt alone holds (F-603)', (
      tester,
    ) async {
      final bindings = await pump(tester);
      bindings.setPreset(ShortcutPreset.anicel);
      await tester.pump();

      await tester.tap(seekButton);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(rowsListed(tester), [
        'shortcut-row-${EditorActionIds.eyedropperHold}',
        // The tool modifiers on Alt (F-714-Q4 a), read during a drag.
        'shortcut-row-${EditorActionIds.subtractFromSelectionModifier}',
        'shortcut-row-${EditorActionIds.farCornerModifier}',
        'shortcut-row-${EditorActionIds.fromCentreModifier}',
      ]);
    });
    Finder chipSays(String words) =>
        find.descendant(of: seekButton, matching: find.text(words));

    testWidgets('the chip says its words while no key is sought — the key '
        'and ✕ once one is, and pressed then lets it go', (tester) async {
      final bindings = await pump(tester);
      bindings.setActivators(save, const [SingleActivator(f9)]);
      await tester.pump();
      final all = rowsListed(tester);
      final words = chipSays(AppText.strings.shortcutSearchByKey);
      expect(words, findsOneWidget);
      expect(soughtKey, findsNothing);

      await seek(tester, f9);
      expect(rowsListed(tester), ['shortcut-row-$save'], reason: '⛔premise: '
          'it narrowed');
      expect(words, findsNothing);
      expect(
        chipSays(singleActivatorLabel(const SingleActivator(f9))),
        findsOneWidget,
      );
      expect(
        find.descendant(of: seekButton, matching: find.byIcon(Icons.close)),
        findsOneWidget,
      );

      await tester.tap(seekButton);
      await tester.pump();
      expect(rowsListed(tester), all);
      expect(words, findsOneWidget);
      expect(soughtKey, findsNothing);
    });

    testWidgets('Esc while it waits takes nothing — no key is sought, and '
        'the chip says its words', (tester) async {
      final bindings = await pump(tester);
      bindings.setActivators(save, const [SingleActivator(f9)]);
      await tester.pump();
      final all = rowsListed(tester);

      await tester.tap(seekButton);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('shortcut-search-by-key-hint')),
        findsOneWidget,
        reason: '⛔premise: it waits',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(rowsListed(tester), all);
      expect(soughtKey, findsNothing);
      expect(chipSays(AppText.strings.shortcutSearchByKey), findsOneWidget);
    });

    // Q6 a: 「다섯 언어가 칸 폭 안에 — 긴 프랑스어는 줄임」.
    testWidgets('⛔one chip, as wide in every language, its words whole — '
        'and no ↺ beside it', (tester) async {
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      final widths = <AppLanguage, double>{};
      for (final language in AppLanguage.values) {
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
        await tester.pumpWidget(const SizedBox());
        await pump(tester, inTheAppsFaces: true);
        expect(
          chipSays(AppText.strings.shortcutSearchByKey),
          findsOneWidget,
          reason: '$language',
        );
        widths[language] = tester.getRect(seekButton).width;
      }
      for (final width in widths.values) {
        expect(width, closeTo(widths.values.first, 0.01), reason: '$widths');
      }
      expect(
        find.byKey(const ValueKey<String>('shortcut-search-by-key-clear')),
        findsNothing,
      );
    });

    testWidgets('with words too, what answers both', (tester) async {
      final bindings = await pump(tester);
      bindings
        ..setActivators(save, const [SingleActivator(f9)])
        ..setActivators(undo, const [SingleActivator(f9)]);
      await tester.pump();
      await tester.enterText(
        search,
        actionLabelOf(
          bindings.definitions.singleWhere((row) => row.id == save),
        ),
      );
      await seek(tester, f9);
      expect(rowsListed(tester), ['shortcut-row-$save']);
    });

    // 🗣️F-241: an arrow is kept as the timeline reads it, and the X-sheet
    // turns a pressed one — the key sought is what it presses there.
    testWidgets('on the X-sheet an arrow finds what it presses there', (
      tester,
    ) async {
      final sheet = FlipHudController()..framesRunVertically = true;
      addTearDown(sheet.dispose);
      await pump(
        tester,
        bindings: EditorShortcutBindings()
          ..setPreset(ShortcutPreset.anicel)
          ..sheet = sheet,
      );

      await seek(tester, LogicalKeyboardKey.arrowDown);
      final rows = rowsListed(tester);
      expect(rows, contains('shortcut-row-${EditorActionIds.drawingNext}'));
      expect(
        rows,
        isNot(contains('shortcut-row-${EditorActionIds.layerDown}')),
      );
    });

    // 관제 · 공통 (2026-12-13): 「창 너비 · 검색 줄 너비를 언어 다섯 모두에서」
    // — the recording hint, laid beside the field, left the French one 119
    // on the least window, and 68 with the keyboard's boards beside it.
    // ↩️「as wide in every language」: since -Q3 b (유저 2026-12-15) the
    // window is as wide as its rows need, and the Chinese face sets the keys'
    // Latin names narrower — 544.9 against 568.1 here (검증/서피스 on the
    // Surface 2026-12-15: a field of 491 against 527 px). That pin passed
    // only measuring each language in the face of the one before: the
    // theme eases from face to face (MaterialApp's AnimatedTheme). What the
    // line holds beside the field is the same in every language.
    testWidgets('⛔the search field takes the window\'s width less the same '
        'in every language, on the least window', (tester) async {
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      final besides = <AppLanguage, double>{};
      for (final language in AppLanguage.values) {
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
        await pump(tester, inTheAppsFaces: true);
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          Theme.of(tester.element(search)).textTheme.labelSmall?.fontFamily,
          AppTypography.familyFor(language),
          reason: 'premise: $language measured in its own face',
        );
        final field = tester.getSize(search).width;
        expect(field, greaterThan(200), reason: '$language');
        besides[language] = windowSize(tester).width - field;
      }
      for (final beside in besides.values) {
        expect(
          beside,
          closeTo(besides.values.first, 0.01),
          reason: '$besides',
        );
      }
    });

    testWidgets('⛔the search line keeps its place: the field is as wide '
        'while it waits and with a key sought', (tester) async {
      final bindings = await pump(tester);
      bindings.setActivators(save, const [SingleActivator(f9)]);
      await tester.pump();
      final width = tester.getSize(search).width;

      await tester.tap(seekButton);
      await tester.pump();
      expect(tester.getSize(search).width, width, reason: 'waiting');
      await tester.sendKeyEvent(f9);
      await tester.pump();
      expect(tester.getSize(search).width, width, reason: 'F9 sought');
    });

    // 관제 (2026-12-13, card two-chips-fold-a-shortcut-name-into-three-
    // lines): 「다섯 언어 최소 창에서 이름이 몇 줄인지 핀」 — two keys folded
    // 「カンバス表示を右に回転」 into three lines. The approved drawing's row
    // (-Q4 a): the name ONE line, cut where its room ends; two keys on one
    // line beside it, more wrapping in their share of the row.
    testWidgets('⛔a row\'s name is one line in every language, on the least '
        'window — two keys on a line, more wrapping in their share', (
      tester,
    ) async {
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      const turnRight = EditorActionIds.canvasRotateCw;
      const two = [
        SingleActivator(LogicalKeyboardKey.caret),
        SingleActivator(LogicalKeyboardKey.colon, control: true),
      ];
      const four = [
        ...two,
        SingleActivator(
          LogicalKeyboardKey.f12,
          control: true,
          shift: true,
          alt: true,
        ),
        SingleActivator(
          LogicalKeyboardKey.pageDown,
          control: true,
          shift: true,
          alt: true,
        ),
      ];
      final lines = <String, int>{};
      final cut = <AppLanguage>{};
      for (final language in AppLanguage.values) {
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
        // A window of its own per language: one kept across [pump]s goes
        // on hearing the bindings it opened with.
        await tester.pumpWidget(const SizedBox());
        final bindings = await pump(tester, inTheAppsFaces: true);
        final label = actionLabelOf(bindings.definitionFor(turnRight)!);
        await tester.enterText(search, label);
        final row = find.byKey(
          const ValueKey<String>('shortcut-row-$turnRight'),
        );
        final keys = find.descendant(of: row, matching: find.byType(Wrap));
        final chips = find.descendant(
          of: keys,
          matching: find.byType(ActionChip),
        );
        double chip() => tester.getSize(chips.first).height;
        int linesOfTheName(String held) {
          final name = tester.renderObject<RenderParagraph>(
            find.descendant(of: row, matching: find.text(label)),
          );
          expect(
            name.overflow,
            TextOverflow.ellipsis,
            reason: '${language.name}, $held: cut as the drawing cuts it — '
                'the app\'s EllipsisText alone writes one, and says its '
                'whole (F-530)',
          );
          if (name.didExceedMaxLines) {
            cut.add(language);
          }
          return linesOf(name);
        }

        bindings.setActivators(turnRight, two);
        await tester.pump();
        lines['${language.name} 2'] = linesOfTheName('two keys');
        expect(
          tester.getSize(keys).height,
          lessThan(chip() * 1.5),
          reason: '${language.name}: two keys and the gesture on one line',
        );

        bindings.setActivators(turnRight, four);
        await tester.pump();
        lines['${language.name} 4'] = linesOfTheName('four keys');
        expect(
          tester.getSize(keys).width,
          lessThanOrEqualTo(tester.getSize(row).width * 0.6),
          reason: '${language.name}: the keys keep to their share',
        );
        expect(
          tester.getSize(keys).height,
          greaterThan(chip() * 1.5),
          reason: '${language.name}: and wrap past it',
        );
      }
      expect(lines.values.toSet(), {1}, reason: '$lines');
      expect(
        cut,
        AppLanguage.values.toSet(),
        reason: '⛔premise: a name the row cannot hold, in every language — '
            'the fold the card saw',
      );
    });
  });

  // 🗣️two-chips-fold-a-shortcut-name-into-three-lines-Q2 b (유저 2026-12-15
  // 「제안대로하자.」): 「이름은 64 px + … 를 지킨다. 그래도 모자라는 아주 작은
  // 창에선 목록이 옆으로 스크롤」 · -Q3 b (「결정대로 추천대로하고」): 「보통
  // 화면에선 스크롤 없음, 앱 창이 그보다 좁을 때만 목록 가로 스크롤」.
  group('🗣️-Q2 b · Q3 b: a row\'s name keeps 64', () {
    /// The user's number (「이름 바닥 64」), written here and not read from
    /// the app: a floor the app lost must not take the pin with it.
    const floor = 64.0;
    final list = find.byKey(const ValueKey<String>('shortcut-action-list'));
    final sidewaysScroller = find
        .ancestor(
          of: list,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.right,
          ),
        )
        .first;
    ScrollPosition sideways(WidgetTester tester) =>
        tester.state<ScrollableState>(sidewaysScroller).position;
    /// The first element under [row] that [is_] it, looked for in the row
    /// alone: a finder walks the whole window, and the rows are hundreds in
    /// each language of each preset — eighteen minutes of a wide check.
    Element within(Element row, bool Function(Widget widget) is_) {
      Element? found;
      void visit(Element element) {
        if (found != null) return;
        if (is_(element.widget)) {
          found = element;
        } else {
          element.visitChildren(visit);
        }
      }

      row.visitChildren(visit);
      return found!;
    }

    RenderParagraph nameOf(Element row) =>
        within(row, (widget) => widget is EllipsisText).renderObject!
            as RenderParagraph;

    /// Presses open every fold shut in the list's view, one at a time.
    Future<void> openShutFolds(WidgetTester tester) async {
      final shut = find.byWidgetPredicate(
        (widget) => widget is LayerFoldTwirl && !widget.expanded,
      );
      for (var turn = 0; turn < 100; turn += 1) {
        final view = tester.getRect(list);
        final centres = [
          for (final twirl in shut.evaluate())
            (twirl.renderObject! as RenderBox).localToGlobal(
              (twirl.renderObject! as RenderBox).size.center(Offset.zero),
            ),
        ].where(view.contains);
        if (centres.isEmpty) {
          return;
        }
        await tester.tapAt(centres.first);
        await tester.pump();
      }
    }

    /// Every action row [bindings] lists, each laid out in turn and handed
    /// to [each] with the view it stands in: every shelf of the column picked — [shelfLaid] told —
    /// every fold shut opened, and the list scrolled down a view at a time,
    /// as it builds only what it shows.
    Future<void> everyRow(
      WidgetTester tester,
      EditorShortcutBindings bindings, {
      required void Function(ShortcutShelf shelf) shelfLaid,
      required void Function(String id, Element row, Rect view) each,
    }) async {
      final ids = {for (final row in bindings.definitions) row.id};
      final down = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final rows = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith(
              'shortcut-row-',
            ),
      );
      String idOf(Element row) =>
          (row.widget.key! as ValueKey<String>).value.substring(
            'shortcut-row-'.length,
          );
      for (final place in ShortcutShelf.places) {
        for (final shelf in place.shelves) {
          await pick(tester, shelf);
          shelfLaid(shelf);
          final seen = <String>{};
          tester.state<ScrollableState>(down).position.jumpTo(0);
          await tester.pump();
          for (var turn = 0; turn < 200; turn += 1) {
            await openShutFolds(tester);
            final view = tester.getRect(sidewaysScroller);
            for (final row in rows.evaluate()) {
              final id = idOf(row);
              if (ids.contains(id) && seen.add(id)) {
                each(id, row, view);
              }
            }
            final at = tester.state<ScrollableState>(down).position;
            if (at.pixels >= at.maxScrollExtent) {
              break;
            }
            at.jumpTo(
              math.min(
                at.pixels + at.viewportDimension * 0.9,
                at.maxScrollExtent,
              ),
            );
            await tester.pump();
          }
          final listed = {
            for (final key in rowsListed(tester))
              key.substring('shortcut-row-'.length),
          }.intersection(ids);
          expect(seen, listed, reason: '${shelf.name}: every row laid out');
        }
      }
    }

    // ⛔ONE SCREEN IS ENOUGH: 878 wide. Its width share — under 439, half
    // its width — is under 520, so the window stands at exactly its least —
    // 520, or what its widest row needs — and every row is laid out at the
    // narrowest it ever is. A wider screen only widens the window
    // (max(least, share) ≥ least), and a row's name is its room less its
    // keys, the keys no wider than min(0.6 · (row − face), room − 64): the
    // name only grows with the window. ↩️A 1366 × 768 pass beside it
    // doubled the time and pinned nothing more. 2400 tall: the window's
    // height share lets the list show a long page of rows at a time.
    for (final preset in ShortcutPreset.values) {
      for (final language in AppLanguage.values) {
        final held = '${preset.name} ${language.name}';
        testWidgets('⛔on a screen with the room ($held), no list scrolls '
            'sideways, and every name is one line and 64 wide or more — '
            'exactly 64 on the row the window widened for', (tester) async {
          final before = AppText.settings.value;
          addTearDown(() => AppText.settings.value = before);
          AppText.settings.value = AppLanguageSettings(
            programLanguage: language,
          );
          final bindings = await pump(
            tester,
            bindings: EditorShortcutBindings()..setPreset(preset),
            inTheAppsFaces: true,
          );
          await tester.binding.setSurfaceSize(const Size(878, 700));
          await tester.pump();
          final least = windowSize(tester).width;
          await tester.binding.setSurfaceSize(const Size(878, 2400));
          await tester.pump();
          final window = windowSize(tester).width;
          expect(
            window,
            least,
            reason: '⛔premise: 2400 tall, the window is as wide as its '
                'least still',
          );
          final names = <String, double>{};
          await everyRow(
            tester,
            bindings,
            shelfLaid: (shelf) => expect(
              sideways(tester).maxScrollExtent,
              0,
              reason: '$held, ${shelf.name}: the list does not scroll '
                  'sideways',
            ),
            each: (id, row, view) {
              final name = nameOf(row);
              names[id] = name.size.width;
              expect(linesOf(name), 1, reason: '$held, $id: one line');
              final button =
                  within(
                        row,
                        (widget) =>
                            widget.key ==
                            ValueKey<String>('shortcut-reset-$id'),
                      ).renderObject!
                      as RenderBox;
              final reset = button.localToGlobal(Offset.zero) & button.size;
              expect(
                reset.left >= view.left && reset.right <= view.right,
                isTrue,
                reason: '$held, $id: its buttons in the view',
              );
            },
          );
          final narrowest = names.values.reduce(math.min);
          expect(
            narrowest,
            window > 520
                ? closeTo(floor, 0.01)
                : greaterThanOrEqualTo(floor - 0.01),
            reason: '$held: the narrowest name (window $window, '
                '${names.length} rows)',
          );
        });
      }
    }

    // The 400 the card names (「앱 약 400 px」), in the Anicel preset.
    // ↩️Clip Studio's longer name overflowed the line of the preset and the
    // boards there in English and French — that line, not the list, and not
    // this card's: its own card's pin is `the line of the preset and the
    // boards`.
    testWidgets('⛔where the window is narrower than its rows need, the list '
        'scrolls sideways and nothing overflows — a name still exactly 64 '
        'beside its widest key, which stands whole', (tester) async {
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      const turnRight = EditorActionIds.canvasRotateCw;
      const caret = SingleActivator(LogicalKeyboardKey.caret);
      final widest = <(List<SingleActivator>, TouchGesture?)>[
        // A pill: the widest of the row.
        (
          const [
            SingleActivator(
              LogicalKeyboardKey.f12,
              control: true,
              shift: true,
              alt: true,
            ),
          ],
          null,
        ),
        // The gesture's chip.
        (const [caret], TouchGesture.threeFingerLongPress),
        // One narrow pill, the hand after it: the two would stand on one
        // line in their share of the row, but the name's floor folds them.
        (const [caret], null),
      ];
      for (final language in AppLanguage.values) {
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
        await tester.pumpWidget(const SizedBox());
        final bindings = await pump(
          tester,
          bindings: EditorShortcutBindings()..setPreset(ShortcutPreset.anicel),
          inTheAppsFaces: true,
        );
        await tester.binding.setSurfaceSize(const Size(878, 700));
        await tester.pump();
        final needed = windowSize(tester).width;
        await tester.binding.setSurfaceSize(const Size(400, 700));
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${language.name}: nothing overflows',
        );
        expect(
          windowSize(tester).width,
          lessThan(needed),
          reason: '⛔premise: a window narrower than its rows need',
        );
        expect(
          sideways(tester).maxScrollExtent,
          greaterThan(0),
          reason: '${language.name}: the list scrolls sideways',
        );

        final label = actionLabelOf(bindings.definitionFor(turnRight)!);
        await tester.enterText(search, label);
        final row = find.byKey(
          const ValueKey<String>('shortcut-row-$turnRight'),
        );
        for (final (keys, touch) in widest) {
          bindings
            ..setActivators(turnRight, keys)
            ..setTouchGesture(turnRight, touch);
          await tester.pump();
          final held = '${language.name}, $keys $touch';
          expect(tester.takeException(), isNull, reason: held);
          expect(
            rowsListed(tester),
            ['shortcut-row-$turnRight'],
            reason: '⛔premise: the row alone, so the list is its width',
          );
          expect(
            nameOf(tester.element(row)).size.width,
            closeTo(floor, 0.01),
            reason: '$held: the name at its floor',
          );
          for (final chip in find
              .descendant(of: row, matching: find.byType(RawChip))
              .evaluate()) {
            final box = chip.renderObject! as RenderBox;
            expect(
              box.size.width,
              greaterThanOrEqualTo(
                box.getMaxIntrinsicWidth(double.infinity) - 0.01,
              ),
              reason: '$held: a key stands whole',
            );
          }
        }
      }
    });
  });

  // 🗣️the-shortcut-windows-heading-overflows-in-a-narrow-app (found
  // 2026-12-15 during two-chips-fold-a-shortcut-name-into-three-lines; the
  // user's law there, -Q3 b 「창의 최소 폭을 줄들이 서는 폭으로」): the line of
  // the preset and the boards is laid as a row of the list — the preset's
  // name cut down to 64, the line scrolling sideways under that.
  group('the line of the preset and the boards', () {
    /// The user's number (「이름 바닥 64」), written here as the rows' pin
    /// writes it.
    const floor = 64.0;
    final presetButton = find.byKey(const ValueKey<String>('shortcut-preset'));

    /// The line itself: the box it scrolls sideways in under its least.
    final line = find
        .ancestor(of: presetButton, matching: find.byType(OverflowScrollers))
        .first;

    /// Whether a press in [control]'s middle reaches it, once it is brought
    /// into view.
    Future<bool> reached(WidgetTester tester, Finder control) async {
      await tester.ensureVisible(control);
      await tester.pump();
      final box = tester.renderObject<RenderBox>(control);
      final hits = tester.hitTestOnBinding(
        box.localToGlobal(box.size.center(Offset.zero)),
      );
      return hits.path.any((entry) => entry.target == box);
    }

    // The app 878 wide is a screen with the room (`a row's name keeps 64`
    // says why one is enough); 400 is the card's, where Clip Studio's name
    // overflowed; 300 is under the line's least in every preset whose name
    // is cut there, so it scrolls and the name stands at exactly its floor.
    for (final preset in ShortcutPreset.values) {
      testWidgets('⛔(${preset.name}) in every language nothing overflows, '
          'every control on the line is reached, and the preset\'s name '
          'stands whole with the room, cut to no less than 64 without it', (
        tester,
      ) async {
        final before = AppText.settings.value;
        addTearDown(() => AppText.settings.value = before);
        for (final language in AppLanguage.values) {
          AppText.settings.value = AppLanguageSettings(
            programLanguage: language,
          );
          await tester.pumpWidget(const SizedBox());
          await pump(
            tester,
            bindings: EditorShortcutBindings()..setPreset(preset),
            inTheAppsFaces: true,
          );
          for (final app in const [878.0, 400.0, 300.0]) {
            final held = '${language.name}, app $app';
            await tester.binding.setSurfaceSize(Size(app, 700));
            await tester.pump();
            expect(tester.takeException(), isNull, reason: held);
            final name = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: presetButton,
                matching: find.byType(EllipsisText),
              ),
            );
            final whole = name.getMaxIntrinsicWidth(double.infinity);
            final least = math.min(whole, floor);
            expect(
              name.size.width,
              switch (app) {
                878.0 => closeTo(whole, 0.01),
                400.0 => greaterThanOrEqualTo(least - 0.01),
                _ => closeTo(least, 0.01),
              },
              reason: '$held: the name (whole $whole)',
            );
            // The room the boards leave is the name's to be cut in, not the
            // chip's to stand anywhere in: with the room the chip stands at
            // the line's start, where it stood before the line was cut.
            if (app == 878.0) {
              expect(
                tester.getRect(presetButton).left,
                closeTo(tester.getRect(line).left, 0.01),
                reason: '$held: the preset at the line\'s start',
              );
            }
            for (final control in [
              presetButton,
              for (final board in KeyboardBoard.values)
                find.byKey(
                  ValueKey<String>('shortcut-board-pick-${board.name}'),
                ),
            ]) {
              expect(
                await reached(tester, control),
                isTrue,
                reason: '$held: $control reached',
              );
            }
          }
        }
      });
    }
  });

  // 🗣️the-shortcut-window-reads-like-the-pros-Q4 a (유저 2026-12-13,
  // 「단축키는 A대로하자. 이쁘고 좋네」): two columns — the places and their
  // shelves on the left, the shelf picked on the right. ↩️One tree, every
  // shelf a fold shut when the window opened (유저 2026-10-08,
  // menu-rows-and-panels-are-shortcut-rows); the places' shelves are the
  // column now, and what folds in the list is a tool's own shelf.
  group('🗣️Q4 a: the places on the left, the shelf picked on the right', () {
    bool isOpen(WidgetTester tester, ShortcutShelf shelf) => tester
        .widget<LayerFoldTwirl>(
          find.byWidgetPredicate(
            (widget) =>
                widget is LayerFoldTwirl &&
                widget.name == 'shortcut-bundle-shelf-${shelf.name}',
          ),
        )
        .expanded;
    String heading(WidgetTester tester) => tester
        .widget<Text>(
          find.byKey(const ValueKey<String>('shortcut-list-heading')),
        )
        .data!;
    String nameOf(ShortcutShelf shelf) =>
        AppText.strings.shortcutShelfName(shelf.name, shelf.label);
    Color? fillOf(WidgetTester tester, ShortcutShelf shelf) =>
        (tester
                    .widget<Ink>(
                      find.descendant(
                        of: find.byKey(
                          ValueKey<String>('shortcut-shelf-pick-${shelf.name}'),
                        ),
                        matching: find.byType(Ink),
                      ),
                    )
                    .decoration!
                as ShapeDecoration)
            .color;

    testWidgets('it opens on 캔버스 › 도구: its rows listed, and it alone in '
        'the accent in the column', (tester) async {
      final bindings = await pump(tester);
      expect(heading(tester), '${nameOf(ShortcutShelf.canvas)} › '
          '${nameOf(ShortcutShelf.tools)}');
      expect(
        rowsListed(tester),
        contains('shortcut-row-${EditorActionIds.toolBrush}'),
      );
      expect(
        rowsListed(tester).every(
          (key) => bindings.definitions
              .singleWhere((row) => key == 'shortcut-row-${row.id}')
              .shelf
              .path
              .contains(ShortcutShelf.tools),
        ),
        isTrue,
      );
      expect(fillOf(tester, ShortcutShelf.tools)!.a, greaterThan(0));
      expect(fillOf(tester, ShortcutShelf.blendModes), Colors.transparent);
    });

    testWidgets('a shelf pressed in the column is the list\'s — its rows and '
        'no other shelf\'s — and the search lets go', (tester) async {
      final bindings = await pump(tester);
      await tester.enterText(search, 'zzzz');
      await tester.pump();
      expect(rowsListed(tester), isEmpty, reason: '⛔premise');

      await pick(tester, ShortcutShelf.blendModes);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(rowsListed(tester), [
        for (final row in bindings.definitions)
          if (row.shelf == ShortcutShelf.blendModes) 'shortcut-row-${row.id}',
      ]);
      expect(heading(tester), endsWith(nameOf(ShortcutShelf.blendModes)));
    });

    testWidgets('each shelf in the column says how many actions stand on it',
        (tester) async {
      final bindings = await pump(tester);
      for (final shelf in [ShortcutShelf.tools, ShortcutShelf.layerHeader]) {
        final count = bindings.definitions
            .where((row) => row.shelf.path.contains(shelf))
            .length;
        expect(count, greaterThan(0), reason: '⛔premise: ${shelf.name}');
        final pickRow = find.byKey(
          ValueKey<String>('shortcut-shelf-pick-${shelf.name}'),
        );
        await bringIntoColumn(tester, pickRow);
        expect(
          find.descendant(of: pickRow, matching: find.text('$count')),
          findsOneWidget,
          reason: shelf.name,
        );
      }
    });

    testWidgets('a shelf\'s rows stand together in its list — though the '
        'registry holds them in two places', (tester) async {
      final bindings = await pump(tester);
      final shelves = [for (final row in bindings.definitions) row.shelf];
      // ⛔premise: a shelf of no shelves whose rows the registry holds apart.
      final apart = shelves.toSet().firstWhere(
        (shelf) =>
            shelf.shelves.isEmpty &&
            shelf.tool == null &&
            shelves.lastIndexOf(shelf) - shelves.indexOf(shelf) >=
                shelves.where((each) => each == shelf).length,
      );
      await pick(tester, apart.path[1]);
      final members = [
        for (final row in bindings.definitions)
          if (row.shelf == apart) 'shortcut-row-${row.id}',
      ];
      final keys = listed(tester);
      final first = keys.indexOf(members.first);
      expect(keys.sublist(first, first + members.length), members);
    });

    // 🗣️F-580 (유저 2026-11-10): 「캔버스-도구에 도구 있고, 그 밑에 해당 도구의
    // 세부도구 … 도구-세부도구-도구-세부도구 순으로 있는게 알기쉬움」 — a
    // tool's row, then a step in what is that tool's: its tiles in the tool
    // library's order, then its own shelf. ↩️「세부 도구」 was one shelf of
    // every tool's tiles, its rows before the tool library's shelves (F-560).
    group('under 도구, a tool\'s own stand a step in under its row', () {
      Future<(EditorShortcutBindings, List<String>)> openTools(
        WidgetTester tester,
      ) async {
        final bindings = await pump(tester);
        // Tall enough that every row of 도구 is laid out at once.
        await tester.binding.setSurfaceSize(const Size(900, 3600));
        await tester.pump();
        return (bindings, listed(tester));
      }

      String rowKeyOf(String id) => 'shortcut-row-$id';

      testWidgets('a tool\'s tiles right under its row, in the tool '
          'library\'s order', (tester) async {
        final (bindings, keys) = await openTools(tester);
        for (final (id, group) in [
          (EditorActionIds.toolSelect, CanvasTool.select),
          (EditorActionIds.toolCut, CanvasTool.cut),
          (EditorActionIds.toolFill, CanvasTool.fill),
          (EditorActionIds.toolTransform, CanvasTool.move),
        ]) {
          final tiles = [
            for (final tile in subToolTilesOf(group))
              rowKeyOf(
                bindings.definitions
                    .singleWhere((row) => row.toolPress == tile.press)
                    .id,
              ),
          ];
          expect(tiles, isNotEmpty, reason: '⛔premise: $id has tiles');
          final at = keys.indexOf(rowKeyOf(id));
          expect(at, isNot(-1), reason: id);
          expect(keys.sublist(at + 1, at + 1 + tiles.length), tiles);
        }
      });

      testWidgets('a tool\'s own shelf right under its row, open', (
        tester,
      ) async {
        final (_, keys) = await openTools(tester);
        for (final (id, shelf) in [
          (EditorActionIds.toolText, ShortcutShelf.texts),
          (EditorActionIds.toolGuide, ShortcutShelf.guides),
        ]) {
          expect(
            keys[keys.indexOf(rowKeyOf(id)) + 1],
            headingKeyOf(shelf),
            reason: id,
          );
          expect(isOpen(tester, shelf), isTrue, reason: shelf.name);
        }
      });

      testWidgets('every row of 도구 stands once — a tile no tool lists is '
          'not lost', (tester) async {
        final (bindings, opened) = await openTools(tester);
        for (final row in bindings.definitions) {
          if (row.shelf.path.contains(ShortcutShelf.tools) &&
              row.brushPress == null) {
            expect(
              opened.where((key) => key == rowKeyOf(row.id)),
              hasLength(1),
              reason: row.id,
            );
          }
        }
      });

      testWidgets('a tile\'s words start where its tool\'s shelf\'s do — one '
          'step in from its tool\'s — and a shelf\'s rows\' where its own '
          'do', (tester) async {
        final (bindings, _) = await openTools(tester);
        Future<double> leftOf(String key, Finder words) async {
          await wheelTo(
            tester,
            'shortcut-action-list',
            find.byKey(ValueKey<String>(key)),
          );
          return tester.getRect(
            find.descendant(
              of: find.byKey(ValueKey<String>(key)),
              matching: words,
            ),
          ).left;
        }

        Future<double> wordsOfRow(String id) => leftOf(
          rowKeyOf(id),
          find.text(actionLabelOf(bindings.definitionFor(id)!)),
        );
        Future<double> wordsOfHeading(ShortcutShelf shelf) =>
            leftOf(headingKeyOf(shelf), find.anyText());

        final cut = await wordsOfRow(EditorActionIds.toolCut);
        final stamp = await wordsOfRow(EditorActionIds.toolCutStamp);
        final texts = await wordsOfHeading(ShortcutShelf.texts);
        final deleteText = await wordsOfRow(EditorActionIds.textDeleteText);
        expect(stamp, texts);
        expect(stamp, greaterThan(cut));
        expect(deleteText, texts);
      });
    });

    testWidgets('what the search finds is listed, wherever it stands; let go, '
        'the shelf picked is the list\'s again', (tester) async {
      final bindings = await pump(tester);
      final elsewhere = bindings.definitions.firstWhere(
        (row) => !row.shelf.path.contains(ShortcutShelf.tools),
      );
      await tester.enterText(search, actionLabelOf(elsewhere));
      await tester.pump();
      expect(rowsListed(tester), contains('shortcut-row-${elsewhere.id}'));
      expect(
        fillOf(tester, ShortcutShelf.tools),
        Colors.transparent,
        reason: 'no shelf is the list\'s while it is searched',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('shortcut-filter-clear')),
      );
      await tester.pump();
      expect(rowsListed(tester), contains(
        'shortcut-row-${EditorActionIds.toolBrush}',
      ));
      expect(fillOf(tester, ShortcutShelf.tools)!.a, greaterThan(0));
    });

    testWidgets('a search for a shelf\'s name finds every row it holds, on '
        'the shelves under it too', (tester) async {
      final bindings = await pump(tester);
      await tester.enterText(search, ShortcutShelf.timeline.label);
      await tester.pump();
      const shelf = ShortcutShelf.cutPill;
      for (final row in bindings.definitions.where((r) => r.shelf == shelf)) {
        expect(
          listed(tester),
          contains('shortcut-row-${row.id}'),
          reason: row.id,
        );
      }
    });
  });

  // 🗣️유저 2026-10-09 (shortcut-presets-anicel-and-clip-studio): 「항목 접게
  // 만든거 좋은데 펼치는거랑 스크롤바랑 겹치는건지 안열림. 그냥 그 줄 누르면
  // 열리도록. 그러고 접기펼치기버튼은 항목 글자 왼쪽에 두도록. 다만 물론
  // 누르는건 그 항목 전체니까 접기펼치기 위젯은 그냥 보이기만할뿐인것임」.
  group('a fold is its whole row, its twirl left of its words', () {
    Finder headingOf(ShortcutShelf shelf) =>
        find.byKey(ValueKey<String>(headingKeyOf(shelf)));
    Finder wordsOf(Finder row) =>
        find.descendant(of: row, matching: find.anyText());
    const shelf = ShortcutShelf.texts;
    final under = find.byKey(
      const ValueKey<String>('shortcut-row-${EditorActionIds.textDeleteText}'),
    );

    Future<void> showTexts(WidgetTester tester) async {
      await pump(tester);
      await tester.binding.setSurfaceSize(const Size(900, 3600));
      await tester.pump();
    }

    testWidgets('pressing a heading\'s WORDS shuts it, and pressing its far '
        'end opens it — the end the list\'s scrollbar runs by', (
      tester,
    ) async {
      await showTexts(tester);
      expect(under, findsOneWidget, reason: '⛔premise: open');

      await tester.tap(wordsOf(headingOf(shelf)));
      await tester.pump();
      expect(under, findsNothing);

      final row = tester.getRect(headingOf(shelf));
      await tester.tapAt(Offset(row.right - 40, row.center.dy));
      await tester.pump();
      expect(under, findsOneWidget);
    });

    testWidgets('the twirl stands left of the words, and only shows', (
      tester,
    ) async {
      await showTexts(tester);
      expect(
        tester.getRect(twirlOf(shelf)).right,
        lessThanOrEqualTo(tester.getRect(wordsOf(headingOf(shelf))).left),
      );
      expect(
        tester
            .widget<LayerFoldTwirl>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is LayerFoldTwirl &&
                    widget.name == 'shortcut-bundle-shelf-${shelf.name}',
              ),
            )
            .onToggle,
        isNull,
      );
    });
  });

  testWidgets('recording waits past a modifier pressed alone, then takes the '
      'chord it modifies', (tester) async {
    // The same question the playback gate asks (`isModifierKey`): a key
    // that modifies another is not one to bind by itself.
    final bindings = await pump(tester);
    final id = bindings.definitions.first.id;
    await openShelvesOf(tester, bindings, id);

    await tester.tap(find.byKey(ValueKey<String>('shortcut-record-$id')));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('shortcut-recording-hint')),
      findsOneWidget,
      reason: 'Ctrl alone is not a key to bind — still recording',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    // The ⌨ records one key more, after the row's own (I-204).
    final recorded = bindings.activatorsFor(id).last;
    expect(recorded.trigger, LogicalKeyboardKey.f9);
    expect(recorded.control, isTrue);
  });


  // 🗣️F-603 (유저 2026-11-16): 「단축키등록시 alt나 컨트롤키를 눌러도
  // 단축키등록안됨. 다 가능하게」.
  group('🗣️F-603: modifiers alone are a key', () {
    const pan = EditorActionIds.canvasPanHold;

    Future<EditorShortcutBindings> recording(
      WidgetTester tester,
      String id,
    ) async {
      final bindings = await pump(tester);
      await openShelvesOf(tester, bindings, id);
      // A row with no key, so the key recorded is its one — the ⌨ records
      // one MORE (I-204).
      await tester.tap(find.byKey(ValueKey<String>('shortcut-unassign-$id')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey<String>('shortcut-record-$id')));
      await tester.pump();
      return bindings;
    }

    Finder hint() =>
        find.byKey(const ValueKey<String>('shortcut-recording-hint'));

    testWidgets('🚨Alt pressed and let go with nothing else is the key of a '
        'held row', (tester) async {
      final bindings = await recording(tester, pan);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(hint(), findsOneWidget, reason: 'it waits while Alt is down');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();

      expect(hint(), findsNothing);
      expect(
        bindings.activatorsFor(pan).map(singleActivatorLabel),
        ['Alt'],
      );
      expect(isModifiersAlone(bindings.activatorsFor(pan).single), isTrue);
    });

    testWidgets('modifiers held together are one key, whichever is let go '
        'first: Ctrl+Alt', (tester) async {
      final bindings = await recording(tester, pan);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();

      expect(
        bindings.activatorsFor(pan).map(singleActivatorLabel),
        ['Ctrl+Alt'],
      );
    });

    // Card a-held-modifiers-repeat-is-heard-as-a-press: on Windows a pen's
    // move lets go of Ctrl in the engine's record with the key still down.
    testWidgets('🚨a Ctrl the engine lets go of under a pen, the key still '
        'down, is not let go: the key pressed after it is the chord', (
      tester,
    ) async {
      ModifierKeys.debugWindowsKeyDown = (key) => key == vkControl;
      addTearDown(() => ModifierKeys.debugWindowsKeyDown = null);
      final bindings = await recording(tester, pan);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(hint(), findsOneWidget, reason: 'Ctrl is still down');

      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump();
      expect(
        bindings.activatorsFor(pan).map(singleActivatorLabel),
        ['Ctrl+F9'],
      );
    });

    testWidgets('a modifier that went down with a key is that chord, not the '
        'modifier alone', (tester) async {
      final bindings = await recording(tester, pan);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();

      expect(
        bindings.activatorsFor(pan).map(singleActivatorLabel),
        ['Alt+F9'],
      );
    });

    // 🗣️F-714-Q4 a: a tool asks whether its modifier's keys are held.
    testWidgets('a tool modifier\'s row takes modifiers alone — a key past '
        'them is none, and the row waits on', (tester) async {
      const constrain = EditorActionIds.constrainModifier;
      final bindings = await pump(tester);
      // Its shelf stands under 도구's rows: the row is found by its name.
      await tester.enterText(
        search,
        bindings.definitionFor(constrain)!.label,
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('shortcut-unassign-$constrain')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('shortcut-record-$constrain')),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(hint(), findsOneWidget, reason: 'still waiting');
      expect(bindings.activatorsFor(constrain), isEmpty);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(hint(), findsNothing);
      expect(
        bindings.activatorsFor(constrain).map(singleActivatorLabel),
        ['Ctrl'],
      );
    });

    testWidgets('🗣️F-603-Q1 「뗐을 때」: a pressed row takes modifiers alone '
        'too — and one recorded after a chord hears that chord\'s Ctrl no '
        'more', (tester) async {
      const undo = EditorActionIds.undo;
      final bindings = await recording(tester, undo);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(hint(), findsNothing);
      expect(bindings.activatorsFor(undo).map(singleActivatorLabel), [
        'Ctrl',
      ]);
      expect(isModifiersAlone(bindings.activatorsFor(undo).single), isTrue);

      // A chord recorded, its Ctrl let go once the row has its key — and the
      // row recorded again: Ctrl alone is a press of its own all the same.
      // Recorded over the row's key, its pill pressed (I-204).
      Future<void> recordOver(String key) async {
        await tester.tap(
          find.byKey(ValueKey<String>('shortcut-key-$undo-$key')),
        );
        await tester.pump();
      }

      await recordOver('Ctrl');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(bindings.activatorsFor(undo).map(singleActivatorLabel), [
        'Ctrl+F9',
      ]);
      await recordOver('Ctrl+F9');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(bindings.activatorsFor(undo).map(singleActivatorLabel), [
        'Ctrl',
      ]);
    });
  });
  testWidgets('the ⌨ records one key more, and the reset restores', (
    tester,
  ) async {
    final bindings = await pump(tester);
    final id = bindings.definitions.first.id;
    final defaults = bindings.activatorsFor(id);
    await openShelvesOf(tester, bindings, id);

    await tester.tap(find.byKey(ValueKey<String>('shortcut-record-$id')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    // SingleActivator has no `==`: compare the trigger and the modifiers.
    expect(
      bindings.activatorsFor(id).map((a) => a.trigger),
      [...defaults.map((a) => a.trigger), LogicalKeyboardKey.f9],
      reason: 'its own keys kept (I-204)',
    );
    final recorded = bindings.activatorsFor(id).last;
    expect(recorded.trigger, LogicalKeyboardKey.f9);
    expect(recorded.control || recorded.shift || recorded.alt, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('shortcut-preset')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        ValueKey<String>('shortcut-preset-${bindings.preset.id}-reset'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<String>('shortcut-preset-reset-confirm-button'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      bindings.activatorsFor(id).map((a) => a.trigger),
      defaults.map((a) => a.trigger),
    );
  });

  // 🗣️I-204 (유저 2026-12-09): 「단축키 설정 두개이상 가능하게. 기존 단축키
  // 버튼은 새롭게 추가하는거고, 기존 단축키 변경은 해당 키 알약 눌러서
  // 바꿀수있게」.
  testWidgets('🗣️I-204: a key pill records a key in its own place, the ⌨ one '
      'more, and the row holds each key once', (tester) async {
    final bindings = await pump(tester);
    final id = bindings.definitions.first.id;
    await openShelvesOf(tester, bindings, id);
    bindings.setActivators(id, const [
      SingleActivator(LogicalKeyboardKey.f7),
      SingleActivator(LogicalKeyboardKey.f8),
    ]);
    await tester.pump();
    List<String> keys() =>
        bindings.activatorsFor(id).map(singleActivatorLabel).toList();
    Future<void> press(String keyValue, LogicalKeyboardKey key) async {
      await tester.tap(find.byKey(ValueKey<String>(keyValue)));
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    await press('shortcut-key-$id-F7', LogicalKeyboardKey.f9);
    expect(keys(), ['F9', 'F8'], reason: 'in its place');

    await press('shortcut-record-$id', LogicalKeyboardKey.f10);
    expect(keys(), ['F9', 'F8', 'F10'], reason: 'one more, after them');

    await press('shortcut-record-$id', LogicalKeyboardKey.f8);
    expect(keys(), ['F9', 'F8', 'F10'], reason: 'a key it holds adds none');

    await press('shortcut-key-$id-F10', LogicalKeyboardKey.f9);
    expect(keys(), ['F8', 'F9'], reason: 'the pill takes it, held once');
  });

  // 🗣️F-522 (유저 2026-11-01): 「키보드 단축키 모두초기화버튼, 현재 프리셋
  // 초기화로 바꾸고, 누르면 초기화하겟냐고 메시지창 띄우기. 그리고 할당 충돌하면
  // 해당 들어있는 항목 다 빨간강조색으로. 어디 들어있는건지 안보임. 패널 안
  // 빨간강조색만들고 미디어 빨간강조색만들고 이런식」.
  // 🗣️a-built-in-preset-resets-from-its-row (유저 2026-12-13): 「기본
  // 프리셋은 목록에서 리셋버튼 만들고싶어. 프리셋 출력 오른쪽에」, -Q2 b
  // (the user's own presets too), and the-shortcut-window-reads-like-the-
  // pros-Q3 a: the foot's reset went.
  group('🚨F-522 · a preset\'s reset on its row', () {
    const spare = SingleActivator(LogicalKeyboardKey.f20);

    List<LogicalKeyboardKey> keysOf(EditorShortcutBindings bindings, String id) =>
        [for (final each in bindings.activatorsFor(id)) each.trigger];

    Future<void> press(WidgetTester tester, Finder button) async {
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Finder resetOf(ShortcutLayout preset) =>
        find.byKey(ValueKey<String>('shortcut-preset-${preset.id}-reset'));

    /// [preset]'s row's reset, pressed from the list the window's preset
    /// button opens.
    Future<void> pressResetOf(
      WidgetTester tester,
      ShortcutLayout preset,
    ) async {
      await press(
        tester,
        find.byKey(const ValueKey<String>('shortcut-preset')),
      );
      await press(tester, resetOf(preset));
    }

    /// A key recorded while [preset] was in use, and the preset in use put
    /// back as it was.
    void recordUnder(
      EditorShortcutBindings bindings,
      ShortcutLayout preset,
      String id,
    ) {
      final inUse = bindings.preset;
      bindings
        ..setPreset(preset)
        ..setActivators(id, const [spare])
        ..setPreset(inUse);
    }

    testWidgets('the window\'s foot holds no reset — only Close', (
      tester,
    ) async {
      await pump(tester);

      expect(
        find.byKey(const ValueKey<String>('shortcut-preset-reset-button')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('shortcut-close-button')),
        findsOneWidget,
      );
    });

    for (final language in AppLanguage.values) {
      testWidgets('a row\'s reset is out on a preset nothing was recorded '
          'over, lit on one something was, and its window names THAT '
          'row\'s preset (${language.name})', (tester) async {
        final before = AppText.settings.value;
        addTearDown(() => AppText.settings.value = before);
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
        final bindings = await pump(tester, inTheAppsFaces: true);
        final strings = AppStrings.of(language);
        const other = ShortcutPreset.tvpaint;
        expect(bindings.preset, isNot(other), reason: '⛔premise');
        recordUnder(bindings, other, bindings.definitions.first.id);
        await tester.pump();

        await press(
          tester,
          find.byKey(const ValueKey<String>('shortcut-preset')),
        );
        // Out while nothing is recorded over the preset (F-583), and in the
        // accent while it is live, as every reset is (🗣️I-176-Q1: 「강조색 —
        // 리셋 법 하나」).
        final inUse = tester.appIconButton(resetOf(bindings.preset));
        expect(inUse.onPressed, isNull);
        expect(inUse.tooltip, strings.shortcutResetPreset);
        expect(
          tester.glyphInkOf(resetOf(bindings.preset)),
          isNot(AppColors.accent),
        );
        expect(tester.appIconButton(resetOf(other)).onPressed, isNotNull);
        expect(tester.glyphInkOf(resetOf(other)), AppColors.accent);

        await press(tester, resetOf(other));

        expect(
          find.text(
            strings.shortcutResetPresetBody(
              strings.shortcutPresetName(other.name, other.label),
            ),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('the reset asks first: cancelled nothing moves, and only the '
        'yes puts the keys back', (tester) async {
      final bindings = await pump(tester);
      final id = bindings.definitions.first.id;
      final defaults = keysOf(bindings, id);
      bindings.setActivators(id, const [spare]);
      await tester.pump();

      await pressResetOf(tester, bindings.preset);
      expect(
        find.byKey(const ValueKey<String>('shortcut-preset-reset-dialog')),
        findsOneWidget,
      );
      expect(keysOf(bindings, id), [spare.trigger], reason: 'not yet answered');

      await press(
        tester,
        find.byKey(
          const ValueKey<String>('shortcut-preset-reset-cancel-button'),
        ),
      );
      expect(keysOf(bindings, id), [spare.trigger]);

      await pressResetOf(tester, bindings.preset);
      await press(
        tester,
        find.byKey(
          const ValueKey<String>('shortcut-preset-reset-confirm-button'),
        ),
      );
      expect(keysOf(bindings, id), defaults);
    });

    testWidgets('a row\'s reset puts back THAT preset — the one in use keeps '
        'what was recorded over it', (tester) async {
      final bindings = await pump(tester);
      final id = bindings.definitions.first.id;
      final inUse = bindings.preset;
      const other = ShortcutPreset.tvpaint;
      recordUnder(bindings, other, id);
      bindings.setActivators(id, const [spare]);
      await tester.pump();

      await pressResetOf(tester, other);
      await press(
        tester,
        find.byKey(
          const ValueKey<String>('shortcut-preset-reset-confirm-button'),
        ),
      );

      expect(bindings.preset, inUse);
      expect(keysOf(bindings, id), [spare.trigger], reason: 'in use, kept');
      expect(bindings.resetChanges(other), isFalse);
      expect(bindings.resetChanges(inUse), isTrue);
    });

    testWidgets('a preset of the user\'s has the same reset, back to the keys '
        'it was made with (-Q2 b)', (tester) async {
      final bindings = await pump(tester);
      final id = bindings.definitions.first.id;
      final made = keysOf(bindings, id);
      final mine = bindings.duplicatePreset(bindings.preset, 'Mine');
      bindings.setActivators(id, const [spare]);
      await tester.pump();

      await pressResetOf(tester, mine);
      await press(
        tester,
        find.byKey(
          const ValueKey<String>('shortcut-preset-reset-confirm-button'),
        ),
      );

      expect(bindings.preset, mine);
      expect(keysOf(bindings, id), made);
    });

    /// The ink [key]'s words are written in.
    Color? inkOf(WidgetTester tester, String key) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.anyText(),
          ),
        )
        .style
        ?.color;

    /// The ink [shelf]'s name is written in, in the column of places (Q4 a)
    /// — beside it stands how many it holds.
    Color? pickInkOf(WidgetTester tester, ShortcutShelf shelf) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(
              ValueKey<String>('shortcut-shelf-pick-${shelf.name}'),
            ),
            matching: find.text(
              AppText.strings.shortcutShelfName(shelf.name, shelf.label),
            ),
          ),
        )
        .style
        ?.color;

    String placeKeyOf(ShortcutShelf place) => 'shortcut-place-${place.name}';

    Color red(WidgetTester tester) =>
        Theme.of(tester.element(search)).colorScheme.error;

    /// A row two shelves deep and a row of another place — the clash under
    /// test, and every fold over the first.
    (String, String) twoPlaces(EditorShortcutBindings bindings) {
      final deep = bindings.definitions.firstWhere(
        (row) => row.shelf.path.length > 1,
      );
      final other = bindings.definitions.firstWhere(
        (row) => row.shelf.path.first != deep.shelf.path.first,
      );
      return (deep.id, other.id);
    }

    /// The red on the way down to [id]'s row: its place's and its shelf's
    /// words in the column, then — that shelf picked — every heading over
    /// it in the list.
    Future<void> everyFoldOverTheRowIsRed(
      WidgetTester tester,
      EditorShortcutBindings bindings,
      String id,
    ) async {
      final color = red(tester);
      final path = shelfOf(bindings, id).path;
      final place = find.byKey(ValueKey<String>(placeKeyOf(path.first)));
      await bringIntoColumn(tester, place);
      expect(inkOf(tester, placeKeyOf(path.first)), color, reason: 'place');
      await pick(tester, path[1]);
      expect(pickInkOf(tester, path[1]), color, reason: path[1].name);
      for (final shelf in path.skip(2)) {
        await tester.ensureVisible(twirlOf(shelf));
        await tester.pump();
        expect(inkOf(tester, headingKeyOf(shelf)), color, reason: shelf.name);
      }
    }

    testWidgets('a clash of keys stands red on every fold over it, step by '
        'step down to its row, while the other places keep their ink', (
      tester,
    ) async {
      final bindings = await pump(tester);
      final (deep, other) = twoPlaces(bindings);
      final place = shelfOf(bindings, deep).path.first;
      final calm = ShortcutShelf.places.firstWhere(
        (each) =>
            each != place && each != shelfOf(bindings, other).path.first,
      );
      final accent = Theme.of(tester.element(search)).colorScheme.primary;
      await bringIntoColumn(
        tester,
        find.byKey(ValueKey<String>(placeKeyOf(place))),
      );
      expect(inkOf(tester, placeKeyOf(place)), accent, reason: '⛔premise');

      bindings
        ..setActivators(deep, const [spare])
        ..setActivators(other, const [spare]);
      await tester.pump();

      final otherPlace = shelfOf(bindings, other).path.first;
      await bringIntoColumn(
        tester,
        find.byKey(ValueKey<String>(placeKeyOf(otherPlace))),
      );
      expect(
        inkOf(tester, placeKeyOf(otherPlace)),
        red(tester),
        reason: 'both sides of the clash',
      );
      await bringIntoColumn(
        tester,
        find.byKey(ValueKey<String>(placeKeyOf(calm))),
      );
      expect(inkOf(tester, placeKeyOf(calm)), accent);
      await everyFoldOverTheRowIsRed(tester, bindings, deep);
      final row = find.byKey(ValueKey<String>('shortcut-row-$deep'));
      await tester.ensureVisible(row);
      await tester.pump();
      Color? rowInk() => tester
          .widget<Text>(
            find.descendant(
              of: row,
              matching: find.text(actionLabelOf(bindings.definitionFor(deep)!)),
            ),
          )
          .style
          ?.color;
      expect(rowInk(), red(tester));

      bindings.setActivators(other, const []);
      await tester.pump();
      expect(rowInk(), isNot(red(tester)), reason: 'it ended');
    });

    testWidgets('a clash of touch gestures stands red the same way', (
      tester,
    ) async {
      final bindings = await pump(tester);
      final (deep, other) = twoPlaces(bindings);
      for (final id in [deep, other]) {
        bindings.setTouchGesture(id, TouchGesture.values.last);
      }
      await tester.pump();
      expect(bindings.touchConflictedActionIds, containsAll([deep, other]));
      expect(bindings.conflictedActionIds, isEmpty, reason: '⛔premise');

      await everyFoldOverTheRowIsRed(tester, bindings, deep);
    });

    testWidgets('the red says what is under a fold, whatever the search '
        'shows of it', (tester) async {
      final bindings = await pump(tester);
      final (deep, other) = twoPlaces(bindings);
      bindings
        ..setActivators(deep, const [spare])
        ..setActivators(other, const [spare]);
      final place = shelfOf(bindings, deep).path.first;
      final calm = bindings.definitions.firstWhere(
        (row) => row.shelf.path.first == place && row.id != deep,
      );
      await tester.enterText(search, actionLabelOf(calm));
      await tester.pump();
      expect(
        actionLabelOf(bindings.definitionFor(deep)!),
        isNot(actionLabelOf(calm)),
        reason: '⛔premise: the search leaves the clash out',
      );

      await bringIntoColumn(
        tester,
        find.byKey(ValueKey<String>(placeKeyOf(place))),
      );
      expect(inkOf(tester, placeKeyOf(place)), red(tester));
    });
  });

  // F-230: the touch column picks from the shared list, 「없음」 first.
  testWidgets('a touch gesture is picked from the list, and 「none」 unbinds '
      'it', (tester) async {
    final bindings = await pump(tester);
    final id = bindings.definitions.first.id;
    final trigger = find.byKey(ValueKey<String>('shortcut-touch-$id'));
    await openShelvesOf(tester, bindings, id);

    Future<void> pick(String row) async {
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>('shortcut-touch-$id-$row')));
      await tester.pumpAndSettle();
    }

    final other = TouchGesture.values.firstWhere(
      (gesture) => gesture != bindings.touchGestureFor(id),
    );
    await pick(other.name);
    expect(bindings.touchGestureFor(id), other);
    await pick('none');
    expect(bindings.touchGestureFor(id), isNull);
  });

  // 🗣️F-318 (유저 2026-10-08): 「동일한 단축키 있을때 빨간 경고메시지가 영어로
  // 뜨고, 단축키 할당 해제 버튼같은게 없음」.
  group('🚨F-318', () {
    // A key no action ships with — a clash made here is these two rows'.
    const spare = SingleActivator(LogicalKeyboardKey.f20);
    final banner = find.byKey(
      const ValueKey<String>('shortcut-conflict-banner'),
    );
    final list = find.byKey(const ValueKey<String>('shortcut-action-list'));

    /// Whether the warning is SHOWN — its line is laid out either way.
    bool warns(WidgetTester tester) => tester
        .widget<Visibility>(
          find.ancestor(of: banner, matching: find.byType(Visibility)),
        )
        .visible;

    void speak(AppLanguage language) {
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
    }

    /// The first row with a key and no touch gesture — the plainest row
    /// there is, and at the top of the list.
    String aKeyedRow(EditorShortcutBindings bindings) => bindings.definitions
        .firstWhere(
          (row) =>
              bindings.activatorsFor(row.id).isNotEmpty &&
              bindings.touchGestureFor(row.id) == null,
        )
        .id;

    /// Two rows put on one key.
    (String, String) clash(EditorShortcutBindings bindings) {
      final [first, second, ...] = bindings.definitions;
      bindings
        ..setActivators(first.id, const [spare])
        ..setActivators(second.id, const [spare]);
      expect(bindings.conflictedActionIds, {first.id, second.id});
      return (first.id, second.id);
    }

    AppIconButton button(WidgetTester tester, String what, String id) =>
        tester.widget<AppIconButton>(
          find.byWidgetPredicate(
            (widget) =>
                widget is AppIconButton &&
                widget.keyValue == 'shortcut-$what-$id',
          ),
        );

    Future<void> tap(WidgetTester tester, String what, String id) async {
      await tester.tap(find.byKey(ValueKey<String>('shortcut-$what-$id')));
      await tester.pump();
    }

    for (final language in AppLanguage.values) {
      testWidgets('the warning for a shared key speaks the program language '
          '(${language.name}) — and its line is there before any key '
          'clashes, so the list does not move when it shows', (tester) async {
        speak(language);
        final bindings = await pump(tester, inTheAppsFaces: true);
        expect(warns(tester), isFalse, reason: 'nothing to warn of yet');
        expect(banner, findsOneWidget, reason: 'and its place is kept');
        final listBefore = tester.getRect(list);
        final lineBefore = tester.getRect(banner);
        expect(lineBefore.height, greaterThan(0));

        clash(bindings);
        await tester.pump();

        expect(warns(tester), isTrue);

        final words = AppStrings.of(language).shortcutConflictBanner;
        expect(tester.widget<Text>(banner).data, words);
        if (language != AppLanguage.en) {
          expect(
            words,
            isNot(AppStrings.of(AppLanguage.en).shortcutConflictBanner),
            reason: '⛔premise: the table has this language\'s sentence',
          );
        }
        expect(tester.getRect(banner), lineBefore);
        expect(tester.getRect(list), listBefore);
      });
    }

    testWidgets('a row\'s key is taken off by its own button — its default '
        'too — and the reset beside it brings the default back', (
      tester,
    ) async {
      final bindings = await pump(tester);
      final id = aKeyedRow(bindings);
      final defaults = [
        for (final activator in bindings.activatorsFor(id)) activator.trigger,
      ];
      await openShelvesOf(tester, bindings, id);
      final row = find.byKey(ValueKey<String>('shortcut-row-$id'));
      expect(
        find.descendant(of: row, matching: find.byType(ActionChip)),
        findsWidgets,
        reason: '⛔premise: the row shows its key',
      );
      expect(button(tester, 'reset', id).onPressed, isNull, reason: '⛔premise');

      await tap(tester, 'unassign', id);

      expect(bindings.activatorsFor(id), isEmpty);
      expect(
        bindings.isOverridden(id),
        isTrue,
        reason: '「no key」 is an answer the bindings keep',
      );
      expect(
        find.descendant(of: row, matching: find.byType(ActionChip)),
        findsNothing,
      );
      expect(
        button(tester, 'unassign', id).onPressed,
        isNull,
        reason: 'nothing left to take off',
      );

      await tap(tester, 'reset', id);
      expect(
        [for (final activator in bindings.activatorsFor(id)) activator.trigger],
        defaults,
      );
      expect(button(tester, 'unassign', id).onPressed, isNotNull);
    });

    testWidgets('taking the key off ends a recording under way for that row', (
      tester,
    ) async {
      final bindings = await pump(tester);
      final id = aKeyedRow(bindings);
      final hint = find.byKey(
        const ValueKey<String>('shortcut-recording-hint'),
      );
      await openShelvesOf(tester, bindings, id);
      await tap(tester, 'record', id);
      expect(hint, findsOneWidget, reason: '⛔premise');

      await tap(tester, 'unassign', id);

      expect(hint, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump();
      expect(bindings.activatorsFor(id), isEmpty, reason: 'nothing recorded');
    });

    testWidgets('a clash ends when one of its rows gives the key up', (
      tester,
    ) async {
      final bindings = await pump(tester);
      final (kept, given) = clash(bindings);
      await tester.pump();
      expect(warns(tester), isTrue, reason: '⛔premise');

      await openShelvesOf(tester, bindings, given);
      await tap(tester, 'unassign', given);

      expect(warns(tester), isFalse);
      expect(bindings.conflictedActionIds, isEmpty);
      expect(bindings.activatorsFor(kept).single.trigger, spare.trigger);
    });

    testWidgets('the button says what it does in the program language', (
      tester,
    ) async {
      speak(AppLanguage.ko);
      final bindings = await pump(tester);
      await openShelvesOf(tester, bindings, aKeyedRow(bindings));
      expect(
        button(tester, 'unassign', aKeyedRow(bindings)).tooltip,
        AppStrings.of(AppLanguage.ko).shortcutUnassign,
      );
    });

    // 🗣️I-158 (유저 2026-11-04): 「키 충돌하면 같은키를 쓰는 동작 있습니다
    // 옆에 대상 텍스트로 보여주게. 예를들어 올가미 채우기(Y) : 펜(Y) 이런식.
    // 여러개 충돌하면 해당 영역 버튼눌러서 리스트팝오버로 여러개 보여주게.
    // 그리고 추가로 펜(Y)이런식으로 이 텍스트를 버튼으로 만들어서, 이걸로
    // 할당하는 기능. 호버하면 설명 말한대로 툴팁으로 보여주고 그거
    // 버튼누르면 올가미채우기의 키가 사라지는식으로」.
    group('🗣️I-158: who clashes stands beside the warning', () {
      const another = SingleActivator(LogicalKeyboardKey.f19);
      final clashList = find.byKey(
        const ValueKey<String>('shortcut-clash-list'),
      );
      Finder keep(String id, SingleActivator key) => find.byKey(
        ValueKey<String>('shortcut-clash-keep-$id-${activatorKey(key)}'),
      );
      String nameOf(EditorShortcutBindings bindings, String id) =>
          actionLabelOf(bindings.definitionFor(id)!);
      List<String> keysOf(EditorShortcutBindings bindings, String id) => [
        for (final activator in bindings.activatorsFor(id))
          activatorKey(activator),
      ];

      testWidgets('a pair: each name with the key, on the warning\'s line '
          'after it — a button, and nothing there before', (tester) async {
        final bindings = await pump(tester);
        final [first, second, ...] = bindings.definitions;
        expect(keep(first.id, spare), findsNothing);

        clash(bindings);
        await tester.pump();

        final line = tester.getRect(banner);
        for (final row in [first, second]) {
          final name = keep(row.id, spare);
          expect(
            tester
                .widget<Text>(
                  find.descendant(of: name, matching: find.anyText()),
                )
                .data,
            labelWithKeys(
              nameOf(bindings, row.id),
              singleActivatorLabel(spare),
            ),
          );
          expect(tester.getRect(name).left, greaterThan(line.right));
          expect(
            tester.getRect(name).center.dy,
            closeTo(line.center.dy, line.height / 2),
          );
        }
        expect(
          tester.getRect(keep(second.id, spare)).left,
          greaterThan(tester.getRect(keep(first.id, spare)).right),
          reason: 'the pair reads along the line, in the registry\'s order',
        );
        expect(clashList, findsNothing);
      });

      testWidgets('a name pressed keeps the key on it alone, and the clash '
          'ends', (tester) async {
        final bindings = await pump(tester);
        final (first, second) = clash(bindings);
        await tester.pump();

        await tester.tap(keep(second, spare));
        await tester.pump();

        expect(keysOf(bindings, second), [activatorKey(spare)]);
        expect(keysOf(bindings, first), isEmpty);
        expect(warns(tester), isFalse);
      });

      testWidgets('hovered, a name says what its press does, in the program '
          'language', (tester) async {
        speak(AppLanguage.ko);
        final bindings = await pump(tester);
        final (first, second) = clash(bindings);
        await tester.pump();

        final strings = AppStrings.of(AppLanguage.ko);
        expect(
          tester
              .widget<AppTooltip>(
                find.ancestor(
                  of: keep(second, spare),
                  matching: find.byType(AppTooltip),
                ),
              )
              .message,
          strings.shortcutClashKeep(
            singleActivatorLabel(spare),
            nameOf(bindings, second),
            nameOf(bindings, first),
          ),
        );
        expect(
          strings.shortcutClashKeep('k', 'n', 'o'),
          isNot(AppStrings.of(AppLanguage.en).shortcutClashKeep('k', 'n', 'o')),
          reason: '⛔premise: the table has this language\'s sentence',
        );
      });

      testWidgets('more than one pair: a button named by their keys opens '
          'the list, a line a pair — and the list under the warning does '
          'not move', (tester) async {
        final bindings = await pump(tester);
        final listBefore = tester.getRect(list);
        final [a, b, c, d, ...] = [
          for (final row in bindings.definitions) row.id,
        ];
        bindings
          ..setActivators(a, const [spare])
          ..setActivators(b, const [spare])
          ..setActivators(c, const [another])
          ..setActivators(d, const [another]);
        await tester.pump();

        expect(keep(a, spare), findsNothing, reason: 'no pair stands alone');
        expect(
          tester.widget<PanelFlyoutButton>(clashList).label,
          '${singleActivatorLabel(spare)}, ${singleActivatorLabel(another)}',
        );
        expect(tester.getRect(list), listBefore);

        await tester.tap(clashList);
        await tester.pumpAndSettle();
        for (final (id, key) in [
          (a, spare),
          (b, spare),
          (c, another),
          (d, another),
        ]) {
          expect(keep(id, key), findsOneWidget, reason: id);
        }

        await tester.tap(keep(c, another));
        await tester.pump();
        expect(keysOf(bindings, c), [activatorKey(another)]);
        expect(keysOf(bindings, d), isEmpty);
        expect(
          keep(d, another),
          findsOneWidget,
          reason: 'the line stays up, and shows where the key went',
        );
        Color? inkOf(String id) => tester
            .widget<TextButton>(keep(id, another))
            .style
            ?.foregroundColor
            ?.resolve({});
        final colors = Theme.of(tester.element(keep(d, another))).colorScheme;
        expect(inkOf(c), colors.primary);
        expect(inkOf(d), colors.onSurfaceVariant);
      });

      testWidgets('one key on three actions is more than a pair', (
        tester,
      ) async {
        final bindings = await pump(tester);
        final [a, b, c, ...] = [
          for (final row in bindings.definitions) row.id,
        ];
        for (final id in [a, b, c]) {
          bindings.setActivators(id, const [spare]);
        }
        await tester.pump();

        expect(keep(a, spare), findsNothing);
        expect(
          tester.widget<PanelFlyoutButton>(clashList).label,
          singleActivatorLabel(spare),
        );
      });
    });
  });

  // 🗣️F-590 (user, 2026-11-15): 「키보드 단축키 창, 스크롤바랑 내부
  // 리셋버튼이랑 겹치니 스크롤바 확실하게 공간 주도록」.
  testWidgets('the list keeps its scrollbar in a lane of its own: beside '
      'the rows, and no bar over a row\'s reset button', (tester) async {
    // The app root's behaviour, as in the app: it lays its own bar over a
    // scrollable on a desktop, and that one must not come back here.
    await pump(tester, scrollBehavior: const AppScrollBehavior());
    // A shelf's name finds every row it holds, on the shelves under it too.
    await tester.enterText(search, ShortcutShelf.timeline.label);
    await tester.pump();

    final window = find.byKey(
      const ValueKey<String>('shortcut-settings-dialog'),
    );
    final rows = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey<String>('shortcut-action-list')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(
      rows.maxScrollExtent,
      greaterThan(0),
      reason: '⛔premise: the rows overflow the list',
    );

    // Two lanes: the column of places' (Q4 a), and this list's.
    expect(
      find.descendant(
        of: window,
        matching: find.byType(AppControllerScrollbar),
      ),
      findsNWidgets(2),
    );
    final bar = find.descendant(
      of: window,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is AppControllerScrollbar &&
            widget.controller.hasClients &&
            identical(widget.controller.position, rows),
      ),
    );
    expect(bar, findsOneWidget, reason: 'the lane is this list\'s');
    final lane = tester.getRect(bar);
    expect(lane.width, AppScrollbarLane.thin);

    final resets = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'shortcut-reset-',
          ),
    );
    expect(resets, findsWidgets, reason: '⛔premise: rows are on screen');
    for (final reset in resets.evaluate()) {
      final box = reset.renderObject! as RenderBox;
      expect(
        box.localToGlobal(box.size.bottomRight(Offset.zero)).dx,
        lessThanOrEqualTo(lane.left),
        reason: '${reset.widget.key}: clear of the lane',
      );
    }
    expect(
      find.descendant(of: window, matching: find.byType(PanelScrollbar)),
      findsNothing,
      reason: 'no second bar laid over the rows',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
