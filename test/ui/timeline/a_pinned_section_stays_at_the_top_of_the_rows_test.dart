import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_sections.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_cursor_layer.dart';

import '../../helpers/named_finders.dart';

/// 🗣️F-689 (유저 2026-12-10): 「각 버튼 위에 섹션 고정 버튼 … 동작은
/// 엑셀이나 구글스프레드시트 행/열 고정이랑 똑같음. 스크롤해도 항상
/// 표시되는거고」 — a pinned section's rows stay at the top of the timeline's
/// rows while the rest scroll under them; let go, they scroll away again.
void main() {
  Layer layer(String id, LayerKind kind) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: const [],
    timeline: const {},
  );

  /// A drawing row holding one three-frame drawing over frames 0..2.
  Layer drawn(String id) => Layer(
    id: LayerId(id),
    name: id,
    frames: [Frame(id: FrameId('$id-cel'), duration: 3, name: id)],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-cel'), length: 3)},
  );

  Project project() => Project(
    id: const ProjectId('pin-project'),
    name: 'Pin Project',
    createdAt: DateTime.utc(2026, 12, 10),
    tracks: [
      Track(
        id: const TrackId('pin-track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('pin-cut'),
            name: 'Pin Cut',
            duration: 12,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              for (var index = 0; index < 30; index += 1)
                drawn('cel-$index'),
              layer('se-1', LayerKind.se),
              layer('cam', LayerKind.camera),
            ],
          ),
        ],
      ),
    ],
  );

  late EditorSessionManager session;

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project())),
    );
    await tester.pumpAndSettle();
    session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
  }

  final viewport = find.byKey(
    const ValueKey<String>('timeline-vertical-scroll-viewport'),
  );

  ScrollPosition rows(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: viewport, matching: find.byType(Scrollable)).first,
      )
      .position;

  double topOf(WidgetTester tester, String layerId) =>
      tester.getTopLeft(find.named('timeline-layer-row-$layerId')).dy;

  Finder cells(String layerId) => find.named('timeline-row-$layerId-cells');

  /// The drawing rows whose cells stand wholly below [line] on screen, top
  /// first.
  List<String> shownBelow(WidgetTester tester, double line) =>
      [
          for (var index = 0; index < 30; index += 1)
            if (cells('cel-$index').evaluate().isNotEmpty &&
                tester.getTopLeft(cells('cel-$index')).dy >= line - 0.5)
              'cel-$index',
        ]
        ..sort((a, b) => tester.getTopLeft(cells(a)).dy.compareTo(
          tester.getTopLeft(cells(b)).dy,
        ));

  /// A point across the middle of [layerId]'s cells, in the [step]th of
  /// twelve steps along what the rows' window shows of them — the first
  /// frames of the cut lie in the first. ↩️Along all of them, the last
  /// steps lay past the window, on its scrollbar, once the transport stood
  /// at the panel's left (I-228).
  Offset onCells(WidgetTester tester, String layerId, int step) {
    final box = tester.getRect(cells(layerId));
    final end = math.min(box.right, tester.getRect(viewport).right);
    final pitch = (end - box.left) / 12;
    return Offset(box.left + pitch * step + pitch / 2, box.center.dy);
  }

  List<String> spanned() => [
    for (final id
        in session.frameRangeSelection.value?.spanLayerIds ?? const <LayerId>[])
      id.value,
  ];

  testWidgets('pinned, the camera row stands at the top of the rows however '
      'far they scroll; let go, it scrolls away with them', (tester) async {
    await pump(tester);
    final top = tester.getTopLeft(viewport).dy;
    expect(topOf(tester, 'cam'), top, reason: 'fixture: camera on top');

    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    rows(tester).jumpTo(200);
    await tester.pumpAndSettle();
    expect(topOf(tester, 'cam'), top, reason: 'held at the top');
    expect(
      find.named('timeline-layer-row-cam'),
      findsOneWidget,
      reason: 'the band\'s row alone — the body builds none under it',
    );

    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    expect(
      find.named('timeline-layer-row-cam'),
      findsNothing,
      reason: 'scrolled away with the rows: out of their window',
    );
  });

  testWidgets('the SE pinned holds the camera rows over it with it — one '
      'line (F-689-Q4)', (tester) async {
    await pump(tester);
    final top = tester.getTopLeft(viewport).dy;
    final seAt = topOf(tester, 'se-1') - top;

    TabRailWiring.of(session).togglePin(TimelineSection.se);
    await tester.pumpAndSettle();
    rows(tester).jumpTo(300);
    await tester.pumpAndSettle();
    expect(topOf(tester, 'cam'), top);
    expect(topOf(tester, 'se-1') - top, seAt);
  });

  testWidgets('a sweep pressed on a pinned row reaches, below the band, the '
      'row shown under the hand — the rows between it and the band '
      'come along, as a frozen pane\'s do', (tester) async {
    await pump(tester);
    final top = tester.getTopLeft(viewport).dy;
    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    rows(tester).jumpTo(200);
    await tester.pumpAndSettle();
    final band = tester.getBottomLeft(cells('cam')).dy;
    expect(band, greaterThan(top), reason: '⛔전제: the camera row is held');
    final target = shownBelow(tester, band)[3];

    final finger = await tester.startGesture(
      onCells(tester, 'cam', 9),
      kind: PointerDeviceKind.mouse,
    );
    await finger.moveTo(onCells(tester, 'cam', 10));
    await tester.pump();
    await finger.moveTo(onCells(tester, target, 10));
    await tester.pump();
    final reached = spanned();
    await finger.up();
    await tester.pumpAndSettle();

    expect(reached.first, 'cam');
    expect(reached.last, target, reason: 'the row under the hand');
  });

  testWidgets('a sweep pressed below the band and carried into it pans the '
      'view back first, holding at the first row the band leaves in sight; '
      'at the top it reaches the pinned rows — 「제일 위까지 이동해서 그 '
      '다음이 해당섹션 선택범위 작동」', (tester) async {
    await pump(tester);
    TabRailWiring.of(session)
      ..togglePin(TimelineSection.camera)
      ..togglePin(TimelineSection.se);
    await tester.pumpAndSettle();
    final rowHeight = tester.getSize(cells('cam')).height;
    rows(tester).jumpTo(rowHeight * 6);
    await tester.pumpAndSettle();
    final band = tester.getBottomLeft(cells('se-1')).dy;
    final pressed = shownBelow(tester, band)[4];

    final finger = await tester.startGesture(
      onCells(tester, pressed, 9),
      kind: PointerDeviceKind.mouse,
    );
    await finger.moveTo(onCells(tester, pressed, 10));
    await tester.pump();
    // Over the band, past the edge band a view's own edge pans by.
    final over = Offset(onCells(tester, pressed, 10).dx, band - 4);
    var was = rows(tester).pixels;
    var steps = 0;
    while (rows(tester).pixels > 0) {
      await finger.moveTo(over + Offset(0, steps.isEven ? 0 : -1));
      await tester.pump();
      expect(
        rows(tester).pixels,
        lessThan(was),
        reason: 'reaching into the band pans the view back',
      );
      was = rows(tester).pixels;
      if (rows(tester).pixels > 0) {
        // In sight, all or some of it: the band's edge may cut a row.
        bool inSight(String id) =>
            tester.getBottomLeft(cells(id)).dy > band + 0.5;
        expect(
          spanned().where((id) => !inSight(id)),
          isEmpty,
          reason: 'held at the rows in sight below the band',
        );
      }
      steps += 1;
      expect(steps, lessThan(200), reason: '⛔the pan goes nowhere');
    }
    await finger.moveTo(over + const Offset(0, -2));
    await tester.pump();
    final reached = spanned();
    await finger.up();
    await tester.pumpAndSettle();
    expect(reached, contains('se-1'), reason: 'at the top, the pinned SE');
  });

  testWidgets('a selection walked onto a row the band covers is brought out '
      'below it; onto a pinned row, nothing scrolls', (tester) async {
    await pump(tester);
    TabRailWiring.of(session)
      ..togglePin(TimelineSection.camera)
      ..togglePin(TimelineSection.se);
    await tester.pumpAndSettle();
    final rowHeight = tester.getSize(cells('cam')).height;
    rows(tester).jumpTo(rowHeight * 6);
    await tester.pumpAndSettle();
    final band = tester.getBottomLeft(cells('se-1')).dy;
    final under = [
      for (var index = 0; index < 30; index += 1)
        if (cells('cel-$index').evaluate().isNotEmpty &&
            tester.getTopLeft(cells('cel-$index')).dy < band - 0.5 &&
            tester.getTopLeft(cells('cel-$index')).dy >=
                tester.getTopLeft(viewport).dy)
          'cel-$index',
    ];
    expect(under, isNotEmpty, reason: '⛔전제: rows under the band');

    session.selectLayer(LayerId(under.first));
    session.revealSelection();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(cells(under.first)).dy,
      greaterThanOrEqualTo(band - 0.5),
      reason: 'out from under the band',
    );

    final standing = rows(tester).pixels;
    session.selectLayer(const LayerId('cam'));
    session.revealSelection();
    await tester.pumpAndSettle();
    expect(rows(tester).pixels, standing, reason: 'a pinned row is in view');
  });

  testWidgets('a rail sweep pressed on a pinned row selects down to the row '
      'shown under the hand', (tester) async {
    await pump(tester);
    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    rows(tester).jumpTo(200);
    await tester.pumpAndSettle();
    final band = tester.getBottomLeft(cells('cam')).dy;
    final target = shownBelow(tester, band)[3];
    Offset onName(String id) {
      final row = tester.getRect(find.named('timeline-layer-row-$id'));
      return Offset(row.left + row.width * 0.45, row.center.dy);
    }

    final finger = await tester.startGesture(
      onName('cam'),
      kind: PointerDeviceKind.mouse,
    );
    await finger.moveTo(onName('cam') + const Offset(0, 6));
    await tester.pump();
    await finger.moveTo(onName(target));
    await tester.pump();
    final selected = [
      for (final row in session.rowSelection.value)
        if (row case LayerRowAddress(:final layerId)) layerId.value,
    ];
    await finger.up();
    await tester.pumpAndSettle();
    expect(selected, contains(target), reason: 'the row under the hand');
    expect(selected, contains('cam'));
  });

  testWidgets('a block carried from below the band into it lands in the '
      'first row in sight below it, the view panned back', (tester) async {
    await pump(tester);
    TabRailWiring.of(session)
      ..togglePin(TimelineSection.camera)
      ..togglePin(TimelineSection.se);
    await tester.pumpAndSettle();
    final rowHeight = tester.getSize(cells('cam')).height;
    rows(tester).jumpTo(rowHeight * 6);
    await tester.pumpAndSettle();
    final band = tester.getBottomLeft(cells('se-1')).dy;
    final pressed = shownBelow(tester, band)[3];

    // Its drawing selected …
    final sweep = await tester.startGesture(
      onCells(tester, pressed, 0),
      kind: PointerDeviceKind.mouse,
    );
    await sweep.moveTo(onCells(tester, pressed, 1));
    await tester.pump();
    await sweep.moveTo(onCells(tester, pressed, 2));
    await tester.pump();
    await sweep.up();
    await tester.pumpAndSettle();
    expect(
      session.frameRangeSelection.value?.spanLayerIds,
      [LayerId(pressed)],
      reason: '⛔전제: the drawing is selected',
    );

    // … carried on along the frames, and up deep into the band: as far
    // over the rows under it as the hand can be.
    final carry = await tester.startGesture(
      onCells(tester, pressed, 1),
      kind: PointerDeviceKind.mouse,
    );
    await carry.moveTo(onCells(tester, pressed, 7));
    await tester.pump();
    await carry.moveTo(
      Offset(onCells(tester, pressed, 7).dx, tester.getTopLeft(viewport).dy + 5),
    );
    await tester.pump();
    await carry.up();
    await tester.pumpAndSettle();

    final landed = [
      for (final layer in session.requireActiveCut.layers)
        if (layer.timeline.keys.any((at) => at != 0)) layer.id.value,
    ];
    expect(landed, hasLength(1), reason: '⛔전제: the drawing moved');
    final inSight = [
      for (var index = 0; index < 30; index += 1)
        if (cells('cel-$index').evaluate().isNotEmpty &&
            tester.getBottomLeft(cells('cel-$index')).dy > band + 0.5)
          'cel-$index',
    ]..sort((a, b) => tester.getTopLeft(cells(a)).dy.compareTo(
      tester.getTopLeft(cells(b)).dy,
    ));
    expect(landed.single, inSight.first, reason: 'the first row in sight');
  });

  testWidgets('a sweep of eyes pressed on a pinned row paints the rows it '
      'crosses below the band — none the band covers', (tester) async {
    await pump(tester);
    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    rows(tester).jumpTo(200);
    await tester.pumpAndSettle();
    final band = tester.getBottomLeft(cells('cam')).dy;
    final target = shownBelow(tester, band)[2];
    final covered = [
      for (var index = 0; index < 30; index += 1)
        if (cells('cel-$index').evaluate().isNotEmpty &&
            tester.getBottomLeft(cells('cel-$index')).dy <= band + 0.5)
          'cel-$index',
    ];
    Finder eye(String id) => find.named('timeline-layer-visibility-$id');
    bool shows(String id) => session.requireActiveCut.layers
        .firstWhere((layer) => layer.id.value == id)
        .isVisible;

    final finger = await tester.startGesture(
      tester.getCenter(eye('cam')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 16));
    final to = tester.getCenter(eye(target));
    final from = tester.getCenter(eye('cam'));
    for (var step = 1; step <= 8; step += 1) {
      await finger.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();

    expect(shows('cam'), isFalse, reason: '⛔전제: the press hid it');
    expect(shows(target), isFalse, reason: 'the row the sweep reached');
    expect(
      [for (final id in covered) if (!shows(id)) id],
      isEmpty,
      reason: 'the band covers them: no sweep reaches them',
    );
  });

  testWidgets('the hover over the band stands on the frozen row it shows',
      (tester) async {
    await pump(tester);
    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    rows(tester).jumpTo(200);
    await tester.pumpAndSettle();
    final at = onCells(tester, 'cam', 4);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at - const Offset(4, 0));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(at);
    await tester.pump();

    final hover = tester
        .widget<TimelineCursorLayer>(find.byType(TimelineCursorLayer).first)
        .hover
        ?.value;
    expect(hover?.row, const LayerRowAddress(LayerId('cam')));
  });
}
