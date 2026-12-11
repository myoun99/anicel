import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_cel_content_source.dart'
    show RowNamingRevision;
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

import '../../helpers/conte_track_fixture.dart';

/// 🚨A CONTE ROW HEARS THE MOVES OF THE ROWS IT LAYS — each cut's row at
/// its seat — and no other row's: the first stroke on an empty cel names
/// that cel's row alone, and repainted every conte row of the film.
/// 🗣️유저 2026-12-04 (card drawing-on-a-conte-layer-is-much-slower-in-the-
/// conte-panel-than-in-the-timeline): 「콘티패널에서 콘티레이어에서
/// 그릴땐 많이느리거든? … 로컬인 타임라인패널 들어가서 그리면 많이
/// 빨라져」.
void main() {
  testWidgets('a move naming a row the conte row does not lay repaints '
      'none of it; one naming a row it lays, or none, repaints it', (
    tester,
  ) async {
    final revision = RowNamingRevision();
    addTearDown(revision.dispose);
    final ConteCelContent content = (
      holdsAPicture: (cut, row, cel) => false,
      cannotBeRead: (cut, row, cel) => false,
      revision: revision,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryboardPanel(
            project: conteTrackProject(),
            stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
            conteCelContent: content,
          ),
        ),
      ),
    );
    final cells =
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (widget) =>
                        widget is CustomPaint &&
                        widget.painter is TimelineRowCellsPainter,
                  ),
                )
                .painter!
            as TimelineRowCellsPainter;
    expect(cells.celContent, isNotNull, reason: '⛔premise: the tint');
    var heard = 0;
    void hear() => heard += 1;
    cells.addListener(hear);
    addTearDown(() => cells.removeListener(hear));

    revision.bump(rows: {conteCelId});
    expect(heard, 0, reason: 'a cut\'s cel row');

    revision.bump(rows: {const LayerId('cut-1-conte')});
    expect(heard, 1, reason: 'the cut\'s row at the seat');

    revision.bump();
    expect(heard, 2, reason: 'a move that names none');
  });
}
