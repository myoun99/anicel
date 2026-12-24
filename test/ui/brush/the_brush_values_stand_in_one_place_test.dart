// 🗣️I-34 (유저 2026-10-18): 「상단띠 오른쪽에 있는 브러시 사이즈/불투명도 등
// 전체적인것들 그냥 캔버스 패널의 왼쪽 중앙 알약 만들어서 거기로 이동」, then
// 「그리고 기본값은 알약으로 두는걸 기본값으로. 그리고 이름도 브러시 값을
// 상단띠로로 바꾸자」.
//
// 🗣️the-brush-values-pill-stands-anywhere-Q1 (유저 2026-12-24): 「정확히는 캔버스
// 변 진짜 어디에나 자유롭게둠. 중앙쪽에 두려하면 스냅해서 제대로 중앙이
// 될수있도록 … 상단띠에도 빈공간에 둘수있음. 상단띠는 젤 지금의 젤 오른쪽이
// 스냅영역. 그렇게하고 패널설정에서 브러시를 상단띠로버튼 없앰 … 옮길때는
// 브러시바에서 배경위에 점선위젯 둬서, 그거 잡아끌어서 이동하는방식 …
// 스크롤도 없앨수있게하듯이, 브러시바도 패널설정에서 없애게 가능하도록」.
//
// THE BRUSH'S VALUES STAND IN ONE PLACE AT A TIME: by default the canvas's
// left edge, and wherever its grip carries them — along any edge, onto the
// top strip — or nowhere, where Settings › 패널 › 「브러시 막대」 puts them
// away; kept with the layout, and a reset of the layout bringing them back.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/brush_bar.dart';
import 'package:anicel/src/ui/brush/brush_bar_place.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/brush_value_group.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/vertical_writing_text.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/brush_values_on_strip.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settings_flyout.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

const pill = ValueKey<String>('canvas-brush-pill');
const row = 'menu-window-brush-bar';

/// The brush's value that wears the same key wherever it stands.
const parts = ['brush-tool-blend-menu-button'];

Finder inStrip(String key) => find.descendant(
  of: find.byType(EditorTopStrip),
  matching: find.byKey(ValueKey<String>(key)),
);

Finder inPill(String key) => find.descendant(
  of: find.byKey(pill),
  matching: find.byKey(ValueKey<String>(key)),
);

Future<void> pumpHome(
  WidgetTester tester, {
  WorkspaceLayoutStore? store,
}) async {
  await tester.pumpWidget(
    MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
  );
  await tester.pumpAndSettle();
}

/// Whether the drawer's row is marked — opened, read, and closed again.
Future<bool> rowMarked(WidgetTester tester) async {
  await openPanelsDrawer(tester);
  final item = find.byKey(const ValueKey<String>(row));
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  final marked = tester.booleanDotIn(item).value;
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  return marked;
}

/// The pill's bars' numbers, each in its readout above its bar (I-135).
const readouts = ['brush-pill-size-readout', 'brush-pill-opacity-readout'];

void expectInThePill(String why, {bool lying = false}) {
  expect(find.byKey(pill), findsOneWidget, reason: why);
  for (final key in [
    ...parts,
    // Lying, it is the strip's own row in a capsule.
    if (lying) ...['top-strip-size-bar', 'top-strip-opacity-bar'],
    if (!lying) ...[
      'brush-pill-size-bar',
      'brush-pill-opacity-bar',
      ...readouts,
    ],
  ]) {
    expect(inPill(key), findsOneWidget, reason: '$key — $why');
  }
  for (final key in [
    ...parts,
    'top-strip-size-bar',
    'top-strip-opacity-bar',
    'top-strip-brush-group-button',
  ]) {
    expect(inStrip(key), findsNothing, reason: '$key off the strip — $why');
  }
}

void expectOnTheStrip(String why) {
  expect(find.byKey(pill), findsNothing, reason: why);
  for (final key in readouts) {
    expect(find.byKey(ValueKey<String>(key)), findsNothing, reason: why);
  }
  for (final key in [
    ...parts,
    'top-strip-size-bar',
    'top-strip-opacity-bar',
  ]) {
    expect(inStrip(key), findsOneWidget, reason: '$key — $why');
  }
}

void main() {
  testWidgets('by default the canvas\'s pill holds them, on its left edge in '
      'the middle of its room, and the strip holds none', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpHome(tester);

    expectInThePill('the default');
    expect(await rowMarked(tester), isTrue, reason: 'the row says so');

    // Where it stands, against what the floor says covers it.
    final floor = tester.widget<CanvasFloorInsets>(
      find.byType(CanvasFloorInsets),
    );
    final shell = tester.getRect(
      find.byKey(const ValueKey<String>('canvas-editor-panel-shell')).first,
    );
    final seat = tester
        .getRect(find.byKey(const ValueKey<String>('canvas-edge-pill')))
        .shift(-shell.topLeft);
    expect(
      floor.insets.left,
      greaterThan(0),
      reason: '⛔premise: a rail is open on the left',
    );
    expect(
      seat.left,
      closeTo(floor.insets.left + 6, 0.01),
      reason: 'on the left edge, past the left rail beside it',
    );
    expect(
      seat.center.dy,
      closeTo((floor.insets.top + shell.height - floor.insets.bottom) / 2, 0.5),
      reason: 'in the middle of the edge that is seen',
    );
  });

  group('its grip carries it', () {
    final grip = find.byKey(const ValueKey<String>('brush-bar-grip'));
    final landing = find.byKey(const ValueKey<String>('brush-bar-landing'));
    final edgePill = find.byKey(const ValueKey<String>('canvas-edge-pill'));

    BrushBar barOf(WidgetTester tester) => tester
        .widget<EditorTopStrip>(find.byType(EditorTopStrip))
        .panelsMenu
        .brushBar;

    /// What of the canvas is seen, on the screen.
    Rect seenOf(WidgetTester tester) => tester
        .widget<CanvasFloorInsets>(find.byType(CanvasFloorInsets))
        .insets
        .deflateRect(
          tester.getRect(
            find.byKey(
              const ValueKey<String>('canvas-editor-panel-shell'),
            ).first,
          ),
        );

    Future<void> pumpWide(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpHome(tester);
    }

    /// Takes the grip and carries it to [to], still held.
    Future<TestGesture> carry(WidgetTester tester, Offset to) async {
      final gesture = await tester.startGesture(tester.getCenter(grip));
      await gesture.moveBy(const Offset(2, 2));
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      return gesture;
    }

    testWidgets('🎯to every edge: near its middle it lands in the middle, '
        'shown there before it is let go', (tester) async {
      await pumpWide(tester);
      for (final edge in [
        CanvasEdge.right,
        CanvasEdge.top,
        CanvasEdge.bottom,
        CanvasEdge.left,
      ]) {
        final seen = seenOf(tester);
        final sizes = BrushValuesPill.sizesIn(tester.element(edgePill));
        // The hand holds the bar by its start, half its length before the
        // middle — and ten pixels off it.
        final along =
            (edge.upright ? sizes.stood.height : sizes.lying.width) / 2 -
            BrushValuesPill.heldAt -
            10;
        final window = tester.getRect(
          find.byKey(
            const ValueKey<String>('canvas-editor-panel-shell'),
          ).first,
        );
        final gesture = await carry(tester, switch (edge) {
          CanvasEdge.left => Offset(seen.left + 20, seen.center.dy - along),
          CanvasEdge.right => Offset(seen.right - 20, seen.center.dy - along),
          CanvasEdge.top => Offset(window.center.dx - along, seen.top + 20),
          CanvasEdge.bottom => Offset(
            window.center.dx - along,
            seen.bottom - 20,
          ),
        });
        expect(landing, findsOneWidget, reason: '$edge');
        final shown = tester.getRect(landing);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(landing, findsNothing);
        expect(barOf(tester).place, BrushBarPlace.on(edge));
        final stands = tester.getRect(edgePill);
        expect(stands, rectMoreOrLessEquals(shown, epsilon: 0.01));
        if (edge.upright) {
          expect(stands.center.dy, closeTo(seen.center.dy, 0.5));
        } else {
          expect(stands.center.dx, closeTo(window.center.dx, 0.5));
        }
        expectInThePill('$edge', lying: !edge.upright);
      }
    });

    testWidgets('anywhere between: the grip stays under the hand', (
      tester,
    ) async {
      await pumpWide(tester);
      final seen = seenOf(tester);
      final to = Offset(seen.left + 40, seen.top + 14);
      final gesture = await carry(tester, to);
      await gesture.up();
      await tester.pumpAndSettle();
      final place = barOf(tester).place;
      expect(place.edge, CanvasEdge.top);
      expect(place.along, isNot(0.5));
      expect(tester.getCenter(grip).dx, closeTo(to.dx, 0.5));
    });

    testWidgets('🎯onto the top strip: near its right end it lands at the '
        'end, elsewhere in its empty part where the hand holds it — and back '
        'down to the canvas', (tester) async {
      await pumpWide(tester);
      final strip = tester.getRect(find.byType(EditorTopStrip));
      final whole = BrushValuesPill.sizesIn(
        tester.element(edgePill),
      ).lying.width;
      var gesture = await carry(
        tester,
        Offset(strip.right - whole, strip.center.dy),
      );
      expect(landing, findsOneWidget);
      final shown = tester.getRect(landing);
      await gesture.up();
      await tester.pumpAndSettle();
      expectOnTheStrip('let go there');
      expect(barOf(tester).place, const BrushBarPlace.strip());
      final atTheEnd = tester.getRect(
        inStrip('brush-tool-pressure-opacity'),
      );
      expect(atTheEnd.right, closeTo(shown.right, 0.5));
      expect(strip.right - atTheEnd.right, lessThan(12));

      final to = Offset(strip.left + 700, strip.center.dy);
      gesture = await carry(tester, to);
      await gesture.up();
      await tester.pumpAndSettle();
      expectOnTheStrip('let go in the middle of it');
      expect(tester.getCenter(grip).dx, closeTo(to.dx, 0.5));
      expect(
        tester.getRect(find.byKey(const ValueKey('project-tab-0'))).right,
        lessThan(tester.getRect(grip).left),
      );

      final seen = seenOf(tester);
      gesture = await carry(tester, Offset(seen.right - 10, seen.bottom - 60));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(barOf(tester).place.edge, CanvasEdge.right);
      expectInThePill('back on the canvas');
    });

    testWidgets('a strip with no room for the bars keeps the grip beside the '
        'button they are under', (tester) async {
      await tester.binding.setSurfaceSize(const Size(560, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpHome(tester);
      barOf(tester).stand(place: const BrushBarPlace.strip(0.4));
      await tester.pumpAndSettle();
      expect(inStrip('top-strip-brush-group-button'), findsOneWidget);
      final seen = seenOf(tester);
      final gesture = await carry(
        tester,
        Offset(seen.left + 10, seen.center.dy),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(barOf(tester).place.edge, CanvasEdge.left);
      expect(find.byKey(pill), findsOneWidget);
    });

    testWidgets('the bar\'s values are not its grip: a drag down the size bar '
        'sets the size and carries nothing', (tester) async {
      await pumpWide(tester);
      await tester.drag(inPill('brush-pill-size-bar'), const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(barOf(tester).place, BrushBarPlace.home);
    });
  });

  testWidgets('Settings › 패널 › 「브러시 막대」 puts the bar away, and again '
      'brings it back where it stood', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpHome(tester);
    await standBrushValuesOnStrip(tester);

    await tapPanelsDrawerRow(tester, row);
    expect(find.byKey(pill), findsNothing);
    expect(inStrip('top-strip-size-bar'), findsNothing);
    expect(await rowMarked(tester), isFalse);

    await tapPanelsDrawerRow(tester, row);
    expectOnTheStrip('the row brought them back');
    expect(await rowMarked(tester), isTrue);
  });

  group('the layout file', () {
    /// A layout file of its own, opened as the app opens.
    Future<WorkspaceLayoutStore> storeIn(WidgetTester tester) async {
      // Real file IO only inside runAsync — awaited on the fake clock a
      // testWidgets body runs on, createTemp never completes.
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('brush_values_place'),
      ))!;
      deleteAfterSessionEnds(directory);
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      return WorkspaceLayoutStore(
        filePath: '${directory.path}/workspace_layout.json',
      );
    }

    /// The payload once it says [saved] — the save is debounced 800 ms
    /// behind the last change; the write is real IO whose steps complete in
    /// real time and continue on the fake clock.
    Future<Map<String, Object?>> savedIn(
      WidgetTester tester,
      WorkspaceLayoutStore store,
      bool Function(Map<String, Object?> payload) saved,
    ) async {
      await tester.pump(const Duration(milliseconds: 900));
      Map<String, Object?>? payload;
      await settleAsync(tester, () async {
        payload = await tester.runAsync<Map<String, Object?>?>(store.load);
        return payload != null && saved(payload!);
      });
      return payload!;
    }

    testWidgets('keeps where the bar stands and whether it does — a restart '
        'stands it where it was left, and a reset of the layout brings it '
        'back to the left edge', (tester) async {
      final store = await storeIn(tester);
      await pumpHome(tester, store: store);

      await standBrushValuesOnStrip(
        tester,
        place: const BrushBarPlace.on(CanvasEdge.right, 0.25),
      );
      await savedIn(
        tester,
        store,
        (payload) => (payload['brushBar'] as Map?)?['edge'] == 'right',
      );

      // A restart: the old workspace goes, a new one reads the same file.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpHome(tester, store: store);
      BrushBar bar() => tester
          .widget<EditorTopStrip>(find.byType(EditorTopStrip))
          .panelsMenu
          .brushBar;
      await settleAsync(tester, () => bar().place != BrushBarPlace.home);
      expect(bar().place, const BrushBarPlace.on(CanvasEdge.right, 0.25));
      expect(bar().shown, isTrue);

      await tapPanelsDrawerRow(tester, row);
      await savedIn(
        tester,
        store,
        (payload) => payload['brushBarHidden'] == true,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpHome(tester, store: store);
      await settleAsync(tester, () => !bar().shown);
      await tester.pumpAndSettle();
      expect(find.byKey(pill), findsNothing);

      await tapPanelsDrawerRow(tester, 'menu-window-reset-layout');
      expectInThePill('the reset');
      expect(bar().place, BrushBarPlace.home);
    });

    testWidgets('of a build before the bar moved stands it on the strip\'s '
        'end where it said so', (tester) async {
      final store = await storeIn(tester);
      await pumpHome(tester, store: store);
      await standBrushValuesOnStrip(tester);
      final payload = await savedIn(
        tester,
        store,
        (payload) => (payload['brushBar'] as Map?)?['edge'] == 'strip',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => store.save(
          {...payload, 'brushValuesOnStrip': true}
            ..remove('brushBar')
            ..remove('brushBarHidden'),
        ),
      );

      await pumpHome(tester, store: store);
      await settleAsync(tester, () => !tester.any(find.byKey(pill)));
      await tester.pumpAndSettle();
      expectOnTheStrip('the restored layout');
    });
  });

  testWidgets('its size is known before it is laid out — stood and lying, at '
      'twice the OS text too: where it stands is', (
    tester,
  ) async {
    final brushTool = ValueNotifier(BrushToolState.defaults);
    addTearDown(brushTool.dispose);
    final bar = BrushBar();
    addTearDown(bar.dispose);
    await tester.binding.setSurfaceSize(const Size(1600, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final scale in [1.0, 2.0]) {
      for (final stood in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(1600, 1600),
                textScaler: TextScaler.linear(scale),
              ),
              child: Material(
                child: Center(
                  child: BrushValuesPill(
                    brushTool: brushTool,
                    bar: bar,
                    stood: stood,
                  ),
                ),
              ),
            ),
          ),
        );
        final sizes = BrushValuesPill.sizesIn(
          tester.element(find.byType(BrushValuesPill)),
        );
        final own = stood ? sizes.stood : sizes.lying;
        final laid = tester.getSize(find.byKey(pill));
        expect(laid.width, closeTo(own.width, 0.01), reason: '$stood $scale');
        expect(laid.height, closeTo(own.height, 0.01), reason: '$stood $scale');
        expect(
          tester.getCenter(find.byKey(const ValueKey('brush-bar-grip'))) -
              tester.getTopLeft(find.byKey(pill)),
          stood
              ? offsetMoreOrLessEquals(
                  Offset(laid.width / 2, BrushValuesPill.heldAt),
                )
              : offsetMoreOrLessEquals(
                  Offset(BrushValuesPill.heldAt, laid.height / 2),
                ),
        );
      }
    }
  });

  testWidgets('the pill as it was drawn (시안 판 6; I-135-Q1 a): as wide as '
      'its numbers, every part 20 across and centred in it, the two bars one '
      'length — each without its name — and the blend as long as their '
      'tracks, written down it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpHome(tester);

    // The pill as DRAWN is the size it lays itself out at (`getSize`), not
    // the one it is shown at: a room shorter than the pill shows the whole
    // pill smaller (the panel's pin 'a panel shorter than the left pill
    // gets the whole pill, …'), and this window's default layout is such a
    // room — 405 for a pill 494 tall (measured 2026-10-19, on the commit
    // that wrote this pin too).
    // ↩️28 until its numbers stood over its bars (I-135): as wide as they
    // are, and the ring's pixel either side — 37 in the app's face
    // (`the_brush_pill_writes_its_numbers_above_its_bars_test`).
    expect(
      tester.getSize(find.byKey(pill)).width,
      tester.getSize(inPill(readouts.first)).width + 2,
    );
    final box = tester.getRect(find.byKey(pill));
    Size part(String key) => tester.getSize(inPill(key));
    for (final key in [
      ...parts,
      'brush-pill-size-bar',
      'brush-pill-opacity-bar',
    ]) {
      expect(
        tester
            .getSize(
              key.endsWith('-bar')
                  ? find.descendant(
                      of: inPill(key),
                      matching: find.byType(FieldSliderTrack),
                    )
                  : inPill(key),
            )
            .width,
        20,
        reason: '$key across',
      );
      expect(
        tester.getRect(inPill(key)).center.dx,
        closeTo(box.center.dx, 0.01),
        reason: '$key centred',
      );
    }
    final size = part('brush-pill-size-bar');
    expect(part('brush-pill-opacity-bar').height, size.height);
    for (final (bar, name) in [
      ('brush-pill-size-bar', AppText.strings.brSize),
      ('brush-pill-opacity-bar', AppText.strings.brOpacity),
    ]) {
      expect(
        find.descendant(of: inPill(bar), matching: find.text(name)),
        findsNothing,
        reason: '$bar: the number alone (I-34-Q3 「숫자만」)',
      );
    }
    expect(
      part('brush-tool-blend-menu-button').height,
      size.height - FieldSlider.readoutHandsReach,
    );
    expect(
      find.descendant(
        of: inPill('brush-tool-blend-menu-button'),
        matching: find.byType(VerticalWritingText),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(pill), matching: find.byType(Divider)),
      findsOneWidget,
      reason: 'the rule between the blend and the bars lies across',
    );

    // The eraser's blend is the same button, dimmed on its one mode (F-442).
    await tester.tap(find.byKey(const ValueKey<String>('tool-eraser-button')));
    await tester.pumpAndSettle();
    final dimmed = inPill('brush-tool-blend-menu-button');
    expect(tester.widget<BrushBlendModeButton>(dimmed).enabled, isFalse);
    expect(tester.getSize(dimmed).width, 20);
    expect(
      find.descendant(of: dimmed, matching: find.byType(VerticalWritingText)),
      findsOneWidget,
    );
  });

  testWidgets('stood, the blend is as thick as it is told in any room — not '
      'only where the pill holds it to that', (tester) async {
    final brushTool = ValueNotifier(BrushToolState.defaults);
    addTearDown(brushTool.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: BrushBlendModeControl(
            brushTool: brushTool,
            axis: Axis.vertical,
            length: 300,
            thickness: 20,
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(BrushBlendModeControl)),
      const Size(20, 300),
    );
  });

  testWidgets('the pill\'s numbers stand whole in their readouts — at twice '
      'the OS text too: the two readouts one size, the wider number\'s', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpHome(tester);

    // The size's readout is its bar's pencil: a press opens the bar's number
    // pad (I-134). ↩️It typed into the bar, in the row turned a quarter
    // clockwise, its field the bar's track whole.
    await tester.tap(inPill(readouts.first));
    await tester.pumpAndSettle();
    await openThePadsKeyboard(tester);
    final input = find.byKey(const ValueKey<String>('field-slider-type-input'));
    await tester.enterText(input, '2000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // The NUMBER each readout writes, which this is about: whole means its
    // line asks no more than the readout holds, across and down.
    final boxes = [for (final key in readouts) inPill(key)];
    expect(tester.getSize(boxes.last), tester.getSize(boxes.first));
    final written = <String>[];
    for (final box in boxes) {
      final number = find.descendant(of: box, matching: find.anyText());
      expect(number, findsOneWidget, reason: '⛔fixture premise: it writes');
      written.add(tester.widget<Text>(number).data!);
      final line = tester.renderObject<RenderParagraph>(
        find.descendant(of: number, matching: find.anyRichText()),
      );
      final room = tester.getSize(box);
      expect(
        line.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(room.width),
        reason: written.last,
      );
      // And the two pixels above and below it still there — the box grows
      // as its LARGEST letters' line grows (F-493: the opacity's 「100」 is
      // written at 12 where the size's 「2000.0」 is at 8).
      expect(
        room.height - line.getMaxIntrinsicHeight(double.infinity),
        greaterThanOrEqualTo(4),
        reason: '${written.last}: its line grown with the OS text',
      );
    }
    expect(written.first, '2000.0', reason: '⛔premise: the widest it says');
  });
}
