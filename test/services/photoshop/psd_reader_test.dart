import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/srgb_byte.dart';
import 'package:anicel/src/services/photoshop/psd_pixels.dart';
import 'package:anicel/src/services/photoshop/psd_reader.dart';

import '../../helpers/psd_fixture.dart';

/// The document reader, exercised against documents the fixture BUILDS.
///
/// The builder moved to `test/helpers/psd_fixture.dart` when the expansion
/// tests needed the same documents; it explains there why these are built
/// rather than checked in as bytes.
void main() {
  group('signature', () {
    test('recognises a document and refuses anything else', () {
      expect(looksLikePsdBytes(buildPsd(width: 1, height: 1)), isTrue);
      expect(
        looksLikePsdBytes(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
        isFalse,
      );
      expect(looksLikePsdBytes(Uint8List(2)), isFalse);
    });

    test('a PNG handed to the reader is refused, not misread', () {
      expect(
        () => readPsdDocument(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0])),
        throwsFormatException,
      );
    });
  });

  group('composite', () {
    test('raw RGB arrives as opaque RGBA', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          compositePlanes: [
            Uint8List.fromList([10, 20, 30, 40]),
            Uint8List.fromList([50, 60, 70, 80]),
            Uint8List.fromList([90, 100, 110, 120]),
          ],
        ),
      );
      expect(document.width, 2);
      expect(document.height, 2);
      expect(document.colorMode, PsdColorMode.rgb);
      expect(document.composite, isNotNull);
      expect(document.composite!.sublist(0, 8), [
        10, 50, 90, 255, //
        20, 60, 100, 255,
      ]);
    });

    test('RLE and raw produce the same picture', () {
      final planes = [
        Uint8List.fromList([1, 2, 3, 4, 5, 6]),
        Uint8List.fromList([7, 8, 9, 10, 11, 12]),
        Uint8List.fromList([13, 14, 15, 16, 17, 18]),
      ];
      final raw = readPsdDocument(
        buildPsd(width: 3, height: 2, compositePlanes: planes),
      );
      final rle = readPsdDocument(
        buildPsd(
          width: 3,
          height: 2,
          compositePlanes: planes,
          rleComposite: true,
        ),
      );
      expect(rle.composite, raw.composite);
    });

    test('a fourth channel is transparency only when the file says so', () {
      final planes = [
        Uint8List.fromList([255, 255]),
        Uint8List.fromList([255, 255]),
        Uint8List.fromList([255, 255]),
        Uint8List.fromList([0, 128]),
      ];
      // No layer section: the spot-channel reading, so the picture is opaque.
      final opaque = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          channels: 4,
          compositePlanes: planes,
        ),
      );
      expect(opaque.composite![3], 255);
      expect(opaque.composite![7], 255);

      // A NEGATIVE layer count is Photoshop saying the first extra channel
      // IS the merged transparency. The count lives in the layer section,
      // so a document making that claim has one.
      final transparent = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          channels: 4,
          compositePlanes: planes,
          mergedAlpha: true,
          layers: [
            PsdTestLayer(
              name: 'only',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [255, 255, 255]),
              alpha: Uint8List.fromList([0, 128]),
            ),
          ],
        ),
      );
      expect(transparent.composite![3], 0);
      expect(transparent.composite![7], 128);
    });

    test('16-bit steps down to 8 and says so', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          depth: 16,
          compositePlanes: [
            Uint8List.fromList([0, 255]),
            Uint8List.fromList([64, 128]),
            Uint8List.fromList([32, 16]),
          ],
        ),
      );
      expect(document.composite!.sublist(0, 8), [
        0, 64, 32, 255, //
        255, 128, 16, 255,
      ]);
      expect(
        document.warnings.map((warning) => warning.english),
        contains('16-bit document stepped down to 8-bit.'),
      );
    });

    // 🧭관제 (gpu-export-path ③, 2026-11-05): NaN and −∞ 0, +∞ 255 — a
    // round of either used to throw and fail the whole import.
    test('🐞32-bit steps down to 8, cut at the ends, and a sample that is '
        'no number stands at the end it leans to', () {
      final values = [
        0.0,
        0.5,
        1.0,
        -0.25,
        1.5,
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ];
      final raw = ByteData(values.length * 4);
      for (final (index, value) in values.indexed) {
        raw.setFloat32(index * 4, value);
      }
      Uint8List eightBit({required bool colour}) {
        final samples = Uint8List(values.length);
        psdSamplesToEightBit(
          raw.buffer.asUint8List(),
          samples,
          depth: 32,
          colour: colour,
        );
        return samples;
      }

      expect(eightBit(colour: false), [0, 128, 255, 0, 255, 0, 255, 0]);
      expect(
        eightBit(colour: true),
        [0, 188, 255, 0, 255, 0, 255, 0],
        reason: 'a colour of 32 bits is light, a mask a share',
      );
    });

    test('grayscale fills all three channels', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          channels: 1,
          mode: PsdColorMode.grayscale.code,
          compositePlanes: [
            Uint8List.fromList([12, 200]),
          ],
        ),
      );
      expect(document.composite, [12, 12, 12, 255, 200, 200, 200, 255]);
    });

    test('CMYK converts and warns rather than refusing', () {
      // Photoshop stores CMYK inverted: 255 is no ink. Pure cyan is then
      // c=0, m=y=k=255.
      final document = readPsdDocument(
        buildPsd(
          width: 1,
          height: 1,
          channels: 4,
          mode: PsdColorMode.cmyk.code,
          compositePlanes: [
            Uint8List.fromList([0]),
            Uint8List.fromList([255]),
            Uint8List.fromList([255]),
            Uint8List.fromList([255]),
          ],
        ),
      );
      expect(document.composite!.sublist(0, 4), [0, 255, 255, 255]);
      expect(
        document.warnings.any((warning) => warning.english.startsWith('CMYK')),
        isTrue,
      );
    });

    // One table of row lengths stands in front of EVERY channel's rows,
    // those nobody reads too.
    for (final psb in [false, true]) {
      for (final channels in [3, 4, 5]) {
        for (final clear in [false, true]) {
          final form = psb ? 'psb' : 'psd';
          final fourth = clear ? 'its transparency' : 'not its own';
          test('PackBits: a $form of $channels channels, a fourth $fourth', () {
            final planes = [
              for (var i = 0; i < channels; i += 1)
                Uint8List.fromList([
                  for (var at = 0; at < 15; at += 1) at * 3 + i * 50 + 1,
                ]),
            ];
            final document = readPsdDocument(
              buildPsd(
                width: 5,
                height: 3,
                channels: channels,
                psb: psb,
                rleComposite: true,
                mergedAlpha: clear,
                compositePlanes: planes,
                layers: [
                  PsdTestLayer(
                    name: 'only',
                    left: 0,
                    top: 0,
                    right: 1,
                    bottom: 1,
                    planes: psdSolidPlanes(1, 1, [4, 5, 6]),
                  ),
                ],
              ),
            );
            expect(document.composite, [
              for (var at = 0; at < 15; at += 1) ...[
                for (final plane in planes.take(3)) plane[at],
                if (clear && channels > 3) planes[3][at] else 255,
              ],
            ]);
          });
        }
      }
    }

    test('a picture short of its colours is none', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          channels: 2,
          compositePlanes: [Uint8List(2), Uint8List(2)],
        ),
      );
      expect(document.composite, isNull);
    });

    test('a bitmap\'s set bit is ink', () {
      final document = readPsdDocument(
        buildPsd(
          width: 10,
          height: 2,
          channels: 1,
          depth: 1,
          mode: PsdColorMode.bitmap.code,
          compositePlanes: [
            Uint8List.fromList([0x81, 0x40, 0x00, 0x80]),
          ],
        ),
      );
      final ink = {(0, 0), (7, 0), (9, 0), (8, 1)};
      expect(document.composite, [
        for (var y = 0; y < 2; y += 1)
          for (var x = 0; x < 10; x += 1) ...[
            for (var i = 0; i < 3; i += 1)
              if (ink.contains((x, y))) 0 else 255,
            255,
          ],
      ]);
    });

    test('a merged picture the file breaks off in, or packs as nobody does, '
        'stops nobody who does not ask for it', () {
      final whole = buildPsd(
        width: 2,
        height: 2,
        rleComposite: true,
        compositePlanes: psdSolidPlanes(2, 2, [1, 2, 3]),
        layers: [
          PsdTestLayer(
            name: 'only',
            left: 0,
            top: 0,
            right: 2,
            bottom: 2,
            planes: psdSolidPlanes(2, 2, [4, 5, 6]),
          ),
        ],
      );
      // Six lengths of two bytes, then six rows of one packet of two: 3.
      final compression = whole.length - 6 * 3 - 6 * 2 - 2;
      expect(whole[compression + 1], 1, reason: '⛔premise');
      Uint8List cut(int end) => Uint8List.sublistView(whole, 0, end);
      PsdDocument read(Uint8List bytes) {
        final document = readPsdDocument(bytes);
        expect(document.layers.single.pixels!.take(4), [4, 5, 6, 255]);
        return document;
      }

      expect(read(whole).composite!.take(4), [1, 2, 3, 255]);
      for (final none in [
        cut(compression),
        cut(compression + 1),
        cut(compression + 5),
        Uint8List.fromList(whole)..[compression + 1] = 9,
      ]) {
        expect(read(none).composite, isNull);
      }
      final short = read(cut(whole.length - 1));
      expect(() => short.composite, throwsFormatException);
    });
  });

  group('layers', () {
    test('bounds, name, opacity, visibility and blend come through', () {
      final document = readPsdDocument(
        buildPsd(
          width: 4,
          height: 4,
          layers: [
            PsdTestLayer(
              name: 'BG',
              left: 1,
              top: 2,
              right: 3,
              bottom: 4,
              opacity: 128,
              hidden: true,
              blend: 'mul ',
              planes: psdSolidPlanes(2, 2, [10, 20, 30]),
            ),
          ],
        ),
      );
      expect(document.layers, hasLength(1));
      final layer = document.layers.single;
      expect(layer.name, 'BG');
      expect(layer.left, 1);
      expect(layer.top, 2);
      expect(layer.width, 2);
      expect(layer.height, 2);
      expect(layer.opacity, 128);
      expect(layer.visible, isFalse);
      expect(layer.blendKey, 'mul ');
      expect(layer.hasPixels, isTrue);
      expect(layer.pixels!.sublist(0, 4), [10, 20, 30, 255]);
    });

    test('the unicode name wins over the truncated Pascal one', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            PsdTestLayer(
              name: 'ascii-only',
              unicodeName: '原画A',
              left: 0,
              top: 0,
              right: 2,
              bottom: 2,
              planes: psdSolidPlanes(2, 2, [1, 2, 3]),
            ),
          ],
        ),
      );
      expect(document.layers.single.name, '原画A');
    });

    test('alpha rides in on channel -1', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          layers: [
            PsdTestLayer(
              name: 'a',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [200, 200, 200]),
              alpha: Uint8List.fromList([255, 0]),
            ),
          ],
        ),
      );
      final pixels = document.layers.single.pixels!;
      expect(pixels[3], 255);
      expect(pixels[7], 0);
    });

    test('a group is a folder row above the members it brackets', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            PsdTestLayer(
              name: '</Layer group>',
              left: 0,
              top: 0,
              right: 0,
              bottom: 0,
              sectionType: 3,
              planes: const [],
            ),
            PsdTestLayer(
              name: 'inside',
              left: 0,
              top: 0,
              right: 2,
              bottom: 2,
              planes: psdSolidPlanes(2, 2, [9, 9, 9]),
            ),
            PsdTestLayer(
              name: 'BOOK',
              left: 0,
              top: 0,
              right: 0,
              bottom: 0,
              sectionType: 1,
              blend: 'pass',
              planes: const [],
            ),
          ],
        ),
      );
      expect(
        document.layers.map((layer) => layer.role).toList(),
        [PsdLayerRole.groupClose, PsdLayerRole.raster, PsdLayerRole.groupOpen],
      );
      expect(document.layers.last.name, 'BOOK');
      expect(document.layers.last.isPassThrough, isTrue);
      expect(document.layers.last.hasPixels, isFalse);
    });

    test('a folder Photoshop shows closed comes back closed — an open one '
        'open (F-306)', () {
      PsdTestLayer row(String name, int section) => PsdTestLayer(
        name: name,
        left: 0,
        top: 0,
        right: 0,
        bottom: 0,
        sectionType: section,
        planes: const [],
      );
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            row('</Layer group>', 3),
            row('open', 1),
            row('</Layer group>', 3),
            row('closed', 2),
          ],
        ),
      );
      expect(
        [for (final layer in document.layers) (layer.role, layer.collapsed)],
        [
          (PsdLayerRole.groupClose, false),
          (PsdLayerRole.groupOpen, false),
          (PsdLayerRole.groupClose, false),
          (PsdLayerRole.groupOpen, true),
        ],
      );
    });

    test('layer effects that are on are said — off at the master switch, or '
        'every effect off, they are not (F-306)', () {
      PsdTestLayer layer(String name, List<int>? effects) => PsdTestLayer(
        name: name,
        left: 0,
        top: 0,
        right: 2,
        bottom: 2,
        planes: psdSolidPlanes(2, 2, [9, 9, 9]),
        effects: effects,
      );
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            layer('none', null),
            layer('shadow', psdEffects()),
            layer('master off', psdEffects(master: false)),
            layer(
              'all off',
              psdEffects(effects: const {'DrSh': false, 'FrFX': false}),
            ),
            layer(
              'one of two',
              psdEffects(effects: const {'DrSh': false, 'FrFX': true}),
            ),
            // A block that cannot be followed: said rather than lost.
            layer('unreadable', const [0, 0, 0, 0, 0, 0, 0, 9]),
          ],
        ),
      );
      expect(
        {
          for (final layer in document.layers)
            layer.name: layer.hasLayerEffects,
        },
        {
          'none': false,
          'shadow': true,
          'master off': false,
          'all off': false,
          'one of two': true,
          'unreadable': true,
        },
      );
      expect(
        document.layers.every((layer) => layer.hasPixels),
        isTrue,
        reason: 'the walk past the blocks did not lose its place',
      );
    });

    test('the legacy effects block counts only where no newer one speaks', () {
      PsdTestLayer layer(String name, {List<int>? effects}) => PsdTestLayer(
        name: name,
        left: 0,
        top: 0,
        right: 2,
        bottom: 2,
        planes: psdSolidPlanes(2, 2, [9, 9, 9]),
        effects: effects,
        legacyEffects: true,
      );
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            layer('legacy alone'),
            layer('newer says off', effects: psdEffects(master: false)),
          ],
        ),
      );
      expect(
        [for (final layer in document.layers) layer.hasLayerEffects],
        [true, false],
      );
    });

    test('a lock the Layers panel set (`lspf`) is read — any of them; none '
        'set is no lock (보드 the-clip-import-leaves-masks-and-locks-'
        'unsaid)', () {
      PsdTestLayer layer(String name, int? protection) => PsdTestLayer(
        name: name,
        left: 0,
        top: 0,
        right: 2,
        bottom: 2,
        planes: psdSolidPlanes(2, 2, [9, 9, 9]),
        protection: protection,
      );
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            layer('no block', null),
            layer('none set', 0),
            layer('transparency', 0x01),
            layer('all', 0x80000000),
          ],
        ),
      );
      expect(
        [for (final layer in document.layers) layer.locked],
        [false, false, true, true],
      );
      expect(
        document.layers.every((layer) => layer.hasPixels),
        isTrue,
        reason: 'the walk past the block did not lose its place',
      );
    });

    test('an adjustment layer is named rather than mistaken for a picture', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            PsdTestLayer(
              name: 'Curves 1',
              left: 0,
              top: 0,
              right: 0,
              bottom: 0,
              adjustment: 'curv',
              planes: const [],
            ),
          ],
        ),
      );
      expect(document.layers.single.adjustmentKey, 'curv');
      expect(document.layers.single.hasPixels, isFalse);
    });

    test('clipping is carried', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            PsdTestLayer(
              name: 'colour',
              left: 0,
              top: 0,
              right: 2,
              bottom: 2,
              clipping: true,
              planes: psdSolidPlanes(2, 2, [1, 1, 1]),
            ),
          ],
        ),
      );
      expect(document.layers.single.clipping, isTrue);
    });

    test('zip-compressed channels read the same as raw ones', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            PsdTestLayer(
              name: 'zipped',
              left: 0,
              top: 0,
              right: 2,
              bottom: 2,
              compression: 2,
              planes: [
                Uint8List.fromList([1, 2, 3, 4]),
                Uint8List.fromList([5, 6, 7, 8]),
                Uint8List.fromList([9, 10, 11, 12]),
              ],
            ),
          ],
        ),
      );
      expect(document.layers.single.pixels!.sublist(0, 8), [
        1, 5, 9, 255, //
        2, 6, 10, 255,
      ]);
    });

    test('layers can be skipped when only the picture is wanted', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 2,
          layers: [
            PsdTestLayer(
              name: 'a',
              left: 0,
              top: 0,
              right: 2,
              bottom: 2,
              planes: psdSolidPlanes(2, 2, [1, 2, 3]),
            ),
          ],
          compositePlanes: [Uint8List(4), Uint8List(4), Uint8List(4)],
        ),
        withLayers: false,
      );
      expect(document.layers, isEmpty);
      expect(document.composite, isNotNull);
    });
  });

  /// 🐞H72 (검증/메인PC 2027-01-02): none of Photoshop's 16-bit files had a
  /// layer to bring in. It keeps those of a document deeper than 8 bits in a
  /// block of the document's own, their place left empty.
  group('a document deeper than 8 bits', () {
    for (final depth in [16, 32]) {
      for (final psb in [false, true]) {
        test('$depth bits${psb ? ', a large one' : ''}: every layer, as the '
            'same layers of 8 are', () {
          PsdDocument at(int depth, {int compression = 0}) => readPsdDocument(
            buildPsd(
              width: 6,
              height: 4,
              depth: depth,
              psb: psb,
              layers: [
                PsdTestLayer(
                  name: 'under',
                  left: 0,
                  top: 0,
                  right: 6,
                  bottom: 4,
                  planes: psdSolidPlanes(6, 4, [10, 20, 30]),
                  compression: compression,
                ),
                PsdTestLayer(
                  name: 'over',
                  unicodeName: '위',
                  left: 1,
                  top: 1,
                  right: 4,
                  bottom: 3,
                  planes: [
                    Uint8List.fromList([255, 0, 128, 40, 50, 60]),
                    Uint8List.fromList([1, 2, 3, 4, 5, 6]),
                    Uint8List.fromList([90, 80, 70, 60, 50, 40]),
                  ],
                  alpha: Uint8List.fromList([255, 128, 64, 32, 16, 0]),
                  opacity: 77,
                  hidden: true,
                  blend: 'mul ',
                  compression: compression,
                ),
              ],
              compositePlanes: psdSolidPlanes(6, 4, [1, 2, 3]),
            ),
          );
          List<Object?> read(PsdDocument document, {bool light = false}) => [
            for (final layer in document.layers)
              (
                layer.name,
                (layer.left, layer.top, layer.width, layer.height),
                (layer.opacity, layer.visible, layer.blendKey),
                [
                  for (final (i, sample) in layer.pixels!.indexed)
                    if (light && i % 4 != 3)
                      srgbByteOf(sample / 255)
                    else
                      sample,
                ].join(','),
              ),
          ];
          final shallow = read(at(8), light: depth == 32);

          expect(shallow, hasLength(2), reason: '⛔premise');
          for (final compression in [0, 1, 2, 3]) {
            expect(
              read(at(depth, compression: compression)),
              shallow,
              reason: 'compression $compression',
            );
          }
        });
      }
    }

    test('its merged picture is transparent where its layers say so, and '
        'where the document does', () {
      PsdDocument flat({required bool says}) => readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          channels: 4,
          depth: 16,
          saysMergedAlpha: says,
          compositePlanes: [
            for (final sample in [9, 8, 7, 100])
              Uint8List.fromList([sample, sample]),
          ],
        ),
      );
      final layered = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          channels: 4,
          depth: 16,
          mergedAlpha: true,
          layers: [
            PsdTestLayer(
              name: 'ink',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [9, 8, 7]),
            ),
          ],
          compositePlanes: [
            for (final sample in [9, 8, 7, 100])
              Uint8List.fromList([sample, sample]),
          ],
        ),
      );

      expect(layered.composite!.take(4), [9, 8, 7, 100]);
      expect(layered.layers.single.name, 'ink');
      expect(flat(says: true).composite!.take(4), [9, 8, 7, 100]);
      expect(flat(says: true).layers, isEmpty);
      expect(flat(says: false).composite!.take(4), [9, 8, 7, 255]);
    });
  });

  group('layer masks', () {
    test('a mask multiplies into alpha', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          layers: [
            PsdTestLayer(
              name: 'masked',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [255, 255, 255]),
              mask: PsdTestMask(
                left: 0,
                top: 0,
                right: 2,
                bottom: 1,
                samples: Uint8List.fromList([255, 0]),
              ),
            ),
          ],
        ),
      );
      final pixels = document.layers.single.pixels!;
      expect(pixels[3], 255);
      expect(pixels[7], 0);
    });

    test('a DISABLED mask is left alone', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          layers: [
            PsdTestLayer(
              name: 'masked',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [255, 255, 255]),
              mask: PsdTestMask(
                left: 0,
                top: 0,
                right: 2,
                bottom: 1,
                samples: Uint8List.fromList([255, 0]),
                disabled: true,
              ),
            ),
          ],
        ),
      );
      expect(document.layers.single.pixels![7], 255);
    });

    test('outside the mask rectangle the default colour rules', () {
      // The mask covers only the left pixel; its default is black, so the
      // right pixel is hidden even though no mask sample describes it.
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          layers: [
            PsdTestLayer(
              name: 'masked',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [255, 255, 255]),
              mask: PsdTestMask(
                left: 0,
                top: 0,
                right: 1,
                bottom: 1,
                samples: Uint8List.fromList([255]),
                defaultColor: 0,
              ),
            ),
          ],
        ),
      );
      final pixels = document.layers.single.pixels!;
      expect(pixels[3], 255);
      expect(pixels[7], 0);
    });

    // A mask that is on but holds no plane — its rectangle empty — was
    // baked through nothing: the layer keeps its pixels as they are, and
    // is said to have left its mask behind, as a group's is (a mutant run
    // on 2026-11-16 found no pin said so).
    test('a mask that is on with no plane is said to be left behind', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          layers: [
            PsdTestLayer(
              name: 'masked',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [255, 255, 255]),
              mask: PsdTestMask(
                left: 0,
                top: 0,
                right: 0,
                bottom: 0,
                samples: Uint8List(0),
                defaultColor: 0,
              ),
            ),
          ],
        ),
      );
      final layer = document.layers.single;
      expect(layer.hasUnbakedMask, isTrue);
      expect(layer.pixels!.sublist(0, 8), List.filled(8, 255));
    });

    test('a mask that is on and that no pixels were baked through — a '
        'group\'s — is said to be left behind; a baked one, and one '
        'switched off, are not (보드 the-clip-import-leaves-masks-and-locks-'
        'unsaid)', () {
      PsdTestMask mask({bool disabled = false}) => PsdTestMask(
        left: 0,
        top: 0,
        right: 2,
        bottom: 1,
        samples: Uint8List.fromList([255, 0]),
        disabled: disabled,
      );
      PsdTestLayer raster(String name, PsdTestMask mask) => PsdTestLayer(
        name: name,
        left: 0,
        top: 0,
        right: 2,
        bottom: 1,
        planes: psdSolidPlanes(2, 1, [255, 255, 255]),
        mask: mask,
      );
      PsdTestLayer group(String name, int section, {PsdTestMask? mask}) =>
          PsdTestLayer(
            name: name,
            left: 0,
            top: 0,
            right: 0,
            bottom: 0,
            planes: const [],
            sectionType: section,
            mask: mask,
          );
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          layers: [
            group('</Layer group>', 3),
            raster('baked', mask()),
            raster('off', mask(disabled: true)),
            group('group', 1, mask: mask()),
            group('</Layer group>', 3),
            group('group off', 1, mask: mask(disabled: true)),
          ],
        ),
      );
      expect(
        [
          for (final layer in document.layers)
            (layer.name, layer.hasUnbakedMask),
        ],
        [
          ('</Layer group>', false),
          ('baked', false),
          ('off', false),
          ('group', true),
          ('</Layer group>', false),
          ('group off', false),
        ],
      );
      expect(document.layers[1].pixels![7], 0, reason: 'baked, as before');
    });
  });

  group('psb', () {
    test('the large format reads through the same path', () {
      final document = readPsdDocument(
        buildPsd(
          width: 2,
          height: 1,
          psb: true,
          layers: [
            PsdTestLayer(
              name: 'big',
              left: 0,
              top: 0,
              right: 2,
              bottom: 1,
              planes: psdSolidPlanes(2, 1, [7, 8, 9]),
            ),
          ],
          compositePlanes: [
            Uint8List.fromList([7, 7]),
            Uint8List.fromList([8, 8]),
            Uint8List.fromList([9, 9]),
          ],
        ),
      );
      expect(document.isPsb, isTrue);
      expect(document.layers.single.name, 'big');
      expect(document.layers.single.pixels!.sublist(0, 4), [7, 8, 9, 255]);
      expect(document.composite!.sublist(0, 4), [7, 8, 9, 255]);
    });
  });
}
