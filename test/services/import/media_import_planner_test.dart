import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import '../../helpers/reference_to.dart';

/// The pure import planner: sequence folding and the invariants the models
/// enforce downstream.
void main() {
  ImportIdMint mint() {
    var layers = 0;
    var frames = 0;
    var cuts = 0;
    return ImportIdMint(
      nextLayerId: () => LayerId('layer-${++layers}'),
      nextFrameId: (layerId) => FrameId('${layerId.value}-cel-${++frames}'),
      nextCutId: () => CutId('cut-${++cuts}'),
    );
  }

  test('planSequenceLayer folds consecutive duplicates into held exposure '
      'and every bake names its SOURCE frame index (not the bake ordinal)',
      () {
    final plan = planSequenceLayer(
      sourceFiles: List<String>.filled(5, 'anim.gif'),
      // A, A, B, C, C — twos with a single in the middle.
      frameFingerprints: const ['A', 'A', 'B', 'C', 'C'],
      displayName: 'anim.gif',
      cutId: const CutId('cut-1'),
      mint: mint(),
    );

    expect(plan.layer.frames, hasLength(3), reason: '5 frames → 3 cels');
    expect(plan.layer.timeline.keys, [0, 2, 3]);
    expect(plan.layer.timeline[0]!.length, 2);
    expect(plan.layer.timeline[2]!.length, 1);
    expect(plan.layer.timeline[3]!.length, 2);
    expect(
      plan.bakes.map((b) => b.sourceFrameIndex),
      [0, 2, 3],
      reason: 'the bake list is compressed — the index must survive it',
    );
    expect(plan.assets, isEmpty, reason: 'no file was named to register');
  });

  // I-76: a numbered run names its cels by their numbers, as the cut folder
  // does — a folded duplicate keeps the first one's.
  test('planSequenceLayer names each cel by its position\'s name', () {
    final plan = planSequenceLayer(
      sourceFiles: const ['A1.png', 'A2.png', 'A3a.png'],
      frameFingerprints: const ['A', 'A', 'B'],
      displayName: 'A',
      cutId: const CutId('cut-1'),
      mint: mint(),
      frameNames: const ['1', '2', '3a'],
    );

    expect([for (final frame in plan.layer.frames) frame.name], ['1', '3a']);
    expect(
      plan.bakes.map((bake) => bake.sourceFile),
      ['A1.png', 'A3a.png'],
      reason: 'each cel bakes from its own file',
    );
  });

  test('🚨a BAKED placement registers nothing — the pixels are the layer\'s '
      'own (F-282-Q6, 유저 2026-10-09: 구우면 풀에 안 남긴다)', () {
    // Baked = no reference handed in (I-68: the door makes one only for a
    // row that is to SHOW its file).
    final sequence = planSequenceLayer(
      sourceFiles: const ['C:/media/a.gif', 'C:/media/a.gif'],
      frameFingerprints: const ['A', 'B'],
      displayName: 'a.gif',
      cutId: const CutId('cut-1'),
      mint: mint(),
    );
    expect(
      sequence.layer.mediaReference,
      isNull,
      reason: 'baked: nothing points at the file',
    );
    expect(sequence.assets, isEmpty);

    final still = planStillImageLayer(
      sourceFile: 'C:/media/b.png',
      displayName: 'b.png',
      cutId: const CutId('cut-1'),
      duration: 24,
      reference: null,
      mint: mint(),
    );
    expect(still.layer.mediaReference, isNull);
    expect(still.assets, isEmpty);

    // ↩️「구워도 풀에 남음」 (09-11): both registered their file.
  });

  // 🗣️F-429: 「레이어 타입(이미지,애니메이션)으로서 지정가능하고 그게
  // 인식기준」 — the kind decides the shape, whatever file the row came from.
  test('a placement is a STILL when it is one picture, of a kind that holds '
      'one cel, placed as a layer of its own', () {
    expect(placesAStill(1, LayerKind.image, ontoFrames: false), isTrue);
    expect(placesAStill(1, LayerKind.animation, ontoFrames: false), isFalse);
    expect(placesAStill(2, LayerKind.image, ontoFrames: false), isFalse);
    expect(
      placesAStill(1, LayerKind.image, ontoFrames: true),
      isFalse,
      reason: 'a row\'s frames take cels — a still is ONE cell there',
    );
    expect(LayerKind.bornOfOnePicture, LayerKind.image);
  });

  test('the law: a placement registers when the layer draws from the file, '
      'or when a sound placed beside a baked picture still reads it', () {
    expect(placementRegisters(baked: false), isTrue);
    expect(placementRegisters(baked: true), isFalse);
    expect(placementRegisters(baked: true, soundReadsIt: true), isTrue);
    expect(placementRegisters(baked: false, soundReadsIt: true), isTrue);
  });

  test("a sequence in REFERENCE mode registers one asset with the FILE's "
      "frame count — not the span's — and stamps the layer reference", () {
    final reference = referenceTo('C:/media/a.gif');
    final plan = planSequenceLayer(
      sourceFiles: const ['a.gif', 'a.gif'],
      frameFingerprints: const ['A', 'B'],
      displayName: 'a.gif',
      cutId: const CutId('cut-1'),
      mint: mint(),
      reference: reference,
      frameCount: 5,
    );
    expect(
      plan.layer.mediaReference,
      same(reference),
      reason: 'the reference the door made — where it stands included',
    );
    expect(plan.assets.single.path, 'C:/media/a.gif');
    expect(
      plan.assets.single.frameCount,
      5,
      reason: 'two frames of a five-frame GIF placed: a preset spans the file',
    );
    expect(plan.assets.single.kind, MediaAssetKind.image);
    // ↩️And 「the fit it was placed with, the entry's placement default」.
    // A placement writes no preset: the entry starts where every placement
    // does (`MediaPreset`), and where this picture stands is the
    // reference's own pose, asserted above.
    expect(plan.assets.single.preset, const MediaPreset());
  });

  // I-68 「가」 (유저 2026-10-10): a row that shows its file says by cel
  // which picture of the FILE each is, so each can be laid again from it.
  test('🎯a row that shows its file says by cel which picture of the FILE '
      'each is — from the span\'s first, past a folded hold — and a baked '
      'one says nothing', () {
    List<int?> sequence({required bool shows}) => [
      for (final frame in planSequenceLayer(
        sourceFiles: List<String>.filled(5, 'C:/media/a.gif'),
        // A, A, B, C, C — from the file's frame 3 on.
        frameFingerprints: const ['A', 'A', 'B', 'C', 'C'],
        displayName: 'a.gif',
        cutId: const CutId('cut-1'),
        mint: mint(),
        reference: shows ? referenceTo('C:/media/a.gif') : null,
        firstPicture: 3,
      ).layer.frames)
        frame.filePicture,
    ];
    expect(sequence(shows: true), [3, 5, 6]);
    expect(sequence(shows: false), [null, null, null]);

    int? still({required bool shows}) => planStillImageLayer(
      sourceFile: 'C:/media/conte.pdf',
      displayName: 'conte.pdf',
      cutId: const CutId('cut-1'),
      duration: 24,
      reference: shows ? referenceTo('C:/media/conte.pdf') : null,
      mint: mint(),
      assetKind: MediaAssetKind.pdf,
      pageCount: 20,
      picture: 12,
    ).layer.frames.single.filePicture;
    expect(still(shows: true), 12, reason: 'page 13 of the conte');
    expect(still(shows: false), isNull);
  });

  test('a PDF plan (assetKind: pdf) registers pageCount instead of '
      'frameCount, on both the sequence and the still shapes', () {
    final sequence = planSequenceLayer(
      sourceFiles: List<String>.filled(3, 'C:/media/conte.pdf'),
      frameFingerprints: const [0, 1, 2],
      displayName: 'conte.pdf',
      cutId: const CutId('cut-1'),
      mint: mint(),
      reference: referenceTo('C:/media/conte.pdf'),
      assetKind: MediaAssetKind.pdf,
      pageCount: 3,
    );
    expect(sequence.assets.single.kind, MediaAssetKind.pdf);
    expect(sequence.assets.single.pageCount, 3);
    expect(sequence.assets.single.frameCount, isNull);
    expect(sequence.bakes, hasLength(3), reason: 'indexes never fold');

    final still = planStillImageLayer(
      sourceFile: 'C:/media/page.pdf',
      displayName: 'page.pdf',
      cutId: const CutId('cut-1'),
      duration: 24,
      reference: referenceTo('C:/media/page.pdf'),
      mint: mint(),
      assetKind: MediaAssetKind.pdf,
      pageCount: 1,
    );
    expect(still.assets.single.kind, MediaAssetKind.pdf);
    expect(still.assets.single.pageCount, 1);
  });
}
