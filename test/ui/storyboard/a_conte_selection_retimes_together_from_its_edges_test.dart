import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';

import '../storyboard_conte_row_probe.dart';
import '../../helpers/storyboard_host.dart';
import '../timeline/timeline_row_chrome_probe.dart';

/// 🗣️F-629 (유저 2026-12-01): 「콘티 레이어에 블록 규칙 사본이 아직 있다 —
/// 블록 여럿을 고르고 엣지를 조절하면 일반 레이어처럼 한꺼번에 안 되고 누른
/// 블록만 조절된다 · 일반 레이어와 최대한 똑같이」 — an edge gripped on the
/// panels inside the selection retimes every selected block of every row it
/// spans, as on the timeline (UI-R17 #3/#8): the conte bringing its cut's
/// length along. ↩️Every strip grip re-timed its own block alone.
///
/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록 선택범위작동하게
/// … 싹 다」): the selection is the TRACK's band, and an edge inside it
/// retimes what it holds in every cut it reaches, each cut's length riding
/// its own conte.
const _trackId = TrackId('bulk-track');

/// The rows' words in their keys: the conte, and the row riding over it.
const _conteRow = 'bulk-track';
const _riderRow = 'bulk-track-conte+1';

String _panelGrip(String edge, int ordinal) =>
    'block-edge-grip-$edge-${trackConteRowId(_trackId).value}-$ordinal';

String _riderGrip(String edge, int ordinal) =>
    'block-edge-grip-$edge-'
    '${trackConteRowId(_trackId, seat: 1).value}-$ordinal';

Layer _row(
  String id,
  Map<int, int> blocks, {
  LayerId? ridesOn,
}) => Layer(
  id: LayerId(id),
  name: id,
  kind: LayerKind.storyboard,
  attachedToLayerId: ridesOn,
  attachedPlacement: AttachedPlacement.above,
  // Free: it keeps its own timing, and hangs its own edges.
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$id-$start'), duration: 1),
  ],
  timeline: {
    for (final entry in blocks.entries)
      entry.key: TimelineExposure.drawing(
        FrameId('$id-${entry.key}'),
        length: entry.value,
      ),
  },
);

Cut _cut(String id, int duration, Map<int, int> panels, Map<int, int> rider) =>
    Cut(
      id: CutId(id),
      name: id,
      duration: duration,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: [
        Layer(
          id: LayerId('$id-cel'),
          name: 'A',
          frames: const [],
          timeline: const {},
        ),
        _row('$id-conte', panels),
        _row('$id-over', rider, ridesOn: LayerId('$id-conte')),
      ],
    );

/// Cut 1 — the one the session stands in — covers [0,15) with three panels
/// of five, its rider three blocks; cut 2 covers [15,25) with two of five,
/// its rider one. Each rider tiles its cut, as a row riding the conte does
/// (F-650).
Project _project() => Project(
  id: const ProjectId('bulk-project'),
  name: 'Bulk',
  createdAt: DateTime.utc(2026, 12, 1),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        _cut('cut-1', 15, {0: 5, 5: 5, 10: 5}, {0: 4, 4: 3, 7: 8}),
        _cut('cut-2', 10, {0: 5, 5: 5}, {0: 10}),
      ],
    ),
  ],
);

StoryboardPanel _panel(WidgetTester tester) =>
    tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));

Cut _cutById(WidgetTester tester, String id) => _panel(
  tester,
).project.tracks.single.cuts.firstWhere((cut) => cut.id == CutId(id));

/// The track's band as `(start, end)` on the track's frames.
(int?, int?) _band(EditorSessionManager s) {
  final band = s.trackFrameRangeSelection.value;
  return (band?.startFrame, band?.endFrameExclusive);
}

/// [row]'s stored blocks in [cut], as `start: length` in its own frames.
Map<int, int> _blocks(WidgetTester tester, String cut, String row) => {
  for (final entry
      in _cutById(tester, cut).layers
          .firstWhere((layer) => layer.id == LayerId('$cut-$row'))
          .timeline
          .entries)
    if (!entry.value.ghost) entry.key: entry.value.length!,
};

/// A mouse sweep on [row] from the cell at [from], [across] frames on and
/// then down onto [downTo] when it is given, let go.
Future<void> _sweep(
  WidgetTester tester,
  String row, {
  required int from,
  required int across,
  String? downTo,
}) async {
  final rect = conteRowRect(tester, row);
  final ppf = _panel(tester).pixelsPerFrame;
  final gesture = await tester.startGesture(
    Offset(rect.left + from * ppf + ppf / 2, rect.center.dy),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await gesture.moveBy(Offset(across * ppf, 0));
  await tester.pump();
  if (downTo != null) {
    final to = conteRowRect(tester, downTo);
    await gesture.moveBy(Offset(0, to.center.dy - rect.center.dy));
    await tester.pump();
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

/// Presses [row]'s grip [id] and moves it [frames] whole frames — in two
/// steps, so the drag clears the slop before the delta lands — let go.
Future<void> _dragGrip(
  WidgetTester tester,
  String row,
  String id,
  int frames,
) async {
  final gesture = await tester.startGesture(
    timelineRowChromeCenter(tester, row, id, prefix: 'storyboard'),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  final step = frames * _panel(tester).pixelsPerFrame / 2;
  await gesture.moveBy(Offset(step, 0));
  await tester.pump();
  await gesture.moveBy(Offset(step, 0));
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  Future<EditorSessionManager> open(WidgetTester tester) async {
    final s = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    expect(s.activeCutOrNull?.id, const CutId('cut-1'), reason: 'fixture');
    return s;
  }

  /// The conte's first two panels, [0,10), selected — swept across them.
  Future<void> selectTwoPanels(
    WidgetTester tester,
    EditorSessionManager s,
  ) async {
    await _sweep(tester, _conteRow, from: 1, across: 6);
    expect(conteLayersInTheBand(s), {const LayerId('cut-1-conte')});
    expect(
      _band(s),
      (0, 10),
      reason: '⛔전제: the band holds the first two panels',
    );
  }

  testWidgets('🎯a panel\'s trailing edge inside the selection retimes every '
      'selected panel, the cut\'s length riding them', (tester) async {
    final s = await open(tester);
    await selectTwoPanels(tester, s);

    await _dragGrip(tester, _conteRow, _panelGrip('end', 0), 2);

    expect(_blocks(tester, 'cut-1', 'conte'), {0: 7, 7: 7, 14: 5});
    expect(_cutById(tester, 'cut-1').duration, 19);
    expect(
      _blocks(tester, 'cut-1', 'over'),
      {0: 4, 4: 3, 7: 12},
      reason: 'the band holds the conte alone: the row keeps its divisions, '
          'its last block holding to the cut\'s new end (F-650)',
    );
  });

  testWidgets('the cut\'s own end, on the last panel, is that panel\'s edge '
      'too: inside the selection, the whole of it', (tester) async {
    final s = await open(tester);
    await _sweep(tester, _conteRow, from: 6, across: 6);
    expect(
      _band(s),
      (5, 15),
      reason: '⛔전제: the band holds the last two panels',
    );

    await _dragGrip(tester, _conteRow, _panelGrip('end', 2), 1);

    expect(_blocks(tester, 'cut-1', 'conte'), {0: 5, 5: 6, 11: 6});
    expect(_cutById(tester, 'cut-1').duration, 17);
  });

  testWidgets('🎯and with nothing selected it is still that panel\'s: it keeps '
      'its one frame, and the panels before it theirs (F-756)', (tester) async {
    await open(tester);

    await _dragGrip(tester, _conteRow, _panelGrip('end', 2), -8);

    expect(_blocks(tester, 'cut-1', 'conte'), {0: 5, 5: 5, 10: 1});
    expect(_cutById(tester, 'cut-1').duration, 11);
  });

  testWidgets('a row riding the conte: its edge inside the selection retimes '
      'every selected block of it', (tester) async {
    final s = await open(tester);
    await _sweep(tester, _riderRow, from: 1, across: 4);
    expect(conteLayersInTheBand(s), {const LayerId('cut-1-over')});
    expect(
      _band(s),
      (0, 7),
      reason: '⛔전제: the band holds the rider\'s first two blocks',
    );

    await _dragGrip(tester, _riderRow, _riderGrip('end', 0), 1);

    // The cut rides the row's end as it rides the conte's (F-650), and the
    // conte's last panel holds to it.
    expect(_blocks(tester, 'cut-1', 'over'), {0: 5, 5: 4, 9: 8});
    expect(_cutById(tester, 'cut-1').duration, 17);
    expect(_blocks(tester, 'cut-1', 'conte'), {0: 5, 5: 5, 10: 7});
  });

  testWidgets('a band over both rows: one edge retimes the selected blocks '
      'of each', (tester) async {
    final s = await open(tester);
    await _sweep(tester, _riderRow, from: 1, across: 4, downTo: _conteRow);
    expect(conteLayersInTheBand(s), {
      const LayerId('cut-1-over'),
      const LayerId('cut-1-conte'),
    });
    final (start!, end!) = _band(s);

    await _dragGrip(tester, _riderRow, _riderGrip('end', 0), 1);

    // Every block of each row whose start the band holds is a frame longer,
    // and the rest pushed on behind them.
    Map<int, int> retimed(Map<int, int> blocks) {
      final out = <int, int>{};
      var shift = 0;
      for (final MapEntry(key: at, value: length) in blocks.entries) {
        final grows = at >= start && at < end ? 1 : 0;
        out[at + shift] = length + grows;
        shift += grows;
      }
      return out;
    }

    expect(_blocks(tester, 'cut-1', 'over'), retimed({0: 4, 4: 3, 7: 8}));
    final conte = retimed({0: 5, 5: 5, 10: 5});
    expect(_blocks(tester, 'cut-1', 'conte'), conte);
    expect(
      _cutById(tester, 'cut-1').duration,
      conte.entries.last.key + conte.entries.last.value,
      reason: 'the conte brings its cut\'s length along',
    );
    expect(
      conte,
      isNot({0: 5, 5: 5, 10: 5}),
      reason: '⛔전제: the band holds a panel',
    );
  });

  testWidgets('an edge outside the selection retimes its own block alone', (
    tester,
  ) async {
    final s = await open(tester);
    await selectTwoPanels(tester, s);

    await _dragGrip(tester, _conteRow, _panelGrip('end', 2), 1);

    expect(_blocks(tester, 'cut-1', 'conte'), {0: 5, 5: 5, 10: 6});
    expect(_cutById(tester, 'cut-1').duration, 16);
  });

  testWidgets('another cut\'s panel outside the band retimes its own block '
      'and cut', (tester) async {
    final s = await open(tester);
    await selectTwoPanels(tester, s);

    // Cut 2's first panel — the track's fourth.
    await _dragGrip(tester, _conteRow, _panelGrip('end', 3), 1);

    expect(_blocks(tester, 'cut-2', 'conte'), {0: 6, 6: 5});
    expect(_cutById(tester, 'cut-2').duration, 11);
    expect(_blocks(tester, 'cut-1', 'conte'), {0: 5, 5: 5, 10: 5});
    expect(_cutById(tester, 'cut-1').duration, 15);
  });

  testWidgets('🎯a band over two cuts\' panels: one edge retimes both, each '
      'cut\'s length riding its own conte', (tester) async {
    final s = await open(tester);
    // Cut 1's last panel [10,15) and cut 2's first [15,20).
    await _sweep(tester, _conteRow, from: 11, across: 5);
    expect(conteLayersInTheBand(s), {
      const LayerId('cut-1-conte'),
      const LayerId('cut-2-conte'),
    });
    expect(_band(s), (10, 20), reason: '⛔전제');

    await _dragGrip(tester, _conteRow, _panelGrip('end', 2), 1);

    expect(_blocks(tester, 'cut-1', 'conte'), {0: 5, 5: 5, 10: 6});
    expect(_cutById(tester, 'cut-1').duration, 16);
    expect(_blocks(tester, 'cut-2', 'conte'), {0: 6, 6: 5});
    expect(_cutById(tester, 'cut-2').duration, 11);

    s.undo();
    await tester.pumpAndSettle();
    expect(
      (_cutById(tester, 'cut-1').duration, _cutById(tester, 'cut-2').duration),
      (15, 10),
      reason: 'one undo puts both cuts back',
    );
  });
}
