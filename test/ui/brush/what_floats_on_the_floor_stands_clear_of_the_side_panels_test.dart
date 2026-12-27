import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/canvas/canvas_warning_pill.dart';

import '../../helpers/text_finders.dart';

/// What holds the middle of an edge of the floor — the view pill at the top,
/// the scrollbar across and the warning at the bottom — beside the columns
/// lying on the floor's sides ([CanvasSideRails]).
///
/// 🐛(card the-view-pill-goes-under-the-side-panels-on-a-narrow-window,
/// 2026-12-26) In half a tablet's screen the pill was wider than what the
/// panels on either side left, and its ends lay under them, where no press
/// reaches.
void main() {
  const floor = Size(900, 420);
  const pill = ValueKey<String>('canvas-view-pill');
  const across = ValueKey<String>('canvas-panbar-horizontal');
  const warning = ValueKey<String>('probe-warning');
  const fit = ValueKey<String>('canvas-viewport-fit');
  const gear = ValueKey<String>('canvas-viewport-settings');
  const margin = 6.0;

  /// All the way down a side, and beside the top or the bottom edge alone.
  const whole = (top: 0.0, bottom: 420.0);
  const high = (top: 0.0, bottom: 100.0);
  const low = (top: 300.0, bottom: 420.0);
  const between = (top: 100.0, bottom: 300.0);

  BrushCanvasPanel panelOf({
    Widget warns = const SizedBox(key: warning, width: 120, height: 28),
  }) => BrushCanvasPanel(
    coordinator: null,
    availableFrameKeys: const [],
    cacheInvalidationSink: BrushEditCacheInvalidationSink(),
    canvasSize: const CanvasSize(width: 300, height: 300),
    warning: warns,
    contentOverride: (context, viewport) => const SizedBox.expand(),
  );

  Future<Rect Function(Key key)> mount(
    WidgetTester tester, {
    required EdgeInsets cover,
    CanvasFloorBand? left,
    CanvasFloorBand? right,
    CanvasEdgePills edgePills = CanvasEdgePills.none,
    BrushCanvasPanel? panel,
  }) async {
    await tester.binding.setSurfaceSize(floor);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CanvasFloorInsets(
            insets: cover,
            leftRailBand: left,
            rightRailBand: right,
            edgePills: edgePills,
            child: panel ?? panelOf(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (key) => tester.getRect(find.byKey(key));
  }

  testWidgets('a column that reaches none of them moves none of them', (
    tester,
  ) async {
    final at = await mount(
      tester,
      cover: const EdgeInsets.only(left: 500, right: 300),
      left: between,
      right: between,
    );
    for (final key in const [pill, across, warning]) {
      expect(at(key).center.dx, floor.width / 2, reason: '$key');
    }
  });

  testWidgets('one beside them that stops short of them moves none either', (
    tester,
  ) async {
    final alone = await mount(tester, cover: EdgeInsets.zero);
    final was = {
      for (final key in const [pill, across, warning]) key: alone(key),
    };
    final at = await mount(
      tester,
      cover: EdgeInsets.only(left: was[pill]!.left - margin),
      left: whole,
    );
    for (final MapEntry(:key, :value) in was.entries) {
      expect(at(key), value, reason: '$key');
    }
  });

  for (final onLeft in const [true, false]) {
    final side = onLeft ? 'left' : 'right';
    EdgeInsets coverOf(double wide) => onLeft
        ? EdgeInsets.only(left: wide)
        : EdgeInsets.only(right: wide);

    testWidgets('one that would cover them on the $side has them stand past '
        'it, no further than that', (tester) async {
      final at = await mount(
        tester,
        cover: coverOf(500),
        left: onLeft ? whole : null,
        right: onLeft ? null : whole,
      );
      for (final key in const [pill, across, warning]) {
        final rect = at(key);
        expect(
          onLeft ? rect.left : floor.width - rect.right,
          500 + margin,
          reason: '$key',
        );
        expect(
          onLeft ? floor.width - rect.right : rect.left,
          greaterThanOrEqualTo(margin),
          reason: '$key',
        );
      }
    });

    testWidgets('one on the $side moves what it reaches and nothing else', (
      tester,
    ) async {
      var at = await mount(
        tester,
        cover: coverOf(500),
        left: onLeft ? high : null,
        right: onLeft ? null : high,
      );
      expect(at(pill).center.dx, isNot(floor.width / 2));
      expect(at(across).center.dx, floor.width / 2);
      expect(at(warning).center.dx, floor.width / 2);
      at = await mount(
        tester,
        cover: coverOf(500),
        left: onLeft ? low : null,
        right: onLeft ? null : low,
      );
      expect(at(pill).center.dx, floor.width / 2);
      expect(at(across).center.dx, isNot(floor.width / 2));
      expect(at(warning).center.dx, isNot(floor.width / 2));
    });
  }

  testWidgets('a column on the left pulled down to them is heard of where '
      'nothing else changed', (tester) async {
    final panel = panelOf();
    for (final (band, moved) in const [(between, false), (whole, true)]) {
      final at = await mount(
        tester,
        cover: const EdgeInsets.only(left: 500),
        left: band,
        panel: panel,
      );
      for (final key in const [pill, across, warning]) {
        expect(at(key).left == 500 + margin, moved, reason: '$key');
      }
    }
  });

  testWidgets('between two they are no wider than what is left, and what the '
      'pill folds is behind its gear', (tester) async {
    final at = await mount(
      tester,
      cover: const EdgeInsets.only(left: 400, right: 300),
      left: whole,
      right: whole,
    );
    for (final key in const [pill, across, warning]) {
      expect(at(key).left, greaterThanOrEqualTo(400 + margin), reason: '$key');
      expect(at(key).right, lessThanOrEqualTo(600 - margin), reason: '$key');
    }
    for (final key in const [fit, gear]) {
      expect(at(pill).contains(at(key).center), isTrue, reason: '$key');
    }
  });

  testWidgets('two that leave less than a scrollbar have it as short as that', (
    tester,
  ) async {
    final at = await mount(
      tester,
      cover: const EdgeInsets.only(left: 400, right: 440),
      left: whole,
      right: whole,
    );
    expect(at(across).left, 400 + margin);
    expect(at(across).right, 460 - margin);
  });

  testWidgets('…and the pill all of what it keeps, smaller — Fit and its '
      'gear', (tester) async {
    final at = await mount(
      tester,
      cover: const EdgeInsets.only(left: 400, right: 440),
      left: whole,
      right: whole,
    );
    expect(at(pill).left, 400 + margin);
    expect(at(pill).right, 460 - margin);
    for (final key in const [fit, gear]) {
      expect(at(pill).contains(at(key).center), isTrue, reason: '$key');
    }
  });

  // 🐛2026-12-27: a box of no words stood for the warning above, and the pill
  // that says it ran 56px past what the panels left at 800 across
  // (「아직 저장한 적 없음」, `a_lost_screen_stops_the_autosave_clock_test`).
  testWidgets('a warning says its words whole where there is room, and as '
      'much of them as fits where there is not — its button always there', (
    tester,
  ) async {
    const words = ValueKey<String>('probe-warning-words');
    const button = ValueKey<String>('probe-warning-list');
    var opened = 0;
    final panel = panelOf(
      warns: CanvasWarningPill(
        name: 'probe-warning',
        words: 'まだ一度も保存していません',
        onOpen: () => opened += 1,
      ),
    );
    // One line, and an end that says it goes on.
    bool cut() => tester
        .renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(words),
            matching: find.anyRichText(),
          ),
        )
        .didExceedMaxLines;

    for (final (room, fits) in const [
      (500.0, true),
      (120.0, false),
      (48.0, false),
    ]) {
      final at = await mount(
        tester,
        cover: EdgeInsets.only(left: 400, right: floor.width - 400 - room),
        left: whole,
        right: whole,
        panel: panel,
      );
      expect(tester.takeException(), isNull, reason: 'at $room');
      expect(at(warning).left, greaterThanOrEqualTo(400 + margin));
      expect(at(warning).right, lessThanOrEqualTo(400 + room - margin));
      expect(cut(), !fits, reason: 'at $room');
      expect(
        at(warning).contains(at(button).topLeft) &&
            at(warning).contains(at(button).bottomRight),
        isTrue,
        reason: 'at $room: ${at(button)} in ${at(warning)}',
      );
      opened = 0;
      await tester.tap(find.byKey(button));
      expect(opened, 1, reason: 'at $room');
    }
  });

  testWidgets('past a column the scrollbar stands clear of a bar on that '
      'edge too', (tester) async {
    // The bar stands where the column brings the scrollbar, and not where
    // the scrollbar would stand with no column.
    const bar = Rect.fromLTWH(620, 370, 60, 44);
    final at = await mount(
      tester,
      cover: const EdgeInsets.only(left: 500),
      left: whole,
      edgePills: const CanvasEdgePills([
        CanvasEdgePill(
          name: 'brush',
          edge: CanvasEdge.bottom,
          rect: bar,
          floor: floor,
          child: SizedBox(width: 60, height: 44),
        ),
      ]),
    );
    expect(at(across).left, 500 + margin);
    expect(at(across).bottom, bar.top - margin);
    expect(at(warning).bottom, at(across).top - margin);
  });
}
