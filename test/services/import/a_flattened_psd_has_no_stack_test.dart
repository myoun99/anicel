import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/services/import/psd_expand_import.dart';

import '../../helpers/psd_fixture.dart';

/// The pixel half of EXPAND — nothing named it (2026-09-05).
///
/// The plan half has its own test (`psd_layer_plan_test`); what is pinned
/// here is the entry's own decision: a FLATTENED document has no stack to
/// expand, and answering null is how the caller falls back to the MERGE
/// reading, which handles it perfectly well.
void main() {
  ImportIdMint mint() {
    var layers = 0;
    var frames = 0;
    return ImportIdMint(
      nextLayerId: () => LayerId('L${layers += 1}'),
      nextFrameId: (_) => FrameId('F${frames += 1}'),
      nextCutId: () => const CutId('C1'),
    );
  }

  Future<PsdExpansion?> expand(Uint8List bytes) => readPsdExpansion(
    bytes: bytes,
    displayName: 'take.psd',
    cutId: const CutId('c'),
    duration: 12,
    canvas: const CanvasSize(width: 64, height: 64),
    fit: MediaFitMode.contain,
    mint: mint(),
    newCut: false,
  );

  /// A valid 8BPS header with no layer section and no image data — what a
  /// flattened document looks like from here.
  Uint8List flattened() => Uint8List.fromList(const [
    0x38, 0x42, 0x50, 0x53, // 8BPS
    0x00, 0x01, // version 1
    0, 0, 0, 0, 0, 0, // reserved
    0x00, 0x03, // channels
    0, 0, 0, 1, // height
    0, 0, 0, 1, // width
    0x00, 0x08, // depth
    0x00, 0x03, // RGB
    0, 0, 0, 0, // colour mode data
    0, 0, 0, 0, // image resources
    0, 0, 0, 0, // layer and mask
  ]);

  test('🚨a FLATTENED document answers null — there is no stack to expand, '
      'and the MERGE reading handles it perfectly well', () async {
    expect(await expand(flattened()), isNull);
  });

  test('⛔bytes that are not a Photoshop file are refused rather than read '
      'as an empty stack', () async {
    await expectLater(
      expand(Uint8List.fromList([1, 2, 3, 4, 5, 6])),
      throwsA(isA<FormatException>()),
    );
  });

  // The other way about: a stack is not asked for the merged picture, which
  // MERGE lays — it was unpacked for nothing (card
  // a-layered-psd-is-unpacked-whole-before-it-is-cut). A merged picture
  // packed by no way there is would be told of, had it been read.
  test('a stack comes without its merged picture being read, saying once '
      'what its layers lost', () async {
    final layered = buildPsd(
      width: 4,
      height: 4,
      channels: 6,
      mode: 4,
      layers: [
        for (final name in ['ink', 'paint'])
          PsdTestLayer(
            name: name,
            left: 0,
            top: 0,
            right: 4,
            bottom: 4,
            planes: psdSolidPlanes(4, 4, [0, 255, 255, 255]),
          ),
      ],
    );
    final expansion = await expand(
      Uint8List.fromList([...layered, 0, 9, 0, 0]),
    );
    expect(expansion!.cels, hasLength(2));
    final said = [for (final warning in expansion.warnings) warning.key];
    expect(said, unorderedEquals(['psdExtraChannels', 'psdCmyk']));
  });
}
