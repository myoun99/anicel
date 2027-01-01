import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_layer_resolve.dart'
    show attachedRowAsShown;
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// A selection that holds a folder's row carries the rows that folder holds
/// along their own frames (F-311), and its own rows across the rows with the
/// hand (UI-R23 #9): one of these may land on one of those. Every drawing is
/// on a row after it, one undo has all of them back.
///
/// ↩️The two were worked out apart, and the row both wrote was left as it
/// slid: the drawing that had landed on it was on no row, and gone with the
/// next save (01-01, the save's random hands; 1.0.1 too).
void main() {
  late EditorSessionManager s;

  /// The row A pasted linked, which goes by its name too.
  LayerId? pastedLinked;
  setUp(() => pastedLinked = null);

  LayerId named(String name) =>
      s.layers.firstWhere((row) => row.name == name).id;

  /// A cut of the rows [said], bottom to top — `folder/row`, a folder named
  /// F1, F2 … — each drawing row with one cel on frame 0 and a red of its
  /// own.
  void stand(List<String> said) {
    bool isAFolder(String name) => name.startsWith('F');
    s = sessionOf((s) {
      final made = <String, Layer>{};
      final names = [for (final row in said) row.split('/').last];
      for (final name in names) {
        s.selectLayer(s.layers.lastWhere((row) => row.folderId == null).id);
        if (isAFolder(name)) {
          s.layerStack.addLayerOfKind(LayerKind.folder);
        } else {
          drawingRow(s, const []);
        }
        made[name] = s.activeLayer!;
      }
      s.repository.setCutLayers(
        cutId: s.requireActiveCut.id,
        layers: [
          for (final row in said)
            made[row.split('/').last]!.copyWith(
              name: row.split('/').last,
              folderId: row.contains('/')
                  ? made[row.split('/').first]!.id
                  : null,
            ),
          for (final row in s.requireActiveCut.layers)
            if (row.kind != LayerKind.animation && row.kind != LayerKind.folder)
              row,
        ],
      );
    });
  }

  /// What each drawing row shows: the red on each frame it starts a block on.
  Map<String, Map<int, int>> shown() {
    final rows = s.requireActiveCut.layers;
    return {
      for (final row in rows)
        if (row.kind == LayerKind.animation)
          row.id == pastedLinked ? 'A too' : row.name: {
            for (final MapEntry(key: at, value: block)
                in attachedRowAsShown(row, rows).timeline.entries)
              at: redOfCel(s, row.id, block.frameId!),
          },
    };
  }

  /// The frames 0 to [last] of the rows from [from] to [to] picked and
  /// carried from [from] onto [onto], [frames] frames on.
  void carry(
    String from,
    String to, {
    required String onto,
    int last = 0,
    int frames = 3,
  }) {
    sweep(s, named(from), from: 0, to: last, over: named(to));
    drag(s, named(from), onto: named(onto), frames: frames);
  }

  /// [carry]'s drag let go: the drawings each row is left with, those the
  /// hand was shown, and an undo and a redo of them all at once.
  void expectLeft(Map<String, Map<int, int>> left) {
    final was = shown();
    final preview = s.dragPreview.value! as BlockMoveDragPreview;
    final landing = {
      for (final MapEntry(key: id, value: row) in preview.previewLayers.entries)
        id: row.timeline,
    };
    final steps = s.historyManager.undoCount;

    s.rangeMove.endFrameRangeMoveDrag(joinTakenNames: true);

    expect(shown(), left);
    for (final MapEntry(key: id, value: timeline) in landing.entries) {
      expect(s.layers.byId(id)!.timeline, timeline, reason: 'as it was shown');
    }
    expect(s.historyManager.undoCount, steps + 1);
    s.undo();
    expect(shown(), was);
    s.redo();
    expect(shown(), left);
  }

  test('🎯the row below a folder\'s, picked with it and carried a row down', () {
    stand(['F1/A', 'F1/B', 'F1', 'C']);
    final [a, b, c] = [for (final row in shown().values) row[0]!];

    carry('B', 'F1', onto: 'A');

    expectLeft({
      'A': {3: b},
      'B': {3: a},
      'C': {0: c},
    });
  });

  test('🎯the row above a folder\'s, picked with it', () {
    stand(['F1/A', 'F1/B', 'F1', 'C']);
    final [a, b, c] = [for (final row in shown().values) row[0]!];

    carry('C', 'F1', onto: 'B');

    expectLeft({
      'A': {3: a},
      'B': {3: c},
      'C': {3: b},
    });
  });

  test('🎯two rows with a folder\'s between them', () {
    stand(['F1/A', 'F1', 'F2/B', 'F2/C', 'F2', 'D']);
    final [a, b, c, d] = [for (final row in shown().values) row[0]!];

    carry('C', 'D', onto: 'A');

    expectLeft({
      'A': {0: a, 3: c},
      'B': {3: d},
      'C': {},
      'D': {3: b},
    });
  });

  test('🎯a folder in the folder picked: a row of the inner one is landed '
      'on', () {
    stand(['F1/A', 'F2/B', 'F1/F2', 'F1', 'C']);
    final [a, b, c] = [for (final row in shown().values) row[0]!];

    carry('C', 'F1', onto: 'B');

    expectLeft({
      'A': {3: a},
      'B': {3: c},
      'C': {3: b},
    });
  });

  test('🎯a block of the row landed on that was not picked goes on before the '
      'one that slides, and is there', () {
    stand(['F1/A', 'F1/B', 'F1', 'C']);
    s.selectLayer(named('B'));
    s.selectFrameIndex(1);
    s.createDrawingAtCurrentFrame();
    final [a, b, c] = [for (final row in shown().values) row[0]!];

    carry('C', 'F1', onto: 'B', frames: 5);

    expectLeft({
      'A': {5: a},
      'B': {5: c, 6: 0},
      'C': {5: b},
    });
  });

  group('the row landed on is linked beside itself:', () {
    late int a;
    late int c;

    /// A's one block on frame [aStandsOn], and A pasted linked above C.
    void standLinked({required int aStandsOn}) {
      stand(['F1/A', 'F1', 'C']);
      s.repository.updateLayer(
        layerId: named('A'),
        update: (row) =>
            row.copyWith(timeline: {aStandsOn: row.timeline[0]!}),
      );
      s.selectLayer(named('C'));
      copyRowsWithThePill(s, [named('A')]);
      pasteLinkedWithThePill(s);
      pastedLinked = s.activeLayer!.id;
      final was = shown();
      [a, c] = [was['A']![aStandsOn]!, was['C']![0]!];
    }

    test('🎯its other use keeps its own blocks', () {
      standLinked(aStandsOn: 1);

      carry('C', 'F1', onto: 'A', last: 1);

      expectLeft({
        'A': {3: c, 4: a},
        'C': {},
        'A too': {1: a},
      });
    });

    test('a cel that use shows goes to no other row for it, so the drag holds '
        '(F-136)', () {
      standLinked(aStandsOn: 0);

      carry('C', 'F1', onto: 'A');

      expect(s.dragPreview.value, isNull);
    });
  });

  test('🎯a row that only rides along is linked beside itself: its other use '
      'keeps its own blocks', () {
    stand(['F1/A', 'F1/B', 'F1', 'C']);
    s.selectLayer(named('C'));
    copyRowsWithThePill(s, [named('A')]);
    pasteLinkedWithThePill(s);
    pastedLinked = s.activeLayer!.id;
    final was = shown();
    final [a, b, c] = [for (final row in ['A', 'B', 'C']) was[row]![0]!];

    carry('C', 'F1', onto: 'B');

    expectLeft({
      'A': {3: a},
      'B': {3: c},
      'C': {3: b},
      'A too': {0: a},
    });
  });

  test('🎯the row landed on has one riding it: that one shows its own '
      'drawing still, under the one that came', () {
    stand(['F1/A', 'F1', 'C']);
    mirrorsOn(s, named('A'), 1);
    s.layerVerbs.renameActiveLayer('on A');
    final was = shown();
    final [a, c] = [was['A']![0]!, was['C']![0]!];

    carry('C', 'F1', onto: 'A');

    expectLeft({
      'A': {3: c},
      'on A': {3: 0},
      'C': {3: a},
    });
  });
}
