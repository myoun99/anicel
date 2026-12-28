import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_sections.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';

import '../../helpers/named_finders.dart';

/// 🗣️F-689-Q3 (유저 2026-12-10): 「X시트도 같은 법으로 열을 고정」 — the
/// X-sheet is the timeline turned on its side, its sections at the right
/// end: a pinned section's columns stay at the right of the sheet while the
/// rest scroll under them.
void main() {
  Layer layer(String id, LayerKind kind) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: const [],
    timeline: const {},
  );

  Project project() => Project(
    id: const ProjectId('sheet-pin-project'),
    name: 'Sheet Pin Project',
    createdAt: DateTime.utc(2026, 12, 10),
    tracks: [
      Track(
        id: const TrackId('sheet-pin-track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('sheet-pin-cut'),
            name: 'Sheet Pin Cut',
            duration: 12,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              for (var index = 0; index < 30; index += 1)
                layer('cel-$index', LayerKind.animation),
              layer('se-1', LayerKind.se),
              layer('cam', LayerKind.camera),
            ],
          ),
        ],
      ),
    ],
  );

  late EditorSessionManager session;

  /// The sheet on a screen [height] tall — one tall enough for the columns'
  /// heads to stand whole where a test presses one.
  Future<void> pump(
    WidgetTester tester, {
    double width = 1400,
    double height = 900,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, height));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project())),
    );
    await tester.pumpAndSettle();
    session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-orientation-toggle-button')),
    );
    await tester.pumpAndSettle();
  }

  final viewport = find.byKey(
    const ValueKey<String>('xsheet-layer-horizontal-viewport'),
  );

  ScrollPosition columns(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: viewport, matching: find.byType(Scrollable)).first,
      )
      .position;

  Finder cells(String id) => find.named('xsheet-column-$id-cells');
  Finder header(String id) => find.named('xsheet-header-$id-row');

  testWidgets('pinned, the camera column stands at the right of the sheet '
      'wherever the columns scroll; let go, it goes with them', (
    tester,
  ) async {
    await pump(tester);
    final right = tester.getTopRight(viewport).dx;
    expect(
      columns(tester).maxScrollExtent,
      greaterThan(0),
      reason: '⛔전제: more columns than the sheet shows',
    );
    columns(tester).jumpTo(0);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(cells('cam')).dx,
      greaterThanOrEqualTo(right),
      reason: 'fixture: at the start the camera column is past the right',
    );

    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    expect(tester.getTopRight(cells('cam')).dx, right, reason: 'held');
    expect(tester.getTopRight(header('cam')).dx, right, reason: 'its head');
    expect(
      cells('cam'),
      findsOneWidget,
      reason: 'the band\'s column alone — the body builds none under it',
    );

    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(cells('cam')).dx, greaterThanOrEqualTo(right));
  });

  testWidgets('a sweep pressed on a pinned column reaches, left of the band, '
      'the column shown under the hand', (tester) async {
    await pump(tester);
    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    columns(tester).jumpTo(0);
    await tester.pumpAndSettle();
    final band = tester.getTopLeft(cells('cam')).dx;
    final shown = [
      for (var index = 0; index < 30; index += 1)
        if (cells('cel-$index').evaluate().isNotEmpty &&
            tester.getTopRight(cells('cel-$index')).dx <= band + 0.5 &&
            tester.getTopLeft(cells('cel-$index')).dx >=
                tester.getTopLeft(viewport).dx)
          'cel-$index',
    ]..sort((a, b) => tester.getTopLeft(cells(b)).dx.compareTo(
      tester.getTopLeft(cells(a)).dx,
    ));
    final target = shown[2];
    Offset onCells(String id, double down) {
      final box = tester.getRect(cells(id));
      return Offset(box.center.dx, box.top + down);
    }

    final finger = await tester.startGesture(
      onCells('cam', 30),
      kind: PointerDeviceKind.mouse,
    );
    await finger.moveTo(onCells('cam', 60));
    await tester.pump();
    await finger.moveTo(onCells(target, 60));
    await tester.pump();
    final reached = [
      for (final id
          in session.frameRangeSelection.value?.spanLayerIds ??
              const <LayerId>[])
        id.value,
    ];
    await finger.up();
    await tester.pumpAndSettle();
    expect(reached, contains('cam'));
    expect(reached, contains(target), reason: 'the column under the hand');
  });

  /// The cel columns wholly in sight left of [band], the nearest first.
  List<String> shownLeftOf(WidgetTester tester, double band) => [
    for (var index = 0; index < 30; index += 1)
      if (cells('cel-$index').evaluate().isNotEmpty &&
          tester.getTopRight(cells('cel-$index')).dx <= band + 0.5 &&
          tester.getTopLeft(cells('cel-$index')).dx >=
              tester.getTopLeft(viewport).dx)
        'cel-$index',
  ]..sort((a, b) => tester.getTopLeft(cells(b)).dx.compareTo(
    tester.getTopLeft(cells(a)).dx,
  ));

  List<String> spanned() => [
    for (final id
        in session.frameRangeSelection.value?.spanLayerIds ??
            const <LayerId>[])
      id.value,
  ];

  testWidgets('a sweep pressed left of the band and carried into it pans the '
      'view on first, holding at the last column the band leaves in sight; '
      'at the end it reaches the pinned columns — 「제일 위까지 이동해서 그 '
      '다음이 해당섹션 선택범위 작동」, on its side', (tester) async {
    await pump(tester);
    TabRailWiring.of(session)
      ..togglePin(TimelineSection.camera)
      ..togglePin(TimelineSection.se);
    await tester.pumpAndSettle();
    columns(tester).jumpTo(0);
    await tester.pumpAndSettle();
    final band = tester.getTopLeft(cells('se-1')).dx;
    final pressed = shownLeftOf(tester, band)[4];
    Offset onCells(String id, double down) {
      final box = tester.getRect(cells(id));
      return Offset(box.center.dx, box.top + down);
    }

    final finger = await tester.startGesture(
      onCells(pressed, 30),
      kind: PointerDeviceKind.mouse,
    );
    await finger.moveTo(onCells(pressed, 60));
    await tester.pump();
    // Over the band, short of the edge band a view's own edge pans by.
    final over = Offset(band + 4, onCells(pressed, 60).dy);
    final end = columns(tester).maxScrollExtent;
    var was = columns(tester).pixels;
    var steps = 0;
    while (columns(tester).pixels < end) {
      await finger.moveTo(over + Offset(steps.isEven ? 0 : 1, 0));
      await tester.pump();
      expect(
        columns(tester).pixels,
        greaterThan(was),
        reason: 'reaching into the band pans the view on',
      );
      was = columns(tester).pixels;
      if (columns(tester).pixels < end) {
        bool inSight(String id) =>
            id.startsWith('cel-') &&
            tester.getTopLeft(cells(id)).dx < band - 0.5;
        expect(
          spanned().where((id) => id.startsWith('cel-') && !inSight(id)),
          isEmpty,
          reason: 'held at the columns in sight left of the band',
        );
      }
      steps += 1;
      expect(steps, lessThan(300), reason: '⛔the pan goes nowhere');
    }
    await finger.moveTo(over + const Offset(2, 0));
    await tester.pump();
    final reached = spanned();
    await finger.up();
    await tester.pumpAndSettle();
    expect(reached, contains('se-1'), reason: 'at the end, the pinned SE');
  });

  testWidgets('a sweep of eyes pressed on a pinned column paints the columns '
      'it crosses left of the band — none the band covers', (tester) async {
    await pump(tester, width: 1300, height: 1600);
    TabRailWiring.of(session).togglePin(TimelineSection.camera);
    await tester.pumpAndSettle();
    columns(tester).jumpTo(0);
    await tester.pumpAndSettle();
    final band = tester.getTopLeft(cells('cam')).dx;
    final target = shownLeftOf(tester, band)[2];
    final covered = [
      for (var index = 0; index < 30; index += 1)
        if (cells('cel-$index').evaluate().isNotEmpty &&
            tester.getTopLeft(cells('cel-$index')).dx >= band - 0.5)
          'cel-$index',
    ];
    expect(covered, isNotEmpty, reason: '⛔전제: columns under the band');
    Finder eye(String id) => find.named('xsheet-layer-visibility-$id');
    bool shows(String id) => session.requireActiveCut.layers
        .firstWhere((layer) => layer.id.value == id)
        .isVisible;

    final from = tester.getCenter(eye('cam'));
    final to = tester.getCenter(eye(target));
    final finger = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 1; step <= 8; step += 1) {
      await finger.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();

    expect(shows('cam'), isFalse, reason: '⛔전제: the press hid it');
    expect(shows(target), isFalse, reason: 'the column the sweep reached');
    expect(
      [for (final id in covered) if (!shows(id)) id],
      isEmpty,
      reason: 'the band covers them: no sweep reaches them',
    );
  });

  testWidgets('a selection walked onto a column the band covers is brought '
      'out left of it; onto a pinned column, nothing scrolls', (tester) async {
    await pump(tester);
    TabRailWiring.of(session)
      ..togglePin(TimelineSection.camera)
      ..togglePin(TimelineSection.se);
    await tester.pumpAndSettle();
    columns(tester).jumpTo(0);
    await tester.pumpAndSettle();
    final band = tester.getTopLeft(cells('se-1')).dx;
    final right = tester.getTopRight(viewport).dx;
    final under = [
      for (var index = 0; index < 30; index += 1)
        if (cells('cel-$index').evaluate().isNotEmpty &&
            tester.getTopRight(cells('cel-$index')).dx > band + 0.5 &&
            tester.getTopLeft(cells('cel-$index')).dx < right)
          'cel-$index',
    ];
    expect(under, isNotEmpty, reason: '⛔전제: columns under the band');

    session.selectLayer(LayerId(under.first));
    session.revealSelection();
    await tester.pumpAndSettle();
    expect(
      tester.getTopRight(cells(under.first)).dx,
      lessThanOrEqualTo(band + 0.5),
      reason: 'out from under the band',
    );

    final standing = columns(tester).pixels;
    session.selectLayer(const LayerId('cam'));
    session.revealSelection();
    await tester.pumpAndSettle();
    expect(columns(tester).pixels, standing, reason: 'a pinned one is shown');
  });
}
