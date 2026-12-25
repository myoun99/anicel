import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/device_viewport.dart';

import '../helpers/canvas_pill.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/brush/brush_canvas_defaults.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_cursor_painter.dart';
import 'package:anicel/src/ui/brush/tool_cursor_sprite.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/drawing_cursor.dart';
import 'package:anicel/src/ui/brush/tool_cursor_look.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/ui/canvas/canvas_view_hold.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/ui/canvas/canvas_zoom_scale.dart';
import 'package:anicel/src/ui/canvas/brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/brush/brush_bar_place.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../helpers/brush_canvas_fixture.dart';
import '../helpers/pinch_recognised_at.dart';
import 'brush_canvas_test_helpers.dart';
import '../helpers/number_pad_keyboard.dart';
import '../helpers/text_finders.dart';

/// Everything a floor pill shows that a rail pill folds away — in the order
/// it is laid out, which is also the reverse of the order it folds in.
///
/// Fit and the zoom readout are deliberately NOT here: they are on both
/// bars, and the tests below assert their own things about them.
const floorPillKeys = <String>[
  'probe-host-verb',
  'canvas-viewport-reset',
  'canvas-viewport-zoom-out',
  'canvas-viewport-zoom-in',
  'canvas-viewport-rotate-ccw',
  'canvas-viewport-rotation-label',
  'canvas-viewport-rotate-cw',
  'canvas-viewport-rotate-reset',
  'canvas-viewport-flip',
  'canvas-viewport-flip-vertical',
  'canvas-paper-color-button',
  'canvas-pasteboard-color-button',
  'canvas-backdrop-color-button',
];

/// A bar on an edge of the floor, of a known size: where it stands along it
/// is the floor's to say ([BrushBarGround]).
typedef TestBar = ({CanvasEdge edge, double along, Size size});

TestBar barOn(CanvasEdge edge, Size size, {double along = 0.5}) =>
    (edge: edge, along: along, size: size);

final testLeftPill = barOn(CanvasEdge.left, const Size(28, 40));
final tallLeftPill = barOn(CanvasEdge.left, const Size(28, 600));

/// How tall the harness stands the panel.
const double harnessHeight = 420;

/// The panel as the app mounts it, with [onFloor] deciding WHERE.
///
/// 🚨[CanvasFloorInsets] is what says "you are lying on the floor", and how
/// much of the artwork is covered — the panel reads it out of the tree
/// rather than being told, which is the whole reason no host had to learn a
/// new parameter. A test that wants either has to put the panel under one.
Widget floorPillHarness({
  required double width,
  required bool onFloor,
  int leadingCount = 0,
  CanvasViewport? viewport,
  Rect? unframedFit,
  bool hasContentToView = true,
  bool oneToOneOnPill = false,
  ValueChanged<CanvasViewport>? onViewportChanged,
  TestBar? leftPill,
  EdgeInsets floorCover = EdgeInsets.zero,
  CanvasFloorBand? floorLeftRailBand,
  CanvasFloorBand? floorRightRailBand,
  String? documentName,
  CanvasTransportBand? transport,
  ValueListenable<double>? sweptWidth,
  CanvasPanbars panbars = CanvasPanbars.both,
}) {
  final frameKeys = BrushCanvasFixture.createFrameKeys();
  final panel = BrushCanvasPanel(
    coordinator: BrushCanvasFixture.createCoordinator(frameKeys: frameKeys),
    availableFrameKeys: frameKeys,
    cacheInvalidationSink: BrushEditCacheInvalidationSink(),
    documentName: documentName,
    transport: transport,
    canvasSize: const CanvasSize(width: 300, height: 300),
    viewport: viewport,
    unframedFit: unframedFit,
    onViewportChanged: onViewportChanged,
    hasContentToView: hasContentToView,
    oneToOneOnPill: oneToOneOnPill,
    panbars: panbars,
    paperColor: 0xFFFFFFFF,
    onPaperColorChanged: (_) {},
    pasteboardColor: 0xFF202020,
    onPasteboardColorChanged: (_) {},
    backdropArgb: 0xFF101010,
    onBackdropColorChanged: (_) {},
    bottomBarLeading: [
      for (var i = 0; i < leadingCount; i += 1)
        AppIconButton(
          keyValue: 'probe-leading-$i',
          tooltip: 'probe $i',
          icon: const Icon(Icons.circle),
          size: AppIconButtonSize.strip,
          onPressed: () {},
        ),
    ],
    // The media viewer's shape: a verb the host keeps in its settings,
    // which the floor unfolds into a button of its own.
    bottomBarSettings: [
      PanelFlyoutItem(
        keyValue: 'probe-host-verb',
        label: 'probe verb',
        icon: Icons.playlist_add_outlined,
        onSelected: () {},
      ),
    ],
    bottomBarHostToken: leadingCount,
  );
  final ground = BrushBarGround(
    size: Size(width, harnessHeight),
    cover: floorCover,
    leftRailBand: floorLeftRailBand,
    rightRailBand: floorRightRailBand,
  );
  final placed = onFloor
      ? CanvasFloorInsets(
          insets: floorCover,
          rightRailBand: floorRightRailBand,
          edgePills: CanvasEdgePills.none.and(switch (leftPill) {
            null => null,
            final bar => CanvasEdgePill(
              name: 'brush',
              edge: bar.edge,
              rect: ground.rectOf(bar.edge, bar.along, bar.size),
              floor: ground.size,
              child: SizedBox.fromSize(size: bar.size),
            ),
          }),
          child: panel,
        )
      : panel;
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: sweptWidth == null
            ? SizedBox(width: width, height: harnessHeight, child: placed)
            : ValueListenableBuilder<double>(
                valueListenable: sweptWidth,
                builder: (_, swept, child) =>
                    SizedBox(
                      width: swept,
                      height: harnessHeight,
                      child: child,
                    ),
                child: placed,
              ),
      ),
    ),
  );
}

/// The pill swept through [widths] on ONE mount, each width answered by
/// [look] — the panel stays, only the room it is given changes.
///
/// ⚖️Why one mount (보드/인프라 2026-11-30, card
/// consult-on-refactoring-and-test-trimming-with-anisched-Q4 「추천대로」 —
/// the suite's two slowest tests, 93 s and 80 s): the pill folds by the
/// width its LayoutBuilder is handed now and by nothing it remembers
/// (viewport_bottom_bar_build.dart, `constraints.maxWidth`), and a
/// `pumpWidget` per width never mounted it afresh either — the same types
/// updated the same elements. What a width cost was a new coordinator and
/// frame keys built for it. ⛔The 1px step through the band where clusters
/// shed stays: that is the sweeps' own decision.
Future<void> sweepThe(
  WidgetTester tester,
  ValueNotifier<double> width,
  Iterable<double> widths,
  void Function(double width) look,
) async {
  for (final at in widths) {
    width.value = at;
    await tester.pumpAndSettle();
    // The sweep is only as good as the room it really gave: a pill held at
    // one wide width would pass every look.
    expect(tester.getSize(find.byType(BrushCanvasPanel)).width, at);
    look(at);
  }
}

/// [from] to [to], [step] apart — the widths a sweep stops at.
Iterable<double> widthsFrom(
  double from,
  double to,
  double Function(double width) step,
) sync* {
  for (var width = from; width <= to; width += step(width)) {
    yield width;
  }
}

/// Which of [keys] the pill still holds while it is drawn smaller than its
/// own size.
///
/// 🐛Since the pill took the page strip's law (08e58d6b1, 2026-10-14) a row
/// the fold under-budgets no longer runs off the capsule — it is shown
/// whole, smaller — so a clip check cannot see a mis-budget any more: with
/// `_gearWidth` or `_essentialBudget` at 0 both sweeps stayed green
/// (보드/인프라 2026-11-30, measured). The ladder is what keeps that shrink
/// for the last shape alone, Fit and the gear, which never fold; a row
/// shrunk with anything else still on it was promised room it did not have.
List<String> heldWhileShrunk(WidgetTester tester, Iterable<String> keys) {
  final fit = find.byKey(const ValueKey<String>('canvas-viewport-fit'));
  if (tester.getRect(fit).width >= tester.getSize(fit).width - 0.01) {
    return const <String>[];
  }
  return <String>[
    for (final key in keys)
      if (find.byKey(ValueKey<String>(key)).evaluate().isNotEmpty) key,
  ];
}

void main() {
  testWidgets('renders embedded canvas without temporary debug controls', (
    tester,
  ) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('brush-canvas-panel')),
      findsOneWidget,
    );
    expect(find.byType(InteractiveBrushEditCanvasView), findsOneWidget);
    expect(
      tester
          .widget<InteractiveBrushEditCanvasView>(
            find.byType(InteractiveBrushEditCanvasView),
          )
          .inputSettings(),
      BrushEditCanvasInputSettings(size: 10),
    );
    expect(
      find.byKey(
        const ValueKey<String>('interactive-brush-edit-canvas-view-listener'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-frame-1-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-frame-2-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-frame-3-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-workspace-undo-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-workspace-redo-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-workspace-reset-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-workspace-active-frame-label')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-workspace-status-text')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-workspace-debug-reset-help')),
      findsNothing,
    );
    expect(find.text('Debug Reset Session'), findsNothing);
    expect(find.text('Undo'), findsNothing);
    expect(find.text('Redo'), findsNothing);
    expect(find.text('Black'), findsNothing);
    expect(find.text('Red'), findsNothing);
  });

  testWidgets('canvas panel does not expose editable brush settings', (
    tester,
  ) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('brush-tool-options-bar')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-tool-size-slider')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-tool-opacity-slider')),
      findsNothing,
    );
  });

  testWidgets('🗣️a DOCKED panel\'s scrollbars are lanes of its own, flush '
      'with its edges and meeting at a corner of neither\'s; the floor keeps '
      'its short capsules (F-209, 유저 2026-09-28: 「가로 세로 스크롤바끼리 '
      '오른쪽끝에서 서로 겹치니까 안겹치도록」 · 「알약이아니라 패널로서 공간 '
      '차지해서」)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Rect rectOf(String key) =>
        tester.getRect(find.byKey(ValueKey<String>(key)));
    Future<(Rect, Rect, Rect)> barsWhen({required bool onFloor}) async {
      await tester.pumpWidget(floorPillHarness(width: 900, onFloor: onFloor));
      await tester.pumpAndSettle();
      return (
        rectOf('canvas-panbar-vertical'),
        rectOf('canvas-panbar-horizontal'),
        rectOf('canvas-editor-panel-shell'),
      );
    }

    // The harness panel is 900 × 420.
    const lane = AppScrollbarLane.thin;
    final (down, across, panel) = await barsWhen(onFloor: false);
    expect(
      down,
      Rect.fromLTRB(
        panel.right - lane,
        panel.top,
        panel.right,
        panel.bottom - lane,
      ),
      reason: 'the right lane runs from the top down to the corner',
    );
    expect(
      across,
      Rect.fromLTRB(
        panel.left,
        panel.bottom - lane,
        panel.right - lane,
        panel.bottom,
      ),
      reason: 'the bottom lane runs from the left across to the corner',
    );
    expect(down.overlaps(across), isFalse, reason: 'the two never cross');
    expect(
      rectOf('canvas-panbar-corner'),
      Rect.fromLTRB(
        panel.right - lane,
        panel.bottom - lane,
        panel.right,
        panel.bottom,
      ),
    );
    final (floor, floorAcross, _) = await barsWhen(onFloor: true);
    expect(floor.height, closeTo(420 * 0.34, 0.5));
    expect(floorAcross.width, closeTo(260, 0.5), reason: 'the floor\'s cap');
    expect(
      find.byKey(const ValueKey<String>('canvas-panbar-corner')),
      findsNothing,
      reason: 'the floor\'s bars float — no lanes, no corner',
    );
  });

  testWidgets('🗣️I-218: a panel that wears the vertical bar alone runs it '
      'the whole edge — docked the right lane down to the bottom, nothing '
      'across it and the artwork framed to the bottom; on the floor its '
      'capsule from under the pill\'s band to over the bottom edge, and the '
      'file name stops short of it '
      '(유저 2026-12-12: 「세로 스크롤바만 최대길이로」)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Rect rectOf(String key) =>
        tester.getRect(find.byKey(ValueKey<String>(key)));
    Future<CanvasViewport> pumpWhen({
      required bool onFloor,
      String? name,
    }) async {
      CanvasViewport? fitted;
      await tester.pumpWidget(
        floorPillHarness(
          width: 900,
          onFloor: onFloor,
          documentName: name,
          panbars: CanvasPanbars.tall,
          onViewportChanged: (view) => fitted = view,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      );
      await tester.pumpAndSettle();
      for (final key in ['canvas-panbar-horizontal', 'canvas-panbar-corner']) {
        expect(find.byKey(ValueKey<String>(key)), findsNothing, reason: key);
      }
      return fitted!;
    }

    // The harness panel is 900 × 420; the artwork is 300 × 300.
    const thin = AppScrollbarLane.thin;
    final docked = await pumpWhen(onFloor: false);
    final panel = rectOf('canvas-editor-panel-shell');
    expect(
      rectOf('canvas-panbar-vertical'),
      Rect.fromLTRB(panel.right - thin, panel.top, panel.right, panel.bottom),
      reason: 'the right lane runs the whole right edge',
    );
    final band = pillBandOf(tester);
    expect(
      renderOf(tester, docked).canvasToViewport(CanvasPoint(x: 150, y: 150)).y,
      closeTo(band + (420 - band) / 2, 0.5),
      reason: 'framed down to the bottom: no lane crosses it',
    );

    await pumpWhen(onFloor: true, name: 'a_very_long_file_name_' * 10);
    final floor = rectOf('canvas-editor-panel-shell');
    final down = rectOf('canvas-panbar-vertical');
    expect(down.width, AppScrollbarLane.thick);
    expect(
      (down.top, down.bottom, down.right),
      (floor.top + pillBandOf(tester), floor.bottom - 6, floor.right - 6),
      reason: 'under the pill\'s band to the bottom margin, at the edge',
    );
    expect(
      rectOf('canvas-document-name').right,
      lessThanOrEqualTo(down.left - 6 + 0.01),
      reason: 'the bar runs down beside the name: the name yields to it',
    );
  });

  testWidgets('🗣️F-440: the panel laid at the back has the thick bars, the '
      'same panel docked the thin ones — 「뒷 배경에 깔리는 패널만 두꺼운 '
      '스크롤바 사용」', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Size sizeOf(String key) =>
        tester.getSize(find.byKey(ValueKey<String>(key)));
    Future<void> pumpWhen({required bool onFloor}) async {
      await tester.pumpWidget(floorPillHarness(width: 900, onFloor: onFloor));
      await tester.pumpAndSettle();
    }

    for (final (onFloor, lane) in const [
      (true, AppScrollbarLane.thick),
      (false, AppScrollbarLane.thin),
    ]) {
      await pumpWhen(onFloor: onFloor);
      final where = onFloor ? 'on the floor' : 'docked';
      expect(sizeOf('canvas-panbar-vertical').width, lane, reason: where);
      expect(sizeOf('canvas-panbar-horizontal').height, lane, reason: where);
      // The bar inside, not only the seat around it: the thumb fills it.
      expect(
        sizeOf('canvas-viewport-vertical-scrollbar').width,
        lane,
        reason: where,
      );
      expect(
        sizeOf('canvas-viewport-horizontal-scrollbar').height,
        lane,
        reason: where,
      );
      // And any bar the panel holds hears the panel's lane.
      expect(
        AppScrollbarLaneScope.of(
          tester.element(find.byKey(const ValueKey<String>(
            'canvas-editor-panel-shell',
          ))),
        ),
        lane,
        reason: where,
      );
    }
  });

  testWidgets('a left pill the floor hands wider frames the artwork past '
      'its width — the floor tells the panel lying there', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<double> fitCentreWith(double width) async {
      CanvasViewport? fitted;
      await tester.pumpWidget(
        floorPillHarness(
          width: 900,
          onFloor: true,
          onViewportChanged: (view) => fitted = view,
          leftPill: barOn(CanvasEdge.left, Size(width, 40)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      );
      await tester.pumpAndSettle();
      return renderOf(
        tester,
        fitted!,
      ).canvasToViewport(CanvasPoint(x: 150, y: 150)).x;
    }

    final narrow = await fitCentreWith(28);
    expect(await fitCentreWith(60), closeTo(narrow + 16, 0.5));
  });

  testWidgets('🗣️F-209: a docked panel\'s lanes take their room, and every '
      'panel\'s pill and the floor\'s left pill their bands — Fit centres the '
      'artwork in what they leave, the pills floating on them; ringed on the '
      'artwork side (유저 2026-09-30: 「판정을 알약까지 포함해서 판정」 · '
      'F-346: the left edge as the top)', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // A rail's width, where the pill fills what it is given, and a floor's.
    for (final width in [220.0, 900.0]) {
      for (final onFloor in [false, true]) {
        CanvasViewport? fitted;
        await tester.pumpWidget(
          floorPillHarness(
            width: width,
            onFloor: onFloor,
            onViewportChanged: (view) => fitted = view,
            leftPill: testLeftPill,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('canvas-viewport-fit')),
        );
        await tester.pumpAndSettle();
        // The harness panel is `width` × 420; the artwork is 300 × 300.
        final lane = onFloor ? 0.0 : AppScrollbarLane.thin;
        final band = pillBandOf(tester);
        final where = '${onFloor ? 'floor' : 'docked'} at ${width}px';
        expect(band, greaterThan(30), reason: 'premise: the pill\'s band');
        // ⛔I-157: the left pill is the floor's — a docked panel stands none.
        expect(
          find.byKey(const ValueKey<String>('canvas-edge-brush')),
          onFloor ? findsOneWidget : findsNothing,
        );
        final leftBand = onFloor ? leftPillBandOf(tester) : 0.0;
        expect(
          leftBand,
          onFloor ? greaterThan(30) : 0,
          reason: 'premise: the left pill\'s band ($where)',
        );
        final centre = renderOf(
          tester,
          fitted!,
        ).canvasToViewport(CanvasPoint(x: 150, y: 150));
        expect(
          centre.x,
          closeTo(leftBand + (width - leftBand - lane) / 2, 0.5),
          reason: 'beside the left pill\'s band ($where)',
        );
        expect(
          centre.y,
          closeTo(band + (420 - band - lane) / 2, 0.5),
          reason: 'below the pill\'s band ($where)',
        );

        final panel = tester.getRect(
          find.byKey(const ValueKey<String>('canvas-editor-panel-shell')),
        );
        final pill = tester.getRect(
          find.byKey(const ValueKey<String>('canvas-view-pill')),
        );
        expect(
          pill.center.dx - panel.left,
          closeTo((width - lane) / 2, 0.5),
          reason: 'the pill holds the middle of what the lanes leave '
              '($where)',
        );
        expect(
          pill.right,
          lessThanOrEqualTo(panel.right - lane + 0.5),
          reason: 'and never reaches into a lane ($where)',
        );
        if (!onFloor) {
          continue;
        }
        // The left pill holds the middle of its edge, as the vertical bar
        // holds the middle of its own.
        final left = tester.getRect(
          find.byKey(const ValueKey<String>('canvas-edge-brush')),
        );
        final bar = tester.getRect(
          find.byKey(const ValueKey<String>('canvas-panbar-vertical')),
        );
        expect(left.center.dy - panel.top, closeTo(harnessHeight / 2, 0.5));
        expect(
          left.center.dy,
          closeTo(bar.center.dy, 0.5),
          reason: 'and the left pill the middle of its edge ($where)',
        );
      }
    }
    // What lies beside a lane is the pasteboard, a colour the user picks:
    // each lane is ringed on its artwork side, as a capsule is.
    await tester.pumpWidget(floorPillHarness(width: 900, onFloor: false));
    await tester.pumpAndSettle();
    Border ringOf(String key) {
      final lane = tester.widget<DecoratedBox>(
        find.byKey(ValueKey<String>(key)),
      );
      return (lane.decoration as BoxDecoration).border! as Border;
    }

    final ring = BorderSide(color: AppColors.backdrop);
    expect(ringOf('canvas-panbar-vertical').left, ring);
    expect(ringOf('canvas-panbar-horizontal').top, ring);
  });

  // ↩️The page strip's own until it went under the bars (F-383); the brush
  // pill took the edge and the law with it (I-34).
  group('the left pill and a rail lying on the floor\'s left edge', () {
    final shell = find.byKey(
      const ValueKey<String>('canvas-editor-panel-shell'),
    );
    final leftCapsule = find.byKey(const ValueKey<String>('canvas-edge-brush'));
    double pillLeft(WidgetTester tester) =>
        tester.getRect(leftCapsule).left - tester.getRect(shell).left;

    /// The floor at 900 × 420, a rail [rail] wide lying on its left edge
    /// over [band] — under a region [top] tall docked on top — Fit pressed:
    /// where the left pill stands in from the box's edge, and where Fit put
    /// the artwork's middle.
    Future<({double left, double centre})> fitBeside(
      WidgetTester tester, {
      required double rail,
      required CanvasFloorBand band,
      double top = 0,
    }) async {
      CanvasViewport? fitted;
      await tester.pumpWidget(
        floorPillHarness(
          width: 900,
          onFloor: true,
          floorCover: EdgeInsets.only(left: rail, top: top),
          floorLeftRailBand: band,
          onViewportChanged: (view) => fitted = view,
          leftPill: testLeftPill,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      );
      await tester.pumpAndSettle();
      return (
        left: pillLeft(tester),
        centre: renderOf(
          tester,
          fitted!,
        ).canvasToViewport(CanvasPoint(x: 150, y: 150)).x,
      );
    }

    // A short rail panel: its band ends far above the left pill, which
    // stands in the middle of its room.
    const above = (top: 0.0, bottom: 120.0);

    // 🗣️F-607 (유저 2026-11-16): 「바닥 도킹으로 타임시트패널깔고
    // 확인해봣는데, 캔버스랑 타임시트패널이랑 서로 브러시 알약 위치가 다름.
    // 타임시트가 좀 더 위쪽인느낌. 사본만든거같은데 캔버스쪽에 맞춰서 법
    // 통일」. The canvas lays nothing under its bar; a timesheet lays its
    // page turner there, a viewer its file's name.
    const turner = CanvasTransportBand(
      height: 30,
      child: SizedBox(height: 30),
    );

    Future<Rect> pillOver(
      WidgetTester tester, {
      String? name,
      CanvasTransportBand? transport,
      TestBar? pill,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        floorPillHarness(
          width: 900,
          onFloor: true,
          documentName: name,
          transport: transport,
          leftPill: pill ?? testLeftPill,
        ),
      );
      await tester.pumpAndSettle();
      return tester.getRect(leftCapsule);
    }

    testWidgets('🗣️F-607: the left pill stands where the canvas stands it, '
        'whatever a panel lays under its bar', (tester) async {
      final canvas = await pillOver(tester);
      expect(
        await pillOver(tester, transport: turner),
        canvas,
        reason: 'a timesheet\'s page turner',
      );
      expect(
        await pillOver(tester, name: 'cut_012.tvpp'),
        canvas,
        reason: 'a viewer\'s file name',
      );
      expect(
        await pillOver(tester, name: 'cut_012.tvpp', transport: turner),
        canvas,
      );
    });

    testWidgets('a left pill as tall as its edge keeps it: the name and the '
        'transport under it step in past it', (tester) async {
      final pill = await pillOver(
        tester,
        name: 'cut_012.tvpp',
        transport: turner,
        pill: tallLeftPill,
      );
      final name = tester.getRect(
        find.byKey(const ValueKey<String>('canvas-document-name')),
      );
      final transport = tester.getRect(
        find.byKey(const ValueKey<String>('canvas-transport')),
      );
      expect(name.bottom, lessThanOrEqualTo(transport.top));
      expect(pill.bottom, greaterThan(transport.top), reason: '⛔premise');
      expect(name.left, closeTo(pill.right + 6, 0.01));
      expect(transport.left, closeTo(pill.right + 6, 0.01));
    });

    testWidgets('🗣️F-530: a file name cut on its plate says itself whole, and '
        'a press on the plate is still the canvas\'s', (tester) async {
      await tester.binding.setSurfaceSize(const Size(300, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(SummonedTooltip.dismiss);
      final name = 'a_very_long_file_name_' * 10;
      await tester.pumpWidget(
        floorPillHarness(width: 300, onFloor: true, documentName: name),
      );
      await tester.pumpAndSettle();
      final plate = find.byKey(const ValueKey<String>('canvas-document-name'));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(plate));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(SummonedTooltip.debugShownMessage, name);

      final hits = tester.hitTestOnBinding(tester.getCenter(plate));
      expect(
        hits.path.map((entry) => entry.target),
        isNot(contains(tester.renderObject(plate))),
        reason: 'a press there reaches past the plate',
      );
    });

    testWidgets('F-346: a rail that is not beside the left pill leaves it on '
        'the box\'s own left edge, so Fit pays the rail or the pill, '
        'whichever reaches further — never the two end to end', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final narrow = await fitBeside(tester, rail: 20, band: above);
      final pill = leftPillBandOf(tester);
      expect(narrow.left, closeTo(6, 0.01), reason: 'on the box\'s own edge');
      expect(pill, greaterThan(20), reason: '⛔premise: it reaches past');
      expect(narrow.centre, closeTo(pill + (900 - pill) / 2, 0.5));

      final wide = await fitBeside(tester, rail: 200, band: above);
      expect(wide.left, closeTo(6, 0.01));
      expect(
        pill,
        lessThan(200),
        reason: '⛔premise: the rail\'s edge reaches past the pill',
      );
      expect(wide.centre, closeTo(200 + (900 - 200) / 2, 0.5));
    });

    testWidgets('🗣️R4 · R3 #5: a rail beside the left pill takes it past the '
        'rail, as the vertical bar steps past the right one — under a rail '
        'nothing on it could be reached — and then Fit pays the two end to '
        'end', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Read where nothing is beside it: its band, and the span it holds.
      await fitBeside(tester, rail: 200, band: above);
      final pill = leftPillBandOf(tester);
      final span = tester
          .getRect(leftCapsule)
          .shift(-tester.getRect(shell).topLeft);
      final sum = 200 + pill + (900 - 200 - pill) / 2;
      const larger = 200 + (900 - 200) / 2;

      final along = await fitBeside(
        tester,
        rail: 200,
        band: (top: 0, bottom: 420),
      );
      expect(along.left, closeTo(206, 0.01), reason: 'the rail, the margin');
      expect(along.centre, closeTo(sum, 0.5));

      // ★At the pill's own ends: Fit asks what the pill's seat decided, not
      // about the middle of the edge.
      final reaching = await fitBeside(
        tester,
        rail: 200,
        band: (top: 0, bottom: span.top + 1),
      );
      expect(reaching.left, closeTo(206, 0.01), reason: 'one pixel into it');
      expect(reaching.centre, closeTo(sum, 0.5));
      final touching = await fitBeside(
        tester,
        rail: 200,
        band: (top: 0, bottom: span.top),
      );
      expect(touching.left, closeTo(6, 0.01), reason: 'ends where it starts');
      expect(touching.centre, closeTo(larger, 0.5));
      final below = await fitBeside(
        tester,
        rail: 200,
        band: (top: span.bottom, bottom: 420),
      );
      expect(below.left, closeTo(6, 0.01), reason: 'starts where it ends');
      expect(below.centre, closeTo(larger, 0.5));

      // ★Under a region docked on top the pill holds the middle of what is
      // left, and the rail's band is read on the floor's own axis.
      await fitBeside(tester, rail: 200, band: above, top: 200);
      final lower = tester
          .getRect(leftCapsule)
          .shift(-tester.getRect(shell).topLeft);
      expect(lower.top, greaterThan(span.top), reason: '⛔premise: lower');
      final underRegion = await fitBeside(
        tester,
        rail: 200,
        band: (top: 200, bottom: lower.top + 1),
        top: 200,
      );
      expect(underRegion.left, closeTo(206, 0.01));
      expect(underRegion.centre, closeTo(sum, 0.5));
    });

    testWidgets('a panel shorter than the left pill gets the whole pill, '
        'smaller, from one end of the edge to the other', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        floorPillHarness(
          width: 900,
          onFloor: true,
          leftPill: tallLeftPill,
        ),
      );
      await tester.pumpAndSettle();
      final box = tester.getRect(shell);
      final capsule = tester.getRect(leftCapsule);
      expect(capsule.top, closeTo(box.top + 6, 0.01));
      expect(capsule.bottom, closeTo(box.bottom - 6, 0.01));
      expect(capsule.width, lessThan(28), reason: 'the whole of it, smaller');
    });

    testWidgets('a left pill that grows into a rail\'s band steps past it, '
        'and the fit the panel paints is of that frame', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // The band ends between the short pill's top and the tall one's.
      Widget withPill(double height) => floorPillHarness(
        width: 900,
        onFloor: true,
        floorCover: const EdgeInsets.only(left: 200),
        floorLeftRailBand: (top: 0, bottom: 150),
        unframedFit: const Rect.fromLTWH(0, 0, 300, 300),
        leftPill: barOn(CanvasEdge.left, Size(28, height)),
      );
      // What the panel paints: the fit resolves at the read, never stored.
      double paintedCentre() => tester
          .widget<CanvasViewportGestureLayer>(
            find.byType(CanvasViewportGestureLayer),
          )
          .viewport
          .canvasToViewport(CanvasPoint(x: 150, y: 150))
          .x;

      await tester.pumpWidget(withPill(40));
      await tester.pumpAndSettle();
      final pill = leftPillBandOf(tester);
      expect(
        tester.getRect(leftCapsule).top - tester.getRect(shell).top,
        greaterThan(150),
        reason: '⛔premise: the short pill is clear of the band',
      );
      expect(paintedCentre(), closeTo(200 + (900 - 200) / 2, 0.5));

      await tester.pumpWidget(withPill(240));
      expect(pillLeft(tester), closeTo(206, 0.01));
      expect(
        paintedCentre(),
        closeTo(200 + pill + (900 - 200 - pill) / 2, 0.5),
      );
    });
  });

  group('🗣️the brush\'s bar on any edge (유저 2026-12-24: 「스크롤바나 다른 '
      '알약이랑 겹치면 그거보다 패널쪽으로 파고들어서 … 세로스크롤바/브러시바 '
      '가 되도록」)', () {
    Rect at(WidgetTester tester, String key) => tester
        .getRect(find.byKey(ValueKey<String>(key)))
        .shift(
          -tester
              .getRect(
                find.byKey(const ValueKey<String>('canvas-editor-panel-shell')),
              )
              .topLeft,
        );

    const stood = Size(28, 200);
    const lying = Size(300, 44);

    /// The floor at 900 × 420 with [bar] on it, Fit pressed: where Fit put
    /// the artwork's middle.
    Future<Offset> fitWith(
      WidgetTester tester,
      TestBar? bar, {
      EdgeInsets cover = EdgeInsets.zero,
      CanvasFloorBand? rightRail,
      CanvasTransportBand? transport,
      String? name,
      CanvasPanbars panbars = CanvasPanbars.both,
      double width = 900,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      CanvasViewport? fitted;
      await tester.pumpWidget(
        floorPillHarness(
          width: width,
          onFloor: true,
          leftPill: bar,
          floorCover: cover,
          floorRightRailBand: rightRail,
          transport: transport,
          documentName: name,
          panbars: panbars,
          onViewportChanged: (view) => fitted = view,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      );
      await tester.pumpAndSettle();
      final centre = renderOf(
        tester,
        fitted!,
      ).canvasToViewport(CanvasPoint(x: 150, y: 150));
      return Offset(centre.x, centre.y);
    }

    testWidgets('right: at its middle it keeps the edge and the vertical bar '
        'steps in past it; at its end the two do not meet, and the bar stays',
        (tester) async {
      await fitWith(tester, null);
      final own = at(tester, 'canvas-panbar-vertical');
      final centre = await fitWith(tester, barOn(CanvasEdge.right, stood));
      final bar = at(tester, 'canvas-edge-brush');
      expect(bar.right, 900 - 6);
      expect(at(tester, 'canvas-panbar-vertical').right, bar.left - 6);
      expect(at(tester, 'canvas-panbar-vertical').center.dy, own.center.dy);
      expect(
        centre.dx,
        closeTo((bar.left - 6) / 2, 0.5),
        reason: 'Fit keeps the artwork clear of the bar',
      );

      await fitWith(
        tester,
        barOn(CanvasEdge.right, const Size(28, 100), along: 1),
      );
      expect(at(tester, 'canvas-edge-brush').bottom, harnessHeight - 6);
      expect(at(tester, 'canvas-panbar-vertical'), own);
    });

    testWidgets('right, beside a rail: the rail, the bar, the scroll bar', (
      tester,
    ) async {
      final centre = await fitWith(
        tester,
        barOn(CanvasEdge.right, stood),
        cover: const EdgeInsets.only(right: 200),
        rightRail: (top: 0, bottom: harnessHeight),
      );
      final bar = at(tester, 'canvas-edge-brush');
      expect(bar.right, 900 - 200 - 6);
      expect(at(tester, 'canvas-panbar-vertical').right, bar.left - 6);
      expect(centre.dx, closeTo((bar.left - 6) / 2, 0.5));
    });

    testWidgets('right, over a view whose scroll bar runs the whole edge', (
      tester,
    ) async {
      await fitWith(
        tester,
        barOn(CanvasEdge.right, const Size(28, 100), along: 1),
        panbars: CanvasPanbars.tall,
      );
      final bar = at(tester, 'canvas-edge-brush');
      expect(at(tester, 'canvas-panbar-vertical').right, bar.left - 6);
    });

    testWidgets('top: in the middle the view pill stands under it, at a '
        'corner beside it — and Fit keeps below whichever is lower', (
      tester,
    ) async {
      final centre = await fitWith(tester, barOn(CanvasEdge.top, lying));
      final bar = at(tester, 'canvas-edge-brush');
      final pill = at(tester, 'canvas-view-pill');
      expect(bar.top, 6);
      expect(bar.center.dx, 450);
      expect(pill.top, bar.bottom + 6);
      expect(pill.center.dx, closeTo(450, 0.5));
      final under = pill.bottom + 6;
      expect(centre.dy, closeTo(under + (harnessHeight - under) / 2, 0.5));

      final corner = await fitWith(
        tester,
        barOn(CanvasEdge.top, const Size(100, 44), along: 0),
      );
      expect(at(tester, 'canvas-edge-brush').left, 6);
      expect(at(tester, 'canvas-view-pill').top, 6);
      final foot = at(tester, 'canvas-edge-brush').bottom + 6;
      expect(foot, greaterThan(at(tester, 'canvas-view-pill').bottom + 6));
      expect(corner.dy, closeTo(foot + (harnessHeight - foot) / 2, 0.5));
    });

    testWidgets('top, over a view whose scroll bar runs the whole edge: the '
        'bar starts under the view pill where that stands now', (tester) async {
      await fitWith(
        tester,
        barOn(CanvasEdge.top, lying),
        panbars: CanvasPanbars.tall,
      );
      expect(
        at(tester, 'canvas-panbar-vertical').top,
        at(tester, 'canvas-view-pill').bottom + 6,
      );
    });

    testWidgets('bottom: the scroll bar, the transport and the name stand '
        'over it', (tester) async {
      final centre = await fitWith(tester, barOn(CanvasEdge.bottom, lying));
      final bar = at(tester, 'canvas-edge-brush');
      expect(bar.bottom, harnessHeight - 6);
      expect(at(tester, 'canvas-panbar-horizontal').bottom, bar.top - 6);
      final band = pillBandOf(tester);
      expect(centre.dy, closeTo(band + (bar.top - 6 - band) / 2, 0.5));

      final over = await fitWith(
        tester,
        barOn(CanvasEdge.bottom, lying),
        transport: const CanvasTransportBand(
          height: 30,
          child: SizedBox(height: 30),
        ),
        name: 'cut_012.tvpp',
      );
      final transport = at(tester, 'canvas-transport');
      final scroll = at(tester, 'canvas-panbar-horizontal');
      expect(at(tester, 'canvas-edge-brush'), bar);
      expect(transport.bottom, bar.top - 6);
      expect(scroll.bottom, transport.top - 6);
      expect(at(tester, 'canvas-document-name').bottom, scroll.top - 6);
      expect(over.dy, closeTo(band + (transport.top - 6 - band) / 2, 0.5));
    });

    for (final edge in const [CanvasEdge.left, CanvasEdge.right]) {
      testWidgets('${edge.name}, in a narrow window: what the bar reaches on '
          'the top and the bottom edge stands aside from it', (tester) async {
        await fitWith(
          tester,
          barOn(edge, const Size(52, 600)),
          width: 160,
        );
        final bar = at(tester, 'canvas-edge-brush');
        final pill = at(tester, 'canvas-view-pill');
        final scroll = at(tester, 'canvas-panbar-horizontal');
        for (final (what, name) in [(pill, 'pill'), (scroll, 'scroll bar')]) {
          expect(
            what.inflate(6 - 0.01).overlaps(bar),
            isFalse,
            reason: 'the $name at $what, the bar at $bar',
          );
          expect(what.left, greaterThanOrEqualTo(6 - 0.01), reason: name);
          expect(what.right, lessThanOrEqualTo(160 - 6 + 0.01), reason: name);
        }
      });
    }
  });

  testWidgets('🗣️playback\'s fit — the frame an owner hands a view nobody '
      'framed — keeps below the pill\'s band as Fit does, on the floor and '
      'docked (유저 2026-09-30: 「캔버스 재생시나 그런거」)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final onFloor in [false, true]) {
      await tester.pumpWidget(
        floorPillHarness(
          width: 900,
          onFloor: onFloor,
          unframedFit: const Rect.fromLTWH(0, 0, 300, 300),
        ),
      );
      await tester.pumpAndSettle();
      // What the panel paints: the fit resolves at the read, never stored.
      final painted = tester
          .widget<CanvasViewportGestureLayer>(
            find.byType(CanvasViewportGestureLayer),
          )
          .viewport;
      final lane = onFloor ? 0.0 : AppScrollbarLane.thin;
      final band = pillBandOf(tester);
      final top = painted.canvasToViewport(CanvasPoint(x: 150, y: 0));
      final centre = painted.canvasToViewport(CanvasPoint(x: 150, y: 150));
      final where = onFloor ? 'floor' : 'docked';
      expect(band, greaterThan(30), reason: 'premise: the pill\'s band');
      expect(top.y, greaterThan(band), reason: 'clear of the pill ($where)');
      expect(
        centre.y,
        closeTo(band + (420 - band - lane) / 2, 0.5),
        reason: 'in the middle of what the band and the lane leave ($where)',
      );
    }
  });

  testWidgets('유저 R4 #4·#5: the pill and BOTH panbars sit the same distance '
      'from the edge they ride, at a floor width and at a rail width', (
    tester,
  ) async {
    // 그 패딩거리 다 통일되있는거맞나? 상단에 알약은 거리 짧은데 가로스크롤바는
    // 더 떨어진 느낌이거든?
    //
    // They come off ONE constant, so the answer is yes — and this is the
    // test that says so, because "they read off the same number" is not the
    // same claim as "they land in the same place". Each of the three is
    // positioned against a different edge through a different Stack, and two
    // of them are additionally offset by the floor's cover.
    //
    // The rail width is here for 유저 R4 #4 (타임시트나 콘티 패널의 알약이
    // 패널탭과의 거리가 너무 먼 것 같다): the sheet panels mount this exact
    // shell, so if their pill really sat lower it would have to be the shell
    // measuring differently at 260px. It does not — the gap is the same
    // number at both widths, and what changes is only how large that number
    // reads beside a 30px tab strip instead of a 48px one.
    //
    // The bars are measured on the FLOOR: a docked panel's are lanes flush
    // with its edges (F-209), pinned above.
    const margin = 6.0;

    Future<Rect> gapsAt(Size size, String key, {bool onFloor = false}) async {
      await tester.binding.setSurfaceSize(size);
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final panel = BrushCanvasPanel(
        coordinator: BrushCanvasFixture.createCoordinator(
          frameKeys: frameKeys,
        ),
        availableFrameKeys: frameKeys,
        cacheInvalidationSink: BrushEditCacheInvalidationSink(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: onFloor
                ? CanvasFloorInsets(insets: EdgeInsets.zero, child: panel)
                : panel,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getRect(find.byKey(ValueKey<String>(key)));
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final size in const [Size(1400, 900), Size(260, 700)]) {
      final panel = size;
      for (final onFloor in [false, true]) {
        final pill = await gapsAt(size, 'canvas-view-pill', onFloor: onFloor);
        expect(
          pill.top,
          closeTo(margin, 0.5),
          reason:
              'the pill hangs off the TOP edge at ${size.width}px '
              '(${onFloor ? 'floor' : 'docked'})',
        );
      }

      final hBar = await gapsAt(
        size,
        'canvas-panbar-horizontal',
        onFloor: true,
      );
      expect(
        panel.height - hBar.bottom,
        closeTo(margin, 0.5),
        reason: 'the horizontal bar rides the BOTTOM edge at ${size.width}px',
      );

      final vBar = await gapsAt(
        size,
        'canvas-panbar-vertical',
        onFloor: true,
      );
      expect(
        panel.width - vBar.right,
        closeTo(margin, 0.5),
        reason: 'the vertical bar rides the RIGHT edge at ${size.width}px',
      );
    }
  });

  testWidgets(
    'renders compact canvas editor panel shell and viewport controls',
    (tester) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final coordinator = BrushCanvasFixture.createCoordinator(
        frameKeys: frameKeys,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('canvas-editor-panel-shell')),
        findsOneWidget,
      );
      // R2 #12: no status strip, docked or floating. The project name and
      // the layer readout are gone from every canvas panel — the user asked
      // for the space back and will ask for a pill if they want them.
      expect(
        find.byKey(const ValueKey<String>('canvas-editor-panel-status-strip')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-status-capsule')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-editor-panel-content')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-panbar-vertical')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-view-pill')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-label')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
        findsOneWidget,
      );
      // The pill shows the READOUT and Fit, and nothing else about the view
      // (유저 확정 2026-08-13). The − and + steps are gone — the readout is
      // already a drag and a tap to type — and 1:1 is one tap away, behind
      // the gear.
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-out')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-in')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-reset')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-settings')),
        findsOneWidget,
      );
      // The ⋮ every panel's settings wear (I-212-Q2) — ↩️a gear.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('canvas-viewport-settings')),
          matching: find.byIcon(Icons.more_vert),
        ),
        findsOneWidget,
      );
      await openViewSettings(tester);
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-reset')),
        findsOneWidget,
      );
    },
  );

  testWidgets('a narrow pill keeps Fit and the gear, and never overflows '
      '(the readout is what sheds)', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
      canvasSize: const CanvasSize(width: 300, height: 300),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 280,
            height: 360,
            child: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
              canvasSize: const CanvasSize(width: 300, height: 300),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // The two that may never shed: Fit, because no gesture replaces it, and
    // the gear, because it is the only way to what is behind it.
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-settings')),
      findsOneWidget,
    );
    // …and everything the pill used to squeeze in beside them is one tap
    // away instead of fighting for the width.
    await openViewSettings(tester);
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-reset')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-settings-view-row')),
      findsOneWidget,
    );
    // Rotate and flip are IN the list at this width — they used to give up
    // their space instead of overflowing, and now there is no width where
    // they have to, because they never compete for the pill's.
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-rotate-ccw')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-flip')),
      findsOneWidget,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('Fit stays INSIDE the pill at every width the shed passes '
      'through — no band where it is clipped away', (tester) async {
    // The shedding ladder budgets the host's leading controls at every
    // threshold but one: `bare`, the gate on the leading controls
    // themselves, compared the raw width. That left a band — measured at
    // 206..250px — where the pill kept all of a paper panel's controls and
    // pushed Fit out past its own ClipPath: invisible and unhittable, in
    // exactly the narrow panel the code promises it to. It blinked back in
    // below 206, so the button flickered as a rail was dragged.
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final leading = <Widget>[
      for (var i = 0; i < 7; i += 1)
        SizedBox(key: ValueKey<String>('probe-leading-$i'), width: 26),
    ];

    for (final width in [160.0, 190.0, 206.0, 215.0, 230.0, 250.0, 300.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: width,
              height: 360,
              child: BrushCanvasPanel(
                coordinator: BrushCanvasFixture.createCoordinator(
                  frameKeys: frameKeys,
                ),
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                allowViewRotation: false,
                bottomBarLeading: leading,
                bottomBarHostToken: width,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final pill = tester.getRect(
        find.byKey(const ValueKey<String>('canvas-view-pill')),
      );
      final fit = tester.getRect(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      );
      expect(
        fit.right,
        lessThanOrEqualTo(pill.right + 0.5),
        reason: 'Fit clipped off the pill at $width',
      );
      // Since 08e58d6b1 the band shows up as a pill shrunk with the leading
      // controls still on it, not as Fit past the clip — see heldWhileShrunk.
      expect(
        heldWhileShrunk(tester, [
          'canvas-viewport-zoom-label',
          for (var i = 0; i < 7; i += 1) 'probe-leading-$i',
        ]),
        isEmpty,
        reason: 'the pill kept them and shrank at $width',
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'the pill overflowed at $width',
      );
    }
  });

  testWidgets('the pill NEVER stands down — a panel too narrow for the zoom '
      'cluster still has Fit', (tester) async {
    // It used to disappear below 190px, on the reading that a capsule
    // around an empty row says nothing. With the docked bar gone (R2 #13)
    // the row is never empty, and the panel narrow enough to have lost the
    // pill is the one that needed it most — Fit is the only control here
    // with no gesture that replaces it.
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
      canvasSize: const CanvasSize(width: 300, height: 300),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 150,
            height: 360,
            child: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              canvasSize: const CanvasSize(width: 300, height: 300),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('canvas-view-pill')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      findsOneWidget,
    );
    // …and everything that does not fit has left rather than overflowed.
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-label')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing the pill shows escapes the capsule, at any width', (
    tester,
  ) async {
    // 🐛The pill sheds clusters at thresholds it computes from the width it
    // is given, and every one of those thresholds has to budget the host's
    // own controls too. A threshold that under-budgets does not overflow
    // loudly — the capsule CLIPS, so the button is still in the tree, still
    // found by `find.byKey`, and simply cannot be seen or pressed. That is
    // how Fit spent a release outside the clip in a 206..250px band.
    //
    // The gear inherited the hazard when it arrived (유저 확정 2026-08-13):
    // it never sheds, so a budget that does not count it promises room the
    // pill has already spent. This sweep is what turned `_essentialBudget`
    // from a number someone added up into a number someone measured — put
    // it back to its pre-gear 60 and the gear left the capsule in a
    // 152..172px band with three host controls, 228..248px with six. Since
    // 08e58d6b1 the same 60 keeps the three and shrinks the pill instead,
    // at 158..165px (measured 2026-11-30) — heldWhileShrunk is what sees it.
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 500));
    final swept = ValueNotifier<double>(60);
    addTearDown(swept.dispose);

    Future<void> mountWith(int leadingCount) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ValueListenableBuilder<double>(
                valueListenable: swept,
                builder: (_, width, child) =>
                    SizedBox(width: width, height: 420, child: child),
                child: BrushCanvasPanel(
                  coordinator: BrushCanvasFixture.createCoordinator(
                    frameKeys: frameKeys,
                  ),
                  availableFrameKeys: frameKeys,
                  cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                  paperColor: 0xFFFFFFFF,
                  onPaperColorChanged: (_) {},
                  // Six is what the media viewer asked for before ⑤ and ⑥
                  // took its register, swap and page controls off the pill.
                  bottomBarLeading: [
                    for (var i = 0; i < leadingCount; i += 1)
                      AppIconButton(
                        keyValue: 'probe-leading-$i',
                        tooltip: 'probe $i',
                        icon: const Icon(Icons.circle),
                        onPressed: () {},
                      ),
                  ],
                  bottomBarHostToken: leadingCount,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Mounted, but not fully inside the capsule that clips it.
    List<String> escapees(int leadingCount) {
      final capsule = find.byKey(const ValueKey<String>('canvas-view-pill'));
      // The pill never stands down, so its absence is itself a failure.
      expect(capsule, findsOneWidget);
      final box = tester.getRect(capsule);
      final out = <String>[];
      for (final key in <String>[
        'canvas-viewport-fit',
        'canvas-viewport-settings',
        'canvas-viewport-zoom-label',
        for (var i = 0; i < leadingCount; i += 1) 'probe-leading-$i',
      ]) {
        final finder = find.byKey(ValueKey<String>(key));
        if (finder.evaluate().isEmpty) {
          continue; // shed, which is the correct way to not fit
        }
        final rect = tester.getRect(finder);
        if (rect.left < box.left - 0.5 || rect.right > box.right + 0.5) {
          out.add(key);
        }
      }
      return out;
    }

    // …and at 2× the OS text size, where the readouts the ladder adds up
    // are wider (text-scale-fixed-height-bars): a ladder that budgeted their
    // 1× widths would keep groups the capsule then clips.
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (scale, leadingCount) in const [
      (1.0, 0),
      (1.0, 3),
      (1.0, 6),
      (2.0, 0),
      (2.0, 3),
      (2.0, 6),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final bad = <String>[];
      // 1px through the band where clusters actually shed — a coarser step
      // walked straight past a width that overflowed by 2px — and coarse
      // above it, where nothing sheds and only the arithmetic is on trial.
      // 🚨From under the pill's LAST shape, Fit and the gear (a panel under
      // 103px — the timesheet's rail below a 438px window): there all it
      // can do is get smaller. ↩️From 120 it never looked.
      swept.value = 60;
      await mountWith(leadingCount);
      await sweepThe(
        tester,
        swept,
        widthsFrom(60, 620, (width) => scale > 1 ? 4 : (width < 340 ? 1 : 8)),
        (width) {
          for (final key in escapees(leadingCount)) {
            bad.add('${width.toInt()}px: $key');
          }
          for (final key in heldWhileShrunk(tester, [
            'canvas-viewport-zoom-label',
            ...floorPillKeys,
            for (var i = 0; i < leadingCount; i += 1) 'probe-leading-$i',
          ])) {
            bad.add('${width.toInt()}px: $key shown smaller');
          }
          final exception = tester.takeException();
          if (exception != null) {
            bad.add('${width.toInt()}px: $exception');
          }
        },
      );
      expect(
        bad,
        isEmpty,
        reason:
            'at $scale×, with $leadingCount host controls, the pill pushed '
            'something '
            'outside its own clip, or kept it and shrank',
      );
    }
  });

  testWidgets('nor on the FLOOR, where it holds everything at once', (
    tester,
  ) async {
    // The same sweep for the pill that starts unfolded. It carries twelve
    // more controls than the rail's, so it is the one whose arithmetic can
    // actually be wrong — and the failure mode is identical: the capsule
    // clips, so a mis-budgeted control is in the tree, found by find.byKey,
    // and cannot be seen or pressed.
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    final swept = ValueNotifier<double>(120);
    addTearDown(swept.dispose);

    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (scale, leadingCount) in const [
      (1.0, 0),
      (1.0, 2),
      (2.0, 0),
      (2.0, 2),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final bad = <String>[];
      swept.value = 120;
      await tester.pumpWidget(
        floorPillHarness(
          width: 120,
          onFloor: true,
          leadingCount: leadingCount,
          sweptWidth: swept,
        ),
      );
      await tester.pumpAndSettle();
      await sweepThe(
        tester,
        swept,
        widthsFrom(120, 900, (width) => scale > 1 ? 4 : (width < 620 ? 1 : 8)),
        (width) {
          final capsule = find.byKey(
            const ValueKey<String>('canvas-view-pill'),
          );
          expect(capsule, findsOneWidget);
          final box = tester.getRect(capsule);
          final held = <String>[
            'canvas-viewport-zoom-label',
            ...floorPillKeys,
            for (var i = 0; i < leadingCount; i += 1) 'probe-leading-$i',
          ];
          for (final key in <String>[
            'canvas-viewport-fit',
            'canvas-viewport-settings',
            ...held,
          ]) {
            final finder = find.byKey(ValueKey<String>(key));
            if (finder.evaluate().isEmpty) {
              continue; // folded, which is the correct way to not fit
            }
            final rect = tester.getRect(finder);
            if (rect.left < box.left - 0.5 || rect.right > box.right + 0.5) {
              bad.add('${width.toInt()}px: $key');
            }
          }
          for (final key in heldWhileShrunk(tester, held)) {
            bad.add('${width.toInt()}px: $key shown smaller');
          }
          final exception = tester.takeException();
          if (exception != null) {
            bad.add('${width.toInt()}px: $exception');
          }
        },
      );
      expect(
        bad,
        isEmpty,
        reason:
            'at $scale×, with $leadingCount host controls, the floor pill '
            'pushed '
            'something outside its own clip, or kept it and shrank',
      );
    }
  });

  testWidgets('a wide floor pill lays everything out and has NO gear', (
    tester,
  ) async {
    // 유저 확정 2026-08-13: 「캔버스패널은 너무 설정에 다넣었어 … 설정에 있는거
    // 다 빼」. The gear stopped being a decision about which controls are
    // common and became the place the ones that did not fit went — so with
    // room for all of them there is nothing behind it and it is not drawn.
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    await tester.pumpWidget(floorPillHarness(width: 900, onFloor: true));
    await tester.pumpAndSettle();

    for (final key in floorPillKeys) {
      expect(
        find.byKey(ValueKey<String>(key)),
        findsOneWidget,
        reason: '$key belongs on a floor pill with room for it',
      );
    }
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-label')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-settings')),
      findsNothing,
      reason: 'nothing folded, so the gear has nothing to hold',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the SAME panel off the floor keeps its gear at that width', (
    tester,
  ) async {
    // 유저 확정: 「바닥 둘만」. A sub viewer dragged as wide as the floor is
    // still not the floor — the rule is about WHERE a panel is, not about
    // how much room it happens to have.
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    await tester.pumpWidget(floorPillHarness(width: 900, onFloor: false));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-settings')),
      findsOneWidget,
    );
    for (final key in floorPillKeys) {
      expect(
        find.byKey(ValueKey<String>(key)),
        findsNothing,
        reason: '$key stays folded off the floor, however wide the panel is',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a floor pill folds outside-in, and lands on the rail bar', (
    tester,
  ) async {
    // The fold ORDER the user gave: colours, rotate/flip, 1:1, the host's
    // own verbs, the zoom steps. Each width below is a step further down
    // that ladder, and the last one is the bar every other panel wears —
    // which is the whole point of 「최대로 버튼 사라지는건 지금 고치기 전
    // 상황되도록」: folding cannot cost more than the old bar already did.
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));

    Future<Set<String>> shownAt(double width) async {
      await tester.pumpWidget(floorPillHarness(width: width, onFloor: true));
      await tester.pumpAndSettle();
      return <String>{
        for (final key in floorPillKeys)
          if (find.byKey(ValueKey<String>(key)).evaluate().isNotEmpty) key,
      };
    }

    final wide = await shownAt(900);
    final medium = await shownAt(420);
    final narrow = await shownAt(300);
    final tiny = await shownAt(150);

    // Every step is a SUBSET of the one before it. A fold that brought
    // something back would be a control blinking in and out as a rail is
    // dragged, which is the defect this bar has had once already.
    expect(wide.containsAll(medium), isTrue, reason: '$wide -> $medium');
    expect(medium.containsAll(narrow), isTrue, reason: '$medium -> $narrow');
    expect(narrow.containsAll(tiny), isTrue, reason: '$narrow -> $tiny');
    expect(medium, isNot(equals(wide)));

    // The colours go first — a choice you make once a project.
    expect(medium.contains('canvas-paper-color-button'), isFalse);
    expect(medium.contains('canvas-viewport-zoom-in'), isTrue);

    // …and the end of the ladder is exactly the bar a rail panel wears.
    expect(tiny, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-settings')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-label')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('what folded off the floor pill is IN the gear', (tester) async {
    // The promise the fold makes: nothing is cut off, it is one tap away.
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    await tester.pumpWidget(floorPillHarness(width: 420, onFloor: true));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('canvas-paper-color-button')),
      findsNothing,
    );
    await openViewSettings(tester);
    expect(
      find.byKey(const ValueKey<String>('canvas-paper-color-button')),
      findsOneWidget,
      reason: 'the colours folded, so the gear is where they went',
    );
  });

  testWidgets('the zoom steps exist ONLY where the floor put them', (
    tester,
  ) async {
    // ⛔They fold into the gear like everything else — but only on a panel
    // that had them. Listing them in a rail panel's gear would hand it two
    // controls it has never had at any width.
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    await tester.pumpWidget(floorPillHarness(width: 150, onFloor: false));
    await tester.pumpAndSettle();

    await openViewSettings(tester);
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-in')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-reset')),
      findsOneWidget,
      reason: '1:1 is in every gear — it is the zoom steps that are not',
    );
  });

  // F-315 (유저 2026-10-08): 「뷰어패널에 1:1 보기버튼 넣고 … 임포트/익스포트
  // 창에서도 … 법 통일해서 적용되도록」.
  testWidgets('🗣️a panel that keeps its 1:1 out shows it on the pill off the '
      'floor — and folds it into the gear only for room', (tester) async {
    final reset = find.byKey(const ValueKey<String>('canvas-viewport-reset'));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));

    await tester.pumpWidget(floorPillHarness(width: 600, onFloor: false));
    await tester.pumpAndSettle();
    expect(reset, findsNothing, reason: 'premise: a rail pill folds it');

    await tester.pumpWidget(
      floorPillHarness(width: 600, onFloor: false, oneToOneOnPill: true),
    );
    await tester.pumpAndSettle();
    expect(reset, findsOneWidget, reason: 'on the pill, the gear shut');
    expect(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-in')),
      findsNothing,
      reason: 'the zoom steps stay the floor\'s',
    );

    await tester.pumpWidget(
      floorPillHarness(width: 150, onFloor: false, oneToOneOnPill: true),
    );
    await tester.pumpAndSettle();
    expect(reset, findsNothing, reason: 'no room for it on the pill');
    await openViewSettings(tester);
    expect(reset, findsOneWidget, reason: 'so the gear is where it went');
  });

  // F-77 (유저: 「뷰어패널 열린거 없으면 확대나 스크롤바같은 조작 버튼
  // 비활성화」). Every verb below publishes through the panel's one viewport
  // publisher, so `onViewportChanged` hears each of them the moment it acts.

  testWidgets('F-77: with nothing to view, fit, 1:1 and the zoom steps stay '
      'on the floor pill and move no view', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    final seen = <CanvasViewport>[];
    await tester.pumpWidget(
      floorPillHarness(
        width: 900,
        onFloor: true,
        viewport: CanvasViewport(zoom: 3.0),
        hasContentToView: false,
        onViewportChanged: seen.add,
      ),
    );
    await tester.pumpAndSettle();
    seen.clear();
    for (final key in const [
      'canvas-viewport-fit',
      'canvas-viewport-reset',
      'canvas-viewport-zoom-out',
      'canvas-viewport-zoom-in',
    ]) {
      final button = find.byKey(ValueKey<String>(key));
      expect(button, findsOneWidget, reason: '$key is in its place');
      await tester.tap(button, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(seen, isEmpty, reason: '$key moved a view there is none of');
    }
  });

  testWidgets('F-77: folded into the gear, 1:1 and the zoom steps are listed '
      'and move no view either', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    final seen = <CanvasViewport>[];
    await tester.pumpWidget(
      floorPillHarness(
        width: 150,
        onFloor: true,
        viewport: CanvasViewport(zoom: 3.0),
        hasContentToView: false,
        onViewportChanged: seen.add,
      ),
    );
    await tester.pumpAndSettle();
    seen.clear();
    for (final key in const [
      'canvas-viewport-reset',
      'canvas-viewport-zoom-out',
      'canvas-viewport-zoom-in',
    ]) {
      await openViewSettings(tester);
      final item = find.byKey(ValueKey<String>(key));
      expect(item, findsOneWidget, reason: '$key is listed');
      await tester.tap(item, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(seen, isEmpty, reason: '$key moved a view there is none of');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('F-77: a host that gains something to view lights its view '
      'controls — both bar memos carry the answer', (tester) async {
    final seen = <CanvasViewport>[];
    // Zoomed in, so the panbar has somewhere to go: without range it takes
    // no drag enabled or not, and the half below would measure nothing.
    Widget harness({required bool hasContentToView}) => floorPillHarness(
      width: 600,
      onFloor: false,
      viewport: CanvasViewport(zoom: 3.0),
      hasContentToView: hasContentToView,
      onViewportChanged: seen.add,
    );
    await tester.pumpWidget(harness(hasContentToView: false));
    await tester.pump();
    await tester.pumpWidget(harness(hasContentToView: true));
    await tester.pump();

    // The panbars FIRST: any zoom change rebuilds them through the viewport
    // their token already carries, so after one only the answer is left
    // unmeasured.
    seen.clear();
    await tester.drag(
      find.byKey(const ValueKey<String>('canvas-viewport-horizontal-scrollbar')),
      const Offset(-60, 0),
    );
    await tester.pumpAndSettle();
    expect(
      seen,
      isNotEmpty,
      reason:
          'the panbars were built with nothing to view; their memo must not '
          'outlive the answer',
    );

    // A pan leaves the pill's token alone — it carries the zoom, not the
    // offset — so the answer is still the only thing that changed for it.
    final label = find.byKey(
      const ValueKey<String>('canvas-viewport-zoom-label'),
    );
    String zoomText() => tester
        .widget<Text>(find.descendant(of: label, matching: find.anyText()))
        .data!;
    final before = zoomText();
    final gesture = await tester.startGesture(tester.getCenter(label));
    for (var step = 0; step < 12; step += 1) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(zoomText(), isNot(before), reason: 'nor may the pill\'s memo');
  });

  testWidgets('keeps inner drawing canvas at Cut canvas size', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
          ),
        ),
      ),
    );

    // The view now fills the editor viewport and renders the Cut-sized
    // canvas inside the painter (viewport transform is in-picture); the
    // drawing area therefore comes from the session surface.
    final canvasView = tester.widget<BrushEditCanvasView>(
      find.byType(BrushEditCanvasView),
    );
    expect(
      canvasView.surface.canvasSize,
      BrushCanvasDefaults.canvasSize,
    );
  });

  testWidgets('fit action uses the available editor viewport size', (
    tester,
  ) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
      canvasSize: const CanvasSize(width: 100, height: 50),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 640,
            height: 360,
            // On the FLOOR, where nothing lies on the artwork: a docked
            // panel's Fit leaves its lanes out (F-209, pinned with them).
            child: CanvasFloorInsets(
              insets: EdgeInsets.zero,
              child: BrushCanvasPanel(
                coordinator: coordinator,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                canvasSize: const CanvasSize(width: 100, height: 50),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final viewportSize = tester.getSize(
      find.byKey(const ValueKey<String>('brush-canvas-editor-viewport')),
    );

    await tester.tap(find.byKey(const ValueKey<String>('canvas-viewport-fit')));
    await tester.pump();

    final canvas = tester.widget<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    );
    // What Fit frames into: the editor viewport less the pill's band across
    // its top edge (the pill is cover — 유저 2026-09-30).
    final band = pillBandOf(tester);
    final window = Size(viewportSize.width, viewportSize.height - band);
    final expected = CanvasViewport.fitToView(
      canvasWidth: 100,
      canvasHeight: 50,
      viewportWidth: window.width,
      viewportHeight: window.height,
    );

    // The zoom lands DOWN to one the pill can say, by less than a readout
    // digit (`a_zoom_lands_where_the_pill_can_say_it_test`), and the view
    // is centred for the zoom it kept — so this pins what Fit MEASURES:
    // the editor viewport, not the whole panel, and not the pill's band.
    final zoom = canvas.viewport.zoom;
    expect(zoom, lessThanOrEqualTo(expected.zoom + 1e-9));
    expect(expected.zoom - zoom, lessThan(1e-4 + 1e-12));
    expect(
      canvas.viewport.panX,
      closeTo((window.width - 100 * zoom) / 2, 1e-6),
    );
    expect(
      canvas.viewport.panY,
      closeTo(band + (window.height - 50 * zoom) / 2, 1e-6),
    );
  });

  testWidgets('🗣️1:1 changes the zoom ALONE, about the middle of what you '
      'see (F-381: 「같은 페이지,상태에서 바껴야하는건데」)', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
      canvasSize: const CanvasSize(width: 100, height: 50),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 640,
            height: 360,
            child: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
              canvasSize: const CanvasSize(width: 100, height: 50),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    CanvasViewport view() => tester
        .widget<InteractiveBrushEditCanvasView>(
          find.byType(InteractiveBrushEditCanvasView),
        )
        .viewport;
    // Fit stands the artwork's middle in the middle of what you see — the
    // point a 1:1 about that middle must leave where it is.
    final middle = CanvasPoint(x: 50, y: 25);
    await tester.tap(find.byKey(const ValueKey<String>('canvas-viewport-fit')));
    await tester.pump();
    // Turned and mirrored too, so that ALONE has something to keep. Those
    // two are knobs and leave the list open; 1:1 is a COMMAND in it, so
    // pressing it closes the list, exactly like the browser's row menu.
    await openViewSettings(tester);
    for (final knob in const [
      'canvas-viewport-rotate-cw',
      'canvas-viewport-flip',
    ]) {
      await tester.tap(find.byKey(ValueKey<String>(knob)));
      await tester.pumpAndSettle();
    }
    final before = view();
    expect(before.rotationDegrees, isNot(0));
    expect(before.flipHorizontal, isTrue);
    final seen = before.canvasToViewport(middle);
    await tester.tap(
      find.byKey(const ValueKey<String>('canvas-viewport-reset')),
    );
    await tester.pumpAndSettle();

    // 1:1 means one artwork pixel per DEVICE pixel (유저 확정 2026-08-21),
    // so the render zoom it lands on is the inverse of the effective ratio
    // — ⛔NOT a bare `CanvasViewport()`, which is one artwork pixel per
    // LOGICAL pixel and drew at 300% on this 3× test view while the button
    // beside it said "1:1".
    expect(view().zoom, closeTo(1 / tester.view.devicePixelRatio, 1e-12));
    final still = view().canvasToViewport(middle);
    expect(still.x, closeTo(seen.x, 1e-6), reason: 'where you were looking');
    expect(still.y, closeTo(seen.y, 1e-6));
    expect(view().rotationDegrees, before.rotationDegrees, reason: 'the turn');
    expect(view().flipHorizontal, isTrue, reason: 'the mirror');
    expect(find.text('100.00%'), findsOneWidget);
  });

  group('zoom label inline percent entry', () {
    Future<void> pumpZoomPanel(WidgetTester tester) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final coordinator = BrushCanvasFixture.createCoordinator(
        frameKeys: frameKeys,
        canvasSize: const CanvasSize(width: 100, height: 50),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              height: 360,
              child: BrushCanvasPanel(
                coordinator: coordinator,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                // A canvas standing on its own IS the floor, and that is where the
                // view controls live (법: 뷰 컨트롤은 바닥에만).
                canvasSize: const CanvasSize(width: 100, height: 50),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    CanvasViewport viewportOf(WidgetTester tester) => tester
        .widget<InteractiveBrushEditCanvasView>(
          find.byType(InteractiveBrushEditCanvasView),
        )
        .viewport;

    /// The readout's PENCIL opens the entry (tool-settings-panel-tidy, 유저
    /// 2026-10-10: 「편집창 여는건 그 옆에 편집아이콘 둬서」). ↩️A tap on the
    /// readout itself did (R10 — before that a double tap, which held every
    /// tap for the double-tap window), and had to wait for the release to
    /// know a tap from a drag.
    Future<void> tapZoomLabel(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-label-edit')),
      );
      await tester.pumpAndSettle();
      await openThePadsKeyboard(tester);
    }

    testWidgets('its pencil, type, and submit set the zoom', (tester) async {
      await pumpZoomPanel(tester);

      await tapZoomLabel(tester);
      final input = find.byKey(
        const ValueKey<String>('canvas-viewport-zoom-input'),
      );
      expect(input, findsOneWidget);

      await tester.enterText(input, '250');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(input, findsNothing);
      // The typed number is a DEVICE-pixel percentage (유저 확정
      // 2026-08-21), so the render zoom it commits is that over the
      // effective ratio. On this 3× test view, 250% is a render 0.8333.
      expect(
        viewportOf(tester).zoom,
        closeTo(2.5 / tester.view.devicePixelRatio, 1e-12),
      );
      expect(find.text('250.00%'), findsOneWidget);
    });

    testWidgets('Escape cancels the entry without committing', (tester) async {
      await pumpZoomPanel(tester);

      await tapZoomLabel(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-input')),
        '300',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-input')),
        findsNothing,
      );
      // Untouched: an uncontrolled panel opens at the IDENTITY — one
      // artwork pixel per device pixel — so the readout is 100% whatever
      // the display's ratio is. (It used to be a bare render 1.0, which
      // read as 300% here and put a project back 3x too large on reopen.)
      expect(
        viewportOf(tester).zoom,
        closeTo(1 / tester.view.devicePixelRatio, 1e-12),
      );
      expect(find.text('100.00%'), findsOneWidget);
    });

    testWidgets('out-of-range entries clamp to the zoom bounds', (
      tester,
    ) async {
      await pumpZoomPanel(tester);

      await tapZoomLabel(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-input')),
        '5000',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      // The readout's own bound is 1600% and it is a DISPLAY percentage
      // now, so the render zoom it lands on is 1600% over the effective
      // ratio. ⚠️`CanvasViewport`'s [minZoom]/[maxZoom] are a SECOND,
      // absolute bound on the render zoom, and the tighter of the two
      // wins: the reachable range in device terms is unchanged from before
      // this convention — only the number on the label moved.
      expect(
        viewportOf(tester).zoom,
        closeTo(16.0 / tester.view.devicePixelRatio, 1e-12),
      );
      expect(find.text('1600.00%'), findsOneWidget);
    });
  });

  testWidgets('passes custom initial input settings to canvas view', (
    tester,
  ) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );
    final settings = BrushEditCanvasInputSettings(
      color: 0xFFFF0000,
      size: 12,
      opacity: 0.75,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
            brushToolState: ValueNotifier(BrushToolState.clamped(
              color: settings.color,
              size: settings.size,
              opacity: settings.opacity,
            )),
          ),
        ),
      ),
    );

    final canvas = tester.widget<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    );
    expect(canvas.inputSettings(), settings);
  });

  testWidgets('the canvas reads the brush in hand, not the one it was built '
      'with (H40 ②)', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final brush = ValueNotifier(BrushToolState.clamped(size: 8));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: BrushCanvasFixture.createCoordinator(
              frameKeys: frameKeys,
            ),
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            brushToolState: brush,
          ),
        ),
      ),
    );
    final canvas = tester.widget<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    );

    // No pump: a size or a colour rebuilds nothing now, so the view the
    // panel built last has to read the brush as it is.
    final next = BrushToolState.clamped(size: 30, color: 0xFFFF0000);
    brush.value = next;
    expect(canvas.inputSettings(), next.toInputSettings());
  });

  testWidgets('commits sampled source dabs into the brush frame store', (
    tester,
  ) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );

    final sink = BrushEditCacheInvalidationSink();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: sink,
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
            brushToolState: ValueNotifier(BrushToolState.clamped(size: 8)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      canvasGlobalOffset(tester, const Offset(1, 1)),
      pointer: 1,
    );
    await gesture.moveTo(canvasGlobalOffset(tester, const Offset(7, 1)));
    await gesture.up();
    await tester.pump();

    // R19 P3b: the stroke lands as raster truth — the pixels are the
    // record (no command bookkeeping to inspect).
    expect(
      coordinator.frameStore.celHasRenderableContent(
        coordinator.activeFrameKey,
      ),
      isTrue,
    );
    // Commit materializes the stroke and invalidates the affected frame and
    // derived layer-tile caches so previews/playback refresh.
    expect(sink.brushFrames, hasLength(1));
    expect(sink.layerTiles, isNotEmpty);
  });

  testWidgets('prepares display cache after drawing', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            // A canvas standing on its own IS the floor, and that is where the
            // view controls live (법: 뷰 컨트롤은 바닥에만).
            brushToolState: ValueNotifier(BrushToolState.clamped(size: 8)),
            canvasSize: BrushCanvasFixture.canvasSize,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      canvasGlobalOffset(tester, const Offset(1, 1)),
      pointer: 1,
    );
    await gesture.moveTo(canvasGlobalOffset(tester, const Offset(7, 1)));

    // Mid-stroke the live pointer path never generates a preview cache.
    expect(
      coordinator.frameStore.displayCacheOrNull(coordinator.activeFrameKey),
      isNull,
    );

    await gesture.up();
    await tester.pump();

    // Pen-up DONATES the committed session surface as the display cache —
    // nothing is generated (the immutable surface is shared), and no later
    // consumer replays the stroke.
    final cache = coordinator.frameStore.displayCacheOrNull(
      coordinator.activeFrameKey,
    )!;
    expect(cache.isValid, isTrue);
    expect(
      identical(
        cache.previewSurface,
        coordinator.activeSessionState.canvasState.currentSurface,
      ),
      isTrue,
    );

    // The committed stroke is materialized into the session surface and
    // displayed from the bitmap (WYSIWYG), not as source-dab stamps.
    // R25-④: the commit landed in the previous frame's post-frame
    // phase, so the view widget rebuilds with the post-commit session
    // state one pump later.
    await tester.pump();
    final canvasView = tester.widget<BrushEditCanvasView>(
      find.byType(BrushEditCanvasView),
    );
    expect(
      canvasView.surface.tiles,
      isNotEmpty,
    );
    expect(
      identical(
        coordinator.frameStore.bakedSurfaceOrNull(coordinator.activeFrameKey),
        cache.previewSurface,
      ),
      isTrue,
      reason: 'the donation is also the bake (raster truth)',
    );
  });

  testWidgets('canvas editor panel shell remains safe at very small heights', (
    tester,
  ) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1200,
            height: 80,
            child: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('canvas-editor-panel-content')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-panbar-vertical')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('canvas-view-pill')),
      findsOneWidget,
    );
  });

  testWidgets('panbar drag syncs parent once at drag end', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
      canvasSize: const CanvasSize(width: 300, height: 300),
    );
    final syncedViewports = <CanvasViewport>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            // Narrow enough that the zoomed canvas overflows the viewport
            // (the panel no longer insets itself 16px on each side).
            width: 560,
            height: 360,
            child: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
              canvasSize: const CanvasSize(width: 300, height: 300),
              viewport: CanvasViewport(zoom: 2),
              onViewportChanged: syncedViewports.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(
          const ValueKey<String>('canvas-viewport-horizontal-scrollbar'),
        ),
      ),
    );
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();

    expect(syncedViewports, isEmpty);

    await gesture.up();
    await tester.pump();

    expect(syncedViewports, hasLength(1));
    expect(syncedViewports.single.panX, isNot(0));
  });

  testWidgets('panbar drag cancel syncs parent once with final viewport', (
    tester,
  ) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
      canvasSize: const CanvasSize(width: 300, height: 300),
    );
    final syncedViewports = <CanvasViewport>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            // Narrow enough that the zoomed canvas overflows the viewport
            // (the panel no longer insets itself 16px on each side).
            width: 560,
            height: 360,
            child: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
              canvasSize: const CanvasSize(width: 300, height: 300),
              viewport: CanvasViewport(zoom: 2),
              onViewportChanged: syncedViewports.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(
          const ValueKey<String>('canvas-viewport-horizontal-scrollbar'),
        ),
      ),
    );
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();

    expect(syncedViewports, isEmpty);

    await gesture.cancel();
    await tester.pump();

    expect(syncedViewports, hasLength(1));
    expect(syncedViewports.single.panX, isNot(0));
  });

  // ⚠️Every recorder in here runs the reported viewport through `renderOf`.
  // The panel publishes DEVICE pixels, and these pins reason in the logical
  // units a gesture is measured in — a 12-pixel drag is 12 logical pixels,
  // whatever the display is. Converting once at the recorder keeps every
  // assertion below reading in the unit it was written in.
  group('viewport gestures (panel-level, frame-independent)', () {
    // The gesture layer lives on the panel, so navigation must work when the
    // viewport shows the blank paper (no editable frame) — coordinator null,
    // contentOverride only.
    Widget blankPanel({
      required ValueChanged<CanvasViewport> onViewportChanged,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 640,
            height: 360,
            child: BrushCanvasPanel(
              coordinator: null,
              availableFrameKeys: const [],
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
              canvasSize: const CanvasSize(width: 300, height: 300),
              onViewportChanged: onViewportChanged,
              contentOverride: (context, viewport) => const SizedBox.expand(),
            ),
          ),
        ),
      );
    }

    /// How far below the viewport's top edge these gestures start.
    ///
    /// The floor's view pill is pinned to the TOP-LEFT corner, so a gesture
    /// aimed at (30, 30) is aimed at the pill. Deltas between two of these
    /// points are unaffected — but anything that measures an ABSOLUTE focal
    /// has to count the same shift, so it is a named number rather than one
    /// buried in a helper.
    const clusterClearance = 60.0;

    Offset viewportPoint(WidgetTester tester, Offset offset) {
      return tester.getTopLeft(
            find.byKey(const ValueKey<String>('brush-canvas-editor-viewport')),
          ) +
          const Offset(0, clusterClearance) +
          offset;
    }

    testWidgets('scroll wheel alone zooms without an editable frame', (
      tester,
    ) async {
      final viewports = <CanvasViewport>[];
      await tester.pumpWidget(
        blankPanel(
          onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
        ),
      );
      await tester.pump();

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(viewportPoint(tester, const Offset(40, 40)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump();

      // ⚠️RELATIVE to where the panel opened, not absolute. A fresh
      // document view opens at the IDENTITY now — one artwork pixel per
      // device pixel, i.e. render `1/ratio` — so an absolute expectation
      // here would only be pinning the test view's ratio.
      final opened = CanvasZoomScale(tester.view.devicePixelRatio).render(1);
      expect(viewports, isNotEmpty);
      expect(viewports.last.zoom, closeTo(opened * 1.1, 1e-9));

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump();

      expect(viewports.last.zoom, closeTo(opened, 1e-9));
    });

    testWidgets('🗣️I-15: the held pan drags the view without an editable '
        'frame — and the wheel click, mapped to 「없음」, drags nothing', (
      tester,
    ) async {
      addTearDown(() => CanvasViewHold.held.value = null);
      addTearDown(
        () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
      );
      AppInput.settings.value = AppInput.settings.value.copyWith(
        canvasWheelClick: const CanvasPointerMapping(
          action: CanvasPointerAction.none,
        ),
      );
      final viewports = <CanvasViewport>[];
      await tester.pumpWidget(
        blankPanel(
          onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
        ),
      );
      await tester.pump();

      Future<void> dragWith(int buttons) async {
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: buttons,
        );
        await gesture.down(viewportPoint(tester, const Offset(30, 30)));
        await gesture.moveTo(viewportPoint(tester, const Offset(42, 51)));
        await gesture.up();
        await tester.pump();
      }

      await dragWith(kMiddleMouseButton);
      expect(viewports, isEmpty, reason: '「없음」: the wheel pans nothing');

      CanvasViewHold.held.value = ViewHold.pan;
      await dragWith(kPrimaryButton);
      expect(viewports, isNotEmpty);
      expect(viewports.last.panX, 12);
      expect(viewports.last.panY, 21);
    });

    testWidgets('trackpad two-finger pan pans the viewport', (tester) async {
      final viewports = <CanvasViewport>[];
      await tester.pumpWidget(
        blankPanel(
          onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
        ),
      );
      await tester.pump();

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      final start = viewportPoint(tester, const Offset(50, 50));
      await gesture.panZoomStart(start);
      await gesture.panZoomUpdate(start, pan: const Offset(14, -9));
      await gesture.panZoomEnd();
      await tester.pump();

      expect(viewports, isNotEmpty);
      // A pan must not touch the zoom — whatever the view opened at.
      expect(
        viewports.last.zoom,
        closeTo(CanvasZoomScale(tester.view.devicePixelRatio).render(1), 1e-9),
      );
      expect(viewports.last.panX, 14);
      expect(viewports.last.panY, -9);
    });

    testWidgets('trackpad pinch zooms the viewport', (tester) async {
      final viewports = <CanvasViewport>[];
      await tester.pumpWidget(
        blankPanel(
          onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
        ),
      );
      await tester.pump();

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      final start = viewportPoint(tester, const Offset(50, 50));
      await gesture.panZoomStart(start);
      await gesture.panZoomUpdate(start, scale: 2.0);
      await gesture.panZoomEnd();
      await tester.pump();

      expect(viewports, isNotEmpty);
      // Relative: a 2x pinch doubles whatever the view opened at.
      expect(
        viewports.last.zoom,
        closeTo(
          CanvasZoomScale(tester.view.devicePixelRatio).render(1) * 2,
          1e-9,
        ),
      );
    });

    testWidgets('two-finger touch pinch zooms and pans without a frame', (
      tester,
    ) async {
      final viewports = <CanvasViewport>[];
      await tester.pumpWidget(
        blankPanel(
          onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
        ),
      );
      await tester.pump();

      final (firstFinger, secondFinger) = await pinchRecognisedAt(
        tester,
        viewportPoint(tester, const Offset(40, 50)),
        viewportPoint(tester, const Offset(80, 50)),
      );

      // Pinch out: distance 40 → 80 doubles the zoom around the start
      // focal (60,50); the new focal (80,50) drags the view 20px along x.
      await secondFinger.moveTo(viewportPoint(tester, const Offset(120, 50)));
      await firstFinger.up();
      await secondFinger.up();
      await tester.pump();

      final opened = CanvasZoomScale(tester.view.devicePixelRatio).render(1);
      expect(viewports, isNotEmpty);
      // Relative: the pinch doubles whatever the view opened at.
      expect(viewports.last.zoom, closeTo(opened * 2, 1e-9));
      expect(viewports.last.panX, closeTo(-40, 1e-9));
      // The focal's ABSOLUTE y is what doubling reflects, so this counts
      // the clearance the gestures started below.
      expect(viewports.last.panY, closeTo(-(50 + clusterClearance), 1e-9));
    });

    testWidgets('two-finger touch navigation works over a stroke in progress', (
      tester,
    ) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final coordinator = BrushCanvasFixture.createCoordinator(
        frameKeys: frameKeys,
        canvasSize: const CanvasSize(width: 300, height: 300),
      );
      final viewports = <CanvasViewport>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              height: 360,
              child: BrushCanvasPanel(
                coordinator: coordinator,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                // A canvas standing on its own IS the floor, and that is where the
                // view controls live (법: 뷰 컨트롤은 바닥에만).
                canvasSize: const CanvasSize(width: 300, height: 300),
                onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Finger 1 starts what looks like a stroke; finger 2 turns the
      // interaction into navigation (the view cancels the stroke).
      final (firstFinger, secondFinger) = await pinchRecognisedAt(
        tester,
        viewportPoint(tester, const Offset(40, 40)),
        viewportPoint(tester, const Offset(80, 40)),
      );

      await secondFinger.moveTo(viewportPoint(tester, const Offset(100, 40)));
      await firstFinger.up();
      await secondFinger.up();
      await tester.pumpAndSettle();

      expect(viewports, isNotEmpty);
    });

    testWidgets('scroll wheel zooms with an editable frame too', (
      tester,
    ) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final coordinator = BrushCanvasFixture.createCoordinator(
        frameKeys: frameKeys,
        canvasSize: const CanvasSize(width: 300, height: 300),
      );
      final viewports = <CanvasViewport>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              height: 360,
              child: BrushCanvasPanel(
                coordinator: coordinator,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                // A canvas standing on its own IS the floor, and that is where the
                // view controls live (법: 뷰 컨트롤은 바닥에만).
                canvasSize: const CanvasSize(width: 300, height: 300),
                onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final pointer = TestPointer(7, PointerDeviceKind.mouse);
      pointer.hover(viewportPoint(tester, const Offset(60, 60)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump();

      expect(viewports, isNotEmpty);
      // Relative to where the view opened (the identity, not render 1.0).
      expect(
        viewports.last.zoom,
        closeTo(
          CanvasZoomScale(tester.view.devicePixelRatio).render(1) * 1.1,
          1e-9,
        ),
      );
    });

    testWidgets('wheel zoom is suppressed while a stroke is active', (
      tester,
    ) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final coordinator = BrushCanvasFixture.createCoordinator(
        frameKeys: frameKeys,
        canvasSize: const CanvasSize(width: 300, height: 300),
      );
      final viewports = <CanvasViewport>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              height: 360,
              child: BrushCanvasPanel(
                coordinator: coordinator,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                // A canvas standing on its own IS the floor, and that is where the
                // view controls live (법: 뷰 컨트롤은 바닥에만).
                canvasSize: const CanvasSize(width: 300, height: 300),
                onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // ⚠️A panel opened without a `viewport` publishes the one it opened at
      // (the identity for this ratio) once, after its first frame — the host
      // draws the readout and answers the zoom verbs, so it has to be told.
      // That emission is not a zoom, and this pin is about the WHEEL.
      viewports.clear();

      // Start a stroke with the primary button and keep it held.
      final strokeGesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await strokeGesture.down(viewportPoint(tester, const Offset(50, 50)));
      await tester.pump();

      final wheelPointer = TestPointer(9, PointerDeviceKind.mouse);
      wheelPointer.hover(viewportPoint(tester, const Offset(60, 60)));
      await tester.sendEventToBinding(
        wheelPointer.scroll(const Offset(0, -120)),
      );
      await tester.pump();

      expect(viewports, isEmpty);

      await strokeGesture.up();
      await tester.pumpAndSettle();
      viewports.clear();

      await tester.sendEventToBinding(
        wheelPointer.scroll(const Offset(0, -120)),
      );
      await tester.pump();
      expect(viewports, isNotEmpty);
      // Relative to where the view opened (the identity, not render 1.0).
      expect(
        viewports.last.zoom,
        closeTo(
          CanvasZoomScale(tester.view.devicePixelRatio).render(1) * 1.1,
          1e-9,
        ),
      );
    });

    testWidgets('a content stroke (a sheet or conte window\'s) holds the '
        'wheel too, asked when the notch arrives', (tester) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final coordinator = BrushCanvasFixture.createCoordinator(
        frameKeys: frameKeys,
        canvasSize: const CanvasSize(width: 300, height: 300),
      );
      final viewports = <CanvasViewport>[];
      final contentStroke = ValueNotifier<bool>(false);
      addTearDown(contentStroke.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              height: 360,
              child: BrushCanvasPanel(
                coordinator: coordinator,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                canvasSize: const CanvasSize(width: 300, height: 300),
                contentStrokeActive: contentStroke,
                onViewportChanged: (v) => viewports.add(renderOf(tester, v)),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      viewports.clear();
      final wheel = TestPointer(9, PointerDeviceKind.mouse);
      wheel.hover(viewportPoint(tester, const Offset(60, 60)));

      contentStroke.value = true;
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
      await tester.pump();
      expect(viewports, isEmpty, reason: 'a window is drawing');

      contentStroke.value = false;
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
      await tester.pump();
      expect(viewports, isNotEmpty);
    });

    testWidgets('a stroke begins without rebuilding the panel — the gesture '
        'layer asks whether one is on when an event arrives', (tester) async {
      // 2026-09-26: the panel held the flag in a setState, and rebuilt
      // itself whole on every pen-down — the shell, the floating controls,
      // the stage — for a value only the gesture layer reads, and only
      // when a wheel or a pan arrives.
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final coordinator = BrushCanvasFixture.createCoordinator(
        frameKeys: frameKeys,
        canvasSize: const CanvasSize(width: 300, height: 300),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              height: 360,
              child: BrushCanvasPanel(
                coordinator: coordinator,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                canvasSize: const CanvasSize(width: 300, height: 300),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final rebuilt = <Widget>[];
      debugOnRebuildDirtyWidget = (element, _) => rebuilt.add(element.widget);
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      final stroke = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await stroke.down(viewportPoint(tester, const Offset(50, 50)));
      await tester.pump();
      await stroke.moveTo(viewportPoint(tester, const Offset(80, 60)));
      await tester.pump();
      debugOnRebuildDirtyWidget = null;

      expect(
        rebuilt.whereType<CanvasViewportGestureLayer>(),
        isEmpty,
        reason: 'the stroke is under way and nothing above the view was '
            'rebuilt to say so',
      );
      await stroke.up();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('the gesture layer reads the stroke gate when the wheel '
      'arrives, not when it was built', (tester) async {
    var drawing = false;
    final viewports = <CanvasViewport>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 300,
          height: 300,
          child: CanvasViewportGestureLayer(
            viewport: CanvasViewport(),
            onViewportChanged: viewports.add,
            strokeActive: () => drawing,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final wheel = TestPointer(9, PointerDeviceKind.mouse);
    wheel.hover(const Offset(60, 60));

    drawing = true;
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
    await tester.pump();
    expect(viewports, isEmpty, reason: 'drawing began after the build');

    drawing = false;
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
    await tester.pump();
    expect(viewports, isNotEmpty);
  });

  group('brush cursor', () {
    Future<void> pumpWithTool(WidgetTester tester, CanvasTool tool) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushCanvasPanel(
              coordinator: BrushCanvasFixture.createCoordinator(
                frameKeys: frameKeys,
              ),
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
              brushToolState: ValueNotifier(
                BrushToolState.clamped(size: 40, tool: tool),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> hoverCanvas(WidgetTester tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(canvasGlobalOffset(tester, const Offset(4, 4)));
      await tester.pump();
    }

    testWidgets('the brush wears a tip outline once the pointer arrives', (
      tester,
    ) async {
      await pumpWithTool(tester, CanvasTool.brush);
      // Nothing is drawn before the pointer has been anywhere: the sprite
      // is mounted with its tool (F-130) and shows nowhere.
      final outline = find.byKey(
        const ValueKey<String>('brush-cursor-overlay'),
      );
      expect(outline, findsOneWidget);
      expect(toolCursorShownAt(tester, outline), isNull);

      await hoverCanvas(tester);

      expect(toolCursorShownAt(tester, outline), isNotNull);
      final painter =
          tester.widget<ToolCursorSprite>(outline).look.painter
              as BrushCursorPainter;
      // A 40px brush is an outline, not the small-brush crosshair. The
      // radius is in SCREEN pixels, so it follows the render zoom — and a
      // fresh view now opens at the identity (one artwork px per device
      // px) rather than at render 1.0.
      final opened = CanvasZoomScale(tester.view.devicePixelRatio).render(1);
      expect(painter.shape, isNotNull);
      expect(painter.shape!.majorRadius, closeTo(20 * opened, 1e-9));
    });

    testWidgets('the eraser wears it too', (tester) async {
      await pumpWithTool(tester, CanvasTool.eraser);
      await hoverCanvas(tester);

      expect(
        toolCursorShownAt(
          tester,
          find.byKey(const ValueKey<String>('brush-cursor-overlay')),
        ),
        isNotNull,
      );
    });

    for (final hold in ViewHold.values) {
      testWidgets('🗣️I-15 · I-88: the ${hold.name} hold takes the aim — the '
          'outline goes the moment it is held, a move under it does not '
          'bring it back, and letting go gives it to the next move', (
        tester,
      ) async {
        addTearDown(() => CanvasViewHold.held.value = null);
        await pumpWithTool(tester, CanvasTool.brush);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(canvasGlobalOffset(tester, const Offset(4, 4)));
        await tester.pump();
        final outline = find.byKey(
          const ValueKey<String>('brush-cursor-overlay'),
        );
        expect(toolCursorShownAt(tester, outline), isNotNull);

        CanvasViewHold.held.value = hold;
        await tester.pump();
        expect(
          toolCursorShownAt(tester, outline),
          isNull,
          reason: 'held, a press paints nothing',
        );
        await mouse.moveTo(canvasGlobalOffset(tester, const Offset(12, 8)));
        await tester.pump();
        expect(
          toolCursorShownAt(tester, outline),
          isNull,
          reason: 'a move under the hold aims none',
        );

        CanvasViewHold.held.value = null;
        await tester.pump();
        await mouse.moveTo(canvasGlobalOffset(tester, const Offset(16, 10)));
        await tester.pump();
        expect(toolCursorShownAt(tester, outline), isNotNull);
      });
    }

    testWidgets('a tiny brush falls back to the crosshair', (tester) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushCanvasPanel(
              coordinator: BrushCanvasFixture.createCoordinator(
                frameKeys: frameKeys,
              ),
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              // A canvas standing on its own IS the floor, and that is where the
              // view controls live (법: 뷰 컨트롤은 바닥에만).
              brushToolState: ValueNotifier(BrushToolState.clamped(size: 1)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await hoverCanvas(tester);

      final painter =
          tester
                  .widget<ToolCursorSprite>(
                    find.byKey(const ValueKey<String>('brush-cursor-overlay')),
                  )
                  .look
                  .painter
              as BrushCursorPainter;
      expect(painter.shape, isNull);
    });

    testWidgets('the non-painting tools keep their own cursors', (
      tester,
    ) async {
      // One mouse for every tool: a second one added while the first is
      // still there is a device added twice.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      for (final (tool, system) in [
        // The bucket is the system's for this mouse (F-441).
        (
          CanvasTool.fill,
          LookMouseCursor(fillCursorLook(), devicePixelRatio: 3),
        ),
        (CanvasTool.select, MouseCursor.defer),
        (CanvasTool.move, MouseCursor.defer),
      ]) {
        await pumpWithTool(tester, tool);
        await mouse.moveTo(Offset.zero);
        await mouse.moveTo(canvasGlobalOffset(tester, const Offset(4, 4)));
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('brush-cursor-overlay')),
          findsNothing,
          reason: '$tool must not wear the brush outline',
        );
        expect(
          tester
              .widget<MouseRegion>(
                find.byKey(const ValueKey<String>('canvas-tool-cursor-region')),
              )
              .cursor,
          system,
          reason: '$tool',
        );
      }
    });
  });
}
