import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_body.dart';

/// 🚨★★★**A HELD PICTURE LANDS THROUGH ONE DOOR** (F-293).
///
/// 🗣️유저 2026-10-05: 「잘라내기도구의 스탬프, 여러 프레임 선택해서 여러프레임
/// 붙여넣을수있도록. **색편집의 픽셀붙여넣기랑 법 통일**」.
///
/// 픽셀 위 / 아래 붙여넣기 and the cut tool's stamp — the press, the drag's
/// trail, 원래 위치에 붙여넣기 — are one verb: a held picture laid on the cels
/// a press names. `pieceLandings` (`services/piece_landing.dart`) is where
/// it is written.
///
/// ⛔A source ratchet beside the behaviour pins
/// (`the_stamp_lands_where_the_pixel_paste_lands_test`), because two doors
/// can agree wherever a pin happens to look: the stamp went down the pen's
/// funnel beside a paste that landed on a whole range (I-55, 2026-10-01),
/// and no pin compared the two.
void main() {
  /// A line's code, its `//` comment apart — a comment may name the door
  /// all it likes.
  String code(String line) {
    final comment = line.indexOf('//');
    return comment < 0 ? line : line.substring(0, comment);
  }

  /// The files under `lib/src` whose code spells [call], and how many were
  /// read to find them.
  ({List<String> files, int scanned}) spelling(String call) {
    final files = <String>[];
    var scanned = 0;
    for (final file in dartFilesUnder('lib/src')) {
      scanned += 1;
      if (file.readAsLinesSync().map(code).any((l) => l.contains(call))) {
        files.add(libPath(file));
      }
    }
    return (files: files..sort(), scanned: scanned);
  }

  // 🗣️brush-fidelity-Q11 · Q12 (유저 2026-10-18): 「같은 문으로 자른다」. A road
  // that spells the outline out has opted out of the selection's softness.
  test('🚨nothing that draws is cut by a selection\'s bare outline — only a '
      'sheet window\'s paper has an edge with no softness', () {
    final found = spelling('SelectionClip.outline(');
    expect(found.scanned, greaterThan(500), reason: 'the scan found lib/src');
    expect(found.files, [
      // Where it is declared.
      'lib/src/services/selection_clip.dart',
      // What a window gives of a cut across several.
      'lib/src/ui/sheet/sheet_cut.dart',
      // A window a stroke begun outside the selection keeps nothing in.
      'lib/src/ui/sheet/sheet_ink_layer.dart',
      // A window's paper, and with it what is selected there — that by its
      // own options, softness and all ([SelectionClip.both]).
      'lib/src/ui/sheet/sheet_selection.dart',
      // What each window keeps of a float laid down across several.
      'lib/src/ui/sheet/sheet_stage.dart',
    ]);
  });

  // 🗣️H108 (브러시/렌더링 2026-12-01 03:11 ⓑ): a clip of every pixel of a box
  // is what a selection takes only where it takes every inked tile it meets
  // whole — anywhere else it is a selection with its edge left out.
  test('🚨a box taken whole is spelled only where a selection takes its '
      'tiles whole', () {
    final found = spelling('SelectionClip.whole(');
    expect(found.scanned, greaterThan(500), reason: 'the scan found lib/src');
    expect(found.files, [
      // Where it is declared.
      'lib/src/services/selection_clip.dart',
      'lib/src/services/selection_lift.dart',
    ]);
  });

  test('🚨a piece\'s dab is built by the roads that hand it to the door', () {
    expect(spelling('buildCutStampDab(').files, [
      'lib/src/services/cut_piece_stamp.dart',
      // On a sheet, whose boxes are no cels of a row a press names: laid in
      // each box it comes to as a dragged shape is, cut by what the box
      // keeps, and its ghost by the same answer (`_stampsIn`).
      'lib/src/ui/brush/brush_canvas_panel.dart',
      'lib/src/ui/brush/canvas_panel/canvas_panel_tap.dart',
    ]);
    expect(spelling('buildCutPasteDab(').files, [
      'lib/src/services/cut_piece_stamp.dart',
      'lib/src/ui/brush/brush_canvas_panel.dart',
      'lib/src/ui/session/pixel_verbs.dart',
      // Laid on no cel: the ink of every window under a cut, put together
      // on the paper as it is shown, for the cut to read.
      'lib/src/ui/sheet/sheet_cut.dart',
    ]);
  });

  test('⛔no road a stamp takes goes down the pen\'s funnel', () {
    final tap = File(
      'lib/src/ui/brush/canvas_panel/canvas_panel_tap.dart',
    ).readAsLinesSync().map(code).join('\n');
    expect(
      tap.contains('_commitSourceStroke('),
      isFalse,
      reason: 'the press and the trail land through `_landStamp`',
    );
    expect(tap.contains('_landStamp('), isTrue, reason: 'premise');

    final panel = File(
      'lib/src/ui/brush/brush_canvas_panel.dart',
    ).readAsStringSync();
    final pasteInPlace = sourceBodyOf(panel, 'void pasteCutPieceAtOrigin()');
    expect(pasteInPlace.contains('_landStamp('), isTrue);
    expect(pasteInPlace.contains('_commitSourceStroke('), isFalse);
    // To the parameter list's close: named parameters open a brace of
    // their own before the body's.
    final landStamp = sourceBodyOf(
      panel,
      RegExp(r'PressedStep _landStamp\([^)]*\)'),
    );
    expect(landStamp.contains('pieceLandings('), isTrue);
    expect(landStamp.contains('_commitSourceStroke('), isFalse);

    final verbs = File(
      'lib/src/ui/session/pixel_verbs.dart',
    ).readAsStringSync();
    // ⚠️The whole parameter list: the body is the first `{` after it.
    expect(
      sourceBodyOf(
        verbs,
        RegExp(r'PressedStep _land\([^)]*\)'),
      ).contains('pieceLandings('),
      isTrue,
      reason: 'and the paste lands through the same one',
    );
    expect(
      sourceBodyOf(verbs, 'PressedStep _pastePixels(').contains('_land('),
      isTrue,
    );
    // vanishing-point-types-Q5: 래스터라이즈 lays its picture as a paste does.
    expect(
      sourceBodyOf(
        verbs,
        RegExp(r'PressedStep canvasPictureStep\([^)]*\)'),
      ).contains('_land('),
      isTrue,
    );
  });
}
