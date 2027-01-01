import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';

import '../../helpers/a_hand_held.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/text_finders.dart';

/// The app tooltip is ONE box that summons the window every tooltip in the
/// app shares — so a screen full of tooltips at rest costs a pointer event
/// nothing and a panel shown again one element apiece, and every tooltip
/// still shows, hides and dismisses the way Flutter's does.
void main() {
  int globalRoutes() =>
      GestureBinding.instance.pointerRouter.debugGlobalRouteCount;

  Widget grid(Widget Function(int index) cell) => MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(
      body: Wrap(
        spacing: 40,
        runSpacing: 40,
        children: [for (var i = 0; i < 40; i += 1) cell(i)],
      ),
    ),
  );

  Widget box(int index) => SizedBox(
    key: ValueKey<String>('box-$index'),
    width: 24,
    height: 24,
  );

  Future<TestGesture> mouseAt(WidgetTester tester, Offset position) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: position);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  // Past the fade either way (in 150ms, out 75ms) and the exit delay (100ms)
  // — in FRAMES: an animation started by a timer inside one long pump has
  // had only that pump's last frame, for Flutter's tooltip as for this one.
  Future<void> settleTooltip(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 10; i += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Whether [words] are on screen — a window still in the tree but faded
  /// to nothing shows nothing.
  bool shows(WidgetTester tester, String words) {
    final text = find.text(words);
    if (text.evaluate().isEmpty) {
      return false;
    }
    final fade = find.ancestor(of: text, matching: find.byType(FadeTransition));
    return tester.widget<FadeTransition>(fade.first).opacity.value > 0;
  }

  testWidgets('it is one element over its child', (tester) async {
    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    final tooltip = tester.element(find.byType(AppTooltip).first);
    final children = <Element>[];
    tooltip.visitChildren(children.add);
    expect(children.single.widget.key, const ValueKey<String>('box-0'));
  });

  testWidgets("forty tooltips at rest hold no pointer route — where Flutter's "
      'hold forty', (tester) async {
    await tester.pumpWidget(grid(box));
    final bare = globalRoutes();

    await tester.pumpWidget(
      grid((i) => Tooltip(message: 'tip $i', child: box(i))),
    );
    expect(
      globalRoutes() - bare,
      40,
      reason: "premise: Flutter's tooltip routes itself from initState",
    );

    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    expect(globalRoutes(), bare);
  });

  testWidgets('a hover shows it and holds the route while it shows; leaving '
      'hides it and lets the route go', (tester) async {
    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    final bare = globalRoutes();
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-3'))));
    await settleTooltip(tester);
    expect(find.text('tip 3'), findsOneWidget);
    expect(globalRoutes(), bare + 1);

    await mouse.moveTo(const Offset(790, 590));
    await settleTooltip(tester);
    expect(find.text('tip 3'), findsNothing);
    expect(globalRoutes(), bare);
  });

  testWidgets('a press somewhere else takes a shown tooltip down — the route '
      'is there when it is needed', (tester) async {
    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    final bare = globalRoutes();
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-3'))));
    await settleTooltip(tester);
    expect(find.text('tip 3'), findsOneWidget);

    await tester.tapAt(const Offset(790, 590));
    await settleTooltip(tester);
    expect(
      find.text('tip 3'),
      findsNothing,
      reason: 'the mouse still hovers it; only the press elsewhere hides it',
    );
    expect(globalRoutes(), bare);
  });

  testWidgets('a long press shows it for a finger, and after the show '
      'duration it hides and lets go', (tester) async {
    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    final bare = globalRoutes();
    await longPress(tester, find.byKey(const ValueKey('box-5')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('tip 5'), findsOneWidget);
    expect(globalRoutes(), bare + 1);

    await tester.pump(const Duration(milliseconds: 1500));
    await settleTooltip(tester);
    expect(find.text('tip 5'), findsNothing);
    expect(globalRoutes(), bare);
  });

  testWidgets('a tooltip whose trigger is manual opens to a hover, never to '
      'a long press', (tester) async {
    await tester.pumpWidget(
      grid(
        (i) => AppTooltip(
          message: 'tip $i',
          triggerMode: TooltipTriggerMode.manual,
          child: box(i),
        ),
      ),
    );
    await longPress(tester, find.byKey(const ValueKey('box-5')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('tip 5'), findsNothing);

    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-5'))));
    await settleTooltip(tester);
    expect(find.text('tip 5'), findsOneWidget);
  });

  testWidgets('a tooltip taken away while it shows lets its route go', (
    tester,
  ) async {
    await tester.pumpWidget(grid(box));
    final bare = globalRoutes();
    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-4'))));
    await settleTooltip(tester);
    expect(globalRoutes(), bare + 1);

    await tester.pumpWidget(grid(box));
    expect(
      shows(tester, 'tip 4'),
      isFalse,
      reason: 'gone in the frame its target went, as a tooltip unmounted '
          'with its target was',
    );
    expect(globalRoutes(), bare);
    await tester.pump();
    expect(find.text('tip 4'), findsNothing);
  });

  testWidgets("dismissAllToolTips takes the app's tooltips down too", (
    tester,
  ) async {
    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    final bare = globalRoutes();
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-7'))));
    await settleTooltip(tester);
    expect(find.text('tip 7'), findsOneWidget);

    expect(AppTooltip.dismissAllToolTips(), isTrue);
    await settleTooltip(tester);
    expect(find.text('tip 7'), findsNothing);
    expect(globalRoutes(), bare);
  });

  testWidgets("it shows where and as Flutter's shows, in the app theme", (
    tester,
  ) async {
    Future<(Rect, Rect)> shownAt(Widget tooltip) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: Center(child: tooltip)),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-0'))));
      await settleTooltip(tester);
      final text = find.text('the same words');
      expect(text, findsOneWidget);
      final shown = (
        tester.getRect(text),
        tester.getRect(
          find.ancestor(of: text, matching: find.byType(Container)).first,
        ),
      );
      await mouse.moveTo(const Offset(1, 1));
      await settleTooltip(tester);
      await mouse.removePointer();
      return shown;
    }

    final theirs = await shownAt(
      Tooltip(message: 'the same words', child: box(0)),
    );
    final ours = await shownAt(
      AppTooltip(message: 'the same words', child: box(0)),
    );
    // Its edge stands in the room round the words, where Flutter's lays the
    // theme's outside it: a pixel less at either end — and as tall, both
    // being the least a tooltip is.
    final wide = theirs.$2;
    expect(ours, (
      theirs.$1,
      Rect.fromLTRB(wide.left + 1, wide.top, wide.right - 1, wide.bottom),
    ));
  });

  for (final language in AppLanguage.values) {
    testWidgets('🚨a long one breaks into lines instead of running across '
        'the window (${language.name})', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final long = AppStrings.of(language).inputPenByItsReportsHelp;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Center(child: AppTooltip(message: long, child: box(0))),
          ),
        ),
      );
      final mouse = await mouseAt(tester, Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-0'))));
      await settleTooltip(tester);

      final words = find.text(long);
      expect(shows(tester, long), isTrue);
      final window = tester.getSize(
        find.ancestor(of: words, matching: find.byType(Container)).first,
      );
      expect(window.width, lessThanOrEqualTo(AppTooltipLook.widest));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: words, matching: find.anyRichText()),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        window.height,
        greaterThan(3 * 12),
        reason: 'all of it is there, a line under another',
      );
      final tops = {
        for (final box in paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: long.length),
          boxHeightStyle: BoxHeightStyle.max,
        ))
          box.top,
      }.toList()..sort();
      final small = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).textTheme.bodySmall!;
      expect(
        [
          for (final (at, top) in tops.indexed.skip(1)) top - tops[at - 1],
        ],
        everyElement(moreOrLessEquals(12 * small.height!, epsilon: 0.5)),
        reason: 'as far apart as any other text of its size',
      );
    });
  }

  testWidgets('one line is no taller for the room between the lines of a '
      'long one', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(child: AppTooltip(message: 'short', child: box(0))),
        ),
      ),
    );
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('box-0'))));
    await settleTooltip(tester);
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.text('short'),
                  matching: find.byType(Container),
                )
                .first,
          )
          .height,
      24,
    );
  }, variant: TargetPlatformVariant.desktop());

  testWidgets("a screen reader hears it as Flutter's", (tester) async {
    final handle = tester.ensureSemantics();
    Widget scene(Widget tooltip) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: Semantics(
            container: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [const Text('before'), tooltip],
            ),
          ),
        ),
      ),
    );
    Future<SemanticsData> heard(Widget tooltip) async {
      await tester.pumpWidget(scene(tooltip));
      return tester.getSemantics(find.text('before')).getSemanticsData();
    }

    const words = Text('words');
    final theirs = await heard(const Tooltip(message: 'said', child: words));
    final ours = await heard(const AppTooltip(message: 'said', child: words));
    expect(ours.tooltip, 'said');
    expect(ours.tooltip, theirs.tooltip);
    expect(ours.label, theirs.label);
    expect(ours.textDirection, theirs.textDirection);
    expect(ours.flagsCollection, theirs.flagsCollection);
    expect(ours.actions, theirs.actions);

    // Built again with other words, it says them in the same frame.
    await tester.pumpWidget(
      scene(const AppTooltip(message: 'said again', child: words)),
    );
    expect(
      tester.getSemantics(find.text('before')).getSemanticsData().tooltip,
      'said again',
    );
    handle.dispose();
  });

  testWidgets("it takes a press on all of its box, as Flutter's does — and "
      'an empty one is its child alone', (tester) async {
    Future<int> pressesUnder(Widget tooltip) async {
      var under = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => under += 1,
                ),
              ),
              Center(child: tooltip),
            ],
          ),
        ),
      );
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('box-0'))),
      );
      return under;
    }

    expect(await pressesUnder(Tooltip(message: 'm', child: box(0))), 0);
    expect(await pressesUnder(AppTooltip(message: 'm', child: box(0))), 0);
    expect(await pressesUnder(Tooltip(message: '', child: box(0))), 1);
    expect(await pressesUnder(AppTooltip(message: '', child: box(0))), 1);
  });

  testWidgets("only the innermost tooltip answers a hover, as Flutter's nest "
      '— another tooltip inside it, or a button', (tester) async {
    Widget scene(Widget Function(String, Widget) tip, Widget inner) =>
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Center(
              child: tip(
                'outer',
                SizedBox(
                  key: const ValueKey<String>('outer'),
                  width: 200,
                  height: 60,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: KeyedSubtree(
                      key: const ValueKey<String>('inner'),
                      child: inner,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    Offset overInner() =>
        tester.getCenter(find.byKey(const ValueKey<String>('inner')));
    Offset overOuter() =>
        tester.getTopLeft(find.byKey(const ValueKey<String>('outer'))) +
        const Offset(10, 30);

    // From outside onto the inner one, out onto the outer, and back in.
    Future<List<List<String>>> walk(Widget app) async {
      await tester.pumpWidget(app);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final shown = <List<String>>[];
      for (final at in [overInner, overOuter, overInner]) {
        await mouse.moveTo(at());
        await settleTooltip(tester);
        shown.add([
          for (final words in ['outer', 'inner'])
            if (shows(tester, words)) words,
        ]);
      }
      await mouse.removePointer();
      await settleTooltip(tester);
      return shown;
    }

    const innerBox = SizedBox(width: 24, height: 24);
    Widget flutters(String message, Widget child) =>
        Tooltip(message: message, child: child);
    Widget ours(String message, Widget child) =>
        AppTooltip(message: message, child: child);

    final theirs = await walk(scene(flutters, flutters('inner', innerBox)));
    expect(theirs, [
      ['inner'],
      ['outer'],
      ['inner'],
    ], reason: "premise: Flutter's tooltips nest so");
    expect(await walk(scene(ours, ours('inner', innerBox))), theirs);
    expect(
      await walk(
        scene(
          ours,
          AppIconButton(
            keyValue: 'inner-button',
            tooltip: 'inner',
            icon: const Icon(Icons.close),
            onPressed: () {},
          ),
        ),
      ),
      theirs,
      reason: 'a light face inside stands innermost as a tooltip does',
    );
  });

  testWidgets('find.tooltipSaying reads it', (tester) async {
    await tester.pumpWidget(
      grid((i) => AppTooltip(message: 'tip $i', child: box(i))),
    );
    expect(find.tooltipSaying('tip 9'), findsOneWidget);
  });
}
