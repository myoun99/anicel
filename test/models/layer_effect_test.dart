import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';

void main() {
  LayerEffect blur({double blurriness = 0, double dimensions = 0}) => LayerEffect(
    id: const EffectId('e-blur'),
    kind: EffectKind.blur,
    parameters: {
      'blurriness': EffectParameter(value: blurriness),
      'blurDimensions': EffectParameter(value: dimensions),
    },
  );

  group('the parameter shape', () {
    test('an unkeyed parameter answers its static value at every frame', () {
      final parameter = EffectParameter(value: 12);
      expect(parameter.isAnimated, isFalse);
      expect(parameter.resolveAt(0), 12);
      expect(parameter.resolveAt(999), 12);
    });

    test('keys WIN over the static value and interpolate between them', () {
      final parameter = EffectParameter(
        value: 99,
        track: PropertyTrack<double>(
          keys: {
            0: const PropertyKey<double>(0),
            10: const PropertyKey<double>(20),
          },
        ),
      );
      expect(parameter.isAnimated, isTrue);
      expect(parameter.resolveAt(0), 0);
      expect(parameter.resolveAt(5), 10);
      expect(parameter.resolveAt(10), 20);
      expect(parameter.resolveAt(50), 20, reason: 'past the last key it holds');
    });

    test('a HOLD key freezes until the next one', () {
      final parameter = EffectParameter(
        track: PropertyTrack<double>(
          keys: {
            0: const PropertyKey<double>(
              4,
              outgoing: KeyExit.hold,
            ),
            10: const PropertyKey<double>(20),
          },
        ),
      );
      expect(parameter.resolveAt(9), 4);
      expect(parameter.resolveAt(10), 20);
    });

    test('a menu is made with its words, or not at all', () {
      // A menu with no words has nothing to show for its value — the lane
      // reads `choices[value]` (I-132-Q6).
      expect(
        () => EffectParameterSpec(
          id: 'p',
          label: 'P',
          defaultValue: 0,
          minimum: 0,
          maximum: 1,
          unit: EffectParameterUnit.choice,
        ),
        throwsAssertionError,
      );
    });
  });

  group('LayerEffect.defaults', () {
    test(
      'every parameter starts at its spec default, so adding a filter is a '
      'no-op',
      () {
        for (final kind in effectKindsAddedAlone) {
          final effect = LayerEffect.defaults(
            id: const EffectId('e1'),
            kind: kind,
          );
          for (final spec in kind.parameters) {
            expect(effect.parameterOf(spec.id).value, spec.defaultValue);
          }
          // A filter changes no pixel until a value moves; a kind whose
          // defaults change pixels changes them as it is added — a cel
          // number added writes the number (I-65), a colour key added
          // keys, as AE's does (I-226-Q5), and a tint, a fill and a glow
          // added are AE's too. A mask added is not drawn yet
          // (fx-masks-and-mattes, 🗣️유저 2026-12-17: 「작성버튼 누르면 …
          // 마스크 작성」) and cuts nothing till it is.
          expect(
            resolveLayerEffectsAt(
              effects: [effect],
              frameIndex: 0,
              blocks: null,
              worn: null,
            ),
            kind.changesNothingAtItsDefaults || kind == EffectKind.mask
                ? isEmpty
                : hasLength(1),
            reason: 'a fresh $kind',
          );
        }
        expect(
          [
            for (final kind in effectKindsAddedAlone)
              if (!kind.changesNothingAtItsDefaults) kind,
          ],
          [
            EffectKind.blackAndWhite,
            EffectKind.changeToColor,
            EffectKind.gradientMap,
            EffectKind.invert,
            EffectKind.solidComposite,
            EffectKind.photoFilter,
            EffectKind.tint,
            EffectKind.tritone,
            EffectKind.bulge,
            EffectKind.magnify,
            EffectKind.mirror,
            EffectKind.turbulentDisplace,
            EffectKind.warp,
            EffectKind.waveWarp,
            EffectKind.fourColorGradient,
            EffectKind.beam,
            EffectKind.cellPattern,
            EffectKind.checkerboard,
            EffectKind.circle,
            EffectKind.ellipse,
            EffectKind.fill,
            EffectKind.focusLines,
            EffectKind.gradientRamp,
            EffectKind.grid,
            EffectKind.speedLines,
            EffectKind.colorKey,
            EffectKind.lumaKey,
            EffectKind.unmult,
            EffectKind.mask,
            EffectKind.matteChoker,
            EffectKind.fractalNoise,
            EffectKind.bevelAlpha,
            EffectKind.bevelEdges,
            EffectKind.dropShadow,
            EffectKind.radialShadow,
            EffectKind.colorEmboss,
            EffectKind.emboss,
            EffectKind.findEdges,
            EffectKind.glow,
            EffectKind.halftone,
            EffectKind.mosaic,
            EffectKind.posterize,
            EffectKind.roughenEdges,
            EffectKind.threshold,
            EffectKind.vignette,
            EffectKind.celNumber,
          ],
        );
      },
    );

    // One that goes below it would be dropped there, and its other way with
    // it.
    test('no strength goes below nothing', () {
      for (final kind in EffectKind.values) {
        if (kind.strength case final strength?) {
          final spec = kind.parameters.singleWhere(
            (parameter) => parameter.id == strength,
          );
          expect(spec.minimum, greaterThanOrEqualTo(0), reason: kind.label);
        }
      }
    });

    test('only a plug-in and a camera lens blur run apart from their chain — '
        'each such step is a round of the plan of its own', () {
      expect(EffectKind.values.where((kind) => kind.runsApart), [
        EffectKind.cameraLensBlur,
        EffectKind.plugin,
      ]);
    });

    test('the constructor NORMALIZES to the kind\'s full spec set', () {
      final partial = LayerEffect(
        id: const EffectId('e1'),
        kind: EffectKind.hueSaturation,
        parameters: {
          'hue': EffectParameter(value: 30),
          // Not a hue/saturation parameter at all: dropped.
          'blurriness': EffectParameter(value: 9),
        },
      );
      expect(partial.parameters.keys, [
        'hue',
        'saturation',
        'lightness',
        effectOpacitySpec.id,
      ]);
      expect(partial.parameterOf('saturation').value, 0);
      // …which is what makes equality mean "the same pixels".
      expect(
        partial,
        LayerEffect(
          id: const EffectId('e1'),
          kind: EffectKind.hueSaturation,
          parameters: {
            'hue': EffectParameter(value: 30),
            'saturation': EffectParameter(value: 0),
            'lightness': EffectParameter(value: 0),
          },
        ),
      );
    });
  });

  test('every blur\'s Border Type is one menu, off as it is added', () {
    for (final kind in EffectKind.values) {
      if (kind.category == EffectCategory.blurAndSharpen &&
          kind.spreadsPixels &&
          // Halved again and again on the engine, what lies past the paper's
          // edge with it: mirrored or wrapped it would halve to another.
          kind != EffectKind.compoundBlur) {
        expect(
          kind.parameterSpec(blurEdgeSpec.id),
          blurEdgeSpec,
          reason: '$kind',
        );
      }
    }
    expect(blurEdgeSpec.defaultValue, 0);
  });

  group('resolveLayerEffectsAt', () {
    test('samples in list order and drops the no-ops', () {
      final resolved = resolveLayerEffectsAt(
        effects: [
          LayerEffect.defaults(
            id: const EffectId('a'),
            kind: EffectKind.brightnessContrast,
          ),
          blur(blurriness: 6, dimensions: 2),
        ],
        frameIndex: 0,
        blocks: null,
        worn: null,
      );
      expect(resolved, hasLength(1));
      expect(resolved.single.kind, EffectKind.blur);
      expect(resolved.single.parameter('blurriness'), 6);
      expect(resolved.single.parameter('blurDimensions'), 2);
    });

    test('a DISABLED effect resolves to nothing but keeps its keys', () {
      final disabled = blur(blurriness: 6).copyWith(enabled: false);
      expect(
        resolveLayerEffectsAt(
          effects: [disabled],
          frameIndex: 0,
          blocks: null,
          worn: null,
        ),
        isEmpty,
      );
      expect(disabled.parameterOf('blurriness').value, 6);
    });

    test('values clamp to the spec range', () {
      final wild = LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.brightnessContrast,
        parameters: {'brightness': EffectParameter(value: 5000)},
      );
      final resolved = resolveLayerEffectsAt(
        effects: [wild],
        frameIndex: 0,
        blocks: null,
        worn: null,
      );
      expect(resolved.single.parameter('brightness'), 100);
    });

    test('an animated parameter samples per frame — held frames differ', () {
      final animated = LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.blur,
        parameters: {
          'blurriness': EffectParameter(
            track: PropertyTrack<double>(
              keys: {
                0: const PropertyKey<double>(0),
                10: const PropertyKey<double>(10),
              },
            ),
          ),
        },
      );
      expect(
        resolveLayerEffectsAt(
          effects: [animated],
          frameIndex: 0,
          blocks: null,
          worn: null,
        ),
        isEmpty,
        reason: 'sampled at its default at frame 0 — nothing to paint',
      );
      expect(
        resolveLayerEffectsAt(
          effects: [animated],
          frameIndex: 5,
          blocks: null,
          worn: null,
        ).single.parameter('blurriness'),
        5,
      );
    });

    test('resolvedEffectsSpreadPixels only answers for a blur', () {
      final colour = LayerEffect(
        id: const EffectId('c'),
        kind: EffectKind.brightnessContrast,
        parameters: {'brightness': EffectParameter(value: 10)},
      );
      expect(
        resolvedEffectsSpreadPixels(
          resolveLayerEffectsAt(
            effects: [colour],
            frameIndex: 0,
            blocks: null,
            worn: null,
          ),
        ),
        isFalse,
      );
      expect(
        resolvedEffectsSpreadPixels(
          resolveLayerEffectsAt(
            effects: [blur(blurriness: 3)],
            frameIndex: 0,
            blocks: null,
            worn: null,
          ),
        ),
        isTrue,
      );
    });
  });

  group('JSON', () {
    test('a chain round-trips with keys, defaults and the enable switch', () {
      final effects = [
        LayerEffect(
          id: const EffectId('e-1'),
          kind: EffectKind.hueSaturation,
          enabled: false,
          parameters: {
            'hue': EffectParameter(
              value: 30,
              track: PropertyTrack<double>(
                keys: {
                  2: const PropertyKey<double>(
                    -10,
                    outgoing: KeyExit.hold,
                  ),
                },
              ),
            ),
          },
        ),
        blur(blurriness: 4),
      ];
      final layer = Layer(
        id: const LayerId('l1'),
        name: 'A',
        frames: const [],
        kind: LayerKind.animation,
        effects: effects,
      );
      final restored = Layer.fromJson(layer.toJson());
      expect(restored.effects, effects);
      expect(restored, layer);
      expect(restored.effects.first.enabled, isFalse);
      expect(
        restored.effects.first.parameterOf('hue').track.keyAt(2)!.outgoing,
        KeyExit.hold,
      );
    });

    test('an empty chain writes no key at all (old files read back equal)', () {
      final layer = Layer(
        id: const LayerId('l1'),
        name: 'A',
        frames: const [],
        kind: LayerKind.animation,
      );
      expect(layer.toJson().containsKey('effects'), isFalse);
      expect(Layer.fromJson(layer.toJson()).effects, isEmpty);
    });

    test('parameters sitting at their default are omitted from JSON', () {
      final json = LayerEffect.defaults(
        id: const EffectId('e'),
        kind: EffectKind.blur,
      ).toJson();
      expect(json['parameters'], isEmpty);
      // …and still load as full defaults.
      expect(LayerEffect.fromJson(json).parameterOf('blurDimensions').value, 0);
    });

    // I-65: a cel number's Position and Scale are keys of its own.
    test('a cel number round-trips where it stands; unkeyed, it writes no '
        'stand', () {
      final keyed = LayerEffect(
        id: const EffectId('n'),
        kind: EffectKind.celNumber,
        stand: TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>.empty().withKey(
            3,
            CanvasPoint(x: 10, y: 20),
          ),
          scale: PropertyTrack<CanvasPoint>.empty().withKey(
            0,
            CanvasPoint(x: 2, y: 2),
          ),
        ),
      );
      expect(LayerEffect.fromJson(keyed.toJson()), keyed);
      final bare = LayerEffect.defaults(
        id: const EffectId('n'),
        kind: EffectKind.celNumber,
      );
      expect(bare.toJson().containsKey('stand'), isFalse);
      expect(LayerEffect.fromJson(bare.toJson()), bare);
    });

    test('a kind that draws no picture of its own stands nowhere', () {
      final blurred = LayerEffect(
        id: const EffectId('b'),
        kind: EffectKind.blur,
        stand: TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>.empty().withKey(
            0,
            CanvasPoint(x: 1, y: 1),
          ),
        ),
      );
      expect(blurred.stand.isEmpty, isTrue);
      expect(blurred.toJson().containsKey('stand'), isFalse);
    });

    test('an unknown effect kind is kept as written, not a silent drop', () {
      // ↩️🗣️It was refused, and the whole file with it, till a newer
      // Anicel's file opened in an older one with what it could not read
      // left as warnings (유저 12-10, card
      // files-open-across-versions-from-the-public-release -Q3;
      // an_effect_of_a_kind_unread_stays_as_written_test.dart).
      final json = {'id': const EffectId('e').toJson(), 'kind': 'timeWarp'};
      final effect = LayerEffect.fromJson(json);

      expect(effect.kind, EffectKind.unread);
      expect(effect.toJson(), json);
    });
  });

  // ↩️A 'labels' group stood here pinning the 07-22 rule: ja localizes, the
  // other languages keep the shared English vocabulary. 유저 2026-09-15
  // (blend-mode-names-language-Q1: 「블렌드 모드도 모든 언어로 번역」)
  // reversed it for every name a model carries — the effect kinds' words live
  // in the string tables, and `model_vocabulary_speaks_every_language_test`
  // pins them in every language.

  group('layer equality', () {
    test('two layers differing only in an effect value are NOT equal', () {
      Layer withBlur(double radius) => Layer(
        id: const LayerId('l1'),
        name: 'A',
        frames: const [],
        effects: [blur(blurriness: radius)],
      );
      expect(withBlur(4) == withBlur(4), isTrue);
      expect(withBlur(4) == withBlur(5), isFalse);
      expect(withBlur(4).hashCode == withBlur(5).hashCode, isFalse);
    });
  });

  group('the kind predicate', () {
    test('a row authors an effect chain unless it has no picture to filter', () {
      // The camera is the frame rather than a thing inside it, and the
      // TRANSITION row is read-only notation on the track's axis — a grade
      // on a boundary annotation would have nothing to grade. A row of a
      // kind this build has no word for draws nothing here, and is only
      // deleted (🗣️-Q4 12-10, files-open-across-versions-from-the-public-
      // release).
      const chainless = {
        LayerKind.camera,
        LayerKind.transition,
        LayerKind.unread,
      };
      for (final kind in LayerKind.values) {
        expect(
          kind.hasLayerEffects,
          !chainless.contains(kind),
          reason: kind.name,
        );
      }
    });
  });
}
