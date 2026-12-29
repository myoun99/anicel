import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): 「셀안에 별개로
/// 레이어 두자는것도 직관적이고 마음에들어」.
void main() {
  const half = (
    opacity: 0.5,
    blendMode: LayerBlendMode.normal,
    isVisible: true,
    clipsToBelow: false,
    layerColor: null,
  );
  const red = (
    opacity: 1.0,
    blendMode: LayerBlendMode.normal,
    isVisible: true,
    clipsToBelow: false,
    layerColor: LayerColor(main: 0xFFFF0000),
  );
  final folded = CelLayers(
    nodes: [
      const CelLayer(number: 2),
      CelFolder(
        nodes: [
          CelLayer.first,
          CelFolder(nodes: const [CelLayer(number: 5)]),
        ],
      ),
      const CelLayer(number: 4, name: 'line'),
    ],
  );
  Frame cel(String id, {CelLayers? layers}) =>
      Frame(id: FrameId(id), duration: 1, layers: layers);

  group('🎯a picture is named by its cel and which layer it is', () {
    final cels = [
      const FrameId('a'),
      const FrameId(''),
      FrameId.read(41),
      FrameId.sheetPage(3),
      FrameId.mirror(under: const LayerId('m'), base: FrameId.read(7)),
    ];

    test('it is spelled, and read back as itself', () {
      for (final cel in cels) {
        for (final number in [1, 2, 13]) {
          final picture = PictureId.at(cel, number);
          expect(PictureId.read(picture.spelling), picture);
          expect(picture.cel, cel);
          expect(picture.number, number);
        }
      }
    });

    test('the first is the cel\'s very name', () {
      for (final cel in cels) {
        expect(PictureId.at(cel, 1), PictureId.first(cel));
        expect(PictureId.at(cel, 1).spelling, cel.spelling);
      }
    });

    test('no two are one, and none past the first reads as a cel', () {
      final spelled = {
        for (final cel in cels)
          for (final number in [1, 2, 13]) PictureId.at(cel, number).spelling,
      };
      expect(spelled, hasLength(cels.length * 3));
      expect(
        PictureId.at(cels.first, 2),
        isNot(PictureId.first(FrameId.read(
          PictureId.at(cels.first, 2).spelling,
        ))),
      );
    });

    test('a copy of the cel holds it under its own name, at its number', () {
      expect(
        PictureId.at(cels.first, 4).of(cels.last),
        PictureId.at(cels.last, 4),
      );
    });

    test('a name with no number is refused', () {
      final broken = PictureId.at(
        cels.first,
        2,
      ).spelling.replaceFirst('2', '');
      expect(() => PictureId.read(broken), throwsFormatException);
    });
  });

  group('🎯a cel of one plain layer', () {
    test('is every cel made before, and holds nothing for it', () {
      final plain = cel('a');
      expect(plain.layers, CelLayers.plain);
      expect(plain.debugHoldsRareFields, isFalse);
      final told = cel('a', layers: CelLayers(nodes: const [CelLayer.first]));
      expect(told.debugHoldsRareFields, isFalse);
      expect(told, plain);
    });

    test('becomes one again when given the plain back', () {
      final back = cel('a', layers: folded).copyWith(layers: CelLayers.plain);
      expect(back, cel('a'));
      expect(back.debugHoldsRareFields, isFalse);
    });

    test('is not one that lays its layer otherwise, or made more', () {
      for (final layers in [
        CelLayers(nodes: const [CelLayer(number: 1, laying: half)]),
        CelLayers(nodes: const [CelLayer(number: 1, name: 'line')]),
        CelLayers(nodes: const [CelLayer(number: 2)]),
        CelLayers(nodes: const [CelLayer.first], laying: half),
        CelLayers(nodes: const [CelLayer(number: 1, laying: red)]),
        CelLayers(nodes: const [CelLayer.first], made: 2),
        CelLayers(nodes: const []),
      ]) {
        expect(layers.isPlain, isFalse, reason: '$layers');
        expect(cel('a', layers: layers).layers, layers);
        expect(cel('a', layers: layers), isNot(cel('a')), reason: '$layers');
      }
    });
  });

  test('🎯its pictures are its layers\', the lowest first, out of the '
      'folders they stand in', () {
    expect(picturesOf(cel('a', layers: folded)), [
      for (final number in [2, 1, 5, 4])
        PictureId.at(const FrameId('a'), number),
    ]);
  });

  test('🎯what it is told keeps its layers, and its copies hold their own', () {
    final layered = cel('a', layers: folded);
    expect(layered.copyWith(name: '3').layers, folded);
    expect(
      picturesOf(layered.copyWith(id: const FrameId('b'))).first,
      PictureId.at(const FrameId('b'), 2),
    );
  });

  group('🎯hung in a cel that stays', () {
    Layer rowOf(List<Frame> cels) => Layer(
      id: const LayerId('row'),
      name: 'A',
      frames: cels,
      timeline: const {},
    );

    test('the layers come, and the cel, its name and its neighbours stay', () {
      final row = rowOf([cel('a').copyWith(name: '1'), cel('b')]);
      final hung = rowWithLayersHung(row, {const FrameId('a'): folded});
      expect(hung.frames.first, row.frames.first.copyWith(layers: folded));
      expect(hung.frames.last, same(row.frames.last));
    });

    test('the next is numbered past every one either held', () {
      final five = CelLayers(nodes: const [CelLayer.first], made: 5);
      final row = rowOf([cel('a', layers: folded.numberedPast(five))]);
      expect(folded.made, 5, reason: '전제: the highest number it holds');
      final nine = CelLayers(nodes: const [CelLayer.first], made: 9);
      for (final (held, given, made) in [
        (nine, folded, 9),
        (folded, nine, 9),
        (folded, CelLayers.plain, 5),
      ]) {
        final after = rowWithLayersHung(
          rowOf([cel('a', layers: held)]),
          {const FrameId('a'): given},
        ).frames.single.layers;
        expect(after.nodes, given.nodes);
        expect(after.made, made);
      }
      expect(row.frames.single.layers.made, 5);
    });

    test('a row it changes nothing of is the very row', () {
      final row = rowOf([cel('a'), cel('b', layers: folded)]);
      expect(
        rowWithLayersHung(row, {
          const FrameId('a'): CelLayers.plain,
          const FrameId('b'): folded,
          const FrameId('elsewhere'): folded,
        }),
        same(row),
      );
    });
  });

  test('a cel no row lists is the one picture it is named by', () {
    expect(picturesOfCelOn(null, const FrameId('a')), [
      const PictureId.first(FrameId('a')),
    ]);
  });
}
