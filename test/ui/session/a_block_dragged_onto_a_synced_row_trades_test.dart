import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/cel_rekey.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_section_policy.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart';

import '../../helpers/a_cel_of_one_tile.dart';

/// 🗣️F-546 (유저 2026-11-03): 「일반행 복사해서 다른 어태치싱크행에
/// 붙여넣을수있듯이. 그게 그림교체로 작동하듯이, 일반행을 어태치싱크행으로
/// 블록을 드래그하는것도 가능하게. 지금은 어태치행으로 드래그하면 기준행의
/// 블록을 바꿔치도록 작동되고있음. 어태치행이랑 그림 바꿔치는느낌? 결과적으로
/// 그렇게되면됨. 발견되는것들 알아서 법 통일」.
///
/// A drag with a synced row on either end moves no block: the blocks it
/// carries trade pictures with the blocks they land on — the one the hand
/// holds with the one under the hand, the others beside it (H111).
void main() {
  setUp(cursorNotices.clear);

  /// A drawing row added over the active one: a new row's cel on frame 0,
  /// and one on each of [frames].
  LayerId drawingRow(EditorSessionManager s, List<int> frames) {
    s.layerStack.addLayerOfKind(LayerKind.animation);
    final row = s.activeLayer!.id;
    for (final frame in frames) {
      s.selectFrameIndex(frame);
      s.createDrawingAtCurrentFrame();
    }
    s.selectFrameIndex(0);
    return row;
  }

  /// [count] synced rows on [row], [placement] it.
  List<LayerId> mirrorsOn(
    EditorSessionManager s,
    LayerId row,
    int count, {
    AttachedPlacement placement = AttachedPlacement.above,
  }) {
    final mirrors = <LayerId>[];
    for (var n = 0; n < count; n += 1) {
      s.selectLayer(row);
      s.folders.addAttachedLayer(placement);
      mirrors.add(s.activeLayer!.id);
    }
    return mirrors;
  }

  /// A session over rows built by [build], every cel of every row painted
  /// its own red, the coordinator the canvas would hand the pixel verbs set
  /// up.
  EditorSessionManager sessionOf(void Function(EditorSessionManager) build) {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    build(s);
    final cut = s.requireActiveCut;
    final first = s.layers.firstWhere((row) => row.frames.isNotEmpty);
    s.pixelEditing.coordinator = BrushFrameEditingCoordinator(
      initialFrameKey: s.brushFrameKeyForCut(
        cut,
        first.id,
        first.frames.first.id,
      ),
      frameStore: s.renderCaches.brushFrameStore,
      sessionStore: BrushFrameEditSessionStore(canvasSize: cut.canvasSize),
      historyPolicy: const BrushHistoryPolicy(),
    );
    var red = 10;
    for (final row in s.layers) {
      for (final frame in row.frames) {
        paint(s, row.id, frame.id, red);
        red += 5;
      }
    }
    return s;
  }

  void sweep(
    EditorSessionManager s,
    LayerId row, {
    required int from,
    required int to,
    LayerId? over,
  }) {
    s.selectLayer(row);
    s.updateFrameRangeSelectionDrag(
      layerId: row,
      anchorIndex: from,
      headIndex: to,
      headLayerId: over,
    );
  }

  void drag(
    EditorSessionManager s,
    LayerId from, {
    required LayerId onto,
    int frames = 0,
  }) {
    expect(s.rangeMove.beginFrameRangeMoveDrag(from), isTrue, reason: '전제');
    s.rangeMove.updateFrameRangeMoveDrag(
      frameDelta: frames,
      targetLayerId: onto,
    );
  }

  List<CelPictureMove> shownMoves(EditorSessionManager s) =>
      switch (s.dragPreview.value) {
        BlockMoveDragPreview(:final picturesMoved) => picturesMoved,
        _ => const [],
      };

  /// The cut's conte (`LayerKind.storyboard`), made where the cut has none,
  /// with a cel on frame 0 and on each of [frames].
  LayerId conteRow(EditorSessionManager s, List<int> frames) {
    if (!s.layers.any((row) => row.kind == LayerKind.storyboard)) {
      s.layerStack.addLayerOfKind(LayerKind.storyboard);
    }
    final conte = s.layers.firstWhere(
      (row) => row.kind == LayerKind.storyboard,
    );
    s.selectLayer(conte.id);
    for (final frame in [0, ...frames]) {
      s.selectFrameIndex(frame);
      s.createDrawingAtCurrentFrame();
    }
    s.selectFrameIndex(0);
    return conte.id;
  }

  /// 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
  /// 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — the
  /// conte and the rows synced on it trade as every row does, by the same
  /// code.
  group('🎯the same on the conte and the rows synced on it (H75)', () {
    ({EditorSessionManager s, LayerId plain, LayerId conte, LayerId mirror})
    rows() {
      late LayerId plain;
      late LayerId conte;
      late LayerId mirror;
      final s = sessionOf((s) {
        conte = conteRow(s, [2, 4]);
        mirror = mirrorsOn(s, conte, 1).single;
        plain = drawingRow(s, [2]);
      });
      return (s: s, plain: plain, conte: conte, mirror: mirror);
    }

    test('a block dragged onto the conte\'s synced row trades pictures with '
        'it, and the conte keeps its own', () {
      final (:s, :plain, :conte, :mirror) = rows();
      final (a, b) = (redAt(s, plain, 0), redAt(s, mirror, 0));
      final conteRed = redAt(s, conte, 0);
      final rowsBefore = s.requireActiveCut.layers;
      sweep(s, plain, from: 0, to: 0);

      drag(s, plain, onto: mirror);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 0), a);
      expect(redAt(s, plain, 0), b);
      expect(redAt(s, conte, 0), conteRed);
      expect(s.requireActiveCut.layers, rowsBefore);
    });

    test('the conte\'s block dragged onto its own synced row trades, as a '
        'base onto its own mirror does', () {
      final (:s, plain: _, :conte, :mirror) = rows();
      final rowsBefore = s.requireActiveCut.layers;
      final (a, b) = (redAt(s, conte, 0), redAt(s, mirror, 2));
      sweep(s, conte, from: 0, to: 0);

      drag(s, conte, onto: mirror, frames: 2);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 2), a);
      expect(redAt(s, conte, 0), b);
      expect(s.requireActiveCut.layers, rowsBefore);
    });
  });

  group('🎯a block dragged onto a synced row', () {
    /// A plain row's cels on 0 and 2 beside a base's on 0, 2 and 4 and its
    /// synced row.
    ({EditorSessionManager s, LayerId plain, LayerId base, LayerId mirror})
    rows() {
      late LayerId plain;
      late LayerId base;
      late LayerId mirror;
      final s = sessionOf((s) {
        base = drawingRow(s, [2, 4]);
        mirror = mirrorsOn(s, base, 1).single;
        s.selectLayer(base);
        plain = drawingRow(s, [2]);
      });
      return (s: s, plain: plain, base: base, mirror: mirror);
    }

    test('trades pictures with the block it lands on: no block, cel, name or '
        'link moves, and one undo trades them back', () {
      final (:s, :plain, :base, :mirror) = rows();
      final (a, b) = (redAt(s, plain, 0), redAt(s, mirror, 0));
      final baseRed = redAt(s, base, 0);
      final rowsBefore = s.requireActiveCut.layers;
      final steps = s.historyManager.undoCount;
      sweep(s, plain, from: 0, to: 0);

      drag(s, plain, onto: mirror);
      expect(redAt(s, plain, 0), a, reason: 'nothing written yet');
      expect(redAt(s, mirror, 0), b);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 0), a);
      expect(redAt(s, plain, 0), b, reason: '유저: 「그림 바꿔치는느낌」');
      expect(
        redAt(s, base, 0),
        baseRed,
        reason: '유저: 「기준행의 블록을 바꿔치도록」 is what stops',
      );
      expect(s.requireActiveCut.layers, rowsBefore);
      expect(s.historyManager.undoCount, steps + 1);
      expect(s.frameRangeSelection.value!.layerId, mirror);
      expect(s.activeLayer!.id, mirror);

      s.undo();
      expect(redAt(s, plain, 0), a);
      expect(redAt(s, mirror, 0), b);
    });

    test('anywhere along the row: the block at the landing, as a paste at '
        'that frame takes it', () {
      final (:s, :plain, :base, :mirror) = rows();
      final a = redAt(s, plain, 0);
      final (held, standing) = (redAt(s, mirror, 2), redAt(s, mirror, 0));
      final baseBefore = s.layerById(base)!.timeline;
      sweep(s, plain, from: 0, to: 0);

      drag(s, plain, onto: mirror, frames: 2);
      expect(s.frameRangeSelection.value!.startIndex, 2);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 2), a);
      expect(redAt(s, plain, 0), held);
      expect(redAt(s, mirror, 0), standing);
      expect(s.frameRangeSelection.value!.startIndex, 2);
      expect(s.layerById(base)!.timeline, baseBefore);
    });

    test('its blocks, the first to the first of those from the landing, '
        'until either runs out', () {
      final (:s, :plain, :mirror, base: _) = rows();
      final (a0, a2) = (redAt(s, plain, 0), redAt(s, plain, 2));
      final (m2, m4) = (redAt(s, mirror, 2), redAt(s, mirror, 4));
      sweep(s, plain, from: 0, to: 2);

      drag(s, plain, onto: mirror, frames: 2);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 2), a0);
      expect(redAt(s, mirror, 4), a2);
      expect(redAt(s, plain, 0), m2);
      expect(redAt(s, plain, 2), m4);
    });

    test('the hand moved along one block shows the same pictures, and the '
        'selection follows it', () {
      final (:s, :plain, :mirror, base: _) = rows();
      sweep(s, plain, from: 0, to: 0);

      drag(s, plain, onto: mirror);
      final shown = s.dragPreview.value;
      expect(shownMoves(s), isNotEmpty);
      s.rangeMove.updateFrameRangeMoveDrag(
        frameDelta: 0,
        targetLayerId: mirror,
      );
      expect(identical(s.dragPreview.value, shown), isTrue);
      s.rangeMove.cancelFrameRangeMoveDrag();
      expect(s.frameRangeSelection.value!.layerId, plain);
    });

    test('⛔slid along by its own mirror it is the slide it was, over a block '
        'of its row or not', () {
      final (:s, :base, :mirror, plain: _) = rows();
      sweep(s, base, from: 0, to: 0, over: mirror);

      drag(s, mirror, onto: mirror, frames: 2);

      expect(shownMoves(s), isEmpty);
      s.rangeMove.cancelFrameRangeMoveDrag();
    });

    test('⛔a span of mirrors over no block still says so at the press', () {
      final (:s, :mirror, base: _, plain: _) = rows();
      sweep(s, mirror, from: 9, to: 9);

      expect(s.rangeMove.beginFrameRangeMoveDrag(mirror), isFalse);
      expect(cursorNotices.message, AppText.strings.noticeEditAttachOwner);
      cursorNotices.clear();
    });

    test('⛔where no block stands at the landing it is the move it was: the '
        'block goes to the base, and the mirror shows it', () {
      final (:s, :plain, :base, :mirror) = rows();
      final cel = s.layerById(plain)!.timeline[0]!.frameId;
      sweep(s, plain, from: 0, to: 0);

      drag(s, plain, onto: mirror, frames: 9);
      expect(shownMoves(s), isEmpty);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(s.layerById(base)!.timeline[9]?.frameId, cel);
      expect(s.layerById(plain)!.timeline[0], isNull);
    });
  });

  // 🗣️H111 (유저 2026-11-30): 「프레임블록 이동 규칙? 서로 블록 교체되는거,
  // 지금 코마수로 따져서 그만큼 이동하면 블록교체엿던거같은데, 쓸데없이
  // 복잡하고 싱크어태치행의 블록 그림교체에서 이상하게 작동하니 심플하게 커서가
  // 다른블록에 닿으면 으로 한다던가?」 — and H111-Q1: 「일반 행은 지금 그대로」.
  // ↩️The span's first block went to the block standing where its START had
  // come to, whichever cell the hand held: a block held by its tail traded
  // only a whole block's length on.
  group('🎯the block the hand holds goes to the block under the hand (H111)',
      () {
    /// [frames] and frame 0 of a new drawing row, each block [length]
    /// frames long.
    LayerId longRow(
      EditorSessionManager s,
      List<int> frames, {
      int length = 2,
    }) {
      final row = drawingRow(s, frames);
      for (final frame in [0, ...frames].reversed) {
        s.selectFrameIndex(frame);
        s.edgeDrag.setCommaForTimelineCursor(length);
      }
      s.selectFrameIndex(0);
      return row;
    }

    /// A base's blocks on 0, 2 and 4 under its synced row, and a plain
    /// row's on 0 and 2 — every block two frames long.
    ({EditorSessionManager s, LayerId plain, LayerId base, LayerId mirror})
    rows() {
      late LayerId plain;
      late LayerId base;
      late LayerId mirror;
      final s = sessionOf((s) {
        base = longRow(s, [2, 4]);
        mirror = mirrorsOn(s, base, 1).single;
        s.selectLayer(base);
        plain = longRow(s, [2]);
      });
      expect(
        [
          for (final MapEntry(key: start, value: block)
              in shownRow(s, mirror).timeline.entries)
            (start, block.length),
        ],
        [(0, 2), (2, 2), (4, 2)],
        reason: '⛔전제: blocks of two frames',
      );
      return (s: s, plain: plain, base: base, mirror: mirror);
    }

    /// The selection grabbed on [row] at frame [grab] and carried [frames]
    /// along, onto [onto] — the row it was grabbed on, with none named.
    void carry(
      EditorSessionManager s,
      LayerId row, {
      required int grab,
      required int frames,
      LayerId? onto,
    }) {
      expect(
        s.rangeMove.beginFrameRangeMoveDrag(row, grab),
        isTrue,
        reason: '전제',
      );
      s.rangeMove.updateFrameRangeMoveDrag(
        frameDelta: frames,
        targetLayerId: onto ?? row,
      );
    }

    test('held by its last cell, one step on stands the hand on the next '
        'block and trades with it — and the selection stands on that '
        'block', () {
      final (:s, :mirror, base: _, plain: _) = rows();
      final (m0, m2, m4) = (
        redAt(s, mirror, 0),
        redAt(s, mirror, 2),
        redAt(s, mirror, 4),
      );
      final rowsBefore = s.requireActiveCut.layers;
      sweep(s, mirror, from: 0, to: 1);

      carry(s, mirror, grab: 1, frames: 1);
      expect(shownMoves(s), isNotEmpty);
      expect(s.frameRangeSelection.value!.startIndex, 2);
      expect(s.frameRangeSelection.value!.endIndexExclusive, 4);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 0), m2);
      expect(redAt(s, mirror, 2), m0);
      expect(redAt(s, mirror, 4), m4);
      expect(s.requireActiveCut.layers, rowsBefore);
      expect(s.frameRangeSelection.value!.startIndex, 2);
      expect(s.frameRangeSelection.value!.endIndexExclusive, 4);
    });

    test('a step that leaves the hand on its own block trades nothing', () {
      final (:s, :mirror, base: _, plain: _) = rows();
      sweep(s, mirror, from: 2, to: 3);

      carry(s, mirror, grab: 2, frames: 1);
      expect(shownMoves(s), isEmpty, reason: 'one on, still its own');
      s.rangeMove.updateFrameRangeMoveDrag(
        frameDelta: 0,
        targetLayerId: mirror,
      );
      expect(shownMoves(s), isEmpty);
      s.rangeMove.cancelFrameRangeMoveDrag();

      sweep(s, mirror, from: 2, to: 3);
      carry(s, mirror, grab: 3, frames: -1);
      expect(shownMoves(s), isEmpty, reason: 'one back, still its own');
      s.rangeMove.cancelFrameRangeMoveDrag();
    });

    test('held by its first cell and carried one frame back, it trades with '
        'the block before', () {
      final (:s, :mirror, base: _, plain: _) = rows();
      final (m0, m2) = (redAt(s, mirror, 0), redAt(s, mirror, 2));
      sweep(s, mirror, from: 2, to: 3);

      carry(s, mirror, grab: 2, frames: -1);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 0), m2);
      expect(redAt(s, mirror, 2), m0);
      expect(s.frameRangeSelection.value!.startIndex, 0);
      expect(s.frameRangeSelection.value!.endIndexExclusive, 2);
    });

    test('of two blocks carried, the one held lands under the hand and the '
        'other on the block beside it', () {
      final (:s, :plain, :mirror, base: _) = rows();
      final (a0, a2) = (redAt(s, plain, 0), redAt(s, plain, 2));
      final (m0, m2, m4) = (
        redAt(s, mirror, 0),
        redAt(s, mirror, 2),
        redAt(s, mirror, 4),
      );
      sweep(s, plain, from: 0, to: 3);

      // Held by the second block's last cell, one step on: the hand is on
      // the mirror's third block.
      carry(s, plain, grab: 3, frames: 1, onto: mirror);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 2), a0);
      expect(redAt(s, mirror, 4), a2);
      expect(redAt(s, plain, 0), m2);
      expect(redAt(s, plain, 2), m4);
      expect(redAt(s, mirror, 0), m0);
      expect(s.frameRangeSelection.value!.startIndex, 2);
      expect(s.frameRangeSelection.value!.endIndexExclusive, 6);
    });

    test('the one that would land past the row\'s first block stays, and '
        'the one held still trades', () {
      final (:s, :plain, :mirror, base: _) = rows();
      final (a0, a2) = (redAt(s, plain, 0), redAt(s, plain, 2));
      final m0 = redAt(s, mirror, 0);
      sweep(s, plain, from: 0, to: 3);

      // Held by the second block and carried back onto the mirror's first.
      carry(s, plain, grab: 2, frames: -1, onto: mirror);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 0), a2);
      expect(redAt(s, plain, 2), m0);
      expect(redAt(s, plain, 0), a0, reason: 'nowhere to land');
    });

    test('⛔a hand on no block trades nothing: a mirror\'s block carried '
        'past the row\'s last is refused, as a move of it is', () {
      final (:s, :mirror, base: _, plain: _) = rows();
      final before = [for (final at in [0, 2, 4]) redAt(s, mirror, at)];
      sweep(s, mirror, from: 4, to: 5);

      carry(s, mirror, grab: 4, frames: 3);
      expect(shownMoves(s), isEmpty);
      s.rangeMove.endFrameRangeMoveDrag();

      expect([for (final at in [0, 2, 4]) redAt(s, mirror, at)], before);
    });

    test('rows landing on blocks of different reach: the selection stands '
        'over every block that took a picture', () {
      late LayerId mirror;
      late LayerId otherMirror;
      late LayerId otherBase;
      late LayerId lower;
      late LayerId upper;
      final s = sessionOf((s) {
        final base = longRow(s, [2, 4]);
        mirror = mirrorsOn(s, base, 1).single;
        otherBase = longRow(s, [], length: 6);
        otherMirror = mirrorsOn(
          s,
          otherBase,
          1,
          placement: AttachedPlacement.below,
        ).single;
        s.selectLayer(otherBase);
        lower = longRow(s, []);
        upper = longRow(s, []);
      });
      final order = [for (final row in sectionedLayerOrder(s.layers)) row.id];
      final at = order.indexOf(mirror);
      expect(
        order.sublist(at, at + 5),
        [mirror, otherMirror, otherBase, lower, upper],
        reason: '⛔전제: each source three rows over a mirror',
      );
      expect(shownRow(s, otherMirror).timeline[0]!.length, 6, reason: '전제');
      final (a, b) = (redAt(s, lower, 0), redAt(s, upper, 0));
      final (m, n) = (redAt(s, mirror, 2), redAt(s, otherMirror, 0));
      sweep(s, upper, from: 0, to: 1, over: lower);

      // Two frames on, the hand stands on the mirror's block on 2–3 and
      // on the other mirror's one block, 0–5.
      carry(s, lower, grab: 0, frames: 2, onto: mirror);
      expect(shownMoves(s), isNotEmpty);
      expect(s.frameRangeSelection.value!.startIndex, 0);
      expect(s.frameRangeSelection.value!.endIndexExclusive, 6);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 2), a);
      expect(redAt(s, otherMirror, 0), b);
      expect(redAt(s, lower, 0), m);
      expect(redAt(s, upper, 0), n);
    });

    test('with no frame named — a caller with no pointer — the span is held '
        'by the start of its first block', () {
      final (:s, :mirror, base: _, plain: _) = rows();
      final (m0, m2) = (redAt(s, mirror, 0), redAt(s, mirror, 2));
      sweep(s, mirror, from: 0, to: 1);

      drag(s, mirror, onto: mirror, frames: 1);
      expect(shownMoves(s), isEmpty, reason: 'frame 1 is its own block');
      s.rangeMove.updateFrameRangeMoveDrag(
        frameDelta: 2,
        targetLayerId: mirror,
      );
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, mirror, 0), m2);
      expect(redAt(s, mirror, 2), m0);
    });
  });

  group('every row on either end', () {
    /// Two attach groups side by side.
    ({
      EditorSessionManager s,
      LayerId base,
      LayerId mirror,
      LayerId otherBase,
      LayerId otherMirror,
    })
    groups() {
      late LayerId base;
      late LayerId mirror;
      late LayerId otherBase;
      late LayerId otherMirror;
      final s = sessionOf((s) {
        base = drawingRow(s, [2]);
        mirror = mirrorsOn(s, base, 1).single;
        s.selectLayer(base);
        otherBase = drawingRow(s, [2]);
        otherMirror = mirrorsOn(s, otherBase, 1).single;
      });
      return (
        s: s,
        base: base,
        mirror: mirror,
        otherBase: otherBase,
        otherMirror: otherMirror,
      );
    }

    void expectTraded(
      EditorSessionManager s,
      LayerId from,
      LayerId onto, {
      int frames = 0,
    }) {
      final rowsBefore = s.requireActiveCut.layers;
      final (a, b) = (redAt(s, from, 0), redAt(s, onto, frames));
      sweep(s, from, from: 0, to: 0);
      drag(s, from, onto: onto, frames: frames);
      s.rangeMove.endFrameRangeMoveDrag();
      expect(redAt(s, onto, frames), a);
      expect(redAt(s, from, 0), b);
      expect(s.requireActiveCut.layers, rowsBefore);
    }

    test('a base onto another group\'s mirror', () {
      final (:s, :base, :otherMirror, mirror: _, otherBase: _) = groups();
      expectTraded(s, base, otherMirror);
    });

    test('a mirror onto another group\'s', () {
      final (:s, :mirror, :otherMirror, base: _, otherBase: _) = groups();
      expectTraded(s, mirror, otherMirror);
    });

    test('a mirror onto a row of its own blocks', () {
      final (:s, :mirror, :otherBase, base: _, otherMirror: _) = groups();
      expectTraded(s, mirror, otherBase);
    });

    test('a base onto its own mirror, along the frames', () {
      final (:s, :base, :mirror, otherBase: _, otherMirror: _) = groups();
      expectTraded(s, base, mirror, frames: 2);
    });

    test('a mirror onto another of its group, along the frames', () {
      late LayerId first;
      late LayerId second;
      final s = sessionOf((s) {
        final base = drawingRow(s, [2]);
        [first, second] = mirrorsOn(s, base, 2);
      });
      expectTraded(s, first, second, frames: 2);
    });

    test('a block swept with its mirror trades once, the base\'s', () {
      final (:s, :base, :mirror, :otherMirror, otherBase: _) = groups();
      final (a, b) = (redAt(s, base, 0), redAt(s, otherMirror, 0));
      final kept = redAt(s, mirror, 0);
      sweep(s, base, from: 0, to: 0, over: mirror);

      drag(s, base, onto: otherMirror);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, otherMirror, 0), a);
      expect(redAt(s, base, 0), b);
      expect(redAt(s, mirror, 0), kept);
    });

    // 🗣️F-593-Q1 (유저 2026-11-15, 「(가) 맞바꾼다 — 싱크행과 같게」): a
    // picture row holding its picture takes a block as its picture, as a
    // synced row does. ↩️Its block was pinned, and a mirror dragged there
    // said to edit the owner.
    test('a mirror onto a picture row holding its picture trades with its '
        'block, as onto another mirror', () {
      late LayerId mirror;
      late LayerId image;
      final s = sessionOf((s) {
        mirror = mirrorsOn(s, drawingRow(s, []), 1).single;
        s.layerStack.addLayerOfKind(LayerKind.image);
        image = s.activeLayer!.id;
      });
      expect(shownRow(s, image).timeline[0]?.frameId, isNotNull, reason: '전제');
      final (a, b) = (redAt(s, mirror, 0), redAt(s, image, 0));
      sweep(s, mirror, from: 0, to: 0);

      drag(s, mirror, onto: image);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(cursorNotices.message, isNull);
      expect(redAt(s, image, 0), a);
      expect(redAt(s, mirror, 0), b);
    });

    test('a mirror with nothing at the landing still says to edit the owner',
        () {
      final (:s, :mirror, :otherBase, base: _, otherMirror: _) = groups();
      final rowsBefore = s.requireActiveCut.layers;
      sweep(s, mirror, from: 0, to: 0);

      drag(s, mirror, onto: otherBase, frames: 9);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(cursorNotices.message, AppText.strings.noticeEditAttachOwner);
      cursorNotices.clear();
      expect(s.requireActiveCut.layers, rowsBefore);
    });

    test('mirrors over one block of two take the press', () {
      late LayerId mirror;
      late LayerId otherMirror;
      final s = sessionOf((s) {
        mirror = mirrorsOn(s, drawingRow(s, [2]), 1).single;
        otherMirror = mirrorsOn(
          s,
          drawingRow(s, []),
          1,
          placement: AttachedPlacement.below,
        ).single;
      });
      sweep(s, otherMirror, from: 2, to: 2, over: mirror);
      expect(
        s.frameRangeSelection.value!.spanLayerIds,
        unorderedEquals([otherMirror, mirror]),
        reason: '전제',
      );

      expect(s.rangeMove.beginFrameRangeMoveDrag(mirror), isTrue);
      s.rangeMove.cancelFrameRangeMoveDrag();
    });

    test('mirrors of two groups take the press, and trade', () {
      late LayerId mirror;
      late LayerId otherBase;
      late LayerId otherMirror;
      final s = sessionOf((s) {
        final base = drawingRow(s, [2]);
        mirror = mirrorsOn(s, base, 1).single;
        otherBase = drawingRow(s, [2]);
        otherMirror = mirrorsOn(
          s,
          otherBase,
          1,
          placement: AttachedPlacement.below,
        ).single;
      });
      expect(
        [for (final row in sectionedLayerOrder(s.layers)) row.id],
        containsAllInOrder([mirror, otherMirror, otherBase]),
        reason: '전제',
      );
      final (a, b) = (redAt(s, otherMirror, 0), redAt(s, mirror, 0));
      final (c, d) = (redAt(s, otherBase, 2), redAt(s, otherMirror, 2));
      sweep(s, otherMirror, from: 0, to: 0, over: mirror);
      expect(
        s.frameRangeSelection.value!.spanLayerIds,
        unorderedEquals([otherMirror, mirror]),
        reason: '전제',
      );

      drag(s, mirror, onto: otherMirror, frames: 2);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, otherBase, 2), a);
      expect(redAt(s, otherMirror, 2), b);
      expect(redAt(s, otherMirror, 0), c);
      expect(redAt(s, mirror, 0), d);
    });
  });

  group('several rows', () {
    /// Rows in the order the walk takes them: a base, its two mirrors [far]
    /// and [near], and [lower] and [upper].
    ({
      EditorSessionManager s,
      LayerId upper,
      LayerId lower,
      LayerId near,
      LayerId far,
      LayerId base,
    })
    stack({List<int> upperCels = const [2]}) {
      late LayerId upper;
      late LayerId lower;
      late LayerId base;
      final s = sessionOf((s) {
        base = drawingRow(s, [2, 4]);
        final mirrors = mirrorsOn(s, base, 2);
        s.selectLayer(mirrors.last);
        lower = drawingRow(s, [2]);
        upper = drawingRow(s, upperCels);
      });
      final order = [for (final row in sectionedLayerOrder(s.layers)) row.id];
      final at = order.indexOf(lower);
      expect(order.sublist(at - 3, at + 2), [
        base,
        order[at - 2],
        order[at - 1],
        lower,
        upper,
      ], reason: '전제');
      return (
        s: s,
        upper: upper,
        lower: lower,
        near: order[at - 1],
        far: order[at - 2],
        base: base,
      );
    }

    test('🎯all landing on synced rows trade together, in one step', () {
      final (:s, :upper, :lower, :near, :far, base: _) = stack();
      final (a, b) = (redAt(s, upper, 0), redAt(s, lower, 0));
      final (m, n) = (redAt(s, near, 0), redAt(s, far, 0));
      final steps = s.historyManager.undoCount;
      sweep(s, upper, from: 0, to: 0, over: lower);

      drag(s, lower, onto: far);
      expect(
        s.frameRangeSelection.value!.spanLayerIds,
        unorderedEquals([near, far]),
      );
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, near, 0), a);
      expect(redAt(s, far, 0), b);
      expect(redAt(s, upper, 0), m);
      expect(redAt(s, lower, 0), n);
      expect(s.historyManager.undoCount, steps + 1);
    });

    for (final frames in [0, 2]) {
      test('⛔one row landing on a synced row and one on a row of its own is '
          'the rigid move it was, $frames frames along', () {
        final (:s, :upper, :lower, :near, far: _, base: _) = stack();
        sweep(s, upper, from: 0, to: 0, over: lower);

        drag(s, lower, onto: near, frames: frames);

        expect(shownMoves(s), isEmpty, reason: 'a block leaves the row');
        s.rangeMove.cancelFrameRangeMoveDrag();
      });
    }

    test('a row of the span with no block in it stands aside', () {
      final (:s, :upper, :lower, :near, far: _, base: _) = stack(
        upperCels: const [],
      );
      final (a, b) = (redAt(s, lower, 2), redAt(s, near, 2));
      sweep(s, upper, from: 2, to: 2, over: lower);

      drag(s, lower, onto: near);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, near, 2), a);
      expect(redAt(s, lower, 2), b);
    });

    test('⛔a landing that gives a cel twice holds: a trade hangs every '
        'picture it takes', () {
      late List<LayerId> mirrors;
      final s = sessionOf((s) {
        mirrors = mirrorsOn(s, drawingRow(s, [2, 4]), 3);
      });
      final order = [
        for (final row in sectionedLayerOrder(s.layers))
          if (mirrors.contains(row.id)) row.id,
      ];
      final [nearest, middle, farthest] = order;
      List<int> pictures() => [
        for (final row in order)
          for (final frame in [0, 2, 4]) redAt(s, row, frame),
      ];
      final before = pictures();
      sweep(s, nearest, from: 0, to: 2, over: middle);

      drag(s, middle, onto: farthest, frames: 2);

      expect(shownMoves(s), isEmpty);
      s.rangeMove.endFrameRangeMoveDrag();
      expect(pictures(), before);
    });
  });

  // 🗣️F-593-Q1 (유저 2026-11-15): 「(가) 맞바꾼다 — 싱크행과 같게」 — 「일반
  // 행의 블록을 그림이 있는 이미지 레이어로 끌어다 놓으면, 어태치 싱크행처럼
  // 그림을 맞바꿀까요?」. ↩️A picture row's block is pinned, and a block
  // dragged onto it moved nothing.
  group('🎯a block dragged onto a picture row holding its picture', () {
    /// A plain row's cels on 0 and 2, and a picture row born with its picture.
    ({EditorSessionManager s, LayerId plain, LayerId image}) rows() {
      late LayerId plain;
      late LayerId image;
      final s = sessionOf((s) {
        plain = drawingRow(s, [2]);
        s.layerStack.addLayerOfKind(LayerKind.image);
        image = s.activeLayer!.id;
      });
      expect(shownRow(s, image).timeline[0]?.frameId, isNotNull, reason: '전제');
      return (s: s, plain: plain, image: image);
    }

    test('trades pictures with its block: no block, cel or name moves, and '
        'one undo trades them back', () {
      final (:s, :plain, :image) = rows();
      final (a, b) = (redAt(s, plain, 0), redAt(s, image, 0));
      final rowsBefore = s.requireActiveCut.layers;
      final steps = s.historyManager.undoCount;
      sweep(s, plain, from: 0, to: 0);

      drag(s, plain, onto: image);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, image, 0), a);
      expect(redAt(s, plain, 0), b);
      expect(s.requireActiveCut.layers, rowsBefore);
      expect(s.historyManager.undoCount, steps + 1);

      s.undo();
      expect(redAt(s, plain, 0), a);
      expect(redAt(s, image, 0), b);
    });

    test('anywhere along its hold: the block the hold shows, as a paste '
        'there takes it (F-140)', () {
      final (:s, :plain, :image) = rows();
      final (a, b) = (redAt(s, plain, 2), redAt(s, image, 0));
      sweep(s, plain, from: 2, to: 2);

      drag(s, plain, onto: image, frames: 3);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, image, 0), a);
      expect(redAt(s, plain, 2), b);
    });

    test("and the picture row's block dragged onto a plain row's trades the "
        'same way — either end, as a synced row on either end does', () {
      final (:s, :plain, :image) = rows();
      final (a, b) = (redAt(s, image, 0), redAt(s, plain, 0));
      sweep(s, image, from: 0, to: 0);

      drag(s, image, onto: plain);
      s.rangeMove.endFrameRangeMoveDrag();

      expect(redAt(s, plain, 0), a);
      expect(redAt(s, image, 0), b);
      expect(cursorNotices.message, isNull);
    });

    test("⛔the picture row's block slid along its own row moves nothing and "
        'says nothing — its press began no drag, and said nothing', () {
      final (:s, plain: _, :image) = rows();
      final b = redAt(s, image, 0);
      final rowsBefore = s.requireActiveCut.layers;
      sweep(s, image, from: 0, to: 0);

      drag(s, image, onto: image, frames: 2);

      expect(shownMoves(s), isEmpty);
      s.rangeMove.endFrameRangeMoveDrag();
      expect(s.requireActiveCut.layers, rowsBefore);
      expect(redAt(s, image, 0), b);
      expect(cursorNotices.message, isNull);
    });

    test('⛔onto a picture row standing EMPTY nothing lands — its one block is '
        'still a cel a drag does not make there', () {
      final (:s, :plain, :image) = rows();
      s.selectLayer(image);
      s.selectFrameIndex(0);
      s.deleteSelectionSubject();
      expect(shownRow(s, image).timeline, isEmpty, reason: '전제: empty');
      final a = redAt(s, plain, 0);
      final rowsBefore = s.requireActiveCut.layers;
      sweep(s, plain, from: 0, to: 0);

      drag(s, plain, onto: image);

      expect(shownMoves(s), isEmpty);
      s.rangeMove.endFrameRangeMoveDrag();
      expect(s.requireActiveCut.layers, rowsBefore);
      expect(redAt(s, plain, 0), a);
    });
  });
}

/// [row] as the rail shows it.
Layer shownRow(EditorSessionManager s, LayerId row) =>
    s.layers.firstWhere((layer) => layer.id == row);

/// Paints [red] over the first tile of [row]'s cel [cel].
void paint(EditorSessionManager s, LayerId row, FrameId cel, int red) {
  final cut = s.requireActiveCut;
  s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
    s.brushFrameKeyForCut(cut, row, cel),
    aCelFilled(cut.canvasSize, [red, 0, 0, 255]),
  );
}

/// The red of what [row] shows at [frame], 0 for an empty cel.
int redAt(EditorSessionManager s, LayerId row, int frame) {
  final cel = shownRow(s, row).timeline[frame]!.frameId!;
  final tile = s.pixelEditing.coordinator!
      .currentSurfaceOf(s.brushFrameKeyForCut(s.requireActiveCut, row, cel))
      .tileAt(TileCoord(x: 0, y: 0));
  return tile == null ? 0 : tile.readPixels((_, view) => view[0]);
}
