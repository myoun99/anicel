import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/fx_plugins/device_fx_binding.dart';

import '../helpers/a_plugin_that_shifts.dart';

/// A RIPPLE AND WAVES RUN ON WHILE THEIR LANES STAND STILL
/// ([EffectKind.running]) — by the project's seconds, as After Effects' run
/// (검증/메인PC 2026-12-24, on what-moves-the-pixels-joins-the-fx-list): the
/// speed at a frame times all the time up to it, back from its phase.
void main() {
  const second = ProjectFrameRate.fps24;

  LayerEffect waves(
    Map<String, EffectParameter> lanes, {
    EffectKind kind = EffectKind.waveWarp,
    FxBasis basis = FxBasis.frame,
  }) => LayerEffect(
    id: const EffectId('e'),
    kind: kind,
    basis: basis,
    parameters: lanes,
  );

  ResolvedLayerEffect at(
    LayerEffect effect,
    int frame, {
    ProjectFrameRate rate = second,
    SplayTreeMap<int, TimelineExposure>? blocks,
  }) => sampleLayerEffectAt(
    effect,
    frameIndex: frame,
    blocks: blocks,
    worn: null,
  ).onTheClock(rate);

  test('waves go a turn a second at a speed of one, which they are added at, '
      'and rings run out from their middle', () {
    final wave = waves({'wavePhase': EffectParameter(value: 100)});
    expect(at(wave, 0).parameter('wavePhase'), 100);
    expect(at(wave, 6).parameter('wavePhase'), 100 - 512);
    expect(at(wave, 48).parameter('wavePhase'), 100 - 4096);
    expect(at(wave, -6).parameter('wavePhase'), 100 + 512);
    final rings = waves({
      'rippleRadius': EffectParameter(value: 40),
      'ripplePhase': EffectParameter(value: 30),
      'rippleSpeed': EffectParameter(value: -5),
    }, kind: EffectKind.ripple);
    expect(at(rings, 3).parameter('ripplePhase'), 30 + 5 * 45);
    expect(at(rings, 3).parameter('rippleRadius'), 40);
  });

  test('a second is the project\'s, of the frames it is told by', () {
    final wave = waves({});
    expect(
      at(wave, 24, rate: const ProjectFrameRate.ntsc(24))
          .parameter('wavePhase'),
      closeTo(-2048 * 1.001, 1e-9),
    );
    expect(
      at(wave, 24, rate: const ProjectFrameRate.integer(12))
          .parameter('wavePhase'),
      -4096,
    );
  });

  test('a speed holds from its key to the next, and past it all the time so '
      'far goes at the new one', () {
    final wave = waves({
      'waveSpeed': EffectParameter(
        track: PropertyTrack<double>(
          keys: {
            0: const PropertyKey<double>(1),
            24: const PropertyKey<double>(3),
          },
        ),
      ),
    });
    expect(at(wave, 12).parameter('wavePhase'), -1024);
    expect(at(wave, 24).parameter('wavePhase'), -3 * 2048);
    for (final kind in EffectKind.values) {
      if (kind.running case final running?) {
        final speed = kind.parameterSpec(running.speed)!;
        expect(speed.keyExit, same(KeyExit.hold), reason: '$kind');
        expect(kind.parameterSpec(running.phase)!.keyExit, isNull);
      }
    }
  });

  test('two frames it stands alike at are one sample — at no speed any two, '
      'and none till its second is told', () {
    LayerEffect runs(double speed) =>
        waves({'waveSpeed': EffectParameter(value: speed)});
    expect(at(runs(0), 3), at(runs(0), 9));
    expect(at(runs(1), 3), isNot(at(runs(1), 9)));
    expect(at(runs(1), 0), at(runs(0), 9));
    ResolvedLayerEffect untold(int frame) => sampleLayerEffectAt(
      runs(1),
      frameIndex: frame,
      blocks: null,
      worn: null,
    );
    expect(untold(3), isNot(untold(9)));
  });

  test('read by its row\'s blocks it stands through each', () {
    final blocks = SplayTreeMap<int, TimelineExposure>.of({
      for (final (at, cel) in const [(0, 'a'), (4, 'b')])
        at: TimelineExposure.drawing(FrameId(cel), length: 4),
    });
    final wave = waves({}, basis: FxBasis.block);
    double phase(int frame) =>
        at(wave, frame, blocks: blocks).parameter('wavePhase');
    expect(phase(3), 0);
    expect(phase(4), -2048 * 4 / 24);
    expect(phase(7), phase(4));
  });

  test('a route that knows the project runs a chain on by it, and hands back '
      'one nothing runs on in as it is', () {
    final cut = Cut(
      id: const CutId('cut'),
      name: 'c1',
      layers: const [],
      duration: 24,
      canvasSize: const CanvasSize(width: 16, height: 9),
    );
    BitmapSurface? none(_, _) => null;
    final bind = deviceFxBinding(
      runnerFor: (_) => null,
      frameRate: second,
      surfaceOf: none,
    );
    List<ResolvedLayerEffect> chain(List<LayerEffect> effects) =>
        resolveLayerEffectsAt(
          effects: effects,
          frameIndex: 6,
          blocks: null,
          worn: null,
        );
    final blur = waves(
      {'blurriness': EffectParameter(value: 4)},
      kind: EffectKind.blur,
    );
    final still = chain([blur, waves({'waveSpeed': EffectParameter()})]);
    expect(bind(still, cut: cut, frameIndex: 6), same(still));
    final run = bind(chain([blur, waves({})]), cut: cut, frameIndex: 6);
    expect(run.first, still.first);
    expect(run.last.parameter('wavePhase'), -512);

    final device = deviceFxBinding(
      runnerFor: (_) => ShiftingFxPlugin(by: 1),
      frameRate: second,
      surfaceOf: none,
    );
    final beside = device(
      chain([
        LayerEffect.defaults(
          id: const EffectId('p'),
          kind: EffectKind.plugin,
          plugin: shiftingFxPluginDescription,
        ),
        waves({}),
      ]),
      cut: cut,
      frameIndex: 6,
    );
    expect(beside.first.run, isNotNull);
    expect(
      beside.last.parameter('wavePhase'),
      -512,
      reason: 'beside a plug-in the device runs too',
    );
  });
}
