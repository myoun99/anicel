import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_accents.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/native/device_battery.dart' show BatteryReading;
import 'package:anicel/src/ui/brush/brush_bar.dart' show BrushBar;
import 'package:anicel/src/ui/brush/brush_bar_place.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart' show CanvasEdge;
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/panels/workspace_panels_menu.dart';
import 'package:anicel/src/ui/theme/app_colors_rederive.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/strip_pill.dart';

import '../../helpers/rail_group_button.dart';
import '../../helpers/test_window.dart';

/// 🗣️F-750-Q2 (유저 2026-12-25): 「띠는 가로 만들고, 나는 옵션으로
/// 둘수있나? 내가 직접 써보고 판단하게」 — with no ground under them the
/// strips' pills lie on the canvas, which runs to the window's edges.
void main() {
  const window = Size(1600, 1100);

  /// Between a pill and the window, and between two things that float.
  const apart = 8.0;

  /// What the pills take of an edge.
  const taken = apart + StripPill.thickness;

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  /// The canvas as the floor lays it.
  Finder canvas() => find
      .descendant(
        of: key('workspace-floor'),
        matching: key('canvas-editor-panel-shell'),
      )
      .first;

  WorkspacePanelsMenuController menuOf(WidgetTester tester) =>
      tester.widget<EditorTopStrip>(find.byType(EditorTopStrip)).panelsMenu;

  void ground(bool laid) =>
      AppColors.accentSettings.value = AppAccentSettings(stripGround: laid);

  Future<void> pumpApp(
    WidgetTester tester, {
    bool laid = false,
    Size size = window,
    ValueListenable<BatteryReading>? battery,
  }) async {
    ground(laid);
    addTearDown(
      () => AppColors.accentSettings.value = const AppAccentSettings(),
    );
    openTestWindow(tester, size);
    await tester.pumpWidget(
      AppColorsRederive(
        child: MaterialApp(
          theme: buildAppTheme(),
          home: HomePage(battery: battery),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Every pill of the three strips, by its name.
  Map<String, Rect> pillsOf(WidgetTester tester) => {
    for (final pill in find.byType(StripPill).evaluate())
      (pill.widget as StripPill).debugLabel: tester.getRect(
        find.byWidget(pill.widget),
      ),
  };

  /// The rail groups that stand open.
  List<String> openRails() {
    const body = 'rail-group-body-';
    return [
      for (final element in find
          .byWidgetPredicate(
            (widget) => switch (widget.key) {
              ValueKey<String>(:final value) => value.startsWith(body),
              _ => false,
            },
          )
          .evaluate())
        (element.widget.key! as ValueKey<String>).value.substring(body.length),
    ];
  }

  /// What floats on the canvas beside the strips, by its name.
  Map<String, Rect> floatsOf(WidgetTester tester) => {
    for (final name in [
      'floating-bottom-region',
      'canvas-view-pill',
      'canvas-panbar-vertical',
      'canvas-panbar-horizontal',
      'canvas-brush-pill',
      for (final id in openRails()) 'rail-group-body-$id',
    ])
      for (final found in key(name).evaluate().take(1))
        name: tester.getRect(find.byWidget(found.widget).first),
  };

  /// The panels beside the drawing put away, each by its own button.
  Future<void> closeTheSides(WidgetTester tester) async {
    for (final id in openRails()) {
      await tester.tap(railGroupButton(id));
      await tester.pumpAndSettle();
    }
  }

  /// [pills] and [floats] with no two of one touching one of the other.
  void expectApart(Map<String, Rect> pills, Map<String, Rect> floats) {
    for (final MapEntry(key: pill, value: at) in pills.entries) {
      for (final MapEntry(key: name, value: float) in floats.entries) {
        expect(
          at.inflate(5.5).overlaps(float),
          isFalse,
          reason: '$pill at $at, $name at $float',
        );
      }
    }
  }

  testWidgets('🎯the canvas is the whole window under the pills, and starts '
      'where the strips end beside a ground', (tester) async {
    await pumpApp(tester, laid: true);
    const strip = StripPill.thickness + 4;
    expect(
      tester.getRect(canvas()),
      Rect.fromLTRB(strip, strip, window.width - strip, window.height),
    );
    await pumpApp(tester);
    expect(tester.getRect(canvas()), Offset.zero & window);
  });

  testWidgets('the pills stand in from the window and apart from each other, '
      'and nothing that floats touches one', (tester) async {
    await pumpApp(tester);
    final pills = pillsOf(tester);
    expect(pills['strip:app']!.topLeft, const Offset(apart, apart));
    expect(pills['strip:history']!.topLeft, const Offset(apart, taken + apart));
    expect(
      pills['strip:tools']!.top - pills['strip:history']!.bottom,
      apart,
    );
    expect(
      window.width - pills['strip:${EditorWorkspace.rightGroupId}']!.right,
      apart,
    );
    final floats = floatsOf(tester);
    expect(
      floats.keys,
      containsAll(<String>[
        'floating-bottom-region',
        'canvas-view-pill',
        'canvas-panbar-vertical',
        'canvas-panbar-horizontal',
        'canvas-brush-pill',
      ]),
      reason: '⛔premise',
    );
    expectApart(pills, floats);
    final rail = floats['rail-group-body-${EditorWorkspace.leftGroupId}']!;
    expect(rail.topLeft, const Offset(taken + apart, taken + apart));
  });

  final region = key('floating-bottom-region');

  /// The region as wide as it goes.
  Future<void> pullTheRegionOut(WidgetTester tester) async {
    await tester.timedDrag(
      key('bottom-inset-left'),
      const Offset(-900, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    // Past the time a second press would make it a double tap.
    await tester.pump(const Duration(seconds: 1));
  }

  // 🗣️F-750 (유저 2026-12-26): 「띠 없음이면 막는게 없으면 공간 다 쓰게.
  // 예를들어 타임라인패널이면 좌우 끝까지 원래 띠가 있던부분까지
  // 확장가능한다던가.」
  testWidgets('🎯the region pulled all the way out has each side to the '
      'window\'s edge, or to the pills that stand there', (tester) async {
    await pumpApp(tester, size: Size(window.width, 1200));
    await pullTheRegionOut(tester);
    final pills = pillsOf(tester);
    final last = pills['strip:${EditorWorkspace.leftGroupId}']!;
    expect(
      last.bottom,
      greaterThan(tester.getRect(region).top),
      reason: '⛔premise: the left pills come down beside it',
    );
    expect(tester.getRect(region).left, taken + apart);
    expect(tester.getRect(region).right, window.width);
    expectApart(pills, {'the region': tester.getRect(region)});

    // Folded, it is lower than the last of the left ones.
    await tester.tap(key('floating-bottom-collapse'));
    await tester.pumpAndSettle();
    expect(
      last.bottom + apart,
      lessThan(tester.getRect(region).top),
      reason: '⛔premise',
    );
    expect(tester.getRect(region).left, 0);
    expect(tester.getRect(region).right, window.width);
    await tester.tap(key('floating-bottom-collapse'));
    await tester.pumpAndSettle();

    menuOf(tester).setRegionOnTop(true);
    await tester.pumpAndSettle();
    expect(tester.getRect(region).top, taken + apart);
    expect(tester.getRect(region).left, taken + apart);
    expect(tester.getRect(region).right, window.width - taken - apart);
    // The view's pill lies as far past it as beside a ground.
    double pastTheRegion() =>
        tester.getRect(key('canvas-view-pill').first).top -
        tester.getRect(region).bottom;
    final past = pastTheRegion();
    expect(past, greaterThan(0));
    ground(true);
    await tester.pumpAndSettle();
    expect(pastTheRegion(), moreOrLessEquals(past, epsilon: 1));
    ground(false);
    await tester.pumpAndSettle();
    // Folded, its row lies just past it.
    await tester.tap(key('floating-bottom-collapse'));
    await tester.pumpAndSettle();
    expect(tester.getRect(region).top, taken + apart);
  });

  for (final (grip, hand) in const [
    ('bottom-inset-left', 100.0),
    ('bottom-inset-right', -100.0),
  ]) {
    testWidgets('$grip: the side under the hand moves with it, off a pill as '
        'off the window\'s edge, and the region stands in the middle again', (
      tester,
    ) async {
      await pumpApp(tester);
      await pullTheRegionOut(tester);
      final before = tester.getRect(region);
      await tester.timedDrag(
        key(grip),
        Offset(hand, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      final after = tester.getRect(region);
      expect(
        hand > 0 ? after.left - before.left : after.right - before.right,
        closeTo(hand, 1),
      );
      expect(after.left, closeTo(window.width - after.right, 1));
    });
  }

  testWidgets('beside a ground the region reaches the strips, as it did', (
    tester,
  ) async {
    await pumpApp(tester, laid: true);
    await pullTheRegionOut(tester);
    expect(tester.getRect(region).left, StripPill.thickness + 4);
    expect(
      tester.getRect(region).right,
      window.width - StripPill.thickness - 4,
    );
    menuOf(tester).setRegionOnTop(true);
    await tester.pumpAndSettle();
    expect(tester.getRect(region).top, StripPill.thickness + 4);
  });

  Future<void> openProjects(WidgetTester tester, int more) async {
    for (var i = 0; i < more; i += 1) {
      await tester.tap(key('top-strip-project-button'));
      await tester.pumpAndSettle();
      await tester.tap(key('menu-file-new'));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('🎯what the projects\' tabs do not reach has the window\'s top: '
      'the view pill and the right panels — and steps under them as they '
      'come', (tester) async {
    await pumpApp(tester);
    await tester.tap(railGroupButton(EditorWorkspace.rightGroupId));
    await tester.pumpAndSettle();
    Rect view() => tester.getRect(key('canvas-view-pill').first);
    Rect panel() => tester.getRect(
      key('rail-group-body-${EditorWorkspace.rightGroupId}'),
    );
    expect(view().top, 6);
    expect(panel().top, apart);
    expect(panel().right, window.width - taken - apart);
    expectApart(pillsOf(tester), floatsOf(tester));

    await openProjects(tester, 1);
    expect(view().top, taken + 6, reason: 'a second tab reaches the pill');
    expect(panel().top, apart, reason: 'and not the panel');
    expectApart(pillsOf(tester), floatsOf(tester));

    await openProjects(tester, 5);
    expect(panel().top, taken + apart);
    expectApart(pillsOf(tester), floatsOf(tester));
  });

  testWidgets('🎯a right panel brought down past the corner\'s one button by '
      'the projects\' tabs has the window\'s side', (tester) async {
    await pumpApp(tester);
    // Every other button of the right strip onto the left one's first.
    for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1) {
      final id = EditorWorkspace.railGroupId(right: true, slot: slot);
      final button = railGroupButton(id);
      if (id == EditorWorkspace.rightGroupId || button.evaluate().isEmpty) {
        continue;
      }
      await tester.timedDragFrom(
        tester.getCenter(button),
        tester.getCenter(railGroupButton(EditorWorkspace.leftGroupId)) -
            tester.getCenter(button),
        const Duration(milliseconds: 200),
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(railGroupButton(EditorWorkspace.rightGroupId));
    await tester.pumpAndSettle();
    Rect panel() => tester.getRect(
      key('rail-group-body-${EditorWorkspace.rightGroupId}'),
    );
    final button = pillsOf(tester)['strip:${EditorWorkspace.rightGroupId}']!;
    expect(button.height, StripPill.thickness, reason: '⛔premise');
    expect(panel().top, apart, reason: '⛔premise: beside the button');
    expect(panel().right, window.width - taken - apart);

    await openProjects(tester, 6);
    expect(panel().top, taken + apart);
    expect(panel().right, window.width - apart);
    expectApart(pillsOf(tester), floatsOf(tester));
  });

  testWidgets('a right panel under the region on top has the window\'s side, '
      'lower than the last of its strip\'s pills', (tester) async {
    await pumpApp(tester);
    await tester.tap(railGroupButton(EditorWorkspace.rightGroupId));
    menuOf(tester).setRegionOnTop(true);
    await tester.pumpAndSettle();
    await pullTheRegionOut(tester);
    final last = pillsOf(tester)['strip:${EditorWorkspace.rightGroupId}']!;
    final panel = tester.getRect(
      key('rail-group-body-${EditorWorkspace.rightGroupId}'),
    );
    expect(panel.top, greaterThan(last.bottom + apart), reason: '⛔premise');
    expect(panel.top, greaterThan(tester.getRect(region).bottom));
    expect(panel.right, window.width - apart);
    expectApart(pillsOf(tester), floatsOf(tester));
  });

  // 🗣️F-750 (유저 2026-12-26): 「오른쪽 띠는 오른쪽위에 브러시바가 없다거나
  // 해서 공간이 비면 오른쪽 위 끝까지 붙어있다던가.」
  group('the right strip\'s pills', () {
    const right = 'strip:${EditorWorkspace.rightGroupId}';
    double topOf(WidgetTester tester) => pillsOf(tester)[right]!.top;

    testWidgets('🎯stand in the window\'s corner while the top strip holds '
        'nothing at its end, and under it with the brush\'s bar there', (
      tester,
    ) async {
      await pumpApp(tester);
      final bar = menuOf(tester).brushBar;
      expect(bar.onStrip, isFalse, reason: '⛔premise');
      expect(topOf(tester), apart);
      expectApart(pillsOf(tester), floatsOf(tester));

      bar.stand(place: const BrushBarPlace.strip());
      await tester.pumpAndSettle();
      expect(topOf(tester), taken + apart);
      expectApart(pillsOf(tester), floatsOf(tester));

      ground(true);
      bar.stand(place: BrushBarPlace.home);
      await tester.pumpAndSettle();
      expect(
        topOf(tester),
        StripPill.thickness + 8,
        reason: 'beside a ground they start under the top strip',
      );
    });

    testWidgets('start under the battery, where there is one', (tester) async {
      final battery = ValueNotifier<BatteryReading>((
        percent: 87,
        charging: false,
      ));
      addTearDown(battery.dispose);
      await pumpApp(tester, battery: battery);
      expect(topOf(tester), taken + apart);
    });

    testWidgets('🚨leave the projects\' tabs the row up to the corner', (
      tester,
    ) async {
      await pumpApp(tester, size: const Size(900, 1100));
      await openProjects(tester, 6);
      final pills = pillsOf(tester);
      final tabs = pills['strip:projects']!;
      expect(pills[right]!.top, apart);
      expect(tabs.right, lessThanOrEqualTo(pills[right]!.left - apart + 0.5));
      expect(
        tabs.right,
        greaterThan(pills[right]!.left - 120),
        reason: '⛔premise: the tabs fill their row',
      );
    });
  });

  testWidgets('🎯the scrollbar stands at the window\'s edge below the right '
      'strip\'s pills, and in past them where it would lie on one', (
    tester,
  ) async {
    await pumpApp(tester);
    await closeTheSides(tester);
    Rect bar() => tester.getRect(key('canvas-panbar-vertical').first);
    final last = pillsOf(tester)['strip:${EditorWorkspace.rightGroupId}']!;
    expect(bar().top, greaterThan(last.bottom), reason: '⛔premise');
    expect(bar().right, window.width - 6);

    openTestWindow(tester, const Size(1600, 640));
    await tester.pumpAndSettle();
    expect(
      bar().top,
      lessThan(pillsOf(tester)['strip:${EditorWorkspace.rightGroupId}']!
          .bottom),
      reason: '⛔premise',
    );
    expect(bar().right, window.width - taken - 6);
  });

  // Every window, the region on either edge, open and folded, the tools on
  // either side: nothing lies on a pill, and what stops short of the window
  // stops at one.
  for (final (name, size) in const [
    ('a desktop', window),
    ('a low window', Size(1280, 620)),
    ('a tablet on its side', Size(1475, 995)),
    ('a tablet upright', Size(744, 1133)),
    ('a phone on its side', Size(1000, 557)),
    ('a phone upright', Size(412, 860)),
  ]) {
    testWidgets('🎯$name: nothing lies on a pill, and the region has the rest '
        'of its row', (tester) async {
      await pumpApp(tester, size: size);
      expect(tester.takeException(), isNull);
      var pulled = false;
      for (final onRight in [false, true]) {
        menuOf(tester).setToolRailOnRight(onRight);
        for (final onTop in [false, true]) {
          menuOf(tester).setRegionOnTop(onTop);
          await tester.pumpAndSettle();
          if (!pulled) {
            await pullTheRegionOut(tester);
            pulled = true;
          }
          for (final folded in [false, true]) {
            final where = 'tools on the right: $onRight, region on top: '
                '$onTop, folded: $folded';
            final pills = pillsOf(tester);
            final at = tester.getRect(region);
            expect(tester.takeException(), isNull, reason: where);
            expectApart(pills, {'the region ($where)': at});
            for (final (edge, side) in [
              ('left', at.left),
              ('right', size.width - at.right),
            ]) {
              if (side == 0) {
                continue;
              }
              expect(side, taken + apart, reason: '$edge — $where');
              expect(
                pills.values.any(
                  (pill) =>
                      (edge == 'left'
                          ? pill.right <= taken + 0.5
                          : pill.left >= size.width - taken - 0.5) &&
                      pill.top < at.bottom + 40 &&
                      pill.bottom > at.top - 40,
                ),
                isTrue,
                reason: 'nothing stands at the $edge — $where',
              );
            }
            await tester.tap(key('floating-bottom-collapse'));
            await tester.pumpAndSettle();
          }
        }
      }
    });
  }

  /// Whether a press at [at] is the canvas's.
  bool reaches(WidgetTester tester, Offset at) {
    final view = tester.renderObject(
      find
          .descendant(
            of: canvas(),
            matching: key('brush-canvas-editor-viewport'),
          )
          .first,
    );
    return tester
        .hitTestOnBinding(at)
        .path
        .any((entry) => entry.target == view);
  }

  testWidgets('🎯a press between the pills is the canvas\'s, and one on a '
      'pill is the pill\'s', (tester) async {
    await pumpApp(tester);
    final pills = pillsOf(tester);
    final between = <String, Offset>{
      'the top strip, past the projects': Offset(
        pills['strip:projects']!.right + 40,
        taken / 2,
      ),
      'the left strip, under its last pill': Offset(
        taken / 2,
        pills['strip:${EditorWorkspace.leftGroupId}']!.bottom + 40,
      ),
      'the right strip, under its last pill': Offset(
        window.width - taken / 2,
        window.height - 200,
      ),
      'the window\'s corner': const Offset(2, 2),
    };
    for (final MapEntry(key: where, value: at) in between.entries) {
      expect(reaches(tester, at), isTrue, reason: where);
    }
    for (final MapEntry(key: name, value: at) in pills.entries) {
      expect(reaches(tester, at.center), isFalse, reason: name);
    }

    ground(true);
    await tester.pumpAndSettle();
    for (final MapEntry(key: where, value: at) in between.entries) {
      expect(reaches(tester, at), isFalse, reason: 'on a ground: $where');
    }
  });

  testWidgets('🎯the switch moves the canvas and the panels at once, and '
      'builds none of them again', (tester) async {
    await pumpApp(tester, laid: true);
    List<State> held() => [
      tester.state(find.byType(EditorWorkspace)),
      tester.state(
        find
            .ancestor(
              of: canvas(),
              matching: find.byWidgetPredicate(
                (widget) => '${widget.runtimeType}' == 'BrushCanvasPanel',
              ),
            )
            .first,
      ),
    ];
    final before = held();
    final beside = tester.getRect(canvas());
    for (final laid in [false, true]) {
      ground(laid);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(canvas()), laid ? beside : Offset.zero & window);
      expect(held(), before);
    }
  });

  // 🗣️F-750 (보드/인프라 12-26): 「「툴 바 배경」 을 끄면 1:1 로 보던 그림이
  // 아래로 2픽셀쯤 움직인다(가로는 그대로)」 — so it is asked of the screen,
  // and with a cutout on one side of it. ↩️Of the middle of the box the
  // strips leave, which is where the 2 pixels were.
  for (final (where, notch) in const [
    ('', FakeViewPadding.zero),
    (' beside a cutout', FakeViewPadding(left: 120, top: 72)),
  ]) {
    testWidgets('a view the user stood somewhere stands there on the screen '
        'through the switch$where', (tester) async {
      tester.view.padding = notch;
      addTearDown(tester.view.resetPadding);
      await pumpApp(tester, laid: true);
      for (var i = 0; i < 3; i += 1) {
        await tester.tap(key('canvas-viewport-zoom-in').first);
        await tester.pumpAndSettle();
      }
      /// Where on the screen the picture's corner lies.
      Offset picture() {
        final view = tester
            .widget<InteractiveBrushEditCanvasView>(
              find
                  .descendant(
                    of: canvas(),
                    matching: find.byType(InteractiveBrushEditCanvasView),
                  )
                  .first,
            )
            .viewport
            .canvasToViewport(CanvasPoint(x: 0, y: 0));
        return tester.getTopLeft(canvas()) + Offset(view.x, view.y);
      }

      final stood = picture();
      for (final laid in [false, true]) {
        ground(laid);
        await tester.pumpAndSettle();
        expect(
          (picture() - stood).distance,
          lessThan(0.01),
          reason: 'a ground: $laid',
        );
      }
    });
  }

  testWidgets('🎯a cutout and a status bar are the pills\' to keep clear of, '
      'and the canvas runs on under them', (tester) async {
    tester.view.padding = const FakeViewPadding(left: 120, top: 72);
    addTearDown(tester.view.resetPadding);
    final kept = const Offset(120, 72) / tester.view.devicePixelRatio;
    await pumpApp(tester);
    expect(tester.getRect(canvas()), Offset.zero & window);
    final pills = pillsOf(tester);
    expect(
      pills['strip:app']!.topLeft,
      kept + const Offset(apart, apart),
    );
    expect(
      pills['strip:history']!.topLeft,
      kept + const Offset(apart, taken + apart),
    );
    expect(
      pills['strip:${EditorWorkspace.rightGroupId}']!.top,
      kept.dy + apart,
    );
    expectApart(pills, floatsOf(tester));
    expect(
      tester
          .getRect(key('rail-group-body-${EditorWorkspace.leftGroupId}'))
          .left,
      kept.dx + taken + apart,
    );

    ground(true);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(canvas()).topLeft,
      kept + const Offset(StripPill.thickness + 4, StripPill.thickness + 4),
    );
    expect(pillsOf(tester)['strip:app']!.topLeft, kept + const Offset(2, 2));
  });

  testWidgets('the brush\'s bar is carried along the pills as along a '
      'strip: to the right edge beside them, and onto the top one', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(railGroupButton(EditorWorkspace.leftGroupId));
    await tester.pumpAndSettle();
    BrushBar bar() => menuOf(tester).brushBar;
    Future<void> carry(Offset to) async {
      final gesture = await tester.startGesture(
        tester.getCenter(key('brush-bar-grip')),
      );
      await gesture.moveTo(to - const Offset(0, 40));
      await gesture.moveTo(to);
      await tester.pump();
      expect(bar().carried, isNotNull, reason: '⛔premise: in hand');
      await gesture.up();
      await tester.pumpAndSettle();
    }

    expect(
      tester.getRect(key('canvas-brush-pill')).left,
      taken + 6,
      reason: 'the edge it starts on, past the pills',
    );
    await carry(Offset(window.width - taken - 20, 120));
    expect(bar().place.edge, CanvasEdge.right);
    expect(tester.getCenter(key('brush-bar-grip')).dy, closeTo(120, 1));
    expectApart(pillsOf(tester), floatsOf(tester));

    await carry(Offset(window.width - 200, taken / 2));
    expect(bar().place, const BrushBarPlace.strip());
    expect(
      tester.getRect(pillOf(key('top-strip-size-bar'))).right,
      window.width - apart,
    );
  });

  for (final mode in AppColorMode.values) {
    testWidgets('${mode.name}: with no ground a pill is the panels\' colour', (
      tester,
    ) async {
      await pumpApp(tester);
      AppColors.accentSettings.value = AppAccentSettings(
        mode: mode,
        stripGround: false,
      );
      await tester.pumpAndSettle();
      final face =
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: pillOf(key('undo-button')),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as ShapeDecoration;
      expect(face.color, AppColors.surface);
    });
  }

  // 🗣️F-750 (유저 2026-12-26): 「테두리는 없음으로 가자. 평면적이고
  // 깔끔/심플해서 좋네」 — beside a ground and with none alike.
  for (final laid in [true, false]) {
    testWidgets('a ground: $laid — nothing that floats wears a line round it, '
        'nor a shadow', (tester) async {
      await pumpApp(tester, laid: laid);
      final floats = {...pillsOf(tester), ...floatsOf(tester)};
      expect(
        floats.keys,
        containsAll(<String>[
          'strip:tools',
          'floating-bottom-region',
          'canvas-view-pill',
          'canvas-panbar-vertical',
          'rail-group-body-${EditorWorkspace.leftGroupId}',
        ]),
        reason: '⛔premise',
      );
      bool isAFloat(Rect at) => floats.values.any(
        (float) =>
            (float.topLeft - at.topLeft).distance < 2 &&
            (float.bottomRight - at.bottomRight).distance < 2,
      );
      final faces = [
        for (final element in find.byType(DecoratedBox).evaluate())
          if (element.renderObject case final RenderBox box
              when isAFloat(box.localToGlobal(Offset.zero) & box.size))
            (element.widget as DecoratedBox).decoration,
      ];
      expect(faces.length, greaterThan(8), reason: '⛔premise: the pills\'');
      for (final face in faces) {
        final (side, shadows) = switch (face) {
          ShapeDecoration(:final OutlinedBorder shape, :final shadows) => (
            shape.side,
            shadows,
          ),
          BoxDecoration(:final border, :final boxShadow) => (
            border?.top ?? BorderSide.none,
            boxShadow,
          ),
          _ => (BorderSide.none, null),
        };
        expect(side.style, BorderStyle.none, reason: '$face');
        expect(shadows ?? const [], isEmpty, reason: '$face');
      }
    });
  }
}

/// The pill [button] stands in.
Finder pillOf(Finder button) =>
    find.ancestor(of: button, matching: find.byType(StripPill));
