import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A WORD'S LOOK IS MADE ONCE (F-658, 2026-12-09 — the conte zoomed a
/// notch at a time on the user's OP): a style a painter sets its words in
/// is one object a look, kept for as long as what it is made of lives
/// (`styleInked`, `styleSized`, `BoundedMemoOn`, `SignedMemo`), and the
/// glyph cache knows a style by its object. ↩️Every word of every paint
/// copied its style — two or three times — and the cache hashed each copy
/// whole.
///
/// ⛔The behaviour pins (`test/ui/text/a_words_look_is_made_once_test.dart`)
/// paint the painters they know. This holds every file that sets words
/// through the glyph cache to the copies it makes outside a memo's build
/// (`() => ….copyWith(`) — the few a widget's build or a span's one key
/// makes. A copy more is a word's style made where it is painted again.
void main() {
  // Each file, and the `copyWith(` calls it holds outside comments and
  // outside a memo's build.
  const ceilings = {
    'lib/src/ui/canvas/flip_hud_overlay.dart': 0,
    // The bands' marks, once a build.
    'lib/src/ui/media/sound_face.dart': 1,
    'lib/src/ui/storyboard_cut_blocks_painter.dart': 0,
    'lib/src/ui/text/dialogue_fit_paint.dart': 0,
    'lib/src/ui/text/laid_out_glyph.dart': 0,
    // The widget's style, once a build.
    'lib/src/ui/text/vertical_writing_text.dart': 1,
    // A span's inkless key, once in the span's life (`_inklessOf`).
    'lib/src/ui/text/word_bake.dart': 1,
    'lib/src/ui/timeline/collapsed_row_overlay.dart': 0,
    // The dialogue's style, once a build.
    'lib/src/ui/timeline/dialogue_fit_text.dart': 1,
    'lib/src/ui/timeline/timeline_block_word.dart': 0,
    // Inside the block word's memo, a line below its `() =>`.
    'lib/src/ui/timeline/timeline_cell_style.dart': 1,
    'lib/src/ui/timeline/timeline_frame_ruler_painter.dart': 0,
    'lib/src/ui/timeline/timeline_glyph_cache.dart': 0,
    'lib/src/ui/timeline/timeline_grid_tile_store.dart': 0,
    'lib/src/ui/timeline/timeline_row_cells_painter.dart': 0,
    'lib/src/ui/timeline/timeline_row_edit_chrome.dart': 0,
    'lib/src/ui/timeline/timeline_row_run_labels_painter.dart': 0,
    'lib/src/ui/timeline/timeline_run_end_handles.dart': 0,
    // Two scroll configurations and the metrics at the zoom laid, no style.
    'lib/src/ui/timeline/xsheet_timeline_grid.dart': 3,
    'lib/src/ui/timesheet/timesheet_document_painter.dart': 0,
    'lib/src/ui/timesheet/document_painter/timesheet_cells_pass.dart': 0,
    'lib/src/ui/timesheet/document_painter/timesheet_instruction_pass.dart':
        0,
    'lib/src/ui/timesheet/document_painter/timesheet_se_pass.dart': 0,
  };

  test('premise: the scan tells a memo\'s build from a paint', () {
    expect(
      _copiesOutsideABuild('lib/src/ui/text/word_bake.dart'),
      1,
      reason: 'an empty scan must not pass for nothing',
    );
    expect(
      _copiesOutsideABuild('lib/src/ui/text/laid_out_glyph.dart'),
      0,
      reason: 'styleInked and styleSized copy inside their builds',
    );
  });

  for (final MapEntry(key: path, value: ceiling) in ceilings.entries) {
    test('$path copies no style where a word is painted', () {
      final copies = _copiesOutsideABuild(path);
      expect(
        copies,
        lessThanOrEqualTo(ceiling),
        reason:
            'a copy more is a word\'s style made where it is painted: make '
            'it once (styleInked, styleSized, BoundedMemoOn, SignedMemo)',
      );
      expect(copies, ceiling, reason: 'a copy fewer: lower the ceiling');
    });
  }
}

/// The `copyWith(` calls [path] makes outside comments and outside a memo's
/// build — a closure that opens on the same line (`() => ….copyWith(`).
int _copiesOutsideABuild(String path) {
  var copies = 0;
  for (final line in File(path).readAsLinesSync()) {
    if (line.trimLeft().startsWith('//')) {
      continue;
    }
    for (final call in RegExp(r'copyWith\(').allMatches(line)) {
      if (!line.substring(0, call.start).contains('() =>')) {
        copies += 1;
      }
    }
  }
  return copies;
}
