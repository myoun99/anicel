import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pill_subject.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart' show linkDuplicateActiveRow;
import '../../helpers/two_linked_cuts.dart';

/// 🗣️F-765-Q15 b (유저 2027-01-01): 「고른 셀을 한 코마씩 차례로」 — cel boxes
/// copied together are one-comma blocks standing one after the other in the
/// order the timeline shows them, and all a paste does with them is what it
/// does with a band's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// [row]'s blocks: where each starts, how long it is, and what is drawn.
  List<(int, int?, int)> blocks(EditorSessionManager s, LayerId row) => [
    for (final MapEntry(key: at, value: block)
        in shownRow(s, row).timeline.entries)
      if (block.frameId case final cel? when !block.ghost)
        (at, block.length, redOfCel(s, row, cel)),
  ];

  List<FrameId> celsOf(EditorSessionManager s, LayerId row) => [
    for (final shown in celsFirstShownIn(s.layerById(row)!)) shown.cel,
  ];

  CelNodeHeld box(LayerId row, FrameId cel) => (
    row: row,
    cel: cel,
    at: const [],
  );

  /// As the window draws them: the cut's rows, the topmost first.
  void drawTheRows(EditorSessionManager s) =>
      s.clipboard.rowsDrawnIn = (_) => [
        for (final row in s.layers.reversed) LayerRowAddress(row.id),
      ];

  void standOn(EditorSessionManager s, LayerId row, int frame) => s
    ..selectLayer(row)
    ..selectFrameIndex(frame);

  void select(EditorSessionManager s, Iterable<CelNodeHeld> boxes) =>
      s.rowSelectionVerbs.rowSelection.value = [
        for (final it in boxes) CelNodeRowAddress(it),
      ];

  /// A row of four cels, painted 110 to 140, and another of one held for four
  /// frames, painted 50.
  ({EditorSessionManager s, LayerId from, LayerId onto}) twoRows() {
    late LayerId from;
    late LayerId onto;
    final s = sessionOf((s) {
      onto = drawingRow(s, const []);
      from = drawingRow(s, const [2, 4, 6]);
    });
    for (final (at, cel) in celsOf(s, from).indexed) {
      paint(s, from, cel, 110 + 10 * at);
    }
    final held = celsOf(s, onto).single;
    s.repository.updateLayer(
      layerId: onto,
      update: (row) => row.copyWith(
        timeline: {0: TimelineExposure.drawing(held, length: 4)},
      ),
    );
    paint(s, onto, held, 50);
    drawTheRows(s);
    return (s: s, from: from, onto: onto);
  }

  test('🎯cels copied together land one comma each, in the order the '
      'timeline shows them and not the one they were picked in, and one undo '
      'takes them back', () {
    final (:s, :from, :onto) = twoRows();
    final cels = celsOf(s, from);
    final was = blocks(s, onto);
    final tracks = s.repository.requireProject().tracks;
    s.clipboard.copyCels([
      for (final at in const [3, 0, 2]) box(from, cels[at]),
    ]);

    standOn(s, onto, 10);
    final steps = s.historyManager.undoCount;
    s.pasteIndependentFrameAtCurrentFrame();
    expect(
      blocks(s, onto).where((it) => it.$1 >= 10),
      [(10, 1, 110), (11, 1, 130), (12, 1, 140)],
    );
    expect(
      {for (final cel in celsOf(s, onto)) cel}.intersection({...cels}),
      isEmpty,
      reason: 'drawings of their own',
    );
    expect(s.historyManager.undoCount, steps + 1);
    s.undo();
    expect(blocks(s, onto), was);
    expect(s.repository.requireProject().tracks, tracks);
  });

  test('and linked, on their own row, they are the same drawings', () {
    final (:s, :from, onto: _) = twoRows();
    final cels = celsOf(s, from);
    s.clipboard.copyCels([box(from, cels[1]), box(from, cels[0])]);
    standOn(s, from, 12);
    expect(s.canPasteLinkedFrameAtCurrentFrame, isTrue);
    s.pasteLinkedFrameAtCurrentFrame();
    final row = s.layerById(from)!;
    expect(
      [for (final at in const [12, 13]) row.timeline[at]?.frameId],
      [cels[0], cels[1]],
    );
  });

  test('🚨pasted among blocks, they do there what a band of one-comma blocks '
      'does', () {
    List<(int, int?, int)> pastedAt(
      int frame, {
      required bool boxes,
      ({int from, int to})? over,
    }) {
      final (:s, :from, :onto) = twoRows();
      final cels = celsOf(s, from);
      if (boxes) {
        s.clipboard.copyCels([for (final cel in cels) box(from, cel)]);
      } else {
        // The same four, one comma each, on a row of their own.
        final scratch = drawingRow(s, const [1, 2, 3]);
        for (final (at, cel) in celsOf(s, scratch).indexed) {
          paint(s, scratch, cel, 110 + 10 * at);
        }
        sweep(s, scratch, from: 0, to: 3);
        s.copyFrameAtCurrentFrame();
        s.clearFrameRangeSelection();
      }
      standOn(s, onto, 4);
      s.createDrawingAtCurrentFrame();
      standOn(s, onto, 8);
      s.createDrawingAtCurrentFrame();
      for (final (at, cel) in celsOf(s, onto).indexed) {
        paint(s, onto, cel, 50 + at);
      }
      standOn(s, onto, frame);
      if (over case (:final from, :final to)) {
        sweep(s, onto, from: from, to: to);
      }
      s.pasteIndependentFrameAtCurrentFrame();
      return blocks(s, onto);
    }

    for (final frame in const [0, 2, 4, 5, 8, 12]) {
      expect(
        pastedAt(frame, boxes: true),
        pastedAt(frame, boxes: false),
        reason: 'stood on $frame',
      );
    }
    for (final over in const [(from: 0, to: 1), (from: 3, to: 9)]) {
      expect(
        pastedAt(over.from, boxes: true, over: over),
        pastedAt(over.from, boxes: false, over: over),
        reason: 'over $over',
      );
    }
  });

  test('🚨one cel alone is the copy of it stood on, wherever it is put', () {
    for (final frame in const [0, 1, 4, 9]) {
      List<(int, int?, int)> pasted({required bool boxes}) {
        final (:s, :from, :onto) = twoRows();
        if (boxes) {
          s.clipboard.copyCels([box(from, celsOf(s, from)[1])]);
        } else {
          standOn(s, from, 2);
          s.copyFrameAtCurrentFrame();
        }
        standOn(s, onto, frame);
        s.pasteIndependentFrameAtCurrentFrame();
        return blocks(s, onto);
      }

      expect(pasted(boxes: true), pasted(boxes: false), reason: '$frame');
    }
  });

  test('🎯cels of several rows land on as many, each row\'s in turn from the '
      'one cell, a row between that gave none taking none', () {
    late LayerId low;
    late LayerId mid;
    late LayerId top;
    final s = sessionOf((s) {
      low = drawingRow(s, const [2]);
      mid = drawingRow(s, const [2]);
      top = drawingRow(s, const [2, 4]);
    });
    drawTheRows(s);
    for (final (row, red) in [(low, 50), (mid, 80), (top, 110)]) {
      for (final (at, cel) in celsOf(s, row).indexed) {
        paint(s, row, cel, red + at);
      }
    }
    s.clipboard.copyCels([
      box(low, celsOf(s, low)[1]),
      box(top, celsOf(s, top)[2]),
      box(top, celsOf(s, top)[0]),
    ]);
    expect(s.clipboard.bankedRowLayerIds, [top, mid, low]);

    // The blocks after are pushed as far on each, as by a band's rows.
    for (final row in [low, mid, top]) {
      standOn(s, row, 11);
      s.createDrawingAtCurrentFrame();
      paint(s, row, celsOf(s, row).last, 200);
    }
    standOn(s, top, 10);
    s.pasteIndependentFrameAtCurrentFrame();
    Iterable<(int, int?, int)> after(LayerId row) =>
        blocks(s, row).where((it) => it.$1 >= 10);
    expect(after(top).take(2), [(10, 1, 110), (11, 1, 112)]);
    expect(after(low).first, (10, 1, 51));
    for (final row in [low, mid, top]) {
      expect(after(row).last.$1, 12, reason: '$row');
      expect(after(row).last.$3, 200);
    }
    expect(after(mid), hasLength(1));
  });

  test('a synced attach row\'s cels are copied with its own pictures', () {
    late LayerId row;
    late LayerId mirror;
    late LayerId onto;
    final s = sessionOf((s) {
      onto = drawingRow(s, const []);
      row = drawingRow(s, const [2]);
      mirror = mirrorsOn(s, row, 1).single;
    });
    drawTheRows(s);
    final cels = celsOf(s, mirror);
    expect(cels, hasLength(2), reason: '⛔premise');
    paint(s, mirror, cels[0], 70);
    paint(s, mirror, cels[1], 71);
    s.clipboard.copyCels([for (final cel in cels) box(mirror, cel)]);
    standOn(s, onto, 10);
    s.pasteIndependentFrameAtCurrentFrame();
    expect(
      blocks(s, onto).where((it) => it.$1 >= 10),
      [(10, 1, 70), (11, 1, 71)],
    );
  });

  test('🚨the shared copy and 잘라내기 take the cels selected: a cut takes '
      'every block of each, as its delete does, in one step — and what was '
      'cut comes back by a paste', () {
    final (:s, :from, :onto) = twoRows();
    final cels = celsOf(s, from);
    s.selectLayer(from);
    linkDuplicateActiveRow(s);
    final pill = TimelineToolbarPanelContext(s);
    standOn(s, onto, 0);
    select(s, [box(from, cels[1]), box(from, cels[2])]);
    expect(
      pill.drawingsTaken(lifted: false),
      [(from, cels[1]), (from, cels[2])],
    );
    pill.copyPress!();
    standOn(s, onto, 10);
    s.pasteIndependentFrameAtCurrentFrame();
    expect(
      blocks(s, onto).where((it) => it.$1 >= 10),
      [(10, 1, 120), (11, 1, 130)],
    );
    s.undo();

    final tracks = s.repository.requireProject().tracks;
    final steps = s.historyManager.undoCount;
    select(s, [box(from, cels[1]), box(from, cels[2])]);
    pill.cutPress!();
    expect(s.historyManager.undoCount, steps + 1);
    for (final row in s.layers) {
      expect(
        row.timeline.values.map((it) => it.frameId),
        isNot(anyOf(contains(cels[1]), contains(cels[2]))),
      );
    }
    s.undo();
    expect(s.repository.requireProject().tracks, tracks);
    s.redo();
    standOn(s, onto, 10);
    s.pasteIndependentFrameAtCurrentFrame();
    expect(
      blocks(s, onto).where((it) => it.$1 >= 10),
      [(10, 1, 120), (11, 1, 130)],
    );
  });

  test('🚨a layer inside a cel selected alone is no board\'s: the copy and '
      'the cut are dead, and the block stood on stays', () {
    final (:s, :from, onto: _) = twoRows();
    final cels = celsOf(s, from);
    standOn(s, from, 4);
    final pill = TimelineToolbarPanelContext(s);
    expect(pill.canCutRun, isTrue, reason: '⛔premise: a block to take');

    select(s, [(row: from, cel: cels[0], at: const [0])]);
    expect(pill.canCopyFrame, isFalse);
    expect(pill.canCutRun, isFalse);
    expect(pill.drawingsTaken(lifted: true), isEmpty);
    final tracks = s.repository.requireProject().tracks;
    pill.cutRun();
    expect(s.repository.requireProject().tracks, tracks);
  });

  test('🚨and no delete\'s, on either panel: a cel keeps its one layer, and '
      'neither the block nor the cut stood on goes for it', () {
    final (:s, :from, onto: _) = twoRows();
    standOn(s, from, 4);
    for (final pill in <ToolbarPanelContext>[
      TimelineToolbarPanelContext(s),
      StoryboardToolbarPanelContext(s),
    ]) {
      s.rowSelectionVerbs.clearRowSelection();
      expect(
        pill.deleteSubject,
        PillSubject.cells,
        reason: '⛔premise: a block to take',
      );

      select(s, [(row: from, cel: celsOf(s, from)[0], at: const [0])]);
      expect(pill.deleteSubject, PillSubject.nothing);
      final tracks = s.repository.requireProject().tracks;
      pill.deleteSelectionSubject();
      expect(s.repository.requireProject().tracks, tracks);
    }
  });

  test('a row duplicated with a layer inside it selected too leaves the row '
      'as it was, and is its copy', () {
    final (:s, :from, onto: _) = twoRows();
    standOn(s, from, 0);
    final was = s.layerById(from)!;
    final rows = s.layers.length;
    s.rowSelectionVerbs.rowSelection.value = [
      LayerRowAddress(from),
      CelNodeRowAddress((row: from, cel: celsOf(s, from)[0], at: const [0])),
    ];

    TimelineToolbarPanelContext(s).duplicate();

    expect(s.layers, hasLength(rows + 1));
    expect(s.layerById(from)!.frames, was.frames);
  });

  test('pasted in the cut linked with theirs, a link shows the same cels and '
      'a copy its own', () {
    final t = TwoLinkedCuts();
    final s = t.s;
    s
      ..selectCut(TwoLinkedCuts.one)
      ..clipboard.copyCels([box(t.row, t.cel)]);
    void standThere(int frame) {
      s.selectCut(t.two);
      standOn(s, t.rowInTwo, frame);
    }

    List<FrameId?> shownIn(CutId cut) => [
      for (final block in t.rowOf(cut).timeline.values) block.frameId,
    ];
    final room = t.rowOf(t.two).timeline.entries.last;
    standThere(room.key + room.value.length!);
    final was = shownIn(t.two);
    // It asks first, as a band's does: the row holds a drawing of that name.
    expect(s.clipboard.pasteLinkedFrameAtCurrentFrame(), isNotNull);
    expect(shownIn(t.two), was);
    s.clipboard.pasteLinkedFrameAtCurrentFrame(joinTakenNames: true);
    expect(shownIn(t.two), [...was, t.cel]);
    s.undo();
    s.pasteIndependentFrameAtCurrentFrame();
    expect(shownIn(t.two), hasLength(was.length + 1));
    expect(shownIn(t.two).last, isNot(t.cel));
  });
}
