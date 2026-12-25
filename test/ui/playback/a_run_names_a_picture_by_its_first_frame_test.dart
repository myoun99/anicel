import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart'
    show debugCheckFrameStanding;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

/// 🚨A cel held a cut long is one picture, asked for by one name and read
/// once (card a-long-films-conte-play-stands-still-as-the-window-is-let-go-
/// past, 2026-12-24). ↩️A run named each frame's pictures by the frame, and
/// each was laid and signed to be found the one before it.
void main() {
  const frames = 12;

  Layer row(String id, Map<int, int> blocks, {TransformTrack? pose}) => Layer(
    id: LayerId(id),
    name: id,
    frames: [
      for (final start in blocks.keys)
        Frame(id: FrameId('$id-$start'), duration: 1),
    ],
    timeline: {
      for (final MapEntry(key: start, value: length) in blocks.entries)
        start: TimelineExposure.drawing(FrameId('$id-$start'), length: length),
    },
    transformTrack: pose,
  );

  Cut cut(String id, Layer row) => Cut(
    id: CutId(id),
    name: id,
    duration: frames,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [row],
  );

  /// Three cuts: a cel held through the first, two in the second, and one
  /// whose row is keyed in the third — a line spoken over the film's frames
  /// 4 to 8, and [worn] over the track.
  Project film({Track Function(Track track)? worn}) {
    final made = createDefaultProject();
    final track = made.tracks.first;
    final line = track.seLayers.first.copyWith(
      frames: [
        Frame(
          id: const FrameId('line'),
          duration: 1,
          name: 'やめて',
          seName: 'A子',
        ),
      ],
      timeline: {
        4: const TimelineExposure.drawing(FrameId('line'), length: 5),
      },
    );
    final spoken = track.copyWith(
      cuts: [
        cut('held', row('a', {0: frames})),
        cut('two', row('b', {0: 6, 6: 6})),
        cut(
          'keyed',
          row(
            'c',
            {0: frames},
            pose: TransformTrack(
              keyframes: {2: TransformPose(center: CanvasPoint(x: 1, y: 2))},
            ),
          ),
        ),
      ],
      seLayers: [line, ...track.seLayers.skip(1)],
    );
    return made.copyWith(tracks: [worn?.call(spoken) ?? spoken]);
  }

  /// How many keys were signed as the last [run] began.
  late int signedBefore;

  /// The run of [scope] over [project], followed by no warmer.
  (EditorSessionManager, FrameDemand) run(
    WidgetTester tester,
    Project project, {
    PlaybackScope scope = PlaybackScope.allCuts,
  }) {
    final s = EditorSessionManager(initialProject: project);
    addTearDown(s.dispose);
    signedBefore = s.playbackRig.framePictures.keysSigned;
    s.playbackRig.playback.play(scope: scope, startGlobalFrame: 0);
    final demand = s.playbackRig.prerenderScheduler.demand!;
    s.playbackRig.prerenderScheduler.cancel();
    addTearDown(s.playbackRig.playback.stop);
    return (s, demand);
  }

  /// What the steps [from] to [to] name their frame's picture and its tags
  /// by.
  ({List<int> shown, List<int> tags}) names(
    FrameDemand demand,
    int from,
    int to,
  ) {
    final asked = [
      for (var step = from; step < to; step += 1) demand.picturesAt(step)!,
    ];
    for (final [shown, tags] in asked) {
      expect(shown.ghosts, FrameGhosts.none);
      expect(tags.ghosts, FrameGhosts.nameTags);
    }
    return (
      shown: [for (final [shown, _] in asked) shown.frameIndex],
      tags: [for (final [_, tags] in asked) tags.frameIndex],
    );
  }

  final each = [for (var at = 0; at < frames; at += 1) at];
  final spoken = [0, 0, 0, 0, 4, 4, 4, 4, 4, 9, 9, 9];

  testWidgets('🚨a run names a frame\'s picture, and its tags\', by the '
      'first frame of its cut that shows it', (tester) async {
    final (_, demand) = run(tester, film());
    expect(names(demand, 0, 12).shown, List.filled(12, 0));
    expect(names(demand, 0, 12).tags, spoken);
    expect(names(demand, 12, 24).shown, [
      ...List.filled(6, 0),
      ...List.filled(6, 6),
    ]);
    expect(names(demand, 12, 24).tags, List.filled(12, 0));
    expect(names(demand, 24, 36).shown, each, reason: 'its row is keyed');
    expect(names(demand, 24, 36).tags, List.filled(12, 0));
    // Known once read: whoever walks it again passes each stretch at once.
    expect(
      [for (final step in [0, 4, 9, 12, 18, 24]) demand.alikeFrom(step)],
      [4, 5, 3, 6, 6, 1],
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a cut played alone names them so too', (tester) async {
    final (_, demand) = run(tester, film(), scope: PlaybackScope.activeCut);

    expect(names(demand, 0, 12).shown, List.filled(12, 0));
    expect(names(demand, 0, 12).tags, spoken);
    expect(
      demand.picturesAt(3)!.map((picture) => picture.paintPaper),
      [true, false],
      reason: 'the cut on its paper, and what is spoken over it',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a frame on the runway past what the film shows of its cut '
      'names its tags by itself: it holds the cut\'s last', (tester) async {
    final s = EditorSessionManager(initialProject: film());
    addTearDown(s.dispose);
    final held = s.repository.requireProject().tracks.first.cuts.first;
    int from(int frame) => s.seEntries.nameTagsAlikeFrom(held, frame);
    expect([for (final at in [8, 9, 11]) from(at)], [4, 9, 9]);
    s.transitions.updateTransitionInstructions({
      9: const InstructionEvent(instructionId: 'ol', length: 6),
    });
    expect(from(14), 9, reason: 'the last the O.L shows of it');
    expect(from(15), 15);
    await tester.pumpAndSettle();
  });

  testWidgets('🚨read ahead, each picture of the film is laid and signed '
      'once', (tester) async {
    final checked = debugCheckFrameStanding;
    debugCheckFrameStanding = false;
    addTearDown(() => debugCheckFrameStanding = checked);
    final (s, demand) = run(tester, film());
    final pictures = s.playbackRig.framePictures;
    await pictures.readAhead(
      demand,
      room: 1 << 40,
      toCome: (bytes: 1, from: 0),
      aside: () async => true,
    );
    // One cel and three of tags; two and one; a frame each and one.
    expect(pictures.keysSigned - signedBefore, (1 + 3) + (2 + 1) + (12 + 1));
    await tester.pumpAndSettle();
  });

  testWidgets('🚨under a V row\'s fx that is keyed each frame is named by '
      'itself — and under one that is not, or is off, by the first',
      (tester) async {
    LayerEffect blur(EffectParameter blurriness) => LayerEffect(
      id: const EffectId('blur'),
      kind: EffectKind.blur,
      parameters: {'blurriness': blurriness},
    );
    final keyed = blur(
      EffectParameter(
        track: PropertyTrack<double>().withKey(3, 0).withKey(9, 20),
      ),
    );
    for (final (effect, enabled, shown) in [
      (keyed, true, each),
      (keyed, false, List.filled(12, 0)),
      (blur(EffectParameter(value: 9)), true, List.filled(12, 0)),
    ]) {
      final (_, demand) = run(
        tester,
        film(
          worn: (track) =>
              track.copyWith(effects: [effect], fxEnabled: enabled),
        ),
      );
      expect(names(demand, 0, 12).shown, shown);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('🚨a burn-in counts the frames: each frame\'s tags are its own',
      (tester) async {
    final (_, demand) = run(
      tester,
      film(
        worn: (track) =>
            track.copyWith(burnIn: track.burnIn.copyWith(enabled: true)),
      ),
    );
    expect(names(demand, 0, 12).tags, each);
    expect(names(demand, 0, 12).shown, List.filled(12, 0));
    await tester.pumpAndSettle();
  });

  testWidgets('🚨while a drag in flight moves the frames each is named by '
      'itself, and by the first again once it lets go', (tester) async {
    final (s, demand) = run(tester, film());
    expect(names(demand, 0, 12).shown, List.filled(12, 0));
    s.dragPreview.value = const MovieEndDragPreview(trailingFrames: 7);

    expect(names(demand, 0, 12).shown, each);
    expect(names(demand, 0, 12).tags, each);
    expect(demand.alikeFrom(0), 1);
    s.dragPreview.value = null;
    expect(names(demand, 0, 12).shown, List.filled(12, 0));
    await tester.pumpAndSettle();
  });
}
