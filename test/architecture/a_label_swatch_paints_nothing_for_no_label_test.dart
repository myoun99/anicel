import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-665 (유저 2026-12-07): 「색라벨 라벨없음은 그냥 빈공간으로(바탕색으로
/// 칠한다기보다 버튼은 있지만 그림 없게 투명하게? …)」 — a colour label's
/// own swatch (its plate on the rail, its dot in a list, the export
/// window's picker, the cut button's row) asks `layerMarkSwatch`, which
/// paints nothing for 「라벨 없음」. What a block is drawn on asks
/// `layerMarkColor`, which keeps 「라벨 없음」 the paper (F-64) — and every
/// file that reads it is named here, so a new reader of a label's colour
/// says which of the two it is.
const _readersOfThePaper = {
  'lib/src/ui/timeline/layer_label_controls.dart':
      'the paper itself, and the swatch read off it',
  'lib/src/ui/timeline/timeline_block_look.dart': 'a block\'s paper',
  'lib/src/ui/timeline/timeline_frame_cells_row.dart': 'a block\'s ground',
  'lib/src/ui/timeline/timeline_row_cells_painter.dart': 'a block\'s paper',
  'lib/src/ui/timeline/timeline_row_run_labels_painter.dart':
      'the paper a run\'s length is written on',
  'lib/src/ui/timeline/timeline_lane_graph.dart':
      'a key\'s mark, in its row\'s colour',
  'lib/src/ui/storyboard/storyboard_conte_row.dart':
      'the ground the conte\'s grips stand on',
  'lib/src/ui/storyboard_cut_blocks_painter.dart': 'a cut block\'s band',
};

void main() {
  test('a label\'s colour is read as its swatch or as a block\'s paper — '
      'every reader of the paper is named', () {
    final readers = <String>{
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            _readsThePaper(file.readAsStringSync()))
          file.path.replaceAll(r'\', '/'),
    };
    expect(readers, _readersOfThePaper.keys.toSet());
  });
}

bool _readsThePaper(String source) => source
    .split('\n')
    .any(
      (line) =>
          !line.trimLeft().startsWith('//') &&
          line.contains('layerMarkColor('),
    );
