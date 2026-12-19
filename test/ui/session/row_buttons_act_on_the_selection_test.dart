// ROW BUTTONS ACT ON THE SELECTION (row-buttons-act-on-the-selection).
//
// 유저 2026-09-25, answering clear-all-marks-meaning-Q1: 「선택범위 선택하고
// 타임시트on off버튼이나 색라벨 변경,참조,fx,어니언,비지블,소리,불투명도,
// 블렌드 이런거 다 선택범위 내부 레이어 조절하면 선택범위 레이어 모두 적용.
// 언두하나. 바깥 레이어 조절하면 바깥 그 레이어만 조절」.
//
// Every button is pressed the way the rails press it —
// through [SessionRowButtonPresses] — and each has its counter-case: the
// press OUTSIDE the selection, which must leave the selected rows alone.
// That the two hosts' rails reach this wiring at all is pinned on real
// widgets in `test/ui/timeline/row_buttons_act_on_the_selection_rails_test.dart`.
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_settings.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';

void main() {
  for (final button in _buttons) {
    group('the ${button.name}', () {
      test('pressed inside the selection, it sets every selected row — '
          'as one undo', () {
        final r = _Rig();
        final was = button.read(r, r.a);
        expect(
          [button.read(r, r.b), button.read(r, r.c)],
          [was, was],
          reason: 'the premise: three rows alike',
        );
        r.select([r.a, r.b]);
        final depth = r.s.historyManager.undoCount;

        button.press(r.presses, r.a);

        expect(button.read(r, r.a), !was);
        expect(
          button.read(r, r.b),
          !was,
          reason: '「선택범위 내부 레이어 조절하면 선택범위 레이어 모두 적용」',
        );
        expect(button.read(r, r.c), was, reason: 'C is outside the selection');
        if (!button.undoes) {
          expect(
            r.s.historyManager.undoCount,
            depth,
            reason: 'shown, not edited (F-162) — the spread leaves no step',
          );
          return;
        }
        r.s.undo();
        expect(
          [button.read(r, r.a), button.read(r, r.b)],
          [was, was],
          reason: '「언두하나」 — ONE undo takes back every row the press set',
        );
      });

      test('pressed outside the selection, it is that row\'s alone', () {
        final r = _Rig();
        final was = button.read(r, r.a);
        r.select([r.a, r.b]);

        button.press(r.presses, r.c);

        expect(button.read(r, r.c), !was);
        expect(
          [button.read(r, r.a), button.read(r, r.b)],
          [was, was],
          reason: '「바깥 레이어 조절하면 바깥 그 레이어만 조절」',
        );
      });

      test('a selected row already showing the new value keeps it', () {
        final r = _Rig();
        final was = button.read(r, r.a);
        r.select(const []);
        button.press(r.presses, r.b);
        expect(button.read(r, r.b), !was, reason: 'the premise: B alone');
        r.select([r.a, r.b]);

        button.press(r.presses, r.a);

        expect(
          [button.read(r, r.a), button.read(r, r.b)],
          [!was, !was],
          reason:
              'the press SETS the pressed row\'s new value on the selection '
              '(the column swipe\'s rule) — flipping B as well would have '
              'sent it back',
        );
      });
    });
  }

  test('the fx master reads a MIXED selected row as the tap does — on', () {
    final r = _Rig();
    // An effect that applies beside a transform that does not: a mix.
    r.s.selectLayer(r.b);
    r.s.effectsAndFx.addEffectToActiveLayer(EffectKind.blur);
    r.s.effectsAndFx.toggleLayerTransformFx(r.b);
    expect(
      [r.s.effectsAndFx.layerFxState(r.a), r.s.effectsAndFx.layerFxState(r.b)],
      [LayerFxState.on, LayerFxState.mixed],
      reason: 'the premise',
    );
    r.select([r.a, r.b]);

    r.presses.toggleFx(r.a);

    expect(
      [r.s.effectsAndFx.layerFxState(r.a), r.s.effectsAndFx.layerFxState(r.b)],
      [LayerFxState.off, LayerFxState.off],
      reason:
          'A showed on and B reads on — a tap on B turns it off — so the '
          'press that turned A off turns B off with it',
    );
  });

  group('the colour label and the take', () {
    const key = LayerMark(process: LayerProcess.key);

    test('a label picked inside the selection lands on every selected row '
        '— as one undo', () {
      final r = _Rig();
      final was = {for (final id in r.cels) id: r.row(id).mark};
      r.select([r.a, r.b]);

      r.presses.pickMark(r.a, (_) => key);

      expect([r.row(r.a).mark, r.row(r.b).mark], [key, key]);
      expect(r.row(r.c).mark, was[r.c], reason: 'C is outside the selection');
      r.s.undo();
      expect([r.row(r.a).mark, r.row(r.b).mark], [was[r.a], was[r.b]]);
    });

    test('a take picked inside the selection keeps each row\'s own label', () {
      final r = _Rig();
      r.select(const []);
      r.presses.pickMark(r.b, (_) => key);
      final labelOfA = r.row(r.a).mark.process;
      expect(labelOfA, isNot(LayerProcess.key), reason: 'the premise');
      r.select([r.a, r.b]);

      r.presses.pickMark(r.a, (current) => current.withTake(3));

      expect([r.row(r.a).mark.take, r.row(r.b).mark.take], [3, 3]);
      expect(
        [r.row(r.a).mark.process, r.row(r.b).mark.process],
        [labelOfA, LayerProcess.key],
        reason:
            'a take is an EDIT of each row\'s mark — handing B the pressed '
            'row\'s finished mark would have copied A\'s label onto it',
      );
    });

    test('picked outside the selection, it is that row\'s alone', () {
      final r = _Rig();
      final was = r.row(r.a).mark;
      r.select([r.a, r.b]);

      r.presses.pickMark(r.c, (_) => key);

      expect(r.row(r.c).mark, key);
      expect([r.row(r.a).mark, r.row(r.b).mark], [was, was]);
    });
  });

  group('the blend', () {
    test('picked inside the selection, it lands on every selected row — '
        'as one undo', () {
      final r = _Rig();
      r.select([r.a, r.b]);

      r.presses.pickBlendMode(r.a, LayerBlendMode.multiply);

      expect(
        [r.row(r.a).blendMode, r.row(r.b).blendMode, r.row(r.c).blendMode],
        [LayerBlendMode.multiply, LayerBlendMode.multiply, LayerBlendMode.normal],
      );
      r.s.undo();
      expect(
        [r.row(r.a).blendMode, r.row(r.b).blendMode],
        [LayerBlendMode.normal, LayerBlendMode.normal],
      );
    });

    test('picked outside the selection, it is that row\'s alone', () {
      final r = _Rig();
      r.select([r.a, r.b]);

      r.presses.pickBlendMode(r.c, LayerBlendMode.screen);

      expect(
        [r.row(r.a).blendMode, r.row(r.b).blendMode, r.row(r.c).blendMode],
        [LayerBlendMode.normal, LayerBlendMode.normal, LayerBlendMode.screen],
      );
    });
  });

  // a-row-shows-in-one-colour (유저 2026-12-20 「판단 알아서 클튜기준으로
  // 해줘」): CLIP STUDIO's レイヤーカラー.
  group('the layer colour', () {
    const red = 0xFFFF0000;

    test('🎯a row is first shown in the default colour, keeps the colour it '
        'was given while it is off, and shows in it again', () {
      final r = _Rig();
      expect(r.row(r.a).layerColor, isNull, reason: 'born with none');

      r.presses.toggleColor(r.a);
      expect(r.row(r.a).layerColor, const LayerColorSettings().first);

      r.presses.pickColor(r.a, main: red);
      r.presses.toggleColor(r.a);
      expect(r.row(r.a).layerColor, const LayerColor(main: red, isOn: false));
      r.presses.toggleColor(r.a);
      expect(r.row(r.a).layerColor, const LayerColor(main: red));
    });

    test('the default is the one kept in the settings', () {
      addTearDown(
        () => LayerColorSettings.settings.value = const LayerColorSettings(),
      );
      const kept = LayerColor(main: red, sub: 0xFF00FF00);
      LayerColorSettings.settings.value = const LayerColorSettings(
        first: kept,
      );
      final r = _Rig();
      r.presses.toggleColor(r.a);
      expect(r.row(r.a).layerColor, kept);
    });

    test('🎯picked inside the selection, it lands on every selected row and '
        'shows it — each keeping its own other colour — as one undo', () {
      final r = _Rig();
      r.select(const []);
      r.presses.pickColor(r.b, sub: 0xFF123456);
      r.presses.toggleColor(r.b);
      final was = r.row(r.b).layerColor;
      r.select([r.a, r.b, r.s1]);

      r.presses.pickColor(r.a, main: red);

      expect(r.row(r.a).layerColor, const LayerColor(main: red));
      expect(
        r.row(r.b).layerColor,
        const LayerColor(main: red, sub: 0xFF123456),
      );
      expect(r.row(r.c).layerColor, isNull, reason: 'outside the selection');
      expect(r.row(r.s1).layerColor, isNull, reason: 'an SE row takes none');
      r.s.undo();
      expect([r.row(r.a).layerColor, r.row(r.b).layerColor], [null, was]);
    });

    test('a row that takes none answers no press and no pick — and leaves '
        'no undo step; nor does the colour it already shows', () {
      final r = _Rig();
      r.select(const []);
      r.presses.pickColor(r.a, main: red);
      final depth = r.s.historyManager.undoCount;

      r.presses.toggleColor(r.s1);
      r.presses.pickColor(r.s1, main: red);
      r.presses.pickColor(r.camera, main: red);
      r.presses.pickColor(r.a, main: red);

      expect(r.row(r.s1).layerColor, isNull);
      expect(r.row(r.camera).layerColor, isNull);
      expect(r.s.historyManager.undoCount, depth);
    });
  });

  group('the opacity slider', () {
    test('dragged inside the selection, it previews and sets every selected '
        'row — as one undo', () {
      final r = _Rig();
      r.select([r.a, r.b]);

      r.presses.previewOpacity(r.a, 0.3);
      expect(r.s.opacityVerbs.dragPreview.value?.layerIds, {r.a, r.b});
      r.presses.commitOpacity(r.a, 0.3);

      expect(
        [r.row(r.a).opacity, r.row(r.b).opacity, r.row(r.c).opacity],
        [0.3, 0.3, 1.0],
      );
      r.s.undo();
      expect([r.row(r.a).opacity, r.row(r.b).opacity], [1.0, 1.0]);
    });

    test('dragged outside the selection, it is that row\'s alone', () {
      final r = _Rig();
      r.select([r.a, r.b]);

      r.presses.previewOpacity(r.c, 0.6);
      expect(r.s.opacityVerbs.dragPreview.value?.layerIds, {r.c});
      r.presses.commitOpacity(r.c, 0.6);

      expect(
        [r.row(r.a).opacity, r.row(r.b).opacity, r.row(r.c).opacity],
        [1.0, 1.0, 0.6],
      );
    });
  });

  // 🗣️F-363 (유저 2026-10-15): 「카메라 불투명도는 레이어랑 통일. 레이어가
  // 눈이랑 불투명도 바꾸면 언두 저장되니까. 기본적으로 레이어 버튼은 그게
  // 기준」. ↩️Its eye and slider drove two notifiers the window held.
  group('the camera row', () {
    test('its eye and its slider write its layer — one undo each — and the '
        'camera view reads them', () {
      final r = _Rig();
      final camera = r.row(r.camera);

      r.presses.toggleVisibility(r.camera);
      r.presses.commitOpacity(r.camera, 0.2);

      expect(
        [r.row(r.camera).isVisible, r.row(r.camera).opacity],
        [!camera.isVisible, 0.2],
      );
      expect(r.s.cameraViewMode.enabled.value, !camera.isVisible);
      expect(r.s.cameraViewMode.dim.value, 0.2);

      r.s.undo();
      r.s.undo();
      expect(
        [r.row(r.camera).isVisible, r.row(r.camera).opacity],
        [camera.isVisible, camera.opacity],
      );
      expect(r.s.cameraViewMode.enabled.value, camera.isVisible);
      expect(r.s.cameraViewMode.dim.value, camera.opacity);
    });

    test('🚨a slider pressed inside a selection that holds the camera moves '
        'the camera too — a selection is not sorted by kind', () {
      final r = _Rig();
      r.select([r.a, r.camera]);

      r.presses.previewOpacity(r.a, 0.4);
      expect(
        r.s.opacityVerbs.dragPreview.value?.layerIds,
        containsAll([r.a, r.camera]),
      );
      expect(
        r.s.cameraViewMode.dim.value,
        0.4,
        reason: 'the view follows the drag, as a picture follows its slider',
      );
      r.presses.commitOpacity(r.a, 0.4);

      expect([r.row(r.a).opacity, r.row(r.camera).opacity], [0.4, 0.4]);
    });
  });

  group("the S row's blend cell — its speaker and its Total (F-577)", () {
    test('the Total inside the selection sets every selected SE row — as '
        'one undo; a drawing row in the selection is passed by', () {
      final r = _Rig();
      r.select([r.s1, r.s2, r.a]);

      r.presses.setTotalVolume(r.s1, 0.5);

      expect(
        [for (final id in [r.s1, r.s2]) r.row(id).seSound.totalVolume],
        [0.5, 0.5],
      );
      expect(
        r.row(r.a).seSound.totalVolume,
        1.0,
        reason: 'a drawing row stands no Total bar',
      );
      r.s.undo();
      expect(
        [for (final id in [r.s1, r.s2]) r.row(id).seSound.totalVolume],
        [1.0, 1.0],
        reason: 'one undo for the whole press',
      );
    });

    test('the Total pressed outside the selection is that row\'s alone', () {
      final r = _Rig();
      r.select([r.s2, r.a]);

      r.presses.setTotalVolume(r.s1, 1.5);

      expect(
        [r.row(r.s1).seSound.totalVolume, r.row(r.s2).seSound.totalVolume],
        [1.5, 1.0],
      );
    });

    test('mute inside the selection mutes every selected SE row — as one '
        'undo; a drawing row in the selection is passed by', () {
      final r = _Rig();
      r.select([r.s1, r.s2, r.a]);

      r.presses.toggleMute(r.s1);

      expect(
        [r.row(r.s1).muted, r.row(r.s2).muted, r.row(r.a).muted],
        [true, true, false],
      );
      r.s.undo();
      expect([r.row(r.s1).muted, r.row(r.s2).muted], [false, false]);
    });

    test('the speaker pressed outside the selection is that row\'s alone', () {
      final r = _Rig();
      r.select([r.s2, r.a]);

      r.presses.toggleMute(r.s1);

      expect([r.row(r.s1).muted, r.row(r.s2).muted], [true, false]);
    });
  });

  test('in a gap the tracks\' own rows still spread — no cut holds them', () {
    final r = _Rig()..parkInAGap();
    expect(r.s.layers, isEmpty, reason: 'the premise: a gap');
    r.select([r.s1, r.s2]);

    r.presses.toggleMute(r.s1);
    r.presses.toggleTimesheet(r.s1);

    expect([r.row(r.s1).muted, r.row(r.s2).muted], [true, true]);
    expect(
      r.row(r.s1).onTimesheet,
      r.row(r.s2).onTimesheet,
      reason: 'the sheet switch spread as well',
    );
  });
}

/// A button with two states, pressed and read as the rail does.
typedef _Button = ({
  String name,
  void Function(SessionRowButtonPresses presses, LayerId pressed) press,
  bool Function(_Rig rig, LayerId id) read,
  bool undoes,
});

final List<_Button> _buttons = [
  (
    name: 'eye',
    press: (p, id) => p.toggleVisibility(id),
    read: (r, id) => r.row(id).isVisible,
    undoes: true,
  ),
  (
    name: 'timesheet switch',
    press: (p, id) => p.toggleTimesheet(id),
    read: (r, id) => r.row(id).onTimesheet,
    undoes: true,
  ),
  (
    name: 'clip',
    press: (p, id) => p.toggleClip(id),
    read: (r, id) => r.row(id).clipsToBelow,
    undoes: true,
  ),
  (
    name: 'layer colour',
    press: (p, id) => p.toggleColor(id),
    read: (r, id) => r.s.layerSwitches.isLayerInItsColor(id),
    undoes: true,
  ),
  (
    name: 'fx master',
    press: (p, id) => p.toggleFx(id),
    read: (r, id) => fxEnabledFromState(r.s.effectsAndFx.layerFxState(id)),
    undoes: true,
  ),
  (
    name: 'onion skin',
    press: (p, id) => p.toggleOnionSkin(id),
    read: (r, id) => r.s.onionSkin.isLayerOnionSkinEnabled(id),
    undoes: false,
  ),
  // 🗣️I-32 (유저 2026-09-14): 「… fx펼치기, … 그룹펼치기 … 레이어에 있는 버튼
  // 전부 조사하고 연결해서 일괄조작가능하게」. The group fold has a file of
  // its own (`a_group_fold_folds_the_selection_test.dart`): its rows need
  // groups to fold.
  (
    name: 'lane twirl',
    press: (p, id) => p.toggleLanes(id),
    read: (r, id) => r.s.railView.expandedLaneLayerIds.value.contains(id),
    undoes: true,
  ),
];

/// Three cels — A and B are selected, C stands outside — the track's two SE
/// rows and the camera.
class _Rig {
  _Rig() : s = EditorSessionManager(initialProject: createDefaultProject()) {
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.animation);
    s.layerStack.addLayerOfKind(LayerKind.animation);
    expect(cels, hasLength(3), reason: 'the premise: three cels');
  }

  final EditorSessionManager s;

  List<LayerId> get cels => [
    for (final layer in s.layers)
      if (layer.kind == LayerKind.animation) layer.id,
  ];
  LayerId get a => cels[0];
  LayerId get b => cels[1];
  LayerId get c => cels[2];

  List<LayerId> get _ses => [
    for (final layer in s.repository.requireProject().tracks.single.seLayers)
      layer.id,
  ];
  LayerId get s1 => _ses[0];
  LayerId get s2 => _ses[1];

  LayerId get camera =>
      s.layers.firstWhere((layer) => layer.kind == LayerKind.camera).id;

  SessionRowButtonPresses get presses => SessionRowButtonPresses(s);

  Layer row(LayerId id) =>
      requireLayerAnywhere(s.repository.requireProject(), id);

  void select(List<LayerId> ids) =>
      s.rowSelection.value = [for (final id in ids) LayerRowAddress(id)];

  /// Stands the playhead in a GAP — a second cut behind four empty frames,
  /// the playhead among them (`import_destination_gate_test`'s recipe).
  void parkInAGap() {
    s.cutVerbs.createCut();
    final track = s.repository.requireProject().tracks.single;
    s.repository.updateCutLeadingGap(
      cutId: track.cuts[1].id,
      leadingGapFrames: 4,
    );
    s.selectCut(track.cuts[0].id);
    s.selectGlobalFrame(track.cuts[0].duration + 1);
  }
}
