import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart'
    show rederiveRunBehaviors;
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_se_window.dart';
import 'package:anicel/src/models/transform_track.dart';

import '../helpers/run_edge_fixtures.dart';

/// I-227: a track's own rows CUT OUT to a window of its frames — a cut split
/// out to a project of its own takes the track's SE rows, its effects and
/// its transitions over the cut's media range, frame 0 the range's first.
///
/// 🗣️I-227-Q5 (유저 2026-12-16 → b): 「창 끝에서 자름 — 창 양 끝에 키,
/// 창 밖 키는 버림」, an eased way the edge cuts measured for the value it
/// moved. Each lane below is read frame by frame over the window, on the
/// track and on the cut out.
void main() {
  // The window: frames 12 to 40 of the track, 28 frames.
  const window = TrackSeWindow(cutStartFrame: 12, cutDurationFrames: 28);

  var minted = 0;
  FrameId mint() => FrameId('minted-${minted++}');

  Layer seRow({
    Map<int, TimelineExposure> timeline = const {},
    List<String> sounds = const [],
    TransformTrack? transform,
    SeSound? sound,
    SeNameTag? nameTag,
    List<LayerEffect> effects = const [],
  }) => Layer(
    id: const LayerId('se-1'),
    name: 'S1',
    kind: LayerKind.se,
    frames: [for (final id in sounds) Frame(id: FrameId(id), duration: 1)],
    timeline: timeline,
    audioClips: [
      for (final id in sounds)
        AudioClip(
          filePath: 'C:/snd/$id.wav',
          frameId: FrameId(id),
          offsetFrames: 3,
        ),
    ],
    transformTrack: transform,
    seSound: sound ?? const SeSound(),
    seNameTag: nameTag,
    effects: effects,
  );

  TimelineExposure block(String id, int length) =>
      TimelineExposure.drawing(FrameId(id), length: length);

  ({Object? frame, int? length}) shape(TimelineExposure exposure) =>
      (frame: exposure.frameId?.value, length: exposure.length);

  Map<Object, int> offsets(Layer row) => {
    for (final clip in row.audioClips) clip.frameId.value: clip.offsetFrames,
  };

  group('a sound the window\'s ends cut keeps the part inside, as tape', () {
    test('one inside rides; one across the head starts at 0 playing from '
        'where frame 12 heard it; one across the tail stops at the end; one '
        'outside goes with its instance and its clip', () {
      final out = window.cutOut(
        seRow(
          sounds: ['before', 'head', 'inside', 'tail', 'after'],
          timeline: {
            0: block('before', 6),
            8: block('head', 12),
            25: block('inside', 5),
            35: block('tail', 15),
            52: block('after', 8),
          },
        ),
        newFrameId: mint,
      );

      expect(out.timeline.map((frame, e) => MapEntry(frame, shape(e))), {
        0: (frame: 'head', length: 8),
        13: (frame: 'inside', length: 5),
        23: (frame: 'tail', length: 5),
      });
      expect(out.frames.map((frame) => frame.id.value), [
        'head',
        'inside',
        'tail',
      ]);
      expect(
        offsets(out),
        {'head': 3 + 4, 'inside': 3, 'tail': 3},
        reason: 'the head\'s sound starts the 4 frames it lost further in',
      );
    });

    test('a sound across both ends keeps the window\'s 28 frames of it', () {
      final out = window.cutOut(
        seRow(sounds: ['long'], timeline: {5: block('long', 40)}),
        newFrameId: mint,
      );

      expect(out.timeline.map((frame, e) => MapEntry(frame, shape(e))), {
        0: (frame: 'long', length: 28),
      });
      expect(offsets(out), {'long': 3 + 7});
    });

    test('a sound shared with another block gives its cut part an instance '
        'of its own, so the other plays as it did', () {
      final out = window.cutOut(
        seRow(
          sounds: ['step'],
          timeline: {4: block('step', 12), 20: block('step', 4)},
        ),
        newFrameId: mint,
      );

      final head = out.timeline[0]!.frameId!;
      expect(head, isNot(const FrameId('step')));
      expect(out.timeline[8]!.frameId, const FrameId('step'));
      expect(offsets(out), {'step': 3, head.value: 3 + 8});
      expect(out.frames.map((frame) => frame.id), [
        const FrameId('step'),
        head,
      ]);
    });

    test('an edge\'s ghost is left out — it is derived again where the row '
        'lands', () {
      final out = window.cutOut(
        seRow(
          sounds: ['held'],
          timeline: {
            14: block('held', 4),
            18: const TimelineExposure.drawing(
              FrameId('held'),
              length: 6,
              ghostOf: endHoldGhost,
            ),
          },
        ),
        newFrameId: mint,
      );

      expect(out.timeline.map((frame, e) => MapEntry(frame, shape(e))), {
        2: (frame: 'held', length: 4),
      });
    });
  });

  /// The widest [local] — a lane cut out — moved from what [global] showed,
  /// over every frame of the window.
  double widestMove<T>(
    PropertyTrack<T> global,
    PropertyTrack<T> local,
    KeyValueSpace<T> space,
    double Function(T a, T b) apart,
  ) {
    var widest = 0.0;
    for (var frame = 0; frame < window.cutDurationFrames; frame += 1) {
      T shown(PropertyTrack<T> keys, int at) => keys.resolveAt(
        frameIndex: at,
        orElse: () => throw StateError('a lane with keys'),
        space: space,
      );
      final moved = apart(
        shown(global, window.toGlobalFrame(frame)),
        shown(local, frame),
      );
      widest = moved > widest ? moved : widest;
    }
    return widest;
  }

  double number(double a, double b) => (a - b).abs();

  double place(CanvasPoint a, CanvasPoint b) =>
      (a.x - b.x).abs() > (a.y - b.y).abs()
      ? (a.x - b.x).abs()
      : (a.y - b.y).abs();

  void expectEveryKeyInside(PropertyTrack<Object?> local) => expect(
    local.keys.keys,
    everyElement(inInclusiveRange(0, window.cutDurationFrames - 1)),
  );

  group('🗣️I-227-Q5 b: every lane keeps the window\'s keys, an edge keyed '
      'at what it showed, and every frame shows what it showed', () {
    test('an EASED way each edge cuts is cut to its half inside', () {
      final rotation = PropertyTrack<double>(
        keys: {
          0: const PropertyKey(0, outgoing: EaseSide()),
          30: const PropertyKey(
            90,
            incoming: EaseSide(),
            outgoing: EaseSide(influence: 0.5),
          ),
          50: const PropertyKey(0, incoming: EaseSide(influence: 0.8)),
        },
      );
      final out = window
          .cutOut(
            seRow(transform: TransformTrack.empty().copyWith(rotation: rotation)),
            newFrameId: mint,
          )
          .transformTrack
          .rotation;

      expect(out.keys.keys, [0, 18, 27]);
      expect(
        widestMove(rotation, out, doubleKeySpace, number),
        lessThanOrEqualTo(1e-6 * 90),
      );
    });

    test('a way the window cuts at both ends is cut to its middle', () {
      final opacity = PropertyTrack<double>(
        keys: {
          4: const PropertyKey(0.1, outgoing: EaseSide(speed: 0.02)),
          48: const PropertyKey(0.9, incoming: EaseSide(influence: 0.6)),
        },
      );
      final out = window
          .cutOut(
            seRow(transform: TransformTrack.empty().copyWith(opacity: opacity)),
            newFrameId: mint,
          )
          .transformTrack
          .opacity;

      expect(out.keys.keys, [0, 27]);
      expect(
        widestMove(opacity, out, doubleKeySpace, number),
        lessThanOrEqualTo(1e-6),
      );
    });

    test('a key on the window\'s first frame whose AUTO sides read the key '
        'before it keeps the sides it was read with', () {
      final rotation = PropertyTrack<double>(
        keys: {
          6: const PropertyKey(0),
          12: const PropertyKey(
            40,
            incoming: KeySide.auto,
            outgoing: KeySide.auto,
          ),
          24: const PropertyKey(10, incoming: KeySide.auto),
        },
      );
      final out = window
          .cutOut(
            seRow(transform: TransformTrack.empty().copyWith(rotation: rotation)),
            newFrameId: mint,
          )
          .transformTrack
          .rotation;

      expect(out.keys.keys, [0, 12]);
      expect(
        widestMove(rotation, out, doubleKeySpace, number),
        lessThanOrEqualTo(1e-6 * 40),
      );
    });

    // The key before the window's first frame shows that frame's very value,
    // so clearing the frames before it moves no side and no path — and
    // dropping it does: the first key's AUTO side and path read no key
    // before it any more, unless they are kept as they were read.
    test('…and where the key before it shows the very value the first '
        'frame does, its AUTO side and path are kept as they were read', () {
      final rotation = PropertyTrack<double>(
        keys: {
          11: const PropertyKey(40),
          12: const PropertyKey(40, outgoing: KeySide.auto),
          24: const PropertyKey(10, incoming: KeySide.auto),
          30: const PropertyKey(-20),
        },
      );
      final position = PropertyTrack<CanvasPoint>(
        keys: {
          11: PropertyKey(CanvasPoint(x: 0, y: 0)),
          12: PropertyKey(CanvasPoint(x: 0, y: 0), path: KeyPath.auto),
          24: PropertyKey(CanvasPoint(x: 100, y: 50), path: KeyPath.auto),
          30: PropertyKey(CanvasPoint(x: 150, y: 0), path: KeyPath.auto),
        },
      );
      final out = window
          .cutOut(
            seRow(
              transform: TransformTrack.empty().copyWith(
                rotation: rotation,
                position: position,
              ),
            ),
            newFrameId: mint,
          )
          .transformTrack;

      expect(out.rotation.keys.keys, [0, 12, 18]);
      expect(
        widestMove(rotation, out.rotation, doubleKeySpace, number),
        lessThanOrEqualTo(1e-6 * 40),
      );
      expect(out.position.keys.keys, [0, 12, 18]);
      expect(
        widestMove(position, out.position, pathKeySpace, place),
        lessThanOrEqualTo(1e-2),
      );
    });

    test('a Position walking an AUTO path keeps its path through the '
        'window', () {
      PropertyKey<CanvasPoint> at(double x, double y) =>
          PropertyKey(CanvasPoint(x: x, y: y), path: KeyPath.auto);
      final position = PropertyTrack<CanvasPoint>(
        keys: {4: at(0, 0), 20: at(100, 50), 36: at(200, 0), 48: at(300, 80)},
      );
      final out = window
          .cutOut(
            seRow(transform: TransformTrack.empty().copyWith(position: position)),
            newFrameId: mint,
          )
          .transformTrack
          .position;

      expectEveryKeyInside(out);
      expect(
        widestMove(position, out, pathKeySpace, place),
        lessThanOrEqualTo(1e-2),
      );
    });

    test('a Position told apart keeps each half\'s way through the window, '
        'and an unkeyed half stays unkeyed', () {
      final x = PropertyTrack<double>(
        keys: {
          4: const PropertyKey(0.0, outgoing: EaseSide(influence: 0.6)),
          48: const PropertyKey(300.0, incoming: EaseSide(influence: 0.2)),
        },
      );
      final out = window
          .cutOut(
            seRow(
              transform: TransformTrack.empty().withPositionHalves((
                x: x,
                y: PropertyTrack.empty(),
              )),
            ),
            newFrameId: mint,
          )
          .transformTrack
          .halves!;

      expectEveryKeyInside(out.x);
      expect(
        widestMove(x, out.x, doubleKeySpace, number),
        lessThanOrEqualTo(1e-2),
      );
      expect(out.y.isEmpty, isTrue);
    });

    test('the sound\'s Volume and Pan, and the name tag\'s members', () {
      final volume = PropertyTrack<double>(
        keys: {
          4: const PropertyKey(0.2),
          20: const PropertyKey(1.5),
          44: const PropertyKey(0.5),
        },
      );
      final pan = PropertyTrack<double>(keys: {2: const PropertyKey(-1)});
      final size = PropertyTrack<double>(
        keys: {
          10: const PropertyKey(12, outgoing: EaseSide()),
          41: const PropertyKey(30, incoming: EaseSide()),
        },
      );
      final bold = PropertyTrack<bool>(
        keys: {
          0: const PropertyKey(true),
          30: const PropertyKey(false),
          45: const PropertyKey(true),
        },
      );
      final ink = PropertyTrack<int>(
        keys: {
          8: const PropertyKey(0xFF000000),
          44: const PropertyKey(0xFFFFFFFF),
        },
      );
      final out = window.cutOut(
        seRow(
          sound: SeSound(volume: volume, pan: pan),
          nameTag: SeNameTag(
            track: SeNameTagTrack(fontSize: size, bold: bold, nameInk: ink),
          ),
        ),
        newFrameId: mint,
      );
      final tag = out.seNameTag!.track!;

      for (final lane in [out.seSound.volume, out.seSound.pan, tag.fontSize]) {
        expectEveryKeyInside(lane);
      }
      expect(out.seSound.pan.keys.keys, [0], reason: 'held from before it');
      expect(
        widestMove(volume, out.seSound.volume, doubleKeySpace, number),
        lessThanOrEqualTo(1e-6 * 1.5),
      );
      expect(widestMove(pan, out.seSound.pan, doubleKeySpace, number), 0);
      expect(
        widestMove(size, tag.fontSize, doubleKeySpace, number),
        lessThanOrEqualTo(1e-6 * 30),
      );
      expect(tag.bold.keys.keys, [0, 18, 27], reason: 'a key at each end');
      expect(
        widestMove(bold, tag.bold, boolHoldKeySpace, (a, b) => a == b ? 0 : 1),
        0,
      );
      expectEveryKeyInside(tag.nameInk);
      expect(
        widestMove(
          ink,
          tag.nameInk,
          argbKeySpace,
          (a, b) => a == b ? 0.0 : 1.0,
        ),
        0,
        reason: 'a colour rounded on its way is keyed on each frame it must',
      );

      final volumeAlone = window
          .cutOut(seRow(sound: SeSound(volume: volume)), newFrameId: mint)
          .seSound
          .volume;
      expectEveryKeyInside(volumeAlone);
      expect(
        widestMove(volume, volumeAlone, doubleKeySpace, number),
        lessThanOrEqualTo(1e-6 * 1.5),
        reason: 'a Volume keyed with no Pan is cut all the same',
      );
    });

    test('an effect\'s parameter, on a row and on the track itself', () {
      final blurriness = PropertyTrack<double>(
        keys: {
          2: const PropertyKey(0, outgoing: EaseSide()),
          22: const PropertyKey(30, incoming: EaseSide()),
          60: const PropertyKey(5),
        },
      );
      final blur = LayerEffect(
        id: const EffectId('fx-1'),
        kind: EffectKind.blur,
        parameters: {'blurriness': EffectParameter(track: blurriness)},
      );
      PropertyTrack<double> blurrinessOf(List<LayerEffect> effects) =>
          effects.single.parameters['blurriness']!.track;

      for (final out in [
        window.cutOut(seRow(effects: [blur]), newFrameId: mint).effects,
        window.cutOutEffects([blur]),
      ]) {
        expectEveryKeyInside(blurrinessOf(out));
        expect(
          widestMove(blurriness, blurrinessOf(out), doubleKeySpace, number),
          lessThanOrEqualTo(1e-6 * 30),
        );
      }
    });

    test('a mask\'s corners, and what it is drawn as', () {
      MaskPath corners(double reach) => MaskPath([
        CanvasPoint(x: -0.5, y: -0.5),
        CanvasPoint(x: reach, y: -0.5),
        CanvasPoint(x: 0, y: 0.5),
      ]);
      final path = PropertyTrack<DrawnValue>.empty()
          .withKey(4, corners(0))
          .withKey(50, corners(0.46));
      final mask = LayerEffect(
        id: const EffectId('fx-mask'),
        kind: EffectKind.mask,
        drawn: MaskShape.polygon,
        handDrawn: {maskPathId: path},
      );
      double second(LayerEffect effect, double frame) => (drawnAt(
        effect,
        effect.specOf(maskPathId)!,
        frame,
      ) as MaskPath).points[1].x;

      for (final out in [
        window.cutOut(seRow(effects: [mask]), newFrameId: mint).effects,
        window.cutOutEffects([mask]),
      ]) {
        expect(out.single.drawn, MaskShape.polygon);
        expectEveryKeyInside(out.single.handDrawn[maskPathId]!);
        for (var frame = 0; frame < 28; frame += 1) {
          expect(
            second(out.single, frame.toDouble()),
            closeTo(second(mask, frame + 12.0), 1e-6),
            reason: 'frame $frame',
          );
        }
      }
    });

    test('a lane keyed only inside the window keeps its very keys', () {
      final rotation = PropertyTrack<double>(
        keys: {
          14: const PropertyKey(5, outgoing: EaseSide()),
          30: const PropertyKey(9, incoming: KeySide.auto),
        },
      );
      final out = window
          .cutOut(
            seRow(transform: TransformTrack.empty().copyWith(rotation: rotation)),
            newFrameId: mint,
          )
          .transformTrack
          .rotation;

      expect(out.keys, {2: rotation.keys[14], 18: rotation.keys[30]});
    });
  });

  test('a track\'s own rows laid on another track: its SE rows cut out with '
      'their ghosts derived again for the cut drawn there, its spans on '
      'that track\'s transition row, its chain, its switch and twirls', () {
    final held = Layer(
      id: const LayerId('se-1'),
      name: 'S1',
      kind: LayerKind.se,
      frames: [Frame(id: const FrameId('held'), duration: 1)],
      timeline: {
        14: const TimelineExposure.drawing(
          FrameId('held'),
          length: 2,
          endEdge: holdMark,
        ),
      },
    );
    final blur = LayerEffect(
      id: const EffectId('fx-1'),
      kind: EffectKind.blur,
      parameters: {
        'blurriness': EffectParameter(
          track: PropertyTrack<double>(
            keys: {2: const PropertyKey(0), 60: const PropertyKey(30)},
          ),
        ),
      },
    );
    final bare = Track(
      id: const TrackId('v'),
      name: 'V',
      cuts: const [],
      seLayers: [rederiveRunBehaviors(held, drawnFrameCount: 60)],
      effects: [blur],
      fxEnabled: false,
      lanesExpanded: true,
      expandedLaneGroups: const {'fx-1'},
    );
    expect(
      bare.seLayers.single.timeline[16]?.length,
      44,
      reason: '⛔premise: held to the track\'s frame 60',
    );
    final source = bare.copyWith(
      transitionLayer: bare.transitionLayer.copyWith(
        instructions: {
          12: const InstructionEvent(instructionId: 'ol', length: 8),
          36: const InstructionEvent(instructionId: 'ol', length: 8),
        },
      ),
    );
    final into = Track(id: const TrackId('n'), name: 'N', cuts: const []);

    final out = window.trackCutOut(
      source,
      into: into,
      drawnFrameCount: 10,
      newFrameId: mint,
    );

    expect(out.id, into.id);
    final timeline = out.seLayers.single.timeline;
    expect(timeline.keys, [2, 4]);
    expect(timeline[4]!.ghostOf, endHoldGhost);
    expect(
      timeline[4]!.length,
      6,
      reason: 'held to the frame the cut there is drawn to, not the track\'s',
    );
    expect(out.transitionLayer.id, into.transitionLayer.id);
    expect(out.transitionLayer.instructions, {
      0: const InstructionEvent(instructionId: 'ol', length: 8),
    });
    expect(out.effects, window.cutOutEffects([blur]));
    expect(out.fxEnabled, isFalse);
    expect(out.lanesExpanded, isTrue);
    expect(out.expandedLaneGroups, {'fx-1'});
  });

  test('a transition span stands in the window when it stands wholly in it '
      '— on its frames; one its ends cut is left out', () {
    InstructionEvent span(int length) =>
        InstructionEvent(instructionId: 'ol', length: length);

    expect(
      window.cutOutSpans({
        2: span(4),
        8: span(6),
        12: span(8),
        30: span(10),
        36: span(8),
        44: span(4),
      }),
      {0: span(8), 18: span(10)},
    );
  });
}
