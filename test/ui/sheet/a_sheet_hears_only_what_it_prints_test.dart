// A SHEET HEARS THE SESSION ONLY WHEN WHAT IT PRINTS CHANGED
// (session-news-rebuilds-unsliced, 2026-10-20): every sheet rebuilt on
// every session notify — the timesheet its shell, 50 elements round a
// document its memo handed back unchanged, and the conte and the envelope
// their whole hosts, 107 and 108 — for a guide picked on the canvas or the
// onion switched on.
import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_frame_grid_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/envelope/cut_envelope_presets.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_paper.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_tab_host.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timesheet/timesheet_strata.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  Future<EditorSessionManager> pumpSheet(
    WidgetTester tester, {
    Project? project,
  }) async {
    final session = EditorSessionManager(
      initialProject: project ?? createDefaultProject(),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TimesheetTabHost(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  TimesheetStrata strata(WidgetTester tester) =>
      tester.widget<TimesheetStrata>(find.byType(TimesheetStrata));

  /// The sheet [project] prints, as pixels — a sheet of its own each time.
  Future<Uint8List> printedOf(WidgetTester tester, Project project) async {
    const capture = ValueKey<String>('printed');
    final session = EditorSessionManager(initialProject: project);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: capture,
            child: TimesheetTabHost(key: ObjectKey(session), session: session),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(capture),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
  }

  /// [project] with [update] applied to every row its tracks hold.
  Project withRows(Project project, Layer Function(Layer row) update) =>
      project.copyWith(
        tracks: [
          for (final track in project.tracks)
            track.copyWith(
              cuts: [
                for (final cut in track.cuts)
                  cut.copyWith(layers: [...cut.layers.map(update)]),
              ],
              seLayers: [...track.seLayers.map(update)],
              transitionLayer: update(track.transitionLayer),
            ),
        ],
      );

  /// How many bytes [a] and [b] differ in.
  int bytesApart(Uint8List a, Uint8List b) {
    expect(a.length, b.length, reason: '⛔premise: one size');
    var apart = 0;
    for (var i = 0; i < a.length; i += 1) {
      if (a[i] != b[i]) {
        apart += 1;
      }
    }
    return apart;
  }

  /// How many times [session] notified while [act] ran.
  int notifiesOf(EditorSessionManager session, void Function() act) {
    var heard = 0;
    void count() => heard += 1;
    session.addListener(count);
    try {
      act();
    } finally {
      session.removeListener(count);
    }
    return heard;
  }

  testWidgets('news the sheet does not print rebuilds none of it', (
    tester,
  ) async {
    final session = await pumpSheet(tester);
    final before = strata(tester);

    final heard = notifiesOf(
      session,
      () => session.cutVerbs.selectedGuideId = const GuideId('picked'),
    );
    await tester.pump();

    expect(heard, greaterThan(0), reason: '⛔premise: the session notified');
    expect(
      identical(strata(tester), before),
      isTrue,
      reason: 'a guide picked on the canvas is nothing the sheet prints',
    );

    // Drain the prerender scheduler's debounced warming.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('news it prints reprints it', (tester) async {
    final session = await pumpSheet(tester);
    final before = strata(tester);

    session.updateTimesheetInfo(
      session.timesheetInfo.copyWith(title: 'A title of its own'),
    );
    await tester.pump();

    expect(
      identical(strata(tester).layout, before.layout),
      isFalse,
      reason: 'the sheet\'s title is printed on it',
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // F-729: a line too long for its block is shared out at the cuts' edges,
  // so the next cut trimmed moves its letters on this one's sheet — and no
  // row of this cut, nor the sound's own, is written anew.
  testWidgets('the next cut trimmed reprints a line that runs on into it — '
      'renamed, it rebuilds none of it', (tester) async {
    Cut cut(String id) => Cut(
      id: CutId(id),
      name: id,
      duration: 24,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: [Layer(id: LayerId('$id-cel'), name: 'A', frames: const [])],
    );
    final session = await pumpSheet(
      tester,
      project: Project(
        id: const ProjectId('a-line-across'),
        name: 'P',
        createdAt: DateTime.utc(2026, 12, 20),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V',
            cuts: [cut('one'), cut('two'), cut('three')],
            seLayers: [
              Layer(
                id: const LayerId('se'),
                name: 'S1',
                kind: LayerKind.se,
                frames: [
                  Frame(
                    id: const FrameId('line'),
                    duration: 60,
                    name: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
                  ),
                ],
                timeline: const {
                  4: TimelineExposure.drawing(FrameId('line'), length: 60),
                },
              ),
            ],
          ),
        ],
      ),
    );
    final before = strata(tester);
    final row = session.activeTrack.seLayers.single;

    session.cutVerbs.renameCut(const CutId('two'), 'B');
    await tester.pump();
    expect(session.cutById(const CutId('two'))!.name, 'B');
    expect(
      identical(strata(tester).layout, before.layout),
      isTrue,
      reason: 'the next cut\'s name is nothing this sheet prints',
    );

    session.edgeDrag
      ..beginCutEdgeDrag(
        cutId: const CutId('two'),
        edge: TimelineBlockEdge.end,
      )
      ..updateCutEdgeDrag(-6)
      ..endCutEdgeDrag();
    await tester.pump();
    expect(session.cutById(const CutId('two'))!.duration, 18);
    expect(
      identical(session.activeTrack.seLayers.single, row),
      isTrue,
      reason: '⛔premise: the sound is the very row it was',
    );
    expect(
      identical(strata(tester).layout, before.layout),
      isFalse,
      reason: 'the line\'s letters are shared out at the cut\'s new end',
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // 🔬Card an-eye-toggle-holds-the-ui-thread (11-18): an eye toggled made
  // the cut anew, and the sheet built its document again and repainted
  // every page for a fact it does not print — on any row it prints: the
  // cut's, the track's SE rows', its transition row's.
  testWidgets('an eye toggled on any row rebuilds none of it', (
    tester,
  ) async {
    final session = await pumpSheet(tester);
    final track = session.repository.requireProject().tracks.single;
    final rows = [
      ...session.requireActiveCut.layers,
      ...track.seLayers,
      track.transitionLayer,
    ];
    expect(
      {for (final row in rows) row.kind},
      containsAll([LayerKind.animation, LayerKind.se, LayerKind.transition]),
      reason: '⛔premise: a row of each the sheet prints',
    );

    for (final row in rows) {
      final before = strata(tester);
      final heard = notifiesOf(
        session,
        () => session.layerSwitches.toggleLayerVisibility(row.id),
      );
      await tester.pump();

      final now = session.repository.requireProject();
      expect(heard, greaterThan(0), reason: '⛔premise: ${row.name} notified');
      expect(
        requireLayerAnywhere(now, row.id).isVisible,
        !row.isVisible,
        reason: '⛔premise: ${row.name}\'s eye turned',
      );
      expect(
        identical(strata(tester), before),
        isTrue,
        reason: '${row.name} (${row.kind.name}): its eye is nothing the '
            'sheet prints',
      );
    }

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // 🔬Card a-frame-lane-band-lets-its-image-go-on-one-row-pick-and-not-another
  // (11-20): a twirl made the cut anew without a word to the session, and
  // at the next word — the first row picked after it — the sheet built its
  // document again and baked its panel once more, for a twirl it does not
  // print: no page prints the rail's folds and twirls.
  testWidgets('a twirl on any row rebuilds none of it, at the next word '
      'either', (tester) async {
    final session = await pumpSheet(tester);
    final track = session.repository.requireProject().tracks.single;
    final rows = [
      ...session.requireActiveCut.layers,
      ...track.seLayers,
      track.transitionLayer,
    ];
    expect(
      {for (final row in rows) row.kind},
      containsAll([LayerKind.animation, LayerKind.se, LayerKind.transition]),
      reason: '⛔premise: a row of each the sheet prints',
    );

    for (final (index, row) in rows.indexed) {
      final before = strata(tester);
      final project = session.repository.requireProject();
      session.layerSwitches.toggleLayerLanes(row.id);
      final heard = notifiesOf(
        session,
        () => session.cutVerbs.selectedGuideId = GuideId('picked-$index'),
      );
      await tester.pump();

      expect(heard, greaterThan(0), reason: '⛔premise: a word came after');
      expect(
        identical(session.repository.requireProject(), project),
        isFalse,
        reason: '⛔premise: ${row.name}\'s twirl was written',
      );
      expect(
        identical(strata(tester), before),
        isTrue,
        reason: '${row.name} (${row.kind.name}): its twirl is nothing the '
            'sheet prints',
      );
    }

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // What lets the sheet leave the eyes out of what it hears ([AsPrinted] in
  // its `_printedBy`): it prints none. A sheet that came to print one — a
  // hidden row greyed, left off — hears it again there.
  testWidgets('the sheet prints no eye: every eye shut, it is the very same '
      'picture', (tester) async {
    final base = createDefaultProject(createdAt: DateTime.utc(2026, 11, 18));
    final track = base.tracks.single;
    final sounding = [
      track.seLayers.first.copyWith(
        frames: [
          Frame(id: const FrameId('voice'), duration: 6),
        ],
        timeline: const {
          2: TimelineExposure.drawing(FrameId('voice'), length: 6),
        },
      ),
      ...track.seLayers.skip(1),
    ];
    final open = base.copyWith(
      tracks: [track.copyWith(seLayers: sounding)],
    );

    final shown = await printedOf(tester, open);
    // What a sheet printing the eye would make of a hidden row — one left
    // off it — the capture sees, for a row of each kind that prints here.
    for (final kind in [LayerKind.animation, LayerKind.se]) {
      final leftOff = await printedOf(
        tester,
        withRows(
          open,
          (row) => row.kind == kind ? row.copyWith(onTimesheet: false) : row,
        ),
      );
      expect(
        bytesApart(leftOff, shown),
        greaterThan(0),
        reason: '⛔premise: the capture sees the ${kind.name} rows printed',
      );
    }
    final shut = await printedOf(
      tester,
      withRows(open, (row) => row.copyWith(isVisible: false)),
    );

    expect(
      bytesApart(shut, shown),
      0,
      reason: 'a row prints the same shown or hidden',
    );
  });

  // 🗣️F-489 — the unnamed head's mark is an app pick, not the session's:
  // a pick in Preferences is printed on the sheet all the same.
  testWidgets('a mark picked for the unnamed head reprints it', (
    tester,
  ) async {
    addTearDown(
      () => AppFrameGridSettings.settings.value = const AppFrameGridSettings(),
    );
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final unnamed = Frame(
      id: const FrameId('u'),
      duration: 1,
    );
    await pumpSheet(
      tester,
      project: base.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              cut.copyWith(
                layers: [
                  Layer(
                    id: const LayerId('a'),
                    name: 'A',
                    frames: [unnamed],
                    timeline: const {
                      0: TimelineExposure.drawing(FrameId('u'), length: 3),
                    },
                  ),
                  ...cut.layers,
                ],
              ),
            ],
          ),
        ],
      ),
    );
    final before = strata(tester);
    Set<InbetweenMark> marks(TimesheetStrata strata) => {
      for (final column in strata.layout.document.columns)
        for (final cell in column.cells) ?cell.mark,
    };
    expect(marks(before), {InbetweenMark.two}, reason: '⛔premise');

    AppFrameGridSettings.settings.value = const AppFrameGridSettings(
      unnamedMark: InbetweenMark.one,
    );
    await tester.pump();

    expect(identical(strata(tester).layout, before.layout), isFalse);
    expect(marks(strata(tester)), {InbetweenMark.one});

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // The conte and the envelope hear the session where the workspace hosts
  // them, so they are asked there — both in one app.
  testWidgets('in the app, the conte and the envelope rebuild for what they '
      'print and for nothing else', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();

    // 🔬The conte prints the eye — a cell's picture is the cut as it shows
    // — and the envelope does not (card an-eye-toggle-holds-the-ui-thread,
    // 11-18): it was rebuilt for one, heard by the project's identity.
    //
    // What is built again is what prints: the conte's host, the envelope's
    // PAPER — its panel stands round it (F-657, the cut under the playhead
    // turning it over).
    for (final (tab, host, printsTheEye) in [
      ('timeline-mode-conte-button', find.byType(ConteTabHost), true),
      ('timeline-mode-envelope-button', find.byType(CutEnvelopePaper), false),
    ]) {
      await tester.tap(find.byKey(ValueKey<String>(tab)));
      await tester.pumpAndSettle();
      var before = tester.widget(host);
      final session = switch (before) {
        ConteTabHost(:final session) => session,
        CutEnvelopePaper(:final session) => session,
        _ => fail('⛔premise: $tab shows its sheet'),
      };

      final heard = notifiesOf(
        session,
        () => session.cutVerbs.selectedGuideId = GuideId('picked by $tab'),
      );
      await tester.pump();
      expect(heard, greaterThan(0), reason: '⛔premise: the session notified');
      expect(
        identical(tester.widget(host), before),
        isTrue,
        reason: '$tab: a guide picked on the canvas is nothing it prints',
      );

      final rowA = session.requireActiveCut.layers.firstWhere(
        (row) => row.kind == LayerKind.animation,
      );
      session.layerSwitches.toggleLayerVisibility(rowA.id);
      await tester.pump();
      expect(
        identical(tester.widget(host), before),
        !printsTheEye,
        reason: '$tab: an eye ${printsTheEye ? 'is' : 'is not'} printed',
      );
      await tester.pumpAndSettle();
      before = tester.widget(host);

      session.layerStack.addLayer();
      await tester.pump();
      expect(
        identical(tester.widget(host), before),
        isFalse,
        reason: '$tab: a new row\'s cel is printed',
      );
      await tester.pumpAndSettle();
      before = tester.widget(host);

      session.updateTimesheetInfo(
        session.timesheetInfo.copyWith(title: 'Titled by $tab'),
      );
      await tester.pump();
      expect(
        identical(tester.widget(host), before),
        isFalse,
        reason: '$tab: the work it prints is a new one',
      );
      await tester.pumpAndSettle();
    }

    // The form an envelope is printed on is the work's, and nothing
    // else the envelope prints moves with it.
    CutEnvelopeTabHost envelope() =>
        tester.widget<CutEnvelopeTabHost>(find.byType(CutEnvelopeTabHost));
    final session = envelope().session;
    final other = envelope().formId == CutEnvelopePresets.digitalId
        ? CutEnvelopePresets.analogId
        : CutEnvelopePresets.digitalId;
    session.updateTimesheetInfo(
      session.timesheetInfo.copyWith(envelopeFormId: other),
    );
    await tester.pump();
    expect(envelope().formId, other, reason: 'a form picked is printed on');

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // 🔬Card a-twirl-rebuilds-the-open-conte-on-the-next-notice (11-20): the
  // conte heard the project by identity, and a twirl — written without a
  // word — rebuilt the whole of it, 171 elements, at the next word.
  testWidgets('in the app, a twirl or a fold on any row the conte holds '
      'rebuilds no conte, at the next word either', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-conte-button')),
    );
    await tester.pumpAndSettle();
    final host = find.byType(ConteTabHost);
    final session = tester.widget<ConteTabHost>(host).session;
    session.layerStack.addLayerOfKind(LayerKind.storyboard);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    final track = session.repository.requireProject().tracks.single;
    final rows = session.requireActiveCut.layers;
    expect(
      {for (final row in rows) row.kind},
      containsAll([LayerKind.animation, LayerKind.storyboard]),
      reason: '⛔premise: a cel row and the conte row',
    );
    expect(
      track.conte.base,
      isNotNull,
      reason: '⛔premise: the conte row wears the track\'s conte head',
    );
    final presses = <(String, void Function())>[
      for (final row in rows) ...[
        (
          '${row.kind.name} row twirled',
          () => session.layerSwitches.toggleLayerLanes(row.id),
        ),
        (
          '${row.kind.name} row folded',
          () => session.folders.toggleLayerCollapsed(row.id),
        ),
      ],
      for (final row in track.seLayers)
        (
          'se row twirled',
          () => session.layerSwitches.toggleLayerLanes(row.id),
        ),
      (
        'transition row twirled',
        () => session.layerSwitches.toggleLayerLanes(track.transitionLayer.id),
      ),
      (
        'the V row twirled',
        () => session.layerSwitches.toggleLayerLanes(
          trackTransformLaneCarrierId(track.id),
        ),
      ),
    ];

    for (final (index, (what, press)) in presses.indexed) {
      final before = tester.widget(host);
      final project = session.repository.requireProject();
      press();
      final heard = notifiesOf(
        session,
        () => session.cutVerbs.selectedGuideId = GuideId('picked-$index'),
      );
      await tester.pump();

      expect(heard, greaterThan(0), reason: '⛔premise: a word came after');
      expect(
        identical(session.repository.requireProject(), project),
        isFalse,
        reason: '⛔premise: $what was written',
      );
      expect(
        identical(tester.widget(host), before),
        isTrue,
        reason: '$what: nothing the conte prints',
      );
      await tester.pumpAndSettle();
    }

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('the conte prints the active cut\'s canvas as well — the next '
      'cut a stroke makes is planned from it', (tester) async {
    Cut cut(String id, CanvasSize canvas) => Cut(
      id: CutId(id),
      name: id,
      duration: 6,
      canvasSize: canvas,
      layers: const [],
    );
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('two-canvases'),
        name: 'Two canvases',
        createdAt: DateTime.utc(2026, 10, 20),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'Video',
            cuts: [
              cut('wide', const CanvasSize(width: 640, height: 360)),
              cut('tall', const CanvasSize(width: 360, height: 640)),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);

    session.selectCut(const CutId('wide'));
    final wide = ConteTabHost.printedBy(session);
    session.selectCut(const CutId('tall'));

    expect(
      ConteTabHost.printedBy(session),
      isNot(wide),
      reason: 'the work is the same, the canvas a new cut takes is not',
    );
  });
}
