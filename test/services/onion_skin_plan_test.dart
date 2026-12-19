import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/onion_skin_plan.dart';

void main() {
  Frame frame(String id) =>
      Frame(id: FrameId(id), duration: 1);

  /// A: [0,3) held, B: [3,5), A again (linked): [5,7), C: [8,10) — with an
  /// empty cell at 7.
  final layer = Layer(
    id: const LayerId('layer'),
    name: 'L',
    frames: [frame('a'), frame('b'), frame('c')],
    timeline: {
      0: const TimelineExposure.drawing(FrameId('a'), length: 3),
      3: const TimelineExposure.drawing(FrameId('b'), length: 2),
      5: const TimelineExposure.drawing(FrameId('a'), length: 2),
      8: const TimelineExposure.drawing(FrameId('c'), length: 2),
    },
  );

  // No master enable anymore (UI-R17 #5): application is per-layer at
  // the session; these settings only shape the ghosts.
  const settings = OnionSkinSettings(
    beforePegs: [OnionPeg(opacity: 0.4), OnionPeg(opacity: 0.2)],
    afterPegs: [OnionPeg(opacity: 0.3)],
  );

  test('pegs resolve UNIQUE drawings around the playhead, holds respected, '
      'linked repeats of the current cel skipped', () {
    // Playhead mid-B (frame 4): before = A (its block start, once — the
    // linked A at 5 is after); after = the linked A at 5? A is unique vs
    // current B, so after peg 1 = a.
    final plans = planOnionSkin(
      layer: layer,
      frameIndex: 4,
      settings: settings,
    );
    expect(plans.map((p) => p.frameId.value), ['a', 'a']);
    expect(plans.first.opacity, 0.4);
    expect(plans.first.tint, settings.tintBefore);
    expect(plans.last.opacity, 0.3);
    expect(plans.last.tint, settings.tintAfter);
  });

  test('a held playhead mid-block sees the PREVIOUS drawing, not its own '
      'block start; duplicates across the walk collapse', () {
    // Playhead at frame 6 (inside the linked-A block): current cel = a.
    // Before: b (frame 3); the a-block at 0 is SKIPPED (same cel as
    // current). After: the empty cell at 7 is the next step — F-175 — so
    // the one after peg is spent there and C is not reached.
    final plans = planOnionSkin(
      layer: layer,
      frameIndex: 6,
      settings: settings,
    );
    expect(plans.map((p) => p.frameId.value), ['b']);
  });

  test('a silent peg keeps its slot (peg 2 stays two units back) and '
      'Images mode drops the tints', () {
    final plans = planOnionSkin(
      layer: layer,
      frameIndex: 8,
      settings: settings.copyWith(
        mode: OnionSkinMode.images,
        beforePegs: const [OnionPeg(opacity: 0), OnionPeg(opacity: 0.2)],
        afterPegs: const [OnionPeg(opacity: 0.3)],
      ),
    );
    // At C: the unit before is the EMPTY cell at 7 (F-175), then a (5) —
    // peg 1 (the empty cell) is at 0 anyway, peg 2 = a shows; nothing
    // after C.
    expect(plans.map((p) => p.frameId.value), ['a']);
    expect(plans.single.opacity, 0.2);
    expect(plans.single.tint, isNull);
  });

  test('an empty timeline yields nothing', () {
    expect(
      planOnionSkin(
        layer: layer.copyWith(timeline: const {}, frames: const []),
        frameIndex: 4,
        settings: settings,
      ),
      isEmpty,
    );
  });

  test('an empty cell under the playhead still ghosts the neighbors', () {
    // Frame 7 is uncovered: before walks a(5) then b(3); after finds c.
    final plans = planOnionSkin(
      layer: layer,
      frameIndex: 7,
      settings: settings,
    );
    expect(plans.map((p) => p.frameId.value), ['b', 'a', 'c']);
    // Furthest-first paint order on the before side.
    expect(plans[0].opacity, 0.2);
    expect(plans[1].opacity, 0.4);
  });

  group('F-175: every empty CELL is one step', () {
    // 🗣️유저 2026-09-21: 「어니언스킨 블록 단위일때, 사이에 빈 공간 있는데도
    // 그 너머의 첫번째 블럭이 인식됨. 빈 공간 한칸은 블럭으로서 한칸으로
    // 쳐서 빈공간이면 다음 1번의 어니언스킨 안보이게.」 — and, when the first
    // reading counted a whole empty stretch as ONE step, the case itself
    // (2026-09-24): 「AxxB가 있으면, 첫번째 빈공간 x에 서면 A의 그림은
    // 보이고 B는 안보여야하는데 B가 보임 … 앞뒤2개 보이게 설정한거라면 B가
    // 보이는게 맞음」.

    /// A: [0,1) · x · x · B: [3,4) · C: [4,5), C touching B with no gap.
    final axxb = Layer(
      id: const LayerId('axxb'),
      name: 'AxxB',
      frames: [frame('a'), frame('b'), frame('c')],
      timeline: {
        0: const TimelineExposure.drawing(FrameId('a'), length: 1),
        3: const TimelineExposure.drawing(FrameId('b'), length: 1),
        4: const TimelineExposure.drawing(FrameId('c'), length: 1),
      },
    );

    List<String> ghosts(int frameIndex, {required int each}) {
      final pegs = [
        for (var i = 0; i < each; i += 1) const OnionPeg(opacity: 0.5),
      ];
      return [
        for (final plan in planOnionSkin(
          layer: axxb,
          frameIndex: frameIndex,
          settings: OnionSkinSettings(beforePegs: pegs, afterPegs: pegs),
        ))
          plan.frameId.spelling,
      ];
    }

    test('🚨the user\'s case: on the FIRST x, one each way is A alone', () {
      expect(ghosts(1, each: 1), ['a']);
    });

    test('🚨two each way reach B from the first x — the second x is the '
        'step between', () {
      expect(ghosts(1, each: 2), ['a', 'b']);
    });

    test('on the SECOND x, one each way is B alone — the first x is the '
        'step behind', () {
      expect(ghosts(2, each: 1), ['b']);
    });

    test('from A, B is three steps on: x, x, then B', () {
      expect(ghosts(0, each: 2), isEmpty);
      expect(ghosts(0, each: 3), ['b']);
    });

    test('⛔the CONTROL: blocks that touch step straight onto each other', () {
      // At B (frame 3): one step on is C, glued to B. Without this a walk
      // that spent every step on emptiness would pass the ones above.
      expect(ghosts(3, each: 1), ['c']);
    });
  });

  group('frames step', () {
    const frameSteps = OnionSkinSettings(
      beforePegs: [OnionPeg(opacity: 0.4), OnionPeg(opacity: 0.2)],
      afterPegs: [OnionPeg(opacity: 0.3)],
      step: OnionSkinStep.frames,
    );

    test('a peg is that many FRAMES away, not that many drawings', () {
      // Playhead at 5 (the linked-A block's first frame): one frame back
      // is B at 4, two frames back is B at 3 — the same drawing twice,
      // which is what a raw frame walk means. One frame on is A at 6...
      // which is the drawing already on screen, so it ghosts nothing.
      final plans = planOnionSkin(
        layer: layer,
        frameIndex: 5,
        settings: frameSteps,
      );
      expect(plans.map((p) => p.frameId.value), ['b', 'b']);
      // Furthest first: peg 2 (0.2) paints under peg 1 (0.4).
      expect(plans.map((p) => p.opacity), [0.2, 0.4]);
    });

    test('a hold shows the drawing already on screen — it draws NOTHING '
        'rather than stacking the current cel under itself', () {
      // Playhead at 1, inside A [0,3): every neighbour frame is A.
      expect(
        planOnionSkin(layer: layer, frameIndex: 1, settings: frameSteps),
        isEmpty,
      );
    });

    test('an uncovered frame is simply skipped, and the peg keeps its '
        'distance', () {
      // Playhead at 8 (C): one back = frame 7, empty → nothing; two back
      // = frame 6, the linked A.
      final plans = planOnionSkin(
        layer: layer,
        frameIndex: 8,
        settings: frameSteps,
      );
      expect(plans.map((p) => p.frameId.value), ['a']);
      expect(plans.single.opacity, 0.2, reason: 'peg 2 kept its own value');
    });

    test('the walk stops at frame 0 and runs off the end harmlessly', () {
      expect(
        planOnionSkin(layer: layer, frameIndex: 0, settings: frameSteps),
        isEmpty,
        reason: 'nothing before frame 0, and frame 1 holds the current cel',
      );
      // Frame 9 is C's second frame: back is C itself then the empty 7,
      // forward is past the end.
      expect(
        planOnionSkin(layer: layer, frameIndex: 9, settings: frameSteps),
        isEmpty,
      );
    });
  });

  // 🗣️the-onion-skin-count-is-there-but-not-found-Q1 (유저 2026-12-19):
  // 「처음을 자연스럽게 앞4장 뒤4장까지 보이도록 기본값 변경」.
  test('the shipped default ghosts four drawings each way, the farther the '
      'fainter', () {
    const defaults = OnionSkinSettings();
    for (final (pegs, first) in [
      (defaults.beforePegs, 0.4),
      (defaults.afterPegs, 0.3),
    ]) {
      expect(pegs, hasLength(OnionSkinSettings.maxPegs));
      final shown = [for (final peg in pegs.take(4)) peg.opacity];
      expect(shown.first, first);
      for (var at = 1; at < 4; at += 1) {
        expect(shown[at], closeTo(shown[at - 1] - first / 8, 1e-9));
      }
      expect(pegs.skip(4).any((peg) => peg.shows), isFalse);
    }
    final plans = planOnionSkin(
      layer: layer,
      frameIndex: 4,
      settings: defaults,
    );
    // After B: the linked A, the empty cell at 7 — a step spent —, then C.
    expect(plans.map((p) => p.frameId.value), ['a', 'c', 'a']);
    expect(
      [for (final plan in plans) (plan.opacity * 1000).round()],
      [400, 225, 300],
    );
  });

  test('🚨each side\'s nearest drawing lies over its farther ones', () {
    final row = Layer(
      id: const LayerId('row'),
      name: 'Row',
      frames: [for (final id in 'abcde'.split('')) frame(id)],
      timeline: {
        for (final (at, id) in 'abcde'.split('').indexed)
          at: TimelineExposure.drawing(FrameId(id), length: 1),
      },
    );
    final plans = planOnionSkin(
      layer: row,
      frameIndex: 2,
      settings: const OnionSkinSettings(),
    );
    expect(plans.map((plan) => plan.frameId.value), ['a', 'b', 'e', 'd']);
  });

  test('a peg that comes on past the last still shows', () {
    expect(
      const OnionPeg.fading(0.4, away: OnionSkinSettings.maxPegs - 1).shows,
      isTrue,
    );
  });

  test('🚨a file keeps the pegs it was saved with: one saved with one '
      'drawing each way opens with one, and a short list adds none; a file '
      'of no pegs takes the defaults', () {
    const saved = OnionSkinSettings(
      beforePegs: [OnionPeg(opacity: 0.4)],
      afterPegs: [OnionPeg(opacity: 0.3)],
    );
    final read = OnionSkinSettings.fromJson(saved.toJson());
    for (final (pegs, first) in [
      (read.beforePegs, 0.4),
      (read.afterPegs, 0.3),
    ]) {
      expect(
        [for (final peg in pegs) peg.opacity],
        [first, 0, 0, 0, 0, 0, 0, 0],
      );
    }
    expect(OnionSkinSettings.fromJson(const {}), const OnionSkinSettings());
  });
}
