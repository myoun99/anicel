import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-29, of the panel the conte paper's ＋ makes:
/// 「뒤에 기본값(1+0)인 패널을」 (card a-new-cut-is-24-frames-whatever-the-
/// films-rate) — 1+0 is a second of the work, so every door that makes a cut
/// asks the one place that says it ([bornLengthIn]).
/// ↩️Each made 24 frames whatever the rate: 0+24 in a work of 30.
void main() {
  /// A work of [rate] frames a second: its first cut, then [gap] frames of
  /// nothing before a second one.
  EditorSessionManager workOf(ProjectFrameRate rate, {int gap = 200}) {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final session = EditorSessionManager(
      initialProject: base.copyWith(
        frameRate: rate,
        tracks: [
          track.copyWith(
            cuts: [
              track.cuts.first.copyWith(duration: 7),
              createDefaultCut(
                cutId: const CutId('after'),
                name: '2',
                layerId: const LayerId('after-cel'),
              ).copyWith(leadingGapFrames: gap),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  List<Cut> cutsOf(EditorSessionManager s) => s.activeTrack.cuts;

  final doors = <String, int Function(EditorSessionManager s)>{
    'the new cut': (s) {
      s.cutVerbs.createCut();
      return s.requireActiveCut.duration;
    },
    'the new cut in a gap roomy enough': (s) {
      s.selectGlobalFrame(20);
      expect(s.activeCutOrNull, isNull, reason: '⛔전제: stood in the gap');
      s.cutVerbs.createCut();
      return s.requireActiveCut.duration;
    },
    'the linked cut': (s) {
      s.cutVerbs.createLinkedCutFromActiveCut();
      return s.requireActiveCut.duration;
    },
    'the cut a stroke past the conte\'s last cell makes': (s) {
      final next = s.autoFrame.nextConteCut()!.cut;
      s.autoFrame.addConteCut(next.id);
      final made = cutsOf(s).last;
      expect(made.id, next.id);
      expect(next.duration, made.duration, reason: 'as it was named');
      return made.duration;
    },
    'the first cut of a new timeline': (s) {
      s.timelineVerbs.addTimeline();
      return cutsOf(s).single.duration;
    },
    'the panel put at a cut\'s end': (s) {
      final id = cutsOf(s).first.id;
      s.contePanels.append(id);
      return cutsOf(s).first.duration - 7;
    },
  };

  for (final MapEntry(key: door, value: made) in doors.entries) {
    test('🎯$door is a second long, whatever the rate', () {
      expect(made(workOf(const ProjectFrameRate.integer(30))), 30);
      expect(made(workOf(ProjectFrameRate.fps24)), 24);
    });
  }

  test('a work at 24000/1001 counts 24, and so is its new cut', () {
    final s = workOf(ProjectFrameRate.recommended);
    s.cutVerbs.createCut();
    expect(s.requireActiveCut.duration, 24);
  });

  test('a gap the work\'s second does not fit in gives the cut its room, '
      'though 24 would have fitted', () {
    final s = workOf(const ProjectFrameRate.integer(30), gap: 27);
    s.selectGlobalFrame(7);
    expect(s.activeCutOrNull, isNull, reason: '⛔전제: stood in the gap');

    s.cutVerbs.createCut();

    expect([for (final cut in cutsOf(s)) cut.duration], [7, 27, 24]);
    expect([for (final cut in cutsOf(s)) cut.leadingGapFrames], [0, 0, 0]);
  });
}
