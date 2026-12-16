import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show CameraInstructionDef, CameraInstructionSet, InstructionEvent;
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transitions.dart'
    show cutDrawnFrameCount;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/session/cut_clipboard.dart';

import '../../helpers/project_scratch_folder.dart';
import '../../helpers/run_edge_fixtures.dart';
import '../../helpers/staged_carry.dart';

/// 🗣️I-227 (유저 2026-12-16): 「대상 컷을 새 프로젝트로 분리함」 — and the
/// track's own rows go with the cuts: its SE rows, its transitions, its
/// effect chain, over the frames the cuts are played over. 🗣️-Q4 = a:
/// 「만약 앞에 ol이 붙어있다면, ol만큼 빈 공간 만들도록」 — the tail by the same
/// law (타임라인/콘티, card I-227). 🗣️-Q5 = b: the window's ends cut.
///
/// Cuts 10 11 12 13 of four frames each on V — [0, 4) [4, 8) [8, 12)
/// [12, 16) — an O.L of four across 10|11 (11's head のりしろ two) and one
/// across 12|13 (12's tail two). S1 sounds one block over all sixteen;
/// S2 holds one frame's block on 2. 11's camera is keyed on 0 and 3 — the
/// frame its end would stand on without its O.L.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const v = TrackId('v');

  late AppClipboard clipboard;
  late List<EditorSessionManager> opened;
  late List<Project> born;
  late String sound;

  /// The words a new project is born speaking in place of its source's,
  /// where a test gives it some.
  CameraInstructionSet? speaks;
  setUp(() {
    clipboard = AppClipboard();
    opened = [];
    born = [];
    speaks = null;
    final folder = Directory.systemTemp.createTempSync('anicel-split-rows');
    deleteAfterSessionEnds(folder);
    sound = '${folder.path.replaceAll(r'\', '/')}/sound.bin';
    File(sound).writeAsBytesSync(List<int>.generate(64, (i) => i));
  });

  InstructionEvent ol(int length) =>
      InstructionEvent(instructionId: 'ol', length: length);

  Cut cut(String name, {List<int> cameraKeys = const []}) => Cut(
    id: CutId('cut-$name'),
    name: name,
    duration: 4,
    canvasSize: const CanvasSize(width: 32, height: 32),
    camera: CutCamera(
      keyframes: {
        for (final frame in cameraKeys)
          frame: CameraPose(center: CanvasPoint(x: 16.0 + frame, y: 16)),
      },
    ),
    layers: [Layer(id: LayerId('cut-$name-a'), name: 'A', frames: const [])],
  );

  final blurriness = PropertyTrack<double>(
    keys: {0: const PropertyKey(0), 16: const PropertyKey(32)},
  );

  Project fourCuts() {
    final track = Track(
      id: v,
      name: 'V',
      cuts: [
        cut('10'),
        cut('11', cameraKeys: [0, 3]),
        cut('12'),
        cut('13'),
      ],
      seLayers: [
        Layer(
          id: const LayerId('v-se-1'),
          name: 'S1',
          kind: LayerKind.se,
          frames: [Frame(id: const FrameId('long'), duration: 1)],
          timeline: {
            0: const TimelineExposure.drawing(FrameId('long'), length: 16),
          },
          audioClips: [
            AudioClip(filePath: sound, frameId: const FrameId('long')),
          ],
        ),
        Layer(
          id: const LayerId('v-se-2'),
          name: 'S2',
          kind: LayerKind.se,
          frames: [Frame(id: const FrameId('held'), duration: 1)],
          timeline: {
            2: const TimelineExposure.drawing(
              FrameId('held'),
              length: 1,
              endEdge: holdMark,
            ),
          },
        ),
      ],
      effects: [
        LayerEffect(
          id: const EffectId('fx-1'),
          kind: EffectKind.blur,
          parameters: {'blurriness': EffectParameter(track: blurriness)},
        ),
      ],
      fxEnabled: false,
      lanesExpanded: true,
    );
    return Project(
      id: const ProjectId('cut-split-rows'),
      name: 'Cuts',
      createdAt: DateTime.utc(2026, 12, 16),
      tracks: [
        track.copyWith(
          transitionLayer: track.transitionLayer.copyWith(
            instructions: {2: ol(4), 10: ol(4)},
          ),
        ),
      ],
    );
  }

  Future<void> fill(
    Project made,
    Future<bool> Function(CutClipboard into) into, {
    required bool named,
  }) async {
    final project = switch (speaks) {
      final words? => made.copyWith(cameraInstructions: words),
      null => made,
    };
    final session = EditorSessionManager(
      initialProject: project,
      appClipboard: clipboard,
    );
    addTearDown(session.dispose);
    born.add(project);
    if (await into(session.cutClipboard)) {
      opened.add(session);
    }
  }

  Future<EditorSessionManager> source({Project? project}) async {
    final s = EditorSessionManager(
      initialProject: project ?? fourCuts(),
      appClipboard: clipboard,
      fillANewProject: fill,
    );
    addTearDown(s.dispose);
    await s.mediaPool.addMediaAssets([sound], carried: true);
    return s;
  }

  /// Cuts 11 and 12 in a band.
  void bandOf11And12(EditorSessionManager s) {
    s.selectGlobalFrame(5);
    s.selectTrackRow(v);
    s.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 5,
      headGlobalFrame: 9,
    );
    expect(
      s.storyboardRows.storyboardSelectedCutIds,
      [const CutId('cut-11'), const CutId('cut-12')],
      reason: '⛔premise',
    );
  }

  Track trackOf(EditorSessionManager session) =>
      session.repository.requireProject().tracks.single;

  /// The block S1 sounds on the track of [session], its length, and where
  /// in its sound it starts.
  ({int at, int? length, int offset}) s1Of(EditorSessionManager session) {
    final s1 = trackOf(session).seLayers.first;
    final at = s1.timeline.keys.single;
    return (
      at: at,
      length: s1.timeline[at]!.length,
      offset: s1.audioClips.single.offsetFrames,
    );
  }

  test('🗣️ALL IN ONE: the band takes its track\'s rows over the frames it '
      'is played over — its head O.L\'s room before its first cut, its '
      'tail O.L after its last', () async {
    final s = await source();
    bandOf11And12(s);

    await s.cutsIntoNewProjects.split(oneEach: false);

    final into = opened.single;
    final project = into.repository.requireProject();
    final track = trackOf(into);
    expect([for (final cut in track.cuts) cut.name], ['11', '12']);
    expect(
      [for (final cut in track.cuts) cut.leadingGapFrames],
      [2, 0],
      reason: '-Q4 a: the O.L\'s room before 11, empty',
    );
    expect(track.transitionLayer.instructions, {0: ol(4), 8: ol(4)});
    expect([
      for (final cut in track.cuts) cutDrawnFrameCount(project, cut.id),
    ], [6, 6], reason: 'each drawn for as long as it was');
    expect([for (final row in track.seLayers) row.name], ['S1', 'S2']);
    expect(
      s1Of(into),
      (at: 0, length: 12, offset: 2),
      reason: 'frames 2 to 14 of the sound, from where frame 2 heard it',
    );
    expect(
      carryIn(into, sound),
      isNotNull,
      reason: 'the sound S1 plays came with it, carried',
    );
    final s2 = track.seLayers[1].timeline;
    expect(s2.keys, [0, 1]);
    expect(s2[1]!.ghostOf, endHoldGhost);
    expect(
      s2[1]!.length,
      5,
      reason: 'S2 held to the frame 11 is drawn to, as an edit there holds it',
    );
    expect(
      track.effects.single.parameters['blurriness']!.track.keys.keys,
      [0, 11],
      reason: 'the chain\'s keys at the window\'s ends',
    );
    expect(track.fxEnabled, isFalse);
    expect(track.lanesExpanded, isTrue);
    expect(
      track.cuts.first.camera.keyframes.keys,
      [0, 3],
      reason:
          '🚨the rows went down before the cuts — an O.L laid after 11 '
          'stood would have moved its end, and its camera with it',
    );
  });

  test('🗣️ONE EACH: each new project takes what its own cut is played '
      'over', () async {
    final s = await source();
    bandOf11And12(s);

    await s.cutsIntoNewProjects.split(oneEach: true);

    expect([
      for (final one in opened) trackOf(one).cuts.single.leadingGapFrames,
    ], [2, 0]);
    expect(
      [for (final one in opened) trackOf(one).transitionLayer.instructions],
      [
        {0: ol(4)},
        {2: ol(4)},
      ],
    );
    expect([for (final one in opened) s1Of(one)], [
      (at: 0, length: 6, offset: 2),
      (at: 0, length: 6, offset: 8),
    ]);
  });

  test('one undo takes the cuts and the rows back together — the project '
      'as it was born', () async {
    final s = await source();
    bandOf11And12(s);

    await s.cutsIntoNewProjects.split(oneEach: false);

    final into = opened.single;
    expect(into.historyManager.undoCount, 1);
    into.undo();
    expect(trackOf(into), born.single.tracks.single);
  });

  test('a word the rows spell that reads otherwise where they land is '
      'respelled there, as a cut\'s rows\' words are', () async {
    CameraInstructionSet with1(String word) => CameraInstructionSet(
      defs: [
        ...CameraInstructionSet.standard.defs,
        CameraInstructionDef(id: 'custom-1', name: word, iconKey: 'note'),
      ],
    );
    final four = fourCuts();
    final track = four.tracks.single;
    final s = await source(
      project: four.copyWith(
        cameraInstructions: with1('Wipe'),
        tracks: [
          track.copyWith(
            transitionLayer: track.transitionLayer.copyWith(
              instructions: {
                ...track.transitionLayer.instructions,
                6: const InstructionEvent(instructionId: 'custom-1', length: 2),
              },
            ),
          ),
        ],
      ),
    );
    speaks = with1('Other');
    bandOf11And12(s);

    await s.cutsIntoNewProjects.split(oneEach: false);

    final into = opened.single;
    final spans = trackOf(into).transitionLayer.instructions;
    final respelled = spans[4]!.instructionId!;
    expect(respelled, isNot('custom-1'));
    expect(
      into.repository.requireProject().cameraInstructions
          .defById(respelled)
          ?.name,
      'Wipe',
    );
  });

  // 🗣️a-multi-cut-paste-closes-the-gaps-between-cuts-Q1 (유저 2026-12-16 →
  // 「양 끝도 싣는다」) is a copy's: a split's room before its first cut is
  // its head O.L's (-Q4 a: 「ol만큼 빈 공간」), and only that.
  for (final oneEach in [false, true]) {
    test('🚨${oneEach ? 'ONE EACH' : 'ALL IN ONE'}: a band begun in the gap '
        'before its first cut puts the head O.L\'s room before it once — '
        'not the band\'s empty end as well', () async {
      // 10 on [0, 4), 11 on [7, 11) after a gap of three, 12 on [11, 15);
      // an O.L on [5, 9) — 11's head のりしろ two.
      final four = fourCuts();
      final track = four.tracks.single;
      final s = await source(
        project: four.copyWith(
          tracks: [
            track.copyWith(
              cuts: [
                for (final one in track.cuts)
                  one.copyWith(
                    leadingGapFrames: one.name == '11' ? 3 : 0,
                  ),
              ],
              transitionLayer: track.transitionLayer.copyWith(
                instructions: {5: ol(4)},
              ),
            ),
          ],
        ),
      );
      s.selectGlobalFrame(5);
      s.selectTrackRow(v);
      s.updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: 5,
        headGlobalFrame: 12,
      );
      expect(
        s.storyboardRows.storyboardSelectedCutIds,
        [const CutId('cut-11'), const CutId('cut-12')],
        reason: '⛔premise',
      );
      expect(
        s.storyboardRows.storyboardBandEdges.before,
        2,
        reason: '⛔premise: the band holds two empty frames before 11',
      );

      await s.cutsIntoNewProjects.split(oneEach: oneEach);

      expect(
        trackOf(opened.first).cuts.first.leadingGapFrames,
        2,
        reason: 'the O.L\'s two — not four, its room and the band\'s',
      );
    });
  }

  test('this project is left as it was', () async {
    final s = await source();
    final was = trackOf(s);
    bandOf11And12(s);

    await s.cutsIntoNewProjects.split(oneEach: false);

    expect(trackOf(s), was);
  });
}
