import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/home_page_probes.dart'
    show showStoryboardPanel, tapToolbarButton;
import '../../helpers/the_bottom_panel_up.dart';
import '../storyboard_conte_row_probe.dart'
    show conteLayersInTheBand, conteRowRect;
import '../timeline/timeline_cell_probe.dart' show timelineCellCenter;

/// 🗣️a-band-over-a-conte-row-and-its-sync-row-pastes-one-row-Q1 (유저
/// 2026-12-03 → a): 「서 있는 행부터 아래로 펼친다」 — a clip of several rows
/// pasted standing on one cell, with no band there, lands with that cell as
/// its top left: its top row on the row stood on, the next on the row below,
/// as the screen stacks them, each row by its own law; it stops where the
/// rows do. A plain pair of rows and a conte with its synced row alike.
///
/// ⚠️Every press is a real mouse on the app's own timeline and pill: the
/// rows below are the ones the window draws (`FrameClipboard.rowsDrawnIn`).
void main() {
  /// [build]'s rows, made on a session of their own — the pictures are the
  /// app's to hold, painted once it is up.
  Project projectOf(void Function(EditorSessionManager s) build) {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    build(s);
    return s.repository.requireProject();
  }

  Future<EditorSessionManager> open(
    WidgetTester tester,
    Project project,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project)),
    );
    await tester.pumpAndSettle();
    await pullTheBottomPanelUp(tester);
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  /// A mouse from [from]'s cell to [to]'s, in steps.
  Future<void> sweep(
    WidgetTester tester,
    (LayerId, int) from,
    (LayerId, int) to,
  ) async {
    final start = timelineCellCenter(tester, from.$1.value, from.$2);
    final end = timelineCellCenter(tester, to.$1.value, to.$2);
    final hand = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await hand.moveTo(Offset.lerp(start, end, step / 6)!);
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();
  }

  /// A click on [row]'s cell [frame]: it stands there and lets a band go.
  Future<void> standOn(WidgetTester tester, LayerId row, int frame) async {
    final hand = await tester.startGesture(
      timelineCellCenter(tester, row.value, frame),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
  }

  /// [rows]' cels on frames 0 and 1 swept from the bottom row up and copied,
  /// then a click on [stood]'s cell 4 and the paste. The sweep takes [top],
  /// [bottom] and every row of [between].
  Future<void> copyThenPasteStandingOn(
    WidgetTester tester,
    EditorSessionManager s, {
    required LayerId top,
    required LayerId bottom,
    required LayerId stood,
    Set<LayerId> between = const {},
  }) async {
    await sweep(tester, (bottom, 1), (top, 0));
    expect(
      s.frameRangeSelection.value?.spanLayerIds.toSet(),
      {top, ...between, bottom},
      reason: '⛔premise: the sweep took the rows',
    );
    await tapToolbarButton(tester, const ValueKey('shared-copy-button'));
    await standOn(tester, stood, 4);
    expect(s.frameRangeSelection.value, isNull, reason: '⛔premise: no band');
    await tapToolbarButton(
      tester,
      const ValueKey('shared-paste-independent-button'),
    );
  }

  group('two plain rows over the cut\'s first', () {
    late LayerId top;
    late LayerId bottom;
    late LayerId base;

    Future<EditorSessionManager> rows(WidgetTester tester) async {
      final s = await open(
        tester,
        projectOf((s) {
          base = s.activeLayerId!;
          bottom = drawingRow(s, [1]);
          top = drawingRow(s, [1]);
        }),
      );
      // The app opens on the cut's first row; the canvas stands its pixel
      // verbs on the row it is handed.
      s
        ..selectLayer(top)
        ..selectFrameIndex(0);
      await tester.pumpAndSettle();
      for (final (row, red) in [(top, 30), (bottom, 10)]) {
        final cels = shownRow(s, row).timeline;
        paint(s, row, cels[0]!.frameId!, red);
        paint(s, row, cels[1]!.frameId!, red + 5);
      }
      return s;
    }

    testWidgets('standing on the top row, each row takes its own row of the '
        'clip', (tester) async {
      final s = await rows(tester);

      await copyThenPasteStandingOn(
        tester,
        s,
        top: top,
        bottom: bottom,
        stood: top,
      );

      expect((redAt(s, top, 4), redAt(s, top, 5)), (30, 35));
      expect((redAt(s, bottom, 4), redAt(s, bottom, 5)), (10, 15));
    });

    testWidgets('standing on the bottom row, it takes the clip\'s TOP row, '
        'and the row under it the next', (tester) async {
      final s = await rows(tester);

      await copyThenPasteStandingOn(
        tester,
        s,
        top: top,
        bottom: bottom,
        stood: bottom,
      );

      expect((redAt(s, bottom, 4), redAt(s, bottom, 5)), (30, 35));
      expect((redAt(s, base, 4), redAt(s, base, 5)), (10, 15));
      expect(
        shownRow(s, top).timeline[4],
        isNull,
        reason: 'the row above is no row below',
      );
    });

    // A selection replaces what it covers and nothing else (F-556:
    // 「선택범위로 선택하면 동작하도록 하는게 규칙」) — the spread is the
    // paste with NO band.
    testWidgets('under a band of one row, the clip\'s top row replaces it '
        'and the row below keeps its own', (tester) async {
      final s = await rows(tester);
      await sweep(tester, (bottom, 1), (top, 0));
      await tapToolbarButton(tester, const ValueKey('shared-copy-button'));
      await sweep(tester, (top, 4), (top, 5));
      expect(
        s.frameRangeSelection.value?.spanLayerIds.toSet(),
        {top},
        reason: '⛔premise: a band of one row',
      );
      await tapToolbarButton(
        tester,
        const ValueKey('shared-paste-independent-button'),
      );

      expect((redAt(s, top, 4), redAt(s, top, 5)), (30, 35));
      expect(shownRow(s, bottom).timeline[4], isNull);
    });

    testWidgets('standing on the last row, the clip stops with the rows', (
      tester,
    ) async {
      final s = await rows(tester);

      await copyThenPasteStandingOn(
        tester,
        s,
        top: top,
        bottom: bottom,
        stood: base,
      );

      expect((redAt(s, base, 4), redAt(s, base, 5)), (30, 35));
      expect(shownRow(s, top).timeline[4], isNull);
      expect(shownRow(s, bottom).timeline[4], isNull);
    });
  });

  // 🗣️a-band-from-the-camera-row-pasted-on-it-loses-its-drawings: a band
  // swept from a row that holds no cels keeps every row of it where it was,
  // pasted on that row — the user's rule is that a range works however it
  // was made (F-556).
  group('a band swept from a row over the drawings that holds none', () {
    late LayerId over;
    late LayerId row;

    /// The app over one drawing row with a cel on 0 and 1, painted 10 and 15.
    Future<EditorSessionManager> opened(
      WidgetTester tester,
      LayerKind kind,
    ) async {
      final s = await open(
        tester,
        projectOf((s) => row = drawingRow(s, [1])),
      );
      over = s.layers.firstWhere((layer) => layer.kind == kind).id;
      final drawn = s.clipboard.rowsDrawnIn!(WorkingPanel.timeline);
      expect(
        drawn.indexOf(LayerRowAddress(row)),
        greaterThan(drawn.indexOf(LayerRowAddress(over)) + 1),
        reason: '⛔premise: it is drawn over the drawings, rows between them',
      );
      s
        ..selectLayer(row)
        ..selectFrameIndex(0);
      await tester.pumpAndSettle();
      final cels = shownRow(s, row).timeline;
      paint(s, row, cels[0]!.frameId!, 10);
      paint(s, row, cels[1]!.frameId!, 15);
      return s;
    }

    for (final kind in [LayerKind.camera, LayerKind.transition]) {
      for (final (way, down) in [('down', true), ('up', false)]) {
        testWidgets('🚨the ${kind.name}\'s, swept $way and pasted on it: the '
            'drawings land on their own row', (tester) async {
          final s = await opened(tester, kind);
          await sweep(
            tester,
            down ? (over, 0) : (row, 0),
            down ? (row, 1) : (over, 1),
          );
          expect(
            s.frameRangeSelection.value?.spanLayerIds,
            containsAll([over, row]),
            reason: '⛔premise: the sweep took both',
          );
          await tapToolbarButton(tester, const ValueKey('shared-copy-button'));
          await standOn(tester, over, 4);
          expect(
            s.frameRangeSelection.value,
            isNull,
            reason: '⛔premise: no band',
          );
          await tapToolbarButton(
            tester,
            const ValueKey('shared-paste-independent-button'),
          );

          expect((redAt(s, row, 4), redAt(s, row, 5)), (10, 15));
        });
      }
    }

    testWidgets('a clip of the drawing row alone has no row over it: pasted '
        'on the camera\'s it lays nothing', (tester) async {
      final s = await opened(tester, LayerKind.camera);
      await sweep(tester, (row, 0), (row, 1));
      await tapToolbarButton(tester, const ValueKey('shared-copy-button'));
      await standOn(tester, over, 4);
      final before = s.repository.requireProject();
      await tapToolbarButton(
        tester,
        const ValueKey('shared-paste-independent-button'),
      );

      expect(s.repository.requireProject(), same(before));
    });
  });

  testWidgets('a row between that holds no cels takes no row of the clip: '
      'the next row that does takes the next', (tester) async {
    late LayerId top;
    late LayerId filter;
    late LayerId bottom;
    final s = await open(
      tester,
      projectOf((s) {
        bottom = drawingRow(s, [1]);
        s.layerStack.addLayerOfKind(LayerKind.adjustment);
        filter = s.activeLayer!.id;
        top = drawingRow(s, [1]);
      }),
    );
    final drawn = s.clipboard.rowsDrawnIn!(WorkingPanel.timeline);
    expect(
      [
        drawn.indexOf(LayerRowAddress(filter)),
        drawn.indexOf(LayerRowAddress(bottom)),
      ],
      [
        drawn.indexOf(LayerRowAddress(top)) + 1,
        drawn.indexOf(LayerRowAddress(top)) + 2,
      ],
      reason: '⛔premise: the adjustment row is drawn between the two',
    );
    s
      ..selectLayer(top)
      ..selectFrameIndex(0);
    await tester.pumpAndSettle();
    for (final (row, red) in [(top, 30), (bottom, 10)]) {
      final cels = shownRow(s, row).timeline;
      paint(s, row, cels[0]!.frameId!, red);
      paint(s, row, cels[1]!.frameId!, red + 5);
    }

    await copyThenPasteStandingOn(
      tester,
      s,
      top: top,
      bottom: bottom,
      stood: top,
      between: {filter},
    );

    expect((redAt(s, top, 4), redAt(s, top, 5)), (30, 35));
    expect((redAt(s, bottom, 4), redAt(s, bottom, 5)), (10, 15));
  });

  testWidgets('in cut 2, an S row stood on and the cut\'s row under it each '
      'take theirs on their own axis', (tester) async {
    final s = await open(tester, createDefaultProject());
    s.cutVerbs.createCut();
    await tester.pumpAndSettle();
    final cut2 = s.activeCutGlobalStartFrame;
    expect(cut2, greaterThan(8), reason: '⛔premise: cut 2 starts late');
    final se = s.activeTrack.seLayers.first.id;
    final cel = drawingRow(s, [1]);
    await tester.pumpAndSettle();
    final drawn = s.clipboard.rowsDrawnIn!(WorkingPanel.timeline);
    expect(
      drawn.indexOf(LayerRowAddress(cel)),
      drawn.indexOf(LayerRowAddress(se)) + 1,
      reason: '⛔premise: the cut\'s row is drawn right under the S row',
    );
    s
      ..selectLayer(se)
      ..selectFrameIndex(0);
    s.seEntries.createSeEntryAtCurrentFrame(
      name: '',
      seName: 'A',
      lengthFrames: 2,
    );
    await tester.pumpAndSettle();
    Layer seRow() =>
        s.activeTrack.seLayers.firstWhere((layer) => layer.id == se);
    expect(
      seRow().timeline[cut2],
      isNotNull,
      reason: '⛔premise: A starts at cut 2\'s first frame',
    );

    await copyThenPasteStandingOn(
      tester,
      s,
      top: se,
      bottom: cel,
      stood: se,
    );

    final pasted = seRow().timeline[cut2 + 4]?.frameId;
    expect(
      seRow().frames.where((frame) => frame.id == pasted).single.seName,
      'A',
      reason: 'the S row takes the clip\'s top row on the track\'s frames',
    );
    expect(
      shownRow(s, cel).timeline[4],
      isNotNull,
      reason: 'the cut\'s row takes the next at the cut\'s own frame 4',
    );
  });

  testWidgets('a conte and its synced row: each takes its own, by its own law',
      (tester) async {
    late LayerId conte;
    late LayerId synced;
    final s = await open(
      tester,
      projectOf((s) {
        conte = conteRow(s, [1]);
        synced = mirrorsOn(
          s,
          conte,
          1,
          placement: AttachedPlacement.below,
        ).single;
      }),
    );
    for (final (row, red) in [(conte, 30), (synced, 10)]) {
      final cels = shownRow(s, row).timeline;
      paint(s, row, cels[0]!.frameId!, red);
      paint(s, row, cels[1]!.frameId!, red + 5);
    }

    await copyThenPasteStandingOn(
      tester,
      s,
      top: conte,
      bottom: synced,
      stood: conte,
    );

    expect((redAt(s, conte, 4), redAt(s, conte, 5)), (30, 35));
    expect((redAt(s, synced, 4), redAt(s, synced, 5)), (10, 15));
  });

  testWidgets('on the conte panel\'s track: standing on the conte, it and '
      'its synced row each take their own', (tester) async {
    late LayerId conte;
    late LayerId synced;
    final s = await open(
      tester,
      projectOf((s) {
        conte = conteRow(s, [1]);
        synced = mirrorsOn(
          s,
          conte,
          1,
          placement: AttachedPlacement.below,
        ).single;
      }),
    );
    for (final (row, red) in [(conte, 30), (synced, 10)]) {
      final cels = shownRow(s, row).timeline;
      paint(s, row, cels[0]!.frameId!, red);
      paint(s, row, cels[1]!.frameId!, red + 5);
    }
    await showStoryboardPanel(tester);
    final track = s.repository.requireProject().tracks.first.id.value;
    final ppf = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .pixelsPerFrame;
    Offset cell(String row, int frame) {
      final rect = conteRowRect(tester, row);
      return Offset(rect.left + (frame + 0.5) * ppf, rect.center.dy);
    }

    final hand = await tester.startGesture(
      cell('$track-conte-1', 1),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await hand.moveTo(
        Offset.lerp(cell('$track-conte-1', 1), cell(track, 0), step / 6)!,
      );
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();
    expect(
      conteLayersInTheBand(s),
      {conte, synced},
      reason: '⛔premise: the sweep took both rows',
    );
    await tapToolbarButton(tester, const ValueKey('shared-copy-button'));
    final tap = await tester.startGesture(
      cell(track, 4),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tap.up();
    await tester.pumpAndSettle();
    expect(conteLayersInTheBand(s), isEmpty, reason: '⛔premise: no band');
    await tapToolbarButton(
      tester,
      const ValueKey('shared-paste-independent-button'),
    );

    expect((redAt(s, conte, 4), redAt(s, conte, 5)), (30, 35));
    expect((redAt(s, synced, 4), redAt(s, synced, 5)), (10, 15));
  });

  testWidgets('on the conte panel the rows below are the ones IT draws: a row '
      'the timeline draws under the conte takes none', (tester) async {
    late LayerId conte;
    late LayerId under;
    final s = await open(
      tester,
      projectOf((s) {
        under = drawingRow(s, [1]);
        conte = conteRow(s, [1]);
        final cut = s.requireActiveCut;
        s.repository.setCutLayers(
          cutId: cut.id,
          layers: [
            ...cut.layers.where((row) => row.id == under),
            ...cut.layers.where((row) => row.id != under),
          ],
        );
      }),
    );
    final drawn = s.clipboard.rowsDrawnIn!(WorkingPanel.timeline);
    expect(
      drawn.indexOf(LayerRowAddress(under)),
      drawn.indexOf(LayerRowAddress(conte)) + 1,
      reason: '⛔premise: the timeline draws a row under the conte',
    );
    s
      ..selectLayer(conte)
      ..selectFrameIndex(0);
    await tester.pumpAndSettle();
    for (final (row, red) in [(conte, 30), (under, 10)]) {
      final cels = shownRow(s, row).timeline;
      paint(s, row, cels[0]!.frameId!, red);
      paint(s, row, cels[1]!.frameId!, red + 5);
    }
    await sweep(tester, (under, 1), (conte, 0));
    expect(
      s.frameRangeSelection.value?.spanLayerIds.toSet(),
      {conte, under},
      reason: '⛔premise: the sweep took both rows',
    );
    await tapToolbarButton(tester, const ValueKey('shared-copy-button'));
    await showStoryboardPanel(tester);
    final track = s.repository.requireProject().tracks.first.id.value;
    final ppf = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .pixelsPerFrame;
    final rect = conteRowRect(tester, track);
    final tap = await tester.startGesture(
      Offset(rect.left + 4.5 * ppf, rect.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tap.up();
    await tester.pumpAndSettle();
    expect(conteLayersInTheBand(s), isEmpty, reason: '⛔premise: no band');
    await tapToolbarButton(
      tester,
      const ValueKey('shared-paste-independent-button'),
    );

    expect((redAt(s, conte, 4), redAt(s, conte, 5)), (30, 35));
    expect(
      shownRow(s, under).timeline[4],
      isNull,
      reason: 'the conte panel draws no row under the conte',
    );
  });
}
