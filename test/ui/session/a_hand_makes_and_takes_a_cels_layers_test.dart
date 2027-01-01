import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart'
    show CelNodeHeld, CelNodeRowAddress;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:collection/collection.dart' show IterableIntegerExtension;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart' show drawingRow, redOf;
import '../../helpers/pill_row_clipboard.dart' show linkDuplicateActiveRow;
import '../../helpers/two_linked_cuts.dart';

/// Card a-cel-holds-layers-of-its-own (2026-12-31): which layer of a cel the
/// hand is left on, and the number a new one takes. A step undone takes its
/// layer out of the cel and leaves the layer's picture under its number, for
/// the redo to find ([CelLayerVerbs]).
void main() {
  late EditorSessionManager session;
  late LayerId row;
  late FrameId cel;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    row = drawingRow(session, const [4]);
    cel = session.layerById(row)!.frames.first.id;
    session.selectFrameIndex(0);
  });
  tearDown(() => session.dispose());

  Frame held() => session.layerById(row)!.frameById(cel)!;
  bool drawn(int number) =>
      session.renderCaches.brushFrameStore.celHasRenderableContent(
        session.brushFrameKeyForCut(
          session.activeCutOrNull!,
          row,
          PictureId.at(cel, number),
        ),
      );

  test('🚨a layer made after a copy was undone is blank: it takes a number '
      'the copy did not', () {
    session.renderCaches.brushFrameStore.storeBakedSurface(
      session.brushFrameKeyForCut(
        session.activeCutOrNull!,
        row,
        PictureId.first(cel),
      ),
      aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
    );
    session.celLayers.duplicate(
      [(row: row, cel: cel, at: const [0])],
      nameOf: (node) => node.name,
    );
    final copy = held().layers.layers.last.number;
    expect(drawn(copy), isTrue, reason: '⛔premise: the copy has its picture');

    session.undo();
    expect(held().layers.layers, hasLength(1), reason: '⛔premise: undone');
    session.celLayers.add(row, cel);

    final made = held().layers.layers.last.number;
    expect(held().layers.layers, hasLength(2));
    expect(drawn(made), isFalse);
    expect(made, greaterThan(copy));
    expect(session.standingCelLayers.numberIn(row, held()), made);
  });

  test('and so is one made in a cut that shows the cel of another', () {
    final cuts = TwoLinkedCuts();
    final s = cuts.s;
    s.selectCut(cuts.two);
    s.celLayers.duplicate(
      [(row: cuts.rowInTwo, cel: cuts.cel, at: const [0])],
      nameOf: (_) => null,
    );
    s.undo();
    s.celLayers.add(cuts.rowInTwo, cuts.cel);

    final layers = cuts.rowOf(cuts.two).frameById(cuts.cel)!.layers.layers;
    expect(layers, hasLength(2));
    expect(redOf(s, cuts.inTwo.atLayer(layers.last.number)), 0);
  });

  test("a layer's number counts the layers of its own cel alone", () {
    final other = drawingRow(session, const [4]);
    final beside = session.layerById(other)!.frames.first.id;
    for (final _ in [1, 2, 3]) {
      session.celLayers.add(other, beside);
    }
    session.renderCaches.brushFrameStore.storeBakedSurface(
      session.brushFrameKeyForCut(
        session.activeCutOrNull!,
        other,
        PictureId.at(beside, 4),
      ),
      aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
    );

    session.celLayers.add(row, cel);
    expect(held().layers.layers.last.number, 2);
  });

  // 상담 2027-01-01: a movie row's one cel is one a picture once rasterized,
  // and a layer of it copied then copied nothing, with no word.
  test('🎯a layer held in a cel its file was taken apart from is the one '
      'drawn where it was seen: under the playhead, or where it first is', () {
    final verbs = session.celLayers;
    final whole = (row: row, cel: cel, at: const [0]);
    // As a movie's one cel is shown: over many frames.
    final born = session.layerById(row)!;
    session.repository.replaceLayer(
      layer: born.copyWith(
        timeline: {
          ...born.timeline,
          0: TimelineExposure.drawing(cel, length: 4),
        },
      ),
    );
    final under = verbs.heldPastItsFile(whole, here: 2);
    final elsewhere = verbs.heldPastItsFile(whole, here: 9);
    expect(under(), whole, reason: 'it is there yet');

    final before = session.layerById(row)!;
    session.repository.replaceLayer(
      layer: before.copyWith(
        frames: [
          for (final frame in before.frames)
            if (frame.id != cel) frame,
          for (var at = 0; at < 4; at += 1)
            Frame(id: FrameId('picture $at'), duration: 1),
        ],
        timeline: {
          ...before.timeline,
          for (var at = 0; at < 4; at += 1)
            at: TimelineExposure.drawing(FrameId('picture $at'), length: 1),
        },
      ),
    );

    expect(
      under(),
      (row: row, cel: const FrameId('picture 2'), at: const [0]),
    );
    expect(elsewhere()?.cel, const FrameId('picture 0'));
    verbs.duplicate([under()!], nameOf: (node) => node.name);
    expect(
      session
          .layerById(row)!
          .frameById(const FrameId('picture 2'))!
          .layers
          .layers,
      hasLength(2),
    );
  });

  // 🔬Clip Studio Paint EX's own (검증/메인PC 2027-01-01, card
  // a-cel-holds-layers-of-its-own), its four rows and the one between: the
  // cel holds 1 and 2 over it. Left on [left], or on the one made.
  for (final (said, from, edit, left)
      in <(String, int, void Function(), int?)>[
    ('a new layer', 1, () => session.celLayers.add(row, cel), null),
    (
      'one taken out',
      2,
      () => session.celLayers.delete([(row: row, cel: cel, at: const [1])]),
      1,
    ),
    (
      'a copy',
      1,
      () => session.celLayers.duplicate(
        [(row: row, cel: cel, at: const [0])],
        nameOf: (node) => node.name,
      ),
      null,
    ),
    (
      'a merge down',
      2,
      () {
        final upper = (row: row, cel: cel, at: const [1]);
        session.celLayers.landMergeDown(
          upper,
          session.celLayers.mergeDownOf(upper)!,
          aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
        );
      },
      null,
    ),
    (
      'a name',
      1,
      () => session.celLayers.rename([
        (row: row, cel: cel, at: const [1]),
      ], 'lines'),
      1,
    ),
  ]) {
    test('🎯$said undone stands the hand where it stood right before it, and '
        'redone where it was left right after — moved in between or not', () {
      session.celLayers.add(row, cel);
      int stood() => session.standingCelLayers.numberIn(row, held());
      for (final moved in [false, true]) {
        session.celLayers.standOn(row, cel, from);
        final steps = session.historyManager.undoCount;
        edit();
        final numbers = [
          for (final layer in held().layers.layers) layer.number,
        ];
        final after = left ?? numbers.max;
        expect(stood(), after);
        expect(session.historyManager.undoCount, steps + 1);

        if (moved) {
          session.celLayers.standOn(
            row,
            cel,
            numbers.firstWhere((it) => it != from, orElse: () => after),
          );
        }
        session.undo();
        expect(stood(), from, reason: 'undone, moved: $moved');

        session.celLayers.standOn(row, cel, from == 1 ? 2 : 1);
        session.redo();
        expect(stood(), after, reason: 'redone, moved: $moved');
        session.undo();
        expect(stood(), from, reason: 'and undone again');
      }
    });
  }

  // Several at once are one step, and answer as one does.
  for (final (said, edit) in <(String, void Function(List<CelNodeHeld>))>[
    ('taken out', (held) => session.celLayers.delete(held)),
    (
      'copied',
      (held) => session.celLayers.duplicate(held, nameOf: (_) => null),
    ),
  ]) {
    test('🎯several $said in two cels, undone, stand the hand where it stood '
        'right before it in each', () {
      final other = session.layerById(row)!.frames.last.id;
      expect(other, isNot(cel), reason: 'premise');
      for (final it in [cel, other]) {
        session.celLayers
          ..add(row, it)
          ..add(row, it)
          ..standOn(row, it, 2);
      }
      List<int> stood() => [
        for (final it in [cel, other])
          session.standingCelLayers.numberIn(
            row,
            session.layerById(row)!.frameById(it)!,
          ),
      ];
      final steps = session.historyManager.undoCount;
      edit([
        for (final it in [cel, other])
          for (final at in const [1, 2]) (row: row, cel: it, at: [at]),
      ]);
      final after = stood();
      expect(after, isNot([2, 2]), reason: 'premise: the hand was handed on');
      expect(session.historyManager.undoCount, steps + 1);

      session.celLayers.standOn(row, cel, 1);
      session.undo();
      expect(stood(), [2, 2]);
      session.redo();
      expect(stood(), after);
    });
  }

  test('the canvas hears where an undo stands the hand', () {
    session.celLayers.add(row, cel);
    session.celLayers.standOn(row, cel, 1);
    session.celLayers.add(row, cel);
    var turns = 0;
    void turned() => turns += 1;
    session.standingCelLayers.turns.addListener(turned);
    addTearDown(
      () => session.standingCelLayers.turns.removeListener(turned),
    );
    session.undo();
    expect(turns, greaterThan(0));
  });

  test('🚨a cel two rows of a cut share is edited once by a hand on both: '
      'nothing goes but what is selected, and nothing comes twice', () {
    session.celLayers
      ..add(row, cel)
      ..add(row, cel);
    session.selectLayer(row);
    final before = {for (final it in session.requireActiveCut.layers) it.id};
    linkDuplicateActiveRow(session);
    final twin = session.requireActiveCut.layers
        .where((it) => !before.contains(it.id))
        .single
        .id;
    expect(
      session.layerById(twin)!.frameById(cel),
      isNotNull,
      reason: 'premise: one cel',
    );
    List<int> numbers() => [
      for (final layer in held().layers.layers) layer.number,
    ];
    final lowest = [
      for (final of in [row, twin]) (row: of, cel: cel, at: const [0]),
    ];
    final was = numbers();
    expect(was, hasLength(3), reason: 'premise');

    session.celLayers.delete(lowest);
    expect(numbers(), was.sublist(1));
    session.undo();

    session.celLayers.duplicate(lowest, nameOf: (_) => null);
    expect(numbers(), hasLength(4));
    session.undo();

    // One cel held on the one row and another on the other: each write reads
    // the row as the one before left it, and both rows hold both.
    final other = session.layerById(row)!.frames.last.id;
    expect(other, isNot(cel), reason: 'premise');
    session.celLayers.add(row, other);
    List<int> held2(LayerId of, FrameId it) => [
      for (final layer
          in session.layerById(of)!.frameById(it)!.layers.layers)
        layer.number,
    ];
    final others = held2(row, other);
    final both = [
      (row: row, cel: cel, at: const [0]),
      (row: twin, cel: other, at: const [0]),
    ];
    session.celLayers.lay(both, (now) => now.withEye(isVisible: false));
    for (final of in [row, twin]) {
      for (final it in [cel, other]) {
        expect(
          session.layerById(of)!.frameById(it)!.layers.layers.first.laying
              .isVisible,
          isFalse,
        );
      }
    }
    session.celLayers.delete(both);
    for (final of in [row, twin]) {
      expect(held2(of, cel), was.sublist(1));
      expect(held2(of, other), others.sublist(1));
    }
  });

  // 🚨A ROW WHOSE LINK WAS CUT KEEPS THE IDS ITS CELS HAD, and its cels are
  // others: nothing done to what is held on one of the two rows is done to
  // the other (F-759, 검증 2027-01-01).
  group('of two rows whose link was cut', () {
    late LayerId parted;

    List<String> saidOn(LayerId of) => [
      for (final layer in session.layerById(of)!.frameById(cel)!.layers.layers)
        '${layer.number}${layer.name ?? ''}'
            '${layer.laying.isVisible ? '' : '-'}',
    ];

    setUp(() {
      session.celLayers
        ..add(row, cel)
        ..add(row, cel);
      session.selectLayer(row);
      final before = {for (final it in session.requireActiveCut.layers) it.id};
      linkDuplicateActiveRow(session);
      parted = session.requireActiveCut.layers
          .singleWhere((it) => !before.contains(it.id))
          .id;
      session.layerVerbs.unlinkLayers([parted]);
      for (final of in [row, parted]) {
        expect(saidOn(of), ['1', '2', '3'], reason: '⛔premise: one id');
      }
    });

    /// The second layer on the one row and the lowest on the other.
    List<CelNodeHeld> onBoth() => [
      (row: row, cel: cel, at: const [1]),
      (row: parted, cel: cel, at: const [0]),
    ];

    test('each loses what was held on it, and nothing else', () {
      session.celLayers.delete(onBoth());
      expect([saidOn(row), saidOn(parted)], [
        ['1', '3'],
        ['2', '3'],
      ]);
      session.undo();
      expect([saidOn(row), saidOn(parted)], [
        ['1', '2', '3'],
        ['1', '2', '3'],
      ]);
    });

    test('each is laid, named, copied and put in a folder of its own', () {
      session.celLayers
        ..lay(onBoth(), (now) => now.withEye(isVisible: false))
        ..rename(onBoth(), 'x');
      expect(
        [saidOn(row), saidOn(parted)],
        [
          ['1', '2x-', '3'],
          ['1x-', '2', '3'],
        ],
      );
      session.celLayers.duplicate(onBoth(), nameOf: (_) => 'y');
      expect(
        [saidOn(row), saidOn(parted)],
        [
          // Two cels of one id count their numbers in one run.
          ['1', '2x-', '4y-', '3'],
          ['1x-', '5y-', '2', '3'],
        ],
      );
      session.celLayers.folder(onBoth(), laying: laidPlain);
      List<bool> folders(LayerId of) => [
        for (final node
            in session.layerById(of)!.frameById(cel)!.layers.nodes)
          node is CelFolder,
      ];
      expect(
        [folders(row), folders(parted)],
        [
          [false, true, false, false],
          [true, false, false, false],
        ],
      );
    });

    int stoodOn(LayerId of) => session.standingCelLayers.numberIn(
      of,
      session.layerById(of)!.frameById(cel)!,
    );

    // The next stroke goes there (검증 2027-01-01).
    test('each is stood in on a layer of its own, and a layer come and undone '
        'in the one moves nothing in the other', () {
      session.celLayers
        ..standOn(parted, cel, 3)
        ..standOn(row, cel, 1);
      expect((stoodOn(row), stoodOn(parted)), (1, 3));
      session.celLayers.add(row, cel);
      expect((stoodOn(row), stoodOn(parted)), (4, 3));
      session.undo();
      expect((stoodOn(row), stoodOn(parted)), (1, 3));
      session.redo();
      expect((stoodOn(row), stoodOn(parted)), (4, 3));
    });

    test('each stands where the one they shared was stood in when the link '
        'was cut, and where that is undone they are stood in as one', () {
      int uses() => session.repository.requireProject().linkRegistry.useCountOf(
        cutId: session.requireActiveCut.id,
        layerId: parted,
      );
      // The first press may only walk to where it was done.
      for (var press = 0; press < 3 && uses() == 1; press += 1) {
        session.undo();
      }
      expect(uses(), 2, reason: '⛔premise: linked again');
      session.celLayers.standOn(row, cel, 2);
      expect(stoodOn(parted), 2, reason: '⛔premise: one cel');
      // Another name to go by: what is come to for the first time is stood
      // on by it.
      final other = session.layerById(row)!.frames.last.id;
      session.celLayers
        ..add(row, other)
        ..standOn(row, other, 1);

      session.layerVerbs.unlinkLayers([parted]);
      session.celLayers.standOn(row, cel, 1);
      expect((stoodOn(row), stoodOn(parted)), (1, 2));

      for (var press = 0; press < 3 && uses() == 1; press += 1) {
        session.undo();
      }
      expect((stoodOn(row), stoodOn(parted)), (1, 1));
    });

    test('a cel held whole on the one takes none of what is held in the '
        "other's", () {
      session.deleteCelNodes([
        (row: parted, cel: cel, at: const []),
        (row: row, cel: cel, at: const [1]),
      ]);
      expect(saidOn(row), ['1', '3']);
      expect(session.layerById(parted)!.frameById(cel), isNull);
    });
  });

  for (final onTheLinked in [false, true]) {
    test('🚨a cel deleted on ${onTheLinked ? 'a linked row' : 'its row'} goes '
        'with every block that shows it on the rows of its cut linked to it, '
        'and comes back with one undo', () {
      session.celLayers.add(row, cel);
      session.selectLayer(row);
      final before = {for (final it in session.requireActiveCut.layers) it.id};
      linkDuplicateActiveRow(session);
      final twin = session.requireActiveCut.layers
          .singleWhere((it) => !before.contains(it.id))
          .id;
      List<List<(int, FrameId?)>> shown() => [
        for (final id in [row, twin])
          [
            for (final MapEntry(key: at, value: block)
                in session.layerById(id)!.timeline.entries)
              (at, block.frameId),
          ],
      ];
      final was = shown();
      expect([
        for (final blocks in was) blocks.any((block) => block.$2 == cel),
      ], [true, true], reason: '⛔premise');
      final steps = session.historyManager.undoCount;

      session.deleteCelNodes([
        (row: onTheLinked ? twin : row, cel: cel, at: const []),
      ]);
      expect(shown(), [
        for (final blocks in was)
          [
            for (final block in blocks)
              if (block.$2 != cel) block,
          ],
      ]);
      for (final id in [row, twin]) {
        expect(
          session.layerById(id)!.frameById(cel),
          isNull,
          reason: 'out of their bank',
        );
      }
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      expect(shown(), was);
      expect(held().layers.layers, hasLength(2));

      // Both of them named is the one cel once.
      session.deleteCelNodes([
        for (final id in [row, twin]) (row: id, cel: cel, at: const []),
      ]);
      expect(shown().expand((it) => it).where((it) => it.$2 == cel), isEmpty);
      session.undo();
      expect(shown(), was);
    });
  }

  for (final ofALinkedRow in [false, true]) {
    test('🚨a cel taken off a cut with '
        'a layer in it selected too${ofALinkedRow ? ', on a linked row,' : ''} '
        'keeps the layer in the linked cut that shows it still, and lets go of '
        'both', () {
      final t = TwoLinkedCuts();
      t.s.selectCut(TwoLinkedCuts.one);
      t.s.celLayers.add(t.row, t.cel);
      t.s.selectLayer(t.row);
      final before = {for (final it in t.s.requireActiveCut.layers) it.id};
      linkDuplicateActiveRow(t.s);
      final twin = t.s.requireActiveCut.layers
          .singleWhere((it) => !before.contains(it.id))
          .id;
      final verbs = t.s.rowSelectionVerbs;
      verbs.rowSelection.value = [
        CelNodeRowAddress((row: t.row, cel: t.cel, at: const [])),
        CelNodeRowAddress((
          row: ofALinkedRow ? twin : t.row,
          cel: t.cel,
          at: const [0],
        )),
      ];
      t.s.deleteCelNodes(verbs.selectedCelNodes);
      Layer rowIn(CutId of) => t.cutOf(of).layers.byId(
        of == TwoLinkedCuts.one ? t.row : t.rowInTwo,
      )!;
      bool shows(CutId of) =>
          rowIn(of).timeline.values.any((it) => it.frameId == t.cel);
      expect((shows(TwoLinkedCuts.one), shows(t.two)), (false, true));
      expect(rowIn(t.two).frameById(t.cel)!.layers.layers, hasLength(2));
      expect(redOf(t.s, t.inTwo), TwoLinkedCuts.shared);
      expect(verbs.selectedCelNodes, isEmpty);

      // Deleted there too, it is laid nowhere and leaves the bank.
      t.s
        ..selectCut(t.two)
        ..deleteCelNodes([(row: t.rowInTwo, cel: t.cel, at: const [])]);
      expect(shows(t.two), isFalse);
      for (final cut in [TwoLinkedCuts.one, t.two]) {
        expect(rowIn(cut).frameById(t.cel), isNull);
      }
      t.s.undo();
      expect((shows(TwoLinkedCuts.one), shows(t.two)), (false, true));
      expect(redOf(t.s, t.inTwo), TwoLinkedCuts.shared);
      // An undo of another cut's step would walk there first.
      t.s
        ..selectCut(TwoLinkedCuts.one)
        ..undo();
      expect(shows(TwoLinkedCuts.one), isTrue);
      expect(verbs.selectedCelNodes, isEmpty);
    });
  }

  test('🚨a synced attach row\'s cel deleted is emptied in both linked cuts, '
      'its picture being one, and every block stays (F-765-Q14)', () {
    final t = TwoLinkedCuts();
    final s = t.s;
    s
      ..selectCut(TwoLinkedCuts.one)
      ..selectLayer(t.row);
    final known = {for (final it in s.requireActiveCut.layers) it.id};
    s.folders.addAttachedLayer(AttachedPlacement.above);
    final attached = s.requireActiveCut.layers.singleWhere(
      (it) => !known.contains(it.id),
    );
    final there = t.there(attached.id);
    final own = attached.baseFrameLinks[t.cel]!;
    BrushFrameKey keyIn(CutId cut, LayerId row) =>
        s.brushFrameKeyForCut(t.cutOf(cut), row, PictureId.first(own));
    final keys = [keyIn(TwoLinkedCuts.one, attached.id), keyIn(t.two, there)];
    t.paint(keys.first, 77);
    List<int> reds() => [for (final key in keys) redOf(s, key)];
    expect(reds(), [77, 77], reason: '⛔premise');
    final tracks = s.repository.requireProject().tracks;
    final steps = s.historyManager.undoCount;

    s.deleteCelNodes([(row: attached.id, cel: own, at: const [])]);
    expect(reds(), [0, 0]);
    expect(t.shown(), (TwoLinkedCuts.shared, TwoLinkedCuts.shared));
    expect(s.repository.requireProject().tracks, tracks);
    expect(s.historyManager.undoCount, steps + 1);
    s.undo();
    expect(reds(), [77, 77]);
  });

  test('one taken out hands the hand on to the one right under it, and to '
      'the lowest where none was', () {
    session.celLayers
      ..add(row, cel)
      ..add(row, cel);
    expect(session.standingCelLayers.numberIn(row, held()), 3);

    session.celLayers.delete([(row: row, cel: cel, at: const [2])]);
    expect(session.standingCelLayers.numberIn(row, held()), 2);
    session.undo();

    // The one under it, and not the topmost.
    session.celLayers.standOn(row, cel, 2);
    session.celLayers.delete([(row: row, cel: cel, at: const [1])]);
    expect(session.standingCelLayers.numberIn(row, held()), 1);
    session.undo();
    session.celLayers.delete([(row: row, cel: cel, at: const [2])]);

    session.celLayers.standOn(row, cel, 1);
    session.celLayers.delete([(row: row, cel: cel, at: const [0])]);
    expect(session.standingCelLayers.numberIn(row, held()), 2);
  });

  test('and one that stood over it takes no hand: neither of one taken out, '
      'nor of two made one', () {
    int stood() => session.standingCelLayers.numberIn(row, held());
    session.celLayers
      ..add(row, cel)
      ..add(row, cel)
      ..standOn(row, cel, 2);
    final middle = (row: row, cel: cel, at: const [1]);
    final merged = session.celLayers.mergeDownOf(middle)!;
    session.celLayers.landMergeDown(
      middle,
      merged,
      aCelOfManyColours(session.activeCutOrNull!.canvasSize, 1),
    );
    expect(held().layers.layers.last.number, 3, reason: '⛔premise');
    expect(stood(), merged.number);

    session.undo();
    expect(stood(), 2, reason: '⛔premise');
    session.celLayers.delete([middle]);
    expect(stood(), 1);

    session.undo();
    session.celLayers.standOn(row, cel, 1);
    session.celLayers.delete([(row: row, cel: cel, at: const [0])]);
    expect(stood(), 2, reason: 'none under it: the lowest left');
  });

  test('another layer picked in a cel beside the one stood on is a turn, '
      'and the same one again none', () {
    final other = session.layerById(row)!.frames.last;
    expect(other.id, isNot(cel), reason: '⛔premise');
    session.celLayers.add(row, other.id);
    final standing = session.standingCelLayers;
    final turns = standing.turns.value;
    standing.pick(row, other.id, 1);
    expect(standing.turns.value, turns + 1);
    standing.pick(row, other.id, 1);
    expect(standing.turns.value, turns + 1);
  });
}
