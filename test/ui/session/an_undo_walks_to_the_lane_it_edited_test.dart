import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_camera_row.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId, effectLaneId;
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show laneGroupKey;
import 'package:anicel/src/ui/timeline/reference_lane_policy.dart'
    show referenceGroupLaneId, referencePositionLaneId;
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId, seNameTagSizeLaneId;
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart'
    show seSoundGroupLaneId, seSoundVolumeLaneId;
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/conte_track_fixture.dart';
import '../../helpers/reference_to.dart';

/// 🗣️F-727 (유저 2026-12-20): 「fx의 변형헤더에 서서 fx 값 조절하고, 선 행
/// 그대로 다른곳으로 재생헤드 이동해서 언두 누르면 변형헤더에 서있는게
/// 아니라 해당 레이어에 서있음」.
///
/// An undo's walk (I-41) goes back to the ROW the edit was made on, and a
/// lane is a row — its own layer's is another. On both panels, over every
/// family of lane a row has.
void main() {
  const cel = LayerId('cut-1-cel');
  const camera = LayerId('cut-1-camera');
  const picture = LayerId('cut-1-picture');
  const conte = LayerId('cut-1-conte');
  const blur = EffectId('cel-blur');
  const trackBlur = EffectId('track-blur');
  final transform = transformGroupHeaderLane.laneId;
  final onTheRail = trackConteRowId(conteTrackId);
  final cameraOnTheRail = trackCameraRowId(conteTrackId);
  final carrier = trackTransformLaneCarrierId(conteTrackId);

  /// [conteTrackProject] with an effect on cut-1's cel and on its track, a
  /// camera, and a row that shows a file.
  Project film() {
    final project = conteTrackProject();
    return project.copyWith(
      tracks: [
        for (final track in project.tracks)
          track.copyWith(
            effects: [
              LayerEffect.defaults(id: trackBlur, kind: EffectKind.blur),
            ],
            cuts: [
              for (final cut in track.cuts)
                if (cut.id == const CutId('cut-1'))
                  cut.copyWith(
                    layers: [
                      for (final layer in cut.layers)
                        if (layer.id == cel)
                          layer.copyWith(
                            effects: [
                              LayerEffect.defaults(
                                id: blur,
                                kind: EffectKind.blur,
                              ),
                            ],
                          )
                        else
                          layer,
                      Layer(
                        id: picture,
                        name: 'BG',
                        kind: LayerKind.image,
                        mediaReference: referenceTo('bg.png'),
                        frames: [
                          Frame(
                            id: const FrameId('bg'),
                            duration: 1,
                            filePicture: 0,
                          ),
                        ],
                        timeline: {
                          0: const TimelineExposure.drawing(
                            FrameId('bg'),
                            length: 12,
                          ),
                        },
                      ),
                      Layer(
                        id: camera,
                        name: 'CAM',
                        kind: LayerKind.camera,
                        frames: const [],
                      ),
                    ],
                  )
                else
                  cut,
            ],
          ),
      ],
    );
  }

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: film());
    addTearDown(s.dispose);
    return s
      ..selectCut(const CutId('cut-1'))
      ..selectLayer(cel);
  }

  /// Any edit at all — the walk asks where it was made, not what it was.
  void edit(EditorSessionManager s) => s.laneVerbs.toggleLaneKeyAt(
    cel,
    'position',
    2,
    frameIsGlobal: false,
    description: 'Key',
  );

  bool edited(EditorSessionManager s) =>
      s.layers.byId(cel)!.transformTrack.position.keys.isNotEmpty;

  for (final (called, row) in [
    ('the Transform\'s header', LaneRowAddress(cel, transform)),
    ('a lane of it', const LaneRowAddress(cel, 'position')),
    ('an effect\'s header', LaneRowAddress(cel, effectGroupLaneId(blur))),
    (
      'a lane of it',
      LaneRowAddress(
        cel,
        effectLaneId(blur, EffectKind.blur.specs.first.id),
      ),
    ),
    (
      'a reference\'s header',
      const LaneRowAddress(picture, referenceGroupLaneId),
    ),
    (
      'a lane of it',
      const LaneRowAddress(picture, referencePositionLaneId),
    ),
    ('a camera\'s lane', const LaneRowAddress(camera, 'position')),
    ('a conte row\'s', LaneRowAddress(conte, transform)),
    (
      'a name tag\'s header',
      const LaneRowAddress(conteSeId, seNameTagGroupLaneId),
    ),
    ('a lane of it', const LaneRowAddress(conteSeId, seNameTagSizeLaneId)),
    (
      'a sound\'s header',
      const LaneRowAddress(conteSeId, seSoundGroupLaneId),
    ),
    ('a lane of it', const LaneRowAddress(conteSeId, seSoundVolumeLaneId)),
  ]) {
    test('🚨$called (${row.laneId}): the undo walks to it at its frame and '
        'takes the edit back there; the redo mirrors it', () {
      final s = session()
        ..standOnRow(row)
        ..selectFrameIndex(2);
      edit(s);
      s.selectFrameIndex(7);
      expect(s.standing.timelineStandingRow, row, reason: '⛔premise');

      s.undo();
      expect(s.currentFrameIndex, 2);
      expect(s.standing.timelineStandingRow, row);
      expect(edited(s), isTrue, reason: 'it only walked');

      s.undo();
      expect(edited(s), isFalse);
      expect(s.standing.timelineStandingRow, row, reason: 'still on it');

      s.redo();
      expect(edited(s), isTrue);
      expect(s.standing.timelineStandingRow, row);
      s.redo();
      expect(s.currentFrameIndex, 7, reason: 'and back');
      expect(s.standing.timelineStandingRow, row);
    });
  }

  group('from wherever the user went', () {
    final header = LaneRowAddress(cel, transform);

    for (final (called, go) in <(String, void Function(EditorSessionManager))>[
      ('the layer\'s own row', (s) => s.selectLayer(cel)),
      (
        'another lane of the layer',
        (s) => s.standOnRow(LaneRowAddress(cel, effectGroupLaneId(blur))),
      ),
      ('another layer', (s) => s.selectLayer(picture)),
      (
        'another layer\'s lane',
        (s) => s.standOnRow(const LaneRowAddress(camera, 'position')),
      ),
      ('another cut', (s) => s.selectCut(const CutId('cut-2'))),
      ('a gap', (s) => s.selectGlobalFrame(13)),
    ]) {
      test('$called — the header is walked back to, and the redo goes '
          'where the undo began', () {
        final s = session()
          ..standOnRow(header)
          ..selectFrameIndex(2);
        edit(s);
        go(s);
        final left = (s.standingPlace, s.editingSession.gapGlobalFrame);

        s.undo();
        expect(s.activeCutId, const CutId('cut-1'));
        expect(s.currentFrameIndex, 2);
        expect(s.standing.timelineStandingRow, header);
        expect(edited(s), isTrue, reason: 'it only walked');

        s.redo();
        expect((s.standingPlace, s.editingSession.gapGlobalFrame), left);
      });
    }

    test('lanes shut since stand open again by the time the edit is '
        'walked to', () async {
      final s = session();
      final presses = SessionRowButtonPresses(s)
        ..toggleLanes(cel)
        ..toggleLaneGroup(laneGroupKey(cel, transform));
      const lane = LaneRowAddress(cel, 'position');
      s
        ..standOnRow(lane)
        ..selectFrameIndex(2);
      edit(s);
      // The edit settles where it left the user before the next press.
      await pumpEventQueue();
      presses
        ..toggleLaneGroup(laneGroupKey(cel, transform))
        ..toggleLanes(cel);
      expect(
        s.standing.timelineStandingRow,
        const LayerRowAddress(cel),
        reason: '⛔premise: the folds took the stand',
      );
      s.selectFrameIndex(7);

      for (var press = 0; s.currentFrameIndex != 2 || press < 1; press += 1) {
        s.undo();
      }
      while (s.standing.timelineStandingRow != lane) {
        expect(s.historyManager.canUndo, isTrue, reason: 'never stood on it');
        expect(edited(s), isTrue, reason: 'taken back before it was stood on');
        s.undo();
      }
      expect(edited(s), isTrue);
      expect(s.layerSwitches.isLayerLanesOpen(cel), isTrue);
      expect(s.layerSwitches.isLaneGroupOpen(cel, transform), isTrue);
    });

    test('a lane that is gone is its layer\'s row: the walk lands there', () {
      final gone = LaneRowAddress(cel, effectGroupLaneId(blur));
      final s = session()
        ..standOnRow(gone)
        ..selectFrameIndex(2);
      edit(s);
      final there = s.standingPlace!;
      expect(there.lane, gone.laneId, reason: '⛔premise');
      s
        ..selectLayer(picture)
        ..laneVerbs.removeEffectsNamedByRows([
          (row: s.layers.byId(cel)!, effects: const [blur]),
        ]);

      s.standing.standOn(there);
      expect(s.standing.timelineStandingRow, const LayerRowAddress(cel));
      expect(
        s.standing.isElsewhere(there, from: s.standingPlace),
        isFalse,
        reason: 'nowhere further to walk',
      );
    });
  });

  test('a layer that is gone is nowhere to walk to, whatever lane is stood '
      'on', () {
    final s = session()..standOnRow(const LaneRowAddress(camera, 'position'));
    final here = s.standingPlace!;

    expect(
      s.standing.isElsewhere(
        (
          cut: here.cut,
          layer: const LayerId('gone'),
          lane: transform,
          rail: null,
          frame: here.frame,
        ),
        from: here,
      ),
      isFalse,
    );
  });

  group('on the storyboard', () {
    for (final (called, row) in <(String, TimelineRowAddress)>[
      ('the S row', const LayerRowAddress(conteSeId)),
      (
        'its name tag\'s header',
        const LaneRowAddress(conteSeId, seNameTagGroupLaneId),
      ),
      ('the conte row', LayerRowAddress(onTheRail)),
      ('the conte row\'s Transform', LaneRowAddress(onTheRail, transform)),
      ('the camera row\'s lane', LaneRowAddress(cameraOnTheRail, 'position')),
      (
        'the track\'s effect',
        LaneRowAddress(carrier, effectGroupLaneId(trackBlur)),
      ),
    ]) {
      test('🚨$called is walked back to from the V row and from another '
          'frame', () {
        final s = session()
          ..standOnRow(row, panel: WorkingPanel.storyboard)
          ..selectGlobalFrame(2);
        expect(s.storyboardStandingRow, row, reason: '⛔premise');
        edit(s);
        s.selectGlobalFrame(7);

        s.undo();
        expect(s.currentFrameIndex, 2);
        expect(s.storyboardStandingRow, row);
        expect(edited(s), isTrue, reason: 'it only walked');

        s.standOnRow(
          const TrackRowAddress(conteTrackId),
          panel: WorkingPanel.storyboard,
        );
        s.undo();
        expect(s.storyboardStandingRow, row);
        expect(s.workingPanel, WorkingPanel.storyboard);
        expect(edited(s), isTrue, reason: 'it only walked');

        s.undo();
        expect(edited(s), isFalse);
        expect(s.storyboardStandingRow, row, reason: 'still on it');
      });
    }

    test('a lane that is gone is nowhere to walk to: the rail keeps the '
        'row it stands on', () {
      final gone = LaneRowAddress(carrier, effectGroupLaneId(trackBlur));
      final s = session()
        ..standOnRow(gone, panel: WorkingPanel.storyboard)
        ..selectGlobalFrame(2);
      final there = s.standingPlace!;
      expect(there.rail, gone, reason: '⛔premise');
      s
        ..standOnRow(
          const TrackRowAddress(conteTrackId),
          panel: WorkingPanel.storyboard,
        )
        ..laneVerbs.removeEffectsNamedByRows([
          (
            row: s.laneVerbs.laneVerbLayerFor(carrier)!,
            effects: const [trackBlur],
          ),
        ]);

      expect(s.standing.isElsewhere(there, from: s.standingPlace), isFalse);
      s.standing.standOn(there);
      expect(s.storyboardStandingRow, const TrackRowAddress(conteTrackId));
    });
  });

  test('⛔a row the OTHER panel stood on presses for nothing: an edit made '
      'in the timeline is taken back at once, whatever row the storyboard '
      'stood on', () {
    final s = session()..selectFrameIndex(2);
    edit(s);
    final there = s.standingPlace!;

    expect(
      s.standing.isElsewhere(
        (
          cut: there.cut,
          layer: there.layer,
          lane: there.lane,
          rail: const LayerRowAddress(conteSeId),
          frame: there.frame,
        ),
        from: there,
      ),
      isFalse,
    );
    s.undo();
    expect(edited(s), isFalse);
  });

  // 🗣️I-126: the rail stands where the timeline stands, while the timeline
  // is worked in — a walk made there too.
  test('⛔a walk made in the timeline stands the storyboard where the '
      'timeline stands, not on the row the edit was made on there', () {
    const track = TrackRowAddress(conteTrackId);
    final onTheTrack = LaneRowAddress(carrier, effectGroupLaneId(trackBlur));
    final s = session()
      ..standOnRow(onTheTrack, panel: WorkingPanel.storyboard)
      ..selectGlobalFrame(2);
    expect(s.standingPlace!.rail, onTheTrack, reason: '⛔premise');
    edit(s);
    s
      ..standOnRow(const LayerRowAddress(cel))
      ..selectFrameIndex(7);
    expect(
      (s.workingPanel, s.storyboardStandingRow),
      (WorkingPanel.timeline, track),
      reason: '⛔premise: the rail followed the timeline off the effect',
    );

    s.undo();
    expect(s.currentFrameIndex, 2, reason: 'the walk was made');
    expect(edited(s), isTrue, reason: 'and only the walk');
    expect(s.storyboardStandingRow, track);
  });
}
