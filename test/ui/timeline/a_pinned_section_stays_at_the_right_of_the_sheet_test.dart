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

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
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
