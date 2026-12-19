import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/berth_row.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show SectionBandZone;
import 'package:anicel/src/ui/timeline/timeline_row_filter.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/until_the_words_land.dart';

/// 🗣️F-657 (유저 12-10: 「컷 경계 넘어가는건 여전히 조금 무겁긴」): A CUT A
/// SCRUB CROSSES BUILDS NO CONTE HOST, and the panel shows what a build of
/// it would.
///
/// 🔬검증/메인PC (12-11, a847a132e, the user's OP, 42 cut steps of a conte
/// ruler drag): a crossing still built the whole host — 367 elements to a
/// step inside a cut's 11 on a 30-cut test film — for the few pieces that
/// show the cut stood in: a conte seat's and the camera row's head, which
/// stand for the layer of the cut stood in, its lanes valued there alone,
/// and the cut's name.
const _track = TrackId('t');

Layer _row(
  String cut,
  String id,
  String name, {
  AttachedPlacement? placement,
  bool visible = true,
}) => Layer(
  id: LayerId('$cut-$id'),
  name: name,
  kind: LayerKind.storyboard,
  attachedToLayerId: placement == null ? null : LayerId('$cut-conte'),
  attachedPlacement: placement ?? AttachedPlacement.below,
  attachedMode: AttachedMode.free,
  isVisible: visible,
  frames: [Frame(id: FrameId('$cut-$id-0'), duration: 1)],
  timeline: {0: TimelineExposure.drawing(FrameId('$cut-$id-0'), length: 12)},
);

/// Four cuts of twelve frames whose rows each show the cut they are in: a
/// camera named for it, framing elsewhere; a conte row named for it — the
/// second's eye shut, the third holding none (its rows stand for the first
/// cut's), the fourth's on a canvas twice the size with a row riding below
/// it there alone. (No cut's lanes open alone: the conte row's twirl is the
/// track's, every cut's at once.)
Project _film() => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 12, 11),
  tracks: [
    Track(
      id: _track,
      name: 'V',
      cuts: [
        for (var i = 0; i < 4; i += 1)
          Cut(
            id: CutId('c$i'),
            name: '$i',
            duration: 12,
            canvasSize: i == 3
                ? const CanvasSize(width: 128, height: 72)
                : const CanvasSize(width: 64, height: 36),
            camera: CutCamera(
              keyframes: {
                0: CameraPose(center: CanvasPoint(x: 32, y: 18)),
                4 + i: CameraPose(center: CanvasPoint(x: 20.0 + 6 * i, y: 18)),
              },
            ),
            layers: [
              Layer(
                id: LayerId('c$i-camera'),
                name: 'Cam ${'ABCD'[i]}',
                kind: LayerKind.camera,
                frames: const [],
              ),
              Layer(
                id: LayerId('c$i-cel'),
                name: 'A',
                frames: const [],
                timeline: const {},
              ),
              if (i == 3)
                _row(
                  'c$i',
                  'under',
                  'Under D',
                  placement: AttachedPlacement.below,
                ),
              if (i != 2) ...[
                _row(
                  'c$i',
                  'conte',
                  'Conte ${'ABCD'[i]}',
                  visible: i != 1,
                ),
                _row(
                  'c$i',
                  'over',
                  'Over ${'ABCD'[i]}',
                  placement: AttachedPlacement.above,
                ),
              ],
            ],
          ),
      ],
    ),
  ],
);

/// The screen as it is now — its words landed, so a name baked on one side
/// of a comparison is not a stand-in on the other.
Future<Uint8List> _shot(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await untilTheWordsLand(tester);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find
        .ancestor(
          of: find.byType(StoryboardTabHost),
          matching: find.byType(RepaintBoundary),
        )
        .first,
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

/// How many pixels [a] and [b] differ in.
int _unlike(Uint8List a, Uint8List b) {
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] ||
        a[i + 1] != b[i + 1] ||
        a[i + 2] != b[i + 2] ||
        a[i + 3] != b[i + 3]) {
      count += 1;
    }
  }
  return count;
}

void main() {
  testWidgets('a cut a scrub crosses builds no conte host, nor its panel — '
      'only what shows the cut stood in hears it', (tester) async {
    final session = await pumpStoryboardHost(tester, _film());
    session.frameScrub.scrubGlobalFrame(2);
    await tester.pumpAndSettle();
    final host = tester.widget(find.byType(StoryboardTabHost));
    final panel = tester.widget(find.byType(StoryboardPanel));
    final head = find.byKey(const ValueKey('storyboard-conte-label-t'));
    expect(
      BerthRow.at(tester.element(head))?.id,
      const LayerId('c0-conte'),
      reason: '⛔premise: the conte head stands for the cut stood in',
    );

    session.frameScrub.scrubGlobalFrame(14);
    await tester.pumpAndSettle();

    expect(session.activeCutId, const CutId('c1'), reason: '⛔premise');
    expect(
      BerthRow.at(tester.element(head))?.id,
      const LayerId('c1-conte'),
      reason: 'not vacuous: the head stands for the cut crossed into',
    );
    expect(
      identical(tester.widget(find.byType(StoryboardTabHost)), host),
      isTrue,
    );
    expect(
      identical(tester.widget(find.byType(StoryboardPanel)), panel),
      isTrue,
    );
  });

  testWidgets('a crossing is no pass of its own: what the rows lay off the '
      'pass — the section zones — is handed back as it stood, and the rows '
      'that stand for the cut stood in are laid again', (tester) async {
    final session = await pumpStoryboardHost(tester, _film());
    session.frameScrub.scrubGlobalFrame(2);
    await tester.pumpAndSettle();
    final camera = find.byKey(const ValueKey('storyboard-camera-label-t'));
    final head = tester.widget(camera);
    final zones = tester.widgetList(find.byType(SectionBandZone)).toList();
    expect(zones, isNotEmpty, reason: '⛔premise');

    session.frameScrub.scrubGlobalFrame(14);
    await tester.pumpAndSettle();

    expect(session.activeCutId, const CutId('c1'), reason: '⛔premise');
    expect(
      identical(tester.widget(camera), head),
      isFalse,
      reason: 'not vacuous: the camera row stands for the cut crossed into',
    );
    final crossed = tester.widgetList(find.byType(SectionBandZone)).toList();
    expect(crossed, hasLength(zones.length));
    for (var index = 0; index < zones.length; index += 1) {
      expect(identical(crossed[index], zones[index]), isTrue, reason: '$index');
    }
  });

  /// [session]'s conte as a build of it shows it: the tab put up anew.
  Future<Uint8List> builtAnew(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await tester.pumpWidget(const SizedBox());
    await pumpStoryboardHostOn(tester, session);
    return _shot(tester);
  }

  testWidgets('a crossing shows what a build would — whether the rows stand '
      'where they stood, or another row stands big in the cut come to', (
    tester,
  ) async {
    final session = EditorSessionManager(initialProject: _film());
    addTearDown(session.dispose);
    // The fourth cut's conte row stands big, and no other's.
    session.railView.bigRowIds.value = {const LayerId('c3-conte')};
    await pumpStoryboardHostOn(tester, session);
    session.frameScrub.scrubGlobalFrame(2);
    await tester.pumpAndSettle();
    // What the rows show of the cut stood in, read where it shows — on a
    // crossing and on a build alike: the camera row's name, and the conte
    // row's head standing big where the cut stood in holds the big row.
    final camera = find.byKey(const ValueKey('storyboard-camera-label-t'));
    final conteHead = find.byKey(const ValueKey('storyboard-conte-label-t'));
    final small = tester.getSize(conteHead).height;
    for (final frame in [14, 26, 38, 2, 38, 14]) {
      session.frameScrub.scrubGlobalFrame(frame);
      await tester.pumpAndSettle();
      final cut = session.activeCutId!.value;
      expect(
        find.descendant(
          of: camera,
          matching: find.text('Cam ${'ABCD'[int.parse(cut[1])]}'),
        ),
        findsOneWidget,
        reason: 'the camera row is named for $cut',
      );
      expect(
        tester.getSize(conteHead).height > small,
        cut == 'c3',
        reason: 'the conte row stands big in $cut alone',
      );
      final crossed = await _shot(tester);
      final built = await builtAnew(tester, session);
      expect(
        _unlike(crossed, built),
        0,
        reason: 'crossed into ${session.activeCutId}',
      );
    }
  });

  testWidgets('a crossing with the solo on shows what a build would — the '
      'solo stays up (F-635)', (
    tester,
  ) async {
    final session = EditorSessionManager(initialProject: _film());
    addTearDown(session.dispose);
    await pumpStoryboardHostOn(tester, session);
    session.frameScrub.scrubGlobalFrame(2);
    session.standOnRow(
      LayerRowAddress(trackConteRowId(_track)),
      panel: WorkingPanel.storyboard,
    );
    session.visibilitySolo.toggleLayerVisibilitySolo();
    await tester.pumpAndSettle();
    expect(
      session.visibilitySolo.layerVisibilitySoloEnabled,
      isTrue,
      reason: '⛔premise',
    );
    for (final cut in ['c1', 'c3', 'c0']) {
      session.standing.selectCut(CutId(cut));
      await tester.pumpAndSettle();
      expect(
        session.visibilitySolo.layerVisibilitySoloEnabled,
        isTrue,
        reason: '⛔premise: the solo stays up (F-635)',
      );
      // The crossing wrote the eyes — the cut left's back, the one come to
      // soloed — and no other news came of it: the panel holds the project
      // as they stand.
      expect(
        identical(
          tester.widget<StoryboardPanel>(find.byType(StoryboardPanel)).project,
          session.repository.requireProject(),
        ),
        isTrue,
        reason: 'the panel holds the eyes written in $cut',
      );
      final crossed = await _shot(tester);
      final built = await builtAnew(tester, session);
      expect(
        _unlike(crossed, built),
        0,
        reason: 'crossed into ${session.activeCutId}',
      );
    }
  });

  testWidgets('a crossing with the filter on shows what a build would — the '
      'row it spares goes with the stand', (tester) async {
    final film = _film();
    final track = film.tracks.single;
    final session = EditorSessionManager(
      initialProject: film.copyWith(
        tracks: [
          track.copyWith(
            seLayers: [
              for (final name in ['S1', 'S2'])
                Layer(
                  id: LayerId(name),
                  name: name,
                  kind: LayerKind.se,
                  frames: const [],
                ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    await pumpStoryboardHostOn(tester, session);
    // The second cut left on its cel, the first stood in on an S row — in
    // the timeline, and the rail with it (I-126).
    session.standing.selectCut(const CutId('c1'));
    session.standOnRow(const LayerRowAddress(LayerId('c1-cel')));
    session.standing.selectCut(const CutId('c0'));
    session.standOnRow(const LayerRowAddress(LayerId('S1')));
    session.railView.rowFilter.value = const TimelineRowFilter(
      kinds: {LayerKind.animation},
    );
    await tester.pumpAndSettle();
    Finder label(int slot) =>
        find.byKey(ValueKey<String>('storyboard-se-label-t-$slot'));
    expect(label(1), findsOneWidget, reason: '⛔premise: the filter spares it');
    expect(label(2), findsNothing, reason: '⛔premise: and hides the others');
    final news = session.newsBesideTheCutRevision;

    session.standing.selectCut(const CutId('c1'));

    expect(
      session.newsBesideTheCutRevision,
      news,
      reason: '⛔premise: the crossing says no more than one',
    );
    expect(session.selectedRow, const TrackRowAddress(_track));
    final crossed = await _shot(tester);
    expect(label(1), findsNothing, reason: 'nobody stands on it now');
    final built = await builtAnew(tester, session);
    expect(_unlike(crossed, built), 0);
  });

  testWidgets('a crossing onto another track shows what a build would — '
      'the rail\'s row goes with the track', (tester) async {
    Track track(String id) => Track(
      id: TrackId(id),
      name: id.toUpperCase(),
      cuts: [
        for (var i = 0; i < 2; i += 1)
          Cut(
            id: CutId('$id$i'),
            name: '$id$i',
            duration: 12,
            canvasSize: const CanvasSize(width: 64, height: 36),
            layers: [_row('$id$i', 'conte', 'Conte $id$i')],
          ),
      ],
    );
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026, 12, 11),
        tracks: [track('t'), track('u')],
      ),
    );
    addTearDown(session.dispose);
    await pumpStoryboardHostOn(tester, session);
    for (final cut in [const CutId('u1'), const CutId('t0')]) {
      final row = session.selectedRow;
      session.standing.selectCut(cut);
      expect(session.selectedRow, isNot(row), reason: '⛔premise');
      final crossed = await _shot(tester);
      final built = await builtAnew(tester, session);
      expect(_unlike(crossed, built), 0, reason: 'crossed into $cut');
    }
  });

  testWidgets('a stand shows what a build would', (tester) async {
    final session = EditorSessionManager(initialProject: _film());
    addTearDown(session.dispose);
    await pumpStoryboardHostOn(tester, session);
    session.frameScrub.scrubGlobalFrame(40);
    await tester.pumpAndSettle();
    for (final row in [
      LayerRowAddress(trackConteRowId(_track)),
      const TrackRowAddress(_track),
    ]) {
      session.standOnRow(row, panel: WorkingPanel.storyboard);
      final stood = await _shot(tester);
      final built = await builtAnew(tester, session);
      expect(_unlike(stood, built), 0, reason: 'stood on $row');
    }
  });
}
