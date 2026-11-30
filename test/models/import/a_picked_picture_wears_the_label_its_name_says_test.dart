import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/import/cut_folder_parse.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';

/// 🗣️H96 (유저 2026-11-26): 「s를 작감으로 한다던가 우리가 알아낸 규칙으로
/// 기본값 지정시켜주도록. 생 기본은 라벨없음 그대로」 — a picked picture's
/// label is what its folder's stage and its own letters say, and none where
/// neither says anything.
void main() {
  LayerMark labelOf(String file, String folder) =>
      labelOfPickedPicture(file, folderName: folder);

  test('a cel of a 원화 folder is 원화 소재, and its s is 원화 작감', () {
    expect(
      labelOf('A1.png', 'csm_13_085_gen'),
      const LayerMark(process: LayerProcess.key),
    );
    expect(
      labelOf('A1s.png', 'csm_13_085_gen'),
      const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      ),
    );
  });

  test('a layout folder\'s cel takes its letters\' correction, the CSM '
      'spelling after an underscore too', () {
    expect(
      labelOf('B1_ss.png', 'upn_02_063_lo_ss_k'),
      const LayerMark(
        process: LayerProcess.layout,
        revise: LayerRevise.chiefAnimationDirector,
      ),
    );
    expect(
      labelOf('A3e.png', 'abc_01_002_lo'),
      const LayerMark(
        process: LayerProcess.layout,
        revise: LayerRevise.direction,
      ),
    );
  });

  test('a cel whose folder names no stage and whose name no correction '
      'comes in with no label — the raw default', () {
    expect(labelOf('A1.png', 'Downloads'), LayerMark.none);
  });

  test('a correction in a folder that names no stage is the correction of '
      'the stage a new animation row is born in (H96-Q1)', () {
    expect(
      labelOf('A1s.png', 'Downloads'),
      const LayerMark(
        process: LayerProcess.layout,
        revise: LayerRevise.animationDirector,
      ),
    );
  });

  // 🗣️H96-Q2 (유저 2026-11-26): 「LO 소재」 — the label a new picture row
  // is born with, which is 미술LO since H103 (유저 2026-11-30, Q2: 「미술LO
  // 로 시작」).
  test('a background or a BOOK — no cel — comes in 미술LO, as a new image '
      'row is born, whatever its folder\'s stage, and in a folder of none',
      () {
    const born = LayerMark(process: LayerProcess.art);
    expect(LayerMark.bornOfKind(LayerKind.image), born);
    expect(labelOf('_BG.png', 'csm_13_085_gen'), born);
    expect(labelOf('_BOOK2.png', 'csm_13_085_gen'), born);
    expect(labelOf('_BG.png', 'Downloads'), born);
  });

  test('a name the rules read nothing in comes in with no label', () {
    expect(labelOf('notes 2.png', 'csm_13_085_gen'), LayerMark.none);
    expect(labelOf('scan.png', 'csm_13_085_gen'), LayerMark.none);
  });

  // 🗣️H96-Q3 (유저 2026-11-26): 「대소문자 상관없이」.
  test('a lowercase name reads as its capitals do — a1s is 작감, B1S too', () {
    expect(
      labelOf('a1s.png', 'csm_13_085_gen'),
      const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      ),
    );
    expect(
      labelOf('B1S.png', 'csm_13_085_gen'),
      const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      ),
    );
    expect(
      labelOf('b2_ss.png', 'abc_01_002_lo'),
      const LayerMark(
        process: LayerProcess.layout,
        revise: LayerRevise.chiefAnimationDirector,
      ),
    );
  });
}
