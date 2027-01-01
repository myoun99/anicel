import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/layer_switch_verbs.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/session/visibility_solo.dart';

/// 🗣️H114 — AN EYE SET BY HAND ENDS THE SOLO, THE EYES IT SHOWS KEPT.
///
/// 유저 2026-11-30: 「레이어 솔로인 상태로 다른레이어 비지블 바꾸거나
/// 레전드헤더의 전부 표시 이런거 누르면 솔로 빠져나오게」 — and on
/// a-visibility-change-ends-the-solo-Q1: 「지금 보이는 그대로 두고 솔로 모드만
/// 끈다」 · 「어차피 언두로 돌아갈수있으니 문제없음」.
///
/// The rows are the card's example: A soloed, B and D on and C off before it.
/// The solo's eyes are in no undo step (F-125), so the step of the press
/// carries them — one undo is the eyes from before the solo.
void main() {
  /// Held by their own types — `tool/mutation_run.dart` picks a file's
  /// witnesses by which tests IMPORT it.
  VisibilitySolo soloOf(EditorSessionManager s) => s.visibilitySolo;
  LayerSwitchVerbs switchesOf(EditorSessionManager s) => s.layerSwitches;

  /// The eyes the solo answers for — not the camera's, the camera view
  /// (F-363-Q2).
  Map<LayerId, bool> eyesOf(EditorSessionManager s) => {
    for (final layer in s.layers)
      if (layer.kind.hasPictureEye) layer.id: layer.isVisible,
  };

  Map<LayerId, bool> onlyOn(EditorSessionManager s, Set<LayerId> shown) => {
    for (final id in eyesOf(s).keys) id: shown.contains(id),
  };

  ({
    EditorSessionManager s,
    Map<LayerId, bool> before,
    LayerId a,
    LayerId b,
    LayerId c,
    LayerId d,
  })
  soloedOnA() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    while (eyesOf(s).length < 4) {
      s.layerStack.addLayer();
    }
    final a = s.activeLayerId!;
    final [b, c, d, ...] = [
      for (final id in eyesOf(s).keys)
        if (id != a) id,
    ];
    switchesOf(s).toggleLayerVisibility(c);
    final before = eyesOf(s);
    expect(before[c], isFalse, reason: '⛔전제: C is off before the solo');
    expect(before[d], isTrue, reason: '⛔전제: D is on before the solo');
    soloOf(s).toggleLayerVisibilitySolo();
    expect(eyesOf(s), onlyOn(s, {a}), reason: '⛔전제: A alone is shown');
    return (s: s, before: before, a: a, b: b, c: c, d: d);
  }

  test('ⓐ another row\'s eye: the solo ends, the rows stay as it showed them '
      'and the pressed one turns on — one undo is the eyes from before it, '
      'redo the press again', () {
    final (:s, :before, :a, :b, c: _, d: _) = soloedOnA();
    final entries = s.historyManager.undoCount;

    SessionRowButtonPresses(s).toggleVisibility(b);

    final pressed = onlyOn(s, {a, b});
    expect(soloOf(s).layerVisibilitySoloEnabled, isFalse);
    expect(eyesOf(s), pressed, reason: '「지금 보이는 그대로」 — D stays off');
    expect(s.historyManager.undoCount, entries + 1, reason: 'one press');

    s.undo();
    expect(
      eyesOf(s),
      before,
      reason: '「어차피 언두로 돌아갈수있으니」 — D on again, C still off',
    );
    expect(soloOf(s).layerVisibilitySoloEnabled, isFalse);

    s.redo();
    expect(eyesOf(s), pressed);
  });

  test('ⓑ the soloed row\'s own eye: every row off, and undo is the eyes '
      'from before the solo', () {
    final (:s, :before, :a, b: _, c: _, d: _) = soloedOnA();

    SessionRowButtonPresses(s).toggleVisibility(a);

    expect(soloOf(s).layerVisibilitySoloEnabled, isFalse);
    expect(eyesOf(s), onlyOn(s, {}));
    s.undo();
    expect(eyesOf(s), before);
  });

  // ↩️The rows selected were hidden by the solo of the one stood on, and the
  // press showed them beside it: what is selected is what the solo shows now
  // (places-that-act-on-one-of-several-picked-Q2, 유저 2027-01-01).
  test('a press across the selection ends it the same way — one step for '
      'the rows it sets, which the solo was showing', () {
    final (:s, :before, a: _, :b, c: _, :d) = soloedOnA();
    s.rowSelection.value = [LayerRowAddress(b), LayerRowAddress(d)];
    expect(eyesOf(s), onlyOn(s, {b, d}), reason: '⛔premise');
    final entries = s.historyManager.undoCount;

    SessionRowButtonPresses(s).toggleVisibility(b);

    expect(soloOf(s).layerVisibilitySoloEnabled, isFalse);
    expect(eyesOf(s), onlyOn(s, {}));
    expect(s.historyManager.undoCount, entries + 1);
    s.undo();
    expect(eyesOf(s), before);
  });

  test('ⓒ the legend\'s Show all · Hide all: the solo ends, and undo is the '
      'eyes from before it', () {
    for (final visible in [true, false]) {
      final (:s, :before, a: _, b: _, c: _, d: _) = soloedOnA();

      switchesOf(s).setAllLayersVisibility(visible);

      expect(soloOf(s).layerVisibilitySoloEnabled, isFalse, reason: '$visible');
      expect(eyesOf(s).values, everyElement(visible));
      s.undo();
      expect(eyesOf(s), before, reason: '$visible');
    }
  });

  test('⛔the camera\'s eye leaves the solo up: the camera view is no eye the '
      'solo touches (F-363-Q2)', () {
    final (:s, before: _, :a, b: _, c: _, d: _) = soloedOnA();
    final camera = s.layers.firstWhere(
      (layer) => layer.kind == LayerKind.camera,
    );

    SessionRowButtonPresses(s).toggleVisibility(camera.id);
    s.cameraViewMode.toggle();

    expect(soloOf(s).layerVisibilitySoloEnabled, isTrue);
    expect(eyesOf(s), onlyOn(s, {a}));
  });

  test('the file keeps what the hand left — the eyes from before the solo '
      'are not put back by a save', () {
    final (:s, before: _, :a, :b, c: _, d: _) = soloedOnA();

    SessionRowButtonPresses(s).toggleVisibility(b);

    final project = s.repository.requireProject();
    expect(soloOf(s).projectAsSavedWithoutSolo(project), same(project));
    expect(eyesOf(s), onlyOn(s, {a, b}));
  });
}
