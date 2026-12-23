import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/import/cut_folder_parse.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/revise_letters.dart';

/// 🗣️H96 (유저 2026-11-26): 「s를 작감으로 한다던가 우리가 알아낸 규칙으로
/// 기본값 지정시켜주도록. 생 기본은 라벨없음 그대로」 — a picked picture's
/// label is what its folder's stage and its own letters say, and none where
/// neither says anything.
void main() {
  LayerMark labelOf(String file, String folder, {String? above}) =>
      labelOfPickedPicture(
        file,
        folders: (folder: folder, above: above),
        letters: ReviseLetters.standard,
      );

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

  // 🗣️(판단 = 관제 2026-12-22, 검증/서피스): of 36 columns of the studios' own
  // cuts that both blocks of the sheet write alike, every one had its stage
  // on the folder over the column's.
  test('🎯a column\'s folder leaves it to the one over it, and to no other', () {
    const douga = LayerMark(process: LayerProcess.inbetween);
    for (final column in ['A', 'b', 'BG']) {
      expect(labelOf('A1.png', column, above: '03_動画・動画修正'), douga);
    }
    expect(labelOf('0001.png', 'A', above: '03_動画・動画修正'), douga);
    expect(
      labelOf('A1s.png', 'A', above: '02_原画・原画修正'),
      const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      ),
    );
    expect(labelOf('A1.png', 'A', above: 'Downloads'), LayerMark.none);
    expect(labelOf('A1.png', 'A'), LayerMark.none);
    for (final folder in ['修正', 'Downloads', 'c012', 'A_2']) {
      expect(
        labelOf('A1.png', folder, above: '03_動画'),
        LayerMark.none,
        reason: '$folder is no column\'s: what is over it is not asked',
      );
    }
    expect(
      labelOf('A1.png', 'LO', above: '02_原画'),
      const LayerMark(process: LayerProcess.layout),
      reason: 'a stage\'s own folder is no column\'s',
    );
  });

  // (검증/서피스 2026-12-22): a studio's 원화 of one column were 「Ｃ1」 to
  // 「Ｃ18」 beside its A1 and B1, and wore no stage of the folder's.
  test('🎯a name in full width reads as in half: the cel, its corrector\'s '
      'letter, the folder\'s stage and the column\'s own', () {
    const key = LayerMark(process: LayerProcess.key);
    const layout = LayerMark(process: LayerProcess.layout);
    for (final (file, folder, above, label) in [
      ('Ｃ1.png', '02_原画', null, key),
      ('Ｃ１.png', '01_ＬＯ', null, layout),
      (
        'Ｃ1ｓ.png',
        'csm_13_085_gen',
        null,
        const LayerMark(
          process: LayerProcess.key,
          revise: LayerRevise.animationDirector,
        ),
      ),
      ('１.png', 'Ｃ', '02_原画', key),
      ('1.png', 'C', '01_ＬＯ', layout),
      ('＿BG.png', '02_原画', null, labelOf('_BG.png', '02_原画')),
    ]) {
      expect(labelOf(file, folder, above: above), label, reason: file);
    }
    expect(labelOf('_BG.png', '02_原画'), isNot(key));
  });

  test('a file\'s folder, and the one over it, where there is one', () {
    for (final (path, folders) in [
      (r'C:\work\03_動画\A\1.png', ('A', '03_動画')),
      ('A/1.png', ('A', null)),
      ('1.png', (null, null)),
    ]) {
      expect(
        (mediaParentFolderName(path), mediaParentFolderName(path, up: 2)),
        folders,
        reason: path,
      );
    }
  });

  test('a cel whose folder names no stage and whose name no correction '
      'comes in with no label — the raw default', () {
    expect(labelOf('A1.png', 'Downloads'), LayerMark.none);
  });

  // 🗣️F-678 (유저 2026-12-09): 「임포트시의 묶음파일, 라벨쪽 기본값 LO
  // 소재로 두고」.
  test('🎯a picture picked in a run — a bundle — comes in LO 소재 where '
      'nothing speaks, as a new animation row is born; its folder and its '
      'letters still speak first', () {
    LayerMark inARun(String file, String folder) =>
        labelOfPickedPicture(
          file,
          folders: (folder: folder, above: null),
          letters: ReviseLetters.standard,
          inARun: true,
        );
    const born = LayerMark(process: LayerProcess.layout);
    expect(LayerMark.bornOfKind(LayerKind.animation), born);

    expect(inARun('A1.png', 'Downloads'), born);
    expect(
      inARun('A1.png', 'abc_01_002_gen'),
      labelOf('A1.png', 'abc_01_002_gen'),
    );
    expect(
      labelOf('A1.png', 'abc_01_002_gen'),
      const LayerMark(process: LayerProcess.key),
      reason: 'CONTROL: the folder names a stage',
    );
    expect(inARun('A1s.png', 'Downloads'), labelOf('A1s.png', 'Downloads'));
    expect(inARun('_BG.png', 'Downloads'), labelOf('_BG.png', 'Downloads'));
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
