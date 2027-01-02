import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_section_policy.dart';

import '../flyout_test_helpers.dart';
import 'timeline_cell_probe.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

Layer _layer(String id, LayerKind kind) {
  return Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: const [],
    timeline: const {},
  );
}

Project _project() => _projectOf([
  _layer('cel-a', LayerKind.animation),
  _layer('se-1', LayerKind.se),
  _layer('se-2', LayerKind.se),
  _layer('cam-inst', LayerKind.instruction),
  _layer('cam', LayerKind.camera),
]);

Project _projectOf(List<Layer> layers) {
  return Project(
    id: const ProjectId('vis-project'),
    name: 'Visibility Project',
    createdAt: DateTime.utc(2026, 7, 9),
    tracks: [
      Track(
        id: const TrackId('vis-track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('vis-cut'),
            name: 'Visibility Cut',
            duration: 12,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: layers,
          ),
        ],
      ),
    ],
  );
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(home: HomePage(initialProject: _project())),
  );
  await tester.pumpAndSettle();
}

Finder _row(String layerId) =>
    find.named('timeline-layer-row-$layerId');

// Menu-aware (R-toolbar round): the section show/hide items live in the
// Layer ▾ flyout (both orientations); the horizontal rail additionally
// folds via the gutter chevrons — pinned separately below.
Future<void> _toggleSection(WidgetTester tester, String buttonKey) =>
    tapCommandButton(tester, ValueKey<String>(buttonKey));

void main() {
  group('buildTimelineDisplayRows hiddenSections', () {
    test('hidden sections contribute no rows; the layers stay put', () {
      final layers = [
        _layer('cel-a', LayerKind.animation),
        _layer('se-1', LayerKind.se),
        _layer('se-2', LayerKind.se),
        _layer('cam', LayerKind.camera),
      ];

      final rows = buildTimelineDisplayRows(
        layers: layers,
        expandedLayerIds: const {},
        lanesForLayer: (_) => const [],
        hiddenSections: const {TimelineSection.se, TimelineSection.camera},
      );

      expect(rows, hasLength(1));
      expect(rows.single.layer.id, const LayerId('cel-a'));
      // Purely a view filter — the layer list is untouched.
      expect(layers, hasLength(4));
    });
  });

  testWidgets('toolbar SE toggle hides all SE rows and shows them again', (
    tester,
  ) async {
    await _pump(tester);

    expect(_row('se-1'), findsOneWidget);
    expect(_row('se-2'), findsOneWidget);

    await _toggleSection(tester, 'legend-section-se');
    expect(_row('se-1'), findsNothing);
    expect(_row('se-2'), findsNothing);
    // Other sections stay.
    expect(_row('cel-a'), findsOneWidget);
    expect(_row('cam'), findsOneWidget);

    await _toggleSection(tester, 'legend-section-se');
    expect(_row('se-1'), findsOneWidget);
  });

  testWidgets('camera toggle hides instruction AND camera rows; the active '
      'layer may be hidden without crashing', (tester) async {
    await _pump(tester);

    // Make a camera-section layer active first.
    await tapTimelineCell(tester, 'cam', 0);
    await tester.pumpAndSettle();

    await _toggleSection(tester, 'legend-section-camera');
    expect(_row('cam'), findsNothing);
    expect(_row('cam-inst'), findsNothing);
    expect(_row('cel-a'), findsOneWidget);

    await _toggleSection(tester, 'legend-section-camera');
    expect(_row('cam'), findsOneWidget);
  });

  testWidgets('hidden sections drop their X-sheet columns too (shared '
      'policy)', (tester) async {
    await _pump(tester);

    await _toggleSection(tester, 'legend-section-se');
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-orientation-toggle-button')),
    );
    await tester.pumpAndSettle();

    expect(
      find.named('xsheet-frame-column-area-se-1'),
      findsNothing,
    );
    expect(
      find.named('xsheet-frame-column-area-cel-a'),
      findsOneWidget,
    );

    // R5 #5: the second half of this test used to toggle BACK from inside
    // the X-sheet, through the Layer ▾ item that has since been retired.
    // The switch it drove is the legend's sections cell now, and that cell
    // sits inside the rail WINDOW — reaching it on the stood-up sheet is a
    // geometry problem, not a policy one, and the policy is what this test
    // is for. Turning it back on is pinned in the horizontal test above;
    // the hidden set is orientation-free workspace state, so both surfaces
    // read one answer by construction — which is exactly what the first
    // half here proves.
  });

  // Let go on the direction row, or on one riding it, drawing rows ride it
  // and stand among its section's rows: by their own kind, that section's
  // bracket came out twice under one key (2027-01-02).
  for (final (named, chosen, onto, rides) in [
    ('a row', ['cel-a'], 'cam-inst', true),
    ('a row', ['cel-a'], 'on-inst', true),
    ('two rows', ['cel-c', 'cel-d'], 'on-inst', true),
    // A base that carries riders rides none: it stays where it was, and so
    // do two rows picked on either side of it, which carry it with them.
    ('two rows apart', ['cel-a', 'cel-c'], 'on-inst', false),
    ('an attach group whole', ['cel-b', 'on-b'], 'on-inst', false),
    ('a group and a row', ['cel-b', 'on-b', 'cel-a'], 'on-inst', false),
  ]) {
    testWidgets('🎯$named let go on $onto: one bracket a section, and each '
        'hides with the section it stands in', (tester) async {
      final session = await pumpTimelineHost(
        tester,
        _projectOf([
          _layer('cel-a', LayerKind.animation),
          _layer('cel-b', LayerKind.animation),
          _layer('on-b', LayerKind.animation).copyWith(
            attachedToLayerId: const LayerId('cel-b'),
          ),
          _layer('cel-c', LayerKind.animation),
          _layer('cel-d', LayerKind.animation),
          // No SE row between: a cut's stack holds none (the track does), and
          // a row lands on the direction row beside a drawing row alone.
          _layer('cam-inst', LayerKind.instruction),
          _layer('on-inst', LayerKind.animation).copyWith(
            attachedToLayerId: const LayerId('cam-inst'),
          ),
          _layer('cam', LayerKind.camera),
        ]),
      );
      session.standOnRow(LayerRowAddress(LayerId(chosen.first)));
      session.rowSelection.value = [
        for (final id in chosen) LayerRowAddress(LayerId(id)),
      ];
      final rows = session.layers;
      session.layerRowDragVerbs
        ..beginLayerRowDrag(LayerRowSubject(LayerId(chosen.first)))
        ..updateLayerRowDropOnRow(
          rows,
          rows.indexWhere((row) => row.id == LayerId(onto)),
          LayerId(onto),
        )
        ..endLayerRowDrag();
      await tester.pumpAndSettle();
      expect(
        [
          for (final layer in session.layers)
            if (layer.attachedToLayerId == const LayerId('cam-inst'))
              layer.id.value,
        ],
        unorderedEquals(['on-inst', if (rides) ...chosen]),
        reason: '⛔premise: whether they ride it',
      );

      for (final section in [
        TimelineSection.drawing,
        TimelineSection.camera,
      ]) {
        expect(
          find.byKey(ValueKey<String>('section-bracket-${section.name}')),
          findsOneWidget,
          reason: section.name,
        );
      }
      expect(tester.takeException(), isNull);

      for (final (hidden, rider, other) in [
        (TimelineSection.camera, findsNothing, findsOneWidget),
        (TimelineSection.drawing, findsOneWidget, findsNothing),
      ]) {
        session.railView.hiddenSections.value = {hidden};
        await tester.pumpAndSettle();
        expect(_row('on-inst'), rider, reason: '${hidden.name} hidden');
        for (final id in chosen) {
          expect(
            _row(id),
            rides ? rider : other,
            reason: '$id, ${hidden.name} hidden',
          );
        }
      }
    });
  }

  testWidgets('🎯gone back to, a row riding the direction row shows the '
      'section that one is in', (tester) async {
    final session = await pumpTimelineHost(
      tester,
      _projectOf([
        _layer('cel-a', LayerKind.animation),
        _layer('cel-b', LayerKind.animation),
        _layer('cam-inst', LayerKind.instruction),
        _layer('cam', LayerKind.camera),
      ]),
    );
    session.selectLayer(const LayerId('cel-a'));
    final rows = session.layers;
    session.layerRowDragVerbs
      ..beginLayerRowDrag(const LayerRowSubject(LayerId('cel-a')))
      ..updateLayerRowDropOnRow(
        rows,
        rows.indexWhere((row) => row.id == const LayerId('cam-inst')),
        const LayerId('cam-inst'),
      )
      ..endLayerRowDrag();
    await tester.pumpAndSettle();
    session.railView.hiddenSections.value = {TimelineSection.camera};
    await tester.pumpAndSettle();
    session.selectLayer(const LayerId('cel-a'));
    session.standing.keepStandingShown(reveal: true);
    await tester.pumpAndSettle();
    expect(session.railView.hiddenSections.value, isEmpty);
    expect(_row('cel-a'), findsOneWidget);
  });

  testWidgets('the retired fold controls are gone', (tester) async {
    await _pump(tester);

    expect(
      find.byKey(const ValueKey<String>('timeline-section-collapse-se')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-section-collapse-camera')),
      findsNothing,
    );
    // Upright section headings (one semantics node per bracket).
    expect(find.bySemanticsLabel('ACTION'), findsWidgets);
    expect(find.bySemanticsLabel('CAM'), findsWidgets);
  });
}
