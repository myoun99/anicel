import 'dart:collection' show MapBase;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';

void main() {
  test('a frame is found by its id — the first, were two to wear it — and '
      'none by an id no frame wears', () {
    final first = Frame(id: const FrameId('a'), duration: 1, name: 'first');
    final layer = _layer().copyWith(
      frames: [
        first,
        Frame(id: const FrameId('b'), duration: 1),
        Frame(id: const FrameId('a'), duration: 1, name: 'second'),
      ],
      timeline: const {},
    );
    expect(layer.frameById(const FrameId('a')), same(layer.frames.first));
    expect(layer.frameById(const FrameId('b')), same(layer.frames[1]));
    expect(layer.frameById(const FrameId('c')), isNull);
  });

  // 🔬a-storyboard-drag-asks-every-cut-at-every-step (2026-12-28): a film's
  // conte row is a layer of its thousands of blocks, made at every step.
  test('🚨a layer reads the timeline it is given once, and keeps one of its '
      'own in order', () {
    final given = _CountedTimeline({
      4: const TimelineExposure.drawing(FrameId('b'), length: 2),
      0: const TimelineExposure.drawing(FrameId('a'), length: 4),
    });
    final layer = Layer(
      id: const LayerId('l'),
      name: 'l',
      frames: [
        for (final id in ['a', 'b']) Frame(id: FrameId(id), duration: 1),
      ],
      timeline: given,
    );

    expect(given.walks, 1);
    expect(layer.timeline.keys, [0, 4]);
    given.of[9] = const TimelineExposure.drawing(FrameId('a'), length: 1);
    expect(layer.timeline.keys, [0, 4], reason: 'the map stays the caller\'s');
  });

  group('Layer.kind', () {
    test('defaults to animation kind', () {
      expect(_layer().kind, LayerKind.animation);
    });

    test('copyWith changes kind and preserves other fields', () {
      final layer = _layer();

      final storyboardLayer = layer.copyWith(kind: LayerKind.storyboard);

      expect(storyboardLayer.kind, LayerKind.storyboard);
      expect(storyboardLayer.id, layer.id);
      expect(storyboardLayer.name, layer.name);
      expect(storyboardLayer.frames, layer.frames);
      expect(storyboardLayer.timeline, layer.timeline);
      expect(storyboardLayer.isVisible, layer.isVisible);
      expect(storyboardLayer.opacity, layer.opacity);
    });

    test('equality and hashCode include kind', () {
      final animationLayer = _layer();
      final storyboardLayer = _layer(kind: LayerKind.storyboard);

      expect(storyboardLayer, isNot(animationLayer));
      expect(storyboardLayer.hashCode, isNot(animationLayer.hashCode));
      expect(
        storyboardLayer,
        animationLayer.copyWith(kind: LayerKind.storyboard),
      );
    });

    test('JSON round-trip preserves kind', () {
      final layer = _layer(kind: LayerKind.storyboard);

      final restoredLayer = Layer.fromJson(layer.toJson());

      expect(restoredLayer, layer);
      expect(restoredLayer.kind, LayerKind.storyboard);
      expect(layer.toJson()['kind'], 'storyboard');
    });

    test('old JSON without kind defaults to animation', () {
      final json = _layer(kind: LayerKind.storyboard).toJson()..remove('kind');

      final restoredLayer = Layer.fromJson(json);

      expect(restoredLayer.kind, LayerKind.animation);
    });

    // ↩️A kind it had no word for was refused, and the file with it, till
    // 🗣️-Q3 (12-10, files-open-across-versions-from-the-public-release):
    // 「남긴다」.
    test('a kind it has no word for is kept, and written back as it was '
        'read', () {
      final json = _layer().toJson()..['kind'] = 'panel';

      final kept = Layer.fromJson(json);

      expect(kept.kind, LayerKind.unread);
      expect(kept.toJson(), json);
    });
  });

  group('Layer.onTimesheet and Layer.mark', () {
    test('default to on-timesheet with no mark', () {
      final layer = _layer();

      expect(layer.onTimesheet, isTrue);
      expect(layer.mark, LayerMark.none);
    });

    test('copyWith changes the flags and preserves other fields', () {
      final layer = _layer();

      final updated = layer.copyWith(onTimesheet: false, mark: const LayerMark(process: LayerProcess.conte));

      expect(updated.onTimesheet, isFalse);
      expect(updated.mark, const LayerMark(process: LayerProcess.conte));
      expect(updated.id, layer.id);
      expect(updated.name, layer.name);
      expect(updated.frames, layer.frames);
      expect(updated.timeline, layer.timeline);
      expect(updated.kind, layer.kind);
    });

    test('equality and hashCode include both flags', () {
      final layer = _layer();

      expect(layer.copyWith(onTimesheet: false), isNot(layer));
      expect(layer.copyWith(mark: const LayerMark(process: LayerProcess.layout)), isNot(layer));
      expect(
        layer.copyWith(mark: const LayerMark(process: LayerProcess.layout)).hashCode,
        isNot(layer.hashCode),
      );
      expect(layer.copyWith(mark: const LayerMark(process: LayerProcess.layout)), _layer(mark: const LayerMark(process: LayerProcess.layout)));
    });

    test('JSON round-trip preserves both flags', () {
      final layer = _layer(mark: const LayerMark(process: LayerProcess.layout)).copyWith(onTimesheet: false);

      final restoredLayer = Layer.fromJson(layer.toJson());

      expect(restoredLayer, layer);
      expect(restoredLayer.onTimesheet, isFalse);
      expect(restoredLayer.mark, const LayerMark(process: LayerProcess.layout));
      expect(layer.toJson()['onTimesheet'], false);
      expect(layer.toJson()['mark'], {'process': 'layout'});
    });

    test('old JSON without the keys defaults to on-timesheet, no mark', () {
      final json = _layer().toJson()
        ..remove('onTimesheet')
        ..remove('mark');

      final restoredLayer = Layer.fromJson(json);

      expect(restoredLayer.onTimesheet, isTrue);
      expect(restoredLayer.mark, LayerMark.none);
    });

    test('a mark JSON this build does not know reads as NO label rather '
        'than refusing the project', () {
      // ⛔It used to throw, and that was right while a mark was one of eight
      // colour words: an unknown word meant a corrupt file. A mark is a
      // 공정/수정 pair now, and the shape a stored 'red' takes is not
      // corrupt — it is a project written before the colour label existed.
      //
      // 🚨Guessing a stage from a colour would INVENT data: a layer marked
      // "red" could have been any stage, so there is nothing to recover.
      // Refusing to open the project over a label would be worse than
      // opening it without one, which is what this does.
      for (final unknown in <Object>['magenta', 'red', 42]) {
        final json = _layer().toJson()..['mark'] = unknown;
        expect(
          Layer.fromJson(json).mark,
          LayerMark.none,
          reason: 'stored mark $unknown',
        );
      }
    });

    test('a mark whose stage this build knows survives, revise and all', () {
      final json = _layer().toJson()
        ..['mark'] = {'process': 'layout', 'revise': 'animation-director'};

      expect(
        Layer.fromJson(json).mark,
        const LayerMark(
          process: LayerProcess.layout,
          revise: LayerRevise.animationDirector,
        ),
      );
    });
  });

  test('Layer.clipsToBelow persists under its own key, and only when on '
      '(I-92)', () {
    final clipped = _layer().copyWith(clipsToBelow: true);

    expect(clipped.toJson()['clipToBelow'], true);
    expect(Layer.fromJson(clipped.toJson()).clipsToBelow, isTrue);
    expect(_layer().toJson().containsKey('clipToBelow'), isFalse);
    expect(Layer.fromJson(_layer().toJson()).clipsToBelow, isFalse);
  });

  test('the colour a row shows in goes into its file only where one was '
      'given, and is part of what makes the row (a-row-shows-in-one-colour)',
      () {
    const color = LayerColor(main: 0xFFFF0000, sub: 0xFF00FF00, isOn: false);
    final coloured = _layer().copyWith(layerColor: color);

    expect(Layer.fromJson(coloured.toJson()).layerColor, color);
    expect(_layer().toJson().containsKey('layerColor'), isFalse);
    expect(Layer.fromJson(_layer().toJson()).layerColor, isNull);
    expect(coloured, isNot(_layer()));
    expect(coloured.sameBesideTimeline(_layer()), isFalse);
    expect(coloured.copyWith(name: 'B').layerColor, color);
    expect(coloured.copyWith(layerColor: null).layerColor, isNull);
  });

  group('Layer.timeline', () {
    test('negative timeline indexes are rejected, in a sorted copy', () {
      // The same law PropertyTrack's keys wear (property_track_test): one
      // helper answers both since the round-8 audit (2026-09-06).
      expect(
        () => Layer(
          id: const LayerId('l'),
          name: 'L',
          frames: const [],
          timeline: {
            -1: const TimelineExposure.drawing(FrameId('f'), length: 1),
          },
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            'Timeline indexes must be non-negative.',
          ),
        ),
      );
      final layer = Layer(
        id: const LayerId('l'),
        name: 'L',
        frames: const [],
        timeline: {
          4: const TimelineExposure.drawing(FrameId('b'), length: 1),
          0: const TimelineExposure.drawing(FrameId('a'), length: 2),
        },
      );
      expect(layer.timeline.keys, [0, 4]);
    });
  });
}

Layer _layer({
  LayerKind kind = LayerKind.animation,
  LayerMark mark = LayerMark.none,
}) {
  return Layer(
    id: const LayerId('layer-1'),
    name: 'Line',
    frames: [
      Frame(id: const FrameId('frame-1'), duration: 2),
    ],
    isVisible: false,
    opacity: 0.5,
    kind: kind,
    mark: mark,
  );
}

/// A timeline that counts each walk of it.
class _CountedTimeline extends MapBase<int, TimelineExposure> {
  _CountedTimeline(this.of);

  final Map<int, TimelineExposure> of;
  int walks = 0;

  @override
  Iterable<int> get keys {
    walks += 1;
    return of.keys;
  }

  @override
  TimelineExposure? operator [](Object? key) => of[key];

  @override
  void operator []=(int key, TimelineExposure value) => of[key] = value;

  @override
  void clear() => of.clear();

  @override
  TimelineExposure? remove(Object? key) => of.remove(key);
}
