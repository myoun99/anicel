import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_accents.dart';
import 'package:anicel/src/models/canvas_point.dart';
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
  }) async {
    ground(laid);
    addTearDown(
      () => AppColors.accentSettings.value = const AppAccentSettings(),
    );
    openTestWindow(tester, size);
    await tester.pumpWidget(
      AppColorsRederive(
        child: MaterialApp(theme: buildAppTheme(), home: const HomePage()),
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

  /// What floats on the canvas beside the strips, by its name.
  Map<String, Rect> floatsOf(WidgetTester tester) => {
    for (final name in const [
      'floating-bottom-region',
      'canvas-view-pill',
      'canvas-panbar-vertical',
      'canvas-panbar-horizontal',
      'canvas-brush-pill',
      'rail-group-body-${EditorWorkspace.leftGroupId}',
      'rail-group-body-${EditorWorkspace.rightGroupId}',
    ])
      for (final found in key(name).evaluate().take(1))
        name: tester.getRect(find.byWidget(found.widget).first),
  };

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

  testWidgets('the region pulled all the way out stops short of the pills, '
      'and so does one on the top edge', (tester) async {
    await pumpApp(tester);
    final region = key('floating-bottom-region');
    await tester.timedDrag(
      key('bottom-inset-left'),
      const Offset(-900, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(region).left, taken + apart);
    expect(tester.getRect(region).right, window.width - taken - apart);
    expectApart(pillsOf(tester), {'the region': tester.getRect(region)});

    menuOf(tester).setRegionOnTop(true);
    await tester.pumpAndSettle();
    expect(tester.getRect(region).top, taken + apart);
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

  testWidgets('beside a ground the region reaches the strips, as it did', (
    tester,
  ) async {
    await pumpApp(tester, laid: true);
    final region = key('floating-bottom-region');
    await tester.timedDrag(
      key('bottom-inset-left'),
      const Offset(-900, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(region).left, StripPill.thickness + 4);
    menuOf(tester).setRegionOnTop(true);
    await tester.pumpAndSettle();
    expect(tester.getRect(region).top, StripPill.thickness + 4);
  });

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
        pills['strip:projects']!.right + 200,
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
      kept.dy + taken + apart,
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
