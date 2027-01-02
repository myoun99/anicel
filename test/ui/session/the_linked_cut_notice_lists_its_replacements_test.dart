import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/cut_verbs.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️I-18 link-notice-Q1 (유저): 「겸용 변환 안내문을 목록으로」 — the 겸용
/// conversion's notice names the drawings it replaces, one line each, where
/// it used to give their count.
void main() {
  CutVerbs cutsOf(EditorSessionManager s) => s.cutVerbs;

  /// Cut [name] with one row 'A' showing a drawing named '1' (its own id)
  /// and, when [second], a drawing named '2' as well.
  Cut cut(
    String name, {
    bool second = false,
    double? turned,
    double? lit,
  }) => Cut(
    id: CutId('cut-$name'),
    name: name,
    duration: 4,
    canvasSize: const CanvasSize(width: 32, height: 32),
    layers: [
      Layer(
        id: LayerId('cut-$name-a'),
        name: 'A',
        frames: [
          Frame(
            id: FrameId('cut-$name-one'),
            duration: 1,
            name: '1',
          ),
          if (second)
            Frame(
              id: FrameId('cut-$name-two'),
              duration: 1,
              name: '2',
            ),
        ],
        timeline: {
          0: TimelineExposure.drawing(FrameId('cut-$name-one'), length: 1),
          if (second)
            1: TimelineExposure.drawing(FrameId('cut-$name-two'), length: 1),
        },
        transformTrack: turned == null
            ? null
            : TransformTrack.properties(
                anchorPoint: PropertyTrack.empty(),
                position: PropertyTrack.empty(),
                halves: null,
                scale: PropertyTrack.empty(),
                rotation: PropertyTrack(
                  keys: {0: PropertyKey(turned, name: 'A')},
                ),
                opacity: PropertyTrack.empty(),
              ),
        effects: [
          if (lit != null)
            LayerEffect.defaults(
              id: const EffectId('lit'),
              kind: EffectKind.brightnessContrast,
            ).withParameter(
              'brightness',
              EffectParameter(
                value: 0,
                track: PropertyTrack(keys: {0: PropertyKey(lit, name: 'A')}),
              ),
            ),
        ],
      ),
    ],
  );

  EditorSessionManager opened(List<Cut> cuts) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('linked-notice'),
        name: 'Linked',
        createdAt: DateTime.utc(2026, 10, 1),
        tracks: [Track(id: const TrackId('v'), name: 'V', cuts: cuts)],
      ),
    );
    addTearDown(s.dispose);
    return s;
  }

  // A row riding the conte names the panels its own cut has shown; what
  // joins is every drawing of the rows it is linked with.
  test('the drawings that join are counted by the bank they are in, not by '
      'the one row of the cut that is made linked', () async {
    Set<FrameId> cels(EditorSessionManager s, {required bool riding}) => {
      for (final row in s.layers)
        if (row.kind == LayerKind.storyboard &&
            (row.attachedToLayerId != null) == riding)
          for (final cel in row.frames) cel.id,
    };

    final s = sessionOf((s) => mirrorsOn(s, conteRow(s, [12]), 1));
    final target = s.requireActiveCut.id;
    final its = cels(s, riding: true);
    s.cutVerbs.createLinkedCutFromActiveCut();
    final bank = {...its, ...cels(s, riding: true)};
    expect(
      its.length,
      lessThan(bank.length),
      reason: '⛔전제: the row there names fewer than there are',
    );
    final panels = cels(s, riding: false);
    s.cutVerbs.createCut();
    conteRow(s, const []);

    final told = (await cutsOf(s).convertToLinkedCutPreviewData(target))!;
    expect(told.joiningFrameCount, bank.length + panels.length);
  });

  test('the drawings the origin\'s replace are listed by their place in the '
      'target — cut, row, drawing, and the frame its block starts on', () async {
    final s = opened([cut('1', second: true), cut('2', second: true)]);

    Future<List<String>> replaced() async =>
        (await cutsOf(s).convertToLinkedCutPreviewData(const CutId('cut-2')))!
            .replacedDrawings;

    // F-284 (유저 2026-10-04): 「프레임 링크된거 보여줄때도 동일하게 해서
    // 링크된거 보여주는 창 다 법 통일해서 적용」 — ↩️the line ended with the
    // drawing's name.
    expect(await replaced(), ['2 · A · 1 · 1', '2 · A · 2 · 2']);

    s.panelViews.rulerView.value = FrameRulerView.secondsPlusFrames;
    expect(
      await replaced(),
      ['2 · A · 1 · 0+1', '2 · A · 2 · 0+2'],
      reason: 'the frame is written the session\'s way, which follows the '
          'seconds display',
    );
  });

  test('and what its rows are set to that becomes the origin\'s — cut, row, '
      'and the setting as its control is called', () async {
    final other = cut('2');
    final s = opened([
      cut('1'),
      other.copyWith(
        layers: [
          other.layers.single.copyWith(
            opacity: 0.27,
            blendMode: LayerBlendMode.screen,
          ),
        ],
      ),
    ]);
    expect(
      (await cutsOf(s).convertToLinkedCutPreviewData(const CutId('cut-2')))!
          .replacedSettings,
      ['2 · A · Layer blend mode', '2 · A · Opacity'],
    );
  });

  test('and its named keys that take the origin\'s value — cut, row, the '
      'lane as its row calls it, and the name', () async {
    final s = opened([
      cut('1', turned: 10, lit: 1),
      cut('2', turned: 20, lit: 2),
    ]);
    expect(
      (await cutsOf(s).convertToLinkedCutPreviewData(const CutId('cut-2')))!
          .replacedKeys,
      ['2 · A · Rotation · A', '2 · A · Brightness & Contrast · Brightness · A'],
    );
  });
}
