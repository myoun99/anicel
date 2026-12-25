import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/services/se_name_tag_plan.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard/storyboard_lane_lists.dart'
    show trackLanes;
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/text/se_name_tag_paint.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart';
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart'
    show seSoundGroupLaneId;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformLaneDisplayOrder;

/// 🗣️I-234 (유저 2026-12-21): 「콘티패널의 컷 행 고정fx로서 … 화면에
/// Cut 0101 - p1 00:00:00:01처럼 캔버스에 뭔가 글자 표시하는용 … 컷의 현재
/// 초수표시임. 그리고 추가로 영상 전체 초수도 표시」, in one block at the top
/// right (I-234-Q1). A tag of the V row's, through the one road an S row's
/// name tag takes to every surface.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const trackId = TrackId('t1');
  const a = CutId('a');
  const b = CutId('b');
  const speaker = LayerId('s1');
  const ol = InstructionEvent(instructionId: 'ol', length: 12);

  /// A cut of 24 frames, its conte two panels of 12.
  Cut cut(CutId id, String name) => Cut(
    id: id,
    name: name,
    duration: 24,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      Layer(id: LayerId('cel-$name'), name: 'A', frames: const []),
      Layer(
        id: LayerId('sb-$name'),
        name: 'Conte',
        kind: LayerKind.storyboard,
        frames: [
          for (final panel in ['p1', 'p2'])
            Frame(id: FrameId('$panel-$name'), duration: 1),
        ],
        timeline: {
          0: TimelineExposure.drawing(FrameId('p1-$name'), length: 12),
          12: TimelineExposure.drawing(FrameId('p2-$name'), length: 12),
        },
      ),
    ],
  );

  /// Cuts 0101 [0, 24) and 0102 [24, 48), and one S row speaking over
  /// [0, 4).
  EditorSessionManager open({
    List<LayerEffect> effects = const [],
    bool speaks = true,
  }) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('burn-in'),
        name: 'Burn-in',
        createdAt: DateTime.utc(2026, 12, 22),
        tracks: [
          Track(
            id: trackId,
            name: 'V1',
            effects: effects,
            seLayers: [
              if (speaks)
                Layer(
                  id: speaker,
                  name: 'S1',
                  kind: LayerKind.se,
                  frames: [
                    Frame(
                      id: const FrameId('line'),
                      duration: 1,
                      seName: 'A子',
                    ),
                  ],
                  timeline: const {
                    0: TimelineExposure.drawing(FrameId('line'), length: 4),
                  },
                ),
            ],
            cuts: [cut(a, '0101'), cut(b, '0102')],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  final row = trackTransformLaneCarrierId(trackId);

  Track trackOf(EditorSessionManager s) =>
      s.repository.requireProject().tracks.single;

  void press(EditorSessionManager s) => s.laneVerbs.toggleLaneGroupEnabled(
    row,
    seNameTagGroupLaneId,
    description: 'Toggle effect',
  );

  EditorSessionManager burning() {
    final s = open();
    press(s);
    return s;
  }

  List<ResolvedSeNameTag> tagsAt(
    EditorSessionManager s,
    CutId id,
    int own, {
    TimelineDragPreview? preview,
  }) => s.seEntries.seNameTagsForCutFrame(
    trackOf(s).cuts.firstWhere((cut) => cut.id == id),
    own,
    preview: preview,
  );

  List<String> saidAt(EditorSessionManager s, CutId id, int own) =>
      tagsAt(s, id, own).last.content.text.split('\n');

  test('🚨off until its switch is pressed, one step — and then it says the '
      'cut, its panel, and the time in the cut and in the film', () {
    final s = open();
    expect(tagsAt(s, a, 6), isEmpty);

    press(s);
    expect(saidAt(s, a, 0), ['Cut 0101 - p1', '00:00:00:01', '00:00:00:01']);
    expect(saidAt(s, a, 11).first, 'Cut 0101 - p1');
    expect(saidAt(s, a, 12), ['Cut 0101 - p2', '00:00:00:13', '00:00:00:13']);
    expect(saidAt(s, b, 6), ['Cut 0102 - p1', '00:00:00:07', '00:00:01:07']);

    s.undo();
    expect(tagsAt(s, a, 6), isEmpty);
  });

  test('a cut with no conte is one panel', () {
    final s = burning();
    s.repository.replaceLayer(
      layer: trackOf(s).cuts.first.layers
          .firstWhere((layer) => layer.kind == LayerKind.storyboard)
          .copyWith(frames: const [], timeline: const {}),
    );
    expect(saidAt(s, a, 20).first, 'Cut 0101 - p1');
  });

  test('it is over the speakers\' tags, and goes with the row\'s fx, which '
      'leaves theirs', () {
    final s = burning();
    expect([for (final tag in tagsAt(s, a, 2)) tag.layerId], ['s1', row.value]);

    s.effectsAndFx.toggleTrackFx(trackId);
    expect([for (final tag in tagsAt(s, a, 2)) tag.layerId], ['s1']);
    expect(tagsAt(s, a, 6), isEmpty);
  });

  test('a film nobody speaks in burns in too', () {
    final s = open(speaks: false);
    expect(tagsAt(s, a, 6), isEmpty);
    press(s);
    expect(tagsAt(s, a, 6).single.layerId, row.value);
  });

  test('🚨in an O.L both pictures say one place: the cut whose place the '
      'frame is', () {
    // The O.L plays over [18, 30): b's own frame 0 is the track's 18.
    final s = burning()..transitions.updateTransitionInstructions({18: ol});
    const inA = ['Cut 0101 - p2', '00:00:00:21', '00:00:00:21'];
    expect(saidAt(s, a, 20), inA);
    expect(saidAt(s, b, 2), inA);
    const inB = ['Cut 0102 - p1', '00:00:00:02', '00:00:01:02'];
    expect(saidAt(s, b, 7), inB);
    expect(saidAt(s, a, 25), inB);
    // Past what plays, a cut's own frame is held to its last.
    expect(saidAt(s, a, 400).last, '00:00:00:24');
  });

  group('where it stands', () {
    Rect boxOf(EditorSessionManager s, int own) => seNameTagBoxBounds(
      tagsAt(s, a, own).last,
      canvasSize: const CanvasSize(width: 640, height: 360),
    );

    test('🚨held by its top right corner, off the shot\'s — a longer name '
        'grows into the picture', () {
      final s = burning();
      final shot = s.camera.cameraFrameSize;
      final short = boxOf(s, 6);
      expect(shot.width - short.right, closeTo(short.top, 1e-6));
      expect(short.top, inExclusiveRange(0, shot.height / 10));

      s.repository.renameCut(cutId: a, name: '0101 a much longer name');
      final long = boxOf(s, 6);
      expect(long.right, closeTo(short.right, 1e-6));
      expect(long.top, closeTo(short.top, 1e-6));
      expect(long.left, lessThan(short.left - 50));
    });
  });

  group('its lanes', () {
    List<PropertyLaneRow> lanesOf(
      EditorSessionManager s, {
      bool open = true,
    }) => trackLanes(
      trackOf(s).copyWith(
        expandedLaneGroups: {if (open) seNameTagGroupLaneId},
      ),
      (
        expandedGroupKeys: const {},
        poseCentre: s.camera.cameraFrameSize,
        hasPlugin: (_) => false,
        outcomes: s.fxPlugins.outcomes,
      ),
    );

    test('are the row\'s chain, then the burn-in — a name tag\'s but for the '
        'line it does not say, and no sound', () {
      const blur = EffectId('blur');
      final s = open(
        effects: [LayerEffect.defaults(id: blur, kind: EffectKind.blur)],
      );
      final closed = lanesOf(s, open: false);
      expect([for (final lane in closed) lane.laneId], [
        effectGroupLaneId(blur),
        seNameTagGroupLaneId,
      ]);
      expect(closed.last.label, AppText.strings.tlBurnInGroup);
      expect(closed.last.groupEnabled, isFalse);
      expect(closed.last.previewText!.name, 'Cut 1');
      expect(
        [for (final lane in closed) lane.groupBasis],
        everyElement(isNull),
        reason: 'the row has no blocks for an fx to step on',
      );

      press(s);
      expect(lanesOf(s, open: false).last.groupEnabled, isTrue);
      final ids = [for (final lane in lanesOf(s)) lane.laneId];
      expect(ids, isNot(contains(seSoundGroupLaneId)));
      expect(ids.sublist(ids.indexOf(seNameTagGroupLaneId) + 1), [
        for (final laneId in seNameTagLaneDisplayOrder)
          if (laneId != seNameTagLineInkLaneId &&
              laneId != seNameTagShowLineLaneId)
            laneId,
        ...transformLaneDisplayOrder,
      ]);
    });

    test('its header stands for the lanes it shows — a key put on it keys no '
        'line\'s ink', () {
      final s = burning();
      final layer = s.laneVerbs.laneVerbLayerFor(row)!;
      final targets = s.laneVerbs.laneVerbTargets([
        seNameTagGroupLaneId,
      ], on: s.laneVerbs.laneEditSubjectOf(layer));
      expect(targets, contains(seNameTagNameInkLaneId));
      expect(targets, contains('position'));
      expect(targets, isNot(contains(seNameTagLineInkLaneId)));
      expect(targets, isNot(contains(seNameTagShowLineLaneId)));
    });

    test('🚨a value typed in the second cut is keyed on the track\'s frame, '
        'and the tag follows it before it lands', () {
      final s = burning()..selectCut(b);
      s.selectFrameIndex(6);
      expect(
        s.laneVerbs
            .laneValueSourceAt(s.laneVerbs.laneVerbLayerFor(row)!, 6)
            .frame,
        30,
        reason: 'what the lane says there is read off the track\'s frame',
      );
      final before = tagsAt(s, b, 6).last;
      void type(
        void Function(
          LayerId,
          String,
          int,
          String, {
          required bool frameIsGlobal,
          required bool scaleLinked,
        })
        write,
      ) => write(
        row,
        'position',
        6,
        '40, 30',
        frameIsGlobal: false,
        scaleLinked: false,
      );

      type(s.laneVerbs.previewLaneValueAt);
      final shown = tagsAt(s, b, 6, preview: s.dragPreview.value).last;
      expect(shown.inShot, isNot(before.inShot));
      expect(tagsAt(s, b, 6).last.inShot, before.inShot);
      expect(trackOf(s).burnIn.pose.position.isEmpty, isTrue);

      s.laneVerbs.setLaneValueAt(
        row,
        'position',
        6,
        '40, 30',
        frameIsGlobal: false,
        scaleLinked: false,
        description: 'Set Position',
      );
      expect(
        trackOf(s).burnIn.pose.position.keyAt(30)!.value,
        CanvasPoint(x: 40, y: 30),
      );
      expect(tagsAt(s, b, 6).last.inShot, shown.inShot);
    });

    test('its letters are its own: a size set there is the burn-in\'s, and a '
        'reset puts the burn-in\'s look back', () {
      final s = burning();
      s.laneVerbs.setLaneValueAt(
        row,
        seNameTagSizeLaneId,
        0,
        '50',
        frameIsGlobal: true,
        scaleLinked: false,
        description: 'Set Size',
      );
      expect(tagsAt(s, a, 6).last.content.style.fontSize, 50);
      expect(trackOf(s).seLayers.single.seNameTag, isNull);

      expect(s.laneVerbs.resetLaneGroup(row, seNameTagGroupLaneId), isTrue);
      expect(
        tagsAt(s, a, 6).last.content.style,
        SeNameTag.burnIn.style,
      );
      expect(s.laneVerbs.resetsLaneGroup(row, seNameTagGroupLaneId), isFalse);
    });

    test('a key of it slid along its lane shows on the way and lands on the '
        'track', () {
      final s = burning();
      s.laneVerbs.toggleLaneKeyAt(
        row,
        'position',
        4,
        frameIsGlobal: true,
        description: 'Key Position',
      );
      expect(trackOf(s).burnIn.pose.position.keyAt(4), isNotNull);
      s.updateLaneRangeSelectionDrag(
        layerId: row,
        laneId: 'position',
        anchorIndex: 4,
        headIndex: 4,
        spanLaneIds: const [],
        panel: WorkingPanel.storyboard,
      );
      expect(s.laneMove.beginLaneRangeMoveDrag(), isTrue);
      s.laneMove.updateLaneRangeMoveDrag(frameDelta: 3);
      final shown = timelineDragPreviewTrackRowFor(
        s.dragPreview.value,
        trackId,
      )!;
      expect(shown.transformTrack.position.keyAt(7), isNotNull);
      expect(trackOf(s).burnIn.pose.position.keyAt(7), isNull);

      s.laneMove.endLaneRangeMoveDrag();
      expect(trackOf(s).burnIn.pose.position.keyAt(7), isNotNull);
      expect(trackOf(s).burnIn.pose.position.keyAt(4), isNull);
      expect(trackOf(s).burnIn.enabled, isTrue);
    });
  });
}
