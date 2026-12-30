import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/conte_group.dart' show storyboardLayerForCut;
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/storyboard_coverage.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
/// 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — and
/// (11-27) 「그림교체라던가 잘라내기나 뭐 그런 로직들있잖아. 싱크나 프리나
/// 그런데서 하는것들. 행 간 선택이라던가. 다 콘티 레이어에서도
/// 사용가능하게」.
///
/// THE MATRIX, CLOSED BY ONE CODE: every block verb the timeline's pill and
/// hand give — copy, cut, paste, linked paste and delete, standing and on a
/// selected block; a drag across rows — onto the plain row and inside
/// its own attach group — and along one; a sweep across rows —
/// pressed on each row of the CONTE's family (the conte, a row synced on
/// it, a row riding it free) answers what it answers on the same row of a
/// DRAWING's family (the drawing, its synced row, its free row): the same
/// buttons lit, the same blocks, the same pictures in them, the same memos
/// on them, the same band, the same row stood on. A rule that left the
/// conte out would split the two here.
///
/// 🗣️F-629 (유저 2026-12-01): 「콘티레이어 아직도 블록 규칙 사본존재하네.
/// 최대한 일반레이어랑 똑같이 … 블록 여러개 선택후 엣지조절시 일반레이어처럼
/// 일괄조작 안되고 엣지 누른 블록만 조절됨」 — the EDGES join the matrix, by
/// both doors the conte's family is gripped through: its rows on the
/// timeline, and the panels' grips, against a drawing's family on the
/// timeline. ⚠️The conte's own LEADING edges on the panels are the cut's
/// (유저 2026-08-02) and stand out of it (F-629-Q1).
///
/// The answers are said by ROLE — which row of the family, which block,
/// whose picture — not by id, so the two families compare.
///
/// The memo is the block's: its ACTION and its handwriting
/// (`ExposureMemo.inkId`, 유저 2026-09-25 conte-drawing-target: 「해당
/// 콘티레이어의 해당 콘티블록에 데이터 저장하는느낌」) stay with the block
/// where only a picture moves (I-98: 「내부 그림만 바꿔치기 하는 느낌」) —
/// on the conte as on a drawing.
void main() {
  setUp(cursorNotices.clear);

  const roles = ['plain', 'base', 'synced', 'free'];

  /// A family on the row [base] makes (cels on 0, 4 and 8), with a row
  /// synced on it and one riding it free (cels on 0, 4 and 8 too, held to
  /// cover the cut), beside a plain drawing row (cels on 0 and 4) — every
  /// block's memo naming it.
  ({EditorSessionManager s, Map<String, LayerId> rows}) familyOn(
    LayerId Function(EditorSessionManager s, List<int> frames) base,
  ) {
    late Map<String, LayerId> rows;
    final s = sessionOf((s) {
      final head = base(s, [4, 8]);
      final synced = mirrorsOn(s, head, 1).single;
      s.selectLayer(head);
      s.folders.addAttachedLayer(
        AttachedPlacement.above,
        mode: AttachedMode.free,
      );
      final free = s.activeLayer!.id;
      for (final frame in [0, 4, 8]) {
        s.selectFrameIndex(frame);
        s.createDrawingAtCurrentFrame();
      }
      // As a row riding the conte holds them by its law (F-650) — so the
      // two families' free rows start alike, as their bases do.
      s.exposureVerbs.retimeKeepingTheCutOnItsRow({
        free: {0: 4, 4: 4, 8: s.requireActiveCut.duration - 8},
      });
      s.selectLayer(head);
      final plain = drawingRow(s, [4]);
      rows = {'plain': plain, 'base': head, 'synced': synced, 'free': free};
    });
    // A synced row keeps no blocks of its own — it shows its base's — so
    // its memos are the base's.
    for (final role in roles) {
      final row = rows[role]!;
      final kept = s.requireActiveCut.layers.firstWhere((at) => at.id == row);
      for (final start in kept.timeline.keys.toList()) {
        s.cutCommandCoordinator.updateExposureMemo(
          cutId: s.requireActiveCut.id,
          layerId: row,
          blockStartIndex: start,
          memo: ExposureMemo(note: '$role@$start', actionMemo: 'act $role'),
        );
      }
    }
    s.selectLayer(rows['plain']!);
    s.selectFrameIndex(0);
    return (s: s, rows: rows);
  }

  /// A drawing row ([drawingRow]) whose blocks cover the cut as the conte's
  /// do — each held to the next, the last to the cut's end — so the two
  /// families start alike: the conte's cover is its own, a drawing's new
  /// cel is one frame.
  LayerId drawingCoveringTheCut(EditorSessionManager s, List<int> frames) {
    final row = drawingRow(s, frames);
    final starts = [0, ...frames];
    final end = s.requireActiveCut.duration;
    s.exposureVerbs.retimeKeepingTheCutOnItsRow({
      row: {
        for (final (index, start) in starts.indexed)
          start: (index + 1 < starts.length ? starts[index + 1] : end) - start,
      },
    });
    return row;
  }

  /// Whose picture each red is, by where it stood when the family was made.
  Map<int, String> picturesOf(
    EditorSessionManager s,
    Map<String, LayerId> rows,
  ) => {
    0: 'empty',
    for (final role in roles)
      for (final start in shownRow(s, rows[role]!).timeline.keys)
        redAt(s, rows[role]!, start): '$role@$start',
  };

  /// Where each row of the family on its base ends, by role.
  Map<String, int> endsOf(
    EditorSessionManager s,
    Map<String, LayerId> rows,
  ) => {
    for (final role in roles.skip(1))
      role: shownRow(s, rows[role]!).timeline.entries.fold(
        0,
        (end, entry) => math.max(end, entry.key + (entry.value.length ?? 0)),
      ),
  };

  /// What [s] shows, said by role: each row's blocks — start, length, whose
  /// picture, which drawing (by first sight), its memo — the band, and the
  /// row stood on.
  ///
  /// The base, its synced row and its free row are read as a base of
  /// [kind] holds them — the free row by the law it keeps riding the conte
  /// (🗣️F-650: 「일반 콘티 레이어랑 법 통일」): a kind that covers the cut
  /// without gaps ([LayerKind.coversWithoutGaps]
  /// — the conte's, design E: 「its blocks TILE the cut … deleting a block
  /// hands its frames to the one before it」) fills what a verb left open,
  /// as its store does ([storyboardTimelineFilledToCover]) — each to the
  /// family's furthest end where that runs past the cut, as the conte's cut
  /// rides its rows' end (🗣️F-91: 「컷길이 바뀌는걸 원하는게 맞으니까 법
  /// 나누지말고」) and every row riding it holds to the cut.
  /// Those are the conte's own, not a verb's: the verbs answer alike before
  /// them.
  String answerOf(
    EditorSessionManager s,
    Map<String, LayerId> rows,
    Map<int, String> pictures, {
    LayerKind? kind,
  }) {
    final roleOf = {
      for (final MapEntry(:key, :value) in rows.entries) value: key,
    };
    final drawings = <Object, int>{};
    final out = StringBuffer();
    final end = [
      s.requireActiveCut.duration,
      ...endsOf(s, rows).values,
    ].reduce(math.max);
    for (final role in roles) {
      final row = rows[role]!;
      final shown = shownRow(s, row).timeline;
      final timeline = role != 'plain' && (kind?.coversWithoutGaps ?? false)
          ? storyboardTimelineFilledToCover(
                  timeline: SplayTreeMap.of(shown),
                  cutDuration: end,
                  conteStart: 0,
                ) ??
                shown
          : shown;
      out.write('$role:');
      for (final start in timeline.keys.toList()..sort()) {
        final block = timeline[start]!;
        final cel = block.frameId;
        final picture = cel == null
            ? '-'
            : pictures[redOfCel(s, row, cel)] ?? 'new';
        final drawing = cel == null
            ? '-'
            : drawings.putIfAbsent(cel, () => drawings.length);
        out.write(
          ' [$start+${block.length} $picture d$drawing'
          '${block.ghost ? ' ghost' : ''}'
          ' ${block.memo?.note ?? ''}/${block.memo?.actionMemo ?? ''}]',
        );
      }
      out.writeln();
    }
    final band = s.frameRangeSelection.value;
    out.writeln(
      band == null
          ? 'band: none'
          : 'band: ${band.startIndex}-${band.endIndexExclusive} '
                '${[for (final id in band.layerIds) roleOf[id] ?? 'other']}',
    );
    out.write('stood: ${roleOf[s.activeLayer?.id] ?? 'other'}');
    return out.toString();
  }

  void standOn(EditorSessionManager s, LayerId row, int frame) {
    s.clearTimelineSelections();
    s.selectLayer(row);
    s.selectFrameIndex(frame);
  }

  /// The block of [row] over [from]..[to] selected, as a sweep on it.
  void select(EditorSessionManager s, LayerId row, int from, int to) {
    s.clearTimelineSelections();
    sweep(s, row, from: from, to: to);
  }

  /// The selection carried [frames] along, onto [onto] — what a hand's
  /// drag lands; whether it could be grabbed at all.
  bool dragged(
    EditorSessionManager s,
    LayerId from, {
    required LayerId onto,
    int frames = 0,
  }) {
    if (!s.rangeMove.beginFrameRangeMoveDrag(from)) {
      return false;
    }
    s.rangeMove.updateFrameRangeMoveDrag(
      frameDelta: frames,
      targetLayerId: onto,
    );
    s.rangeMove.endFrameRangeMoveDrag();
    return true;
  }

  /// What a grip on the panels on [edge] of [row]'s block at [start]
  /// begins, as the panels' edges begin it (`_StoryboardPanelEdges`): on
  /// the conte a trailing edge is its panel's comma and the last one the
  /// cut's own end; on a row riding it, its own block's edge.
  bool panelGrip(
    EditorSessionManager s,
    LayerId row,
    int start,
    TimelineBlockEdge edge,
  ) {
    final cut = s.requireActiveCut;
    if (storyboardLayerForCut(cut)?.id != row) {
      return s.edgeDrag.beginStripRowEdgeDrag(
        cutId: cut.id,
        layerId: row,
        blockStartIndex: start,
        edge: edge,
      );
    }
    expect(edge, TimelineBlockEdge.end, reason: 'F-629-Q1');
    final last = shownRow(s, row).timeline.keys.reduce(math.max);
    return start == last
        ? s.edgeDrag.beginCutEdgeDrag(cutId: cut.id, edge: edge)
        : s.edgeDrag.beginStoryboardCommaDrag(
            cutId: cut.id,
            blockStartIndex: start,
          );
  }

  /// A hand on [edge] of [row]'s block at [start], carried [frames] on and
  /// let go — on the panels where [onThePanels] and the row is the conte's
  /// family's, else on the timeline; whether it could be gripped.
  bool edgeDragged(
    EditorSessionManager s,
    LayerId row,
    int start,
    TimelineBlockEdge edge, {
    required int frames,
    bool onThePanels = false,
  }) {
    final edges = s.edgeDrag;
    if (onThePanels && s.layerById(row)!.kind == LayerKind.storyboard) {
      if (!panelGrip(s, row, start, edge)) {
        return false;
      }
      edges.updateCutEdgeDrag(frames);
      edges.endCutEdgeDrag();
      return true;
    }
    if (!edges.beginExposureEdgeDrag(
      layerId: row,
      blockStartIndex: start,
      edge: edge,
    )) {
      return false;
    }
    edges.updateExposureEdgeDrag(frames);
    edges.endExposureEdgeDrag();
    return true;
  }

  /// [row]'s last block's start.
  int lastOf(EditorSessionManager s, LayerId row) =>
      shownRow(s, row).timeline.keys.reduce(math.max);

  ToolbarPanelContext pill(EditorSessionManager s) =>
      TimelineToolbarPanelContext(s);

  /// The pill [row] is pressed through: the panels' for the conte's family
  /// where [onThePanels], else the timeline's.
  ToolbarPanelContext pillFor(
    EditorSessionManager s,
    LayerId row, {
    required bool onThePanels,
  }) => onThePanels && s.layerById(row)!.kind == LayerKind.storyboard
      ? StoryboardToolbarPanelContext(s)
      : pill(s);

  /// Each verb pressed with [it] the row of the role under test and
  /// [plain] the plain row beside the family; it says which buttons were
  /// lit on the way.
  final verbs =
      <
        String,
        String Function(
          EditorSessionManager s,
          LayerId it,
          LayerId plain,
          LayerId synced,
        )
      >{
        'copy standing on its first block, paste standing on its last': (
          s,
          it,
          _,
          _,
        ) {
          standOn(s, it, 0);
          final copy = pill(s).canCopyFrame;
          pill(s).copyFrame();
          standOn(s, it, 8);
          final paste = pill(s).canPasteIndependentFrame;
          pill(s).pasteIndependentFrame();
          return 'copy $copy paste $paste';
        },
        'cut standing on its second block': (s, it, _, _) {
          standOn(s, it, 4);
          final cut = pill(s).canCutRun;
          pill(s).cutRun();
          return 'cut $cut';
        },
        // 🗣️H75 ❌ (검증 2026-12-04): the conte's FIRST and LAST blocks cut
        // drew its cut in, 24 → 12 — the first pulling the second panel's
        // picture twelve frames ahead of every other row — where the same
        // blocks deleted hand their frames to a neighbour. A cut is a
        // delete that keeps what it took, at the row's head and tail as in
        // its middle.
        for (final (name, frame) in [('first', 0), ('last', 8)]) ...{
          'cut standing on its $name block': (s, it, _, _) {
            standOn(s, it, frame);
            final cut = pill(s).canCutRun;
            pill(s).cutRun();
            return 'cut $cut';
          },
          'delete standing on its $name block': (s, it, _, _) {
            standOn(s, it, frame);
            final press = pill(s).deletePress();
            press?.call();
            return 'delete ${press != null}';
          },
        },
        'its last block selected and cut': (s, it, _, _) {
          select(s, it, 8, s.requireActiveCut.duration - 1);
          final cut = pill(s).canCutRun;
          pill(s).cutRun();
          return 'cut $cut';
        },
        'the plain row\'s picture pasted standing on its second block': (
          s,
          it,
          plain,
          _,
        ) {
          standOn(s, plain, 0);
          pill(s).copyFrame();
          standOn(s, it, 4);
          final paste = pill(s).canPasteIndependentFrame;
          pill(s).pasteIndependentFrame();
          return 'paste $paste';
        },
        'the plain row\'s picture pasted linked on its second block': (
          s,
          it,
          plain,
          _,
        ) {
          standOn(s, plain, 0);
          pill(s).copyFrame();
          standOn(s, it, 4);
          final paste = pill(s).canPasteLinkedFrame;
          pill(s).pasteLinkedFrame();
          return 'linked $paste';
        },
        'delete standing on its second block': (s, it, _, _) {
          standOn(s, it, 4);
          final press = pill(s).deletePress();
          press?.call();
          return 'delete ${press != null}';
        },
        'its first block selected, copied and pasted on the plain row': (
          s,
          it,
          plain,
          _,
        ) {
          select(s, it, 0, 3);
          final copy = pill(s).canCopyFrame;
          pill(s).copyFrame();
          standOn(s, plain, 4);
          final paste = pill(s).canPasteIndependentFrame;
          pill(s).pasteIndependentFrame();
          return 'copy $copy paste $paste';
        },
        'its second block selected and cut': (s, it, _, _) {
          select(s, it, 4, 7);
          final cut = pill(s).canCutRun;
          pill(s).cutRun();
          return 'cut $cut';
        },
        'its second block selected and deleted': (s, it, _, _) {
          select(s, it, 4, 7);
          final press = pill(s).deletePress();
          press?.call();
          return 'delete ${press != null}';
        },
        'the plain row\'s first block dragged onto it': (s, it, plain, _) {
          select(s, plain, 0, 3);
          return 'grabbed ${dragged(s, plain, onto: it)}';
        },
        'its first block dragged onto the plain row': (s, it, plain, _) {
          select(s, it, 0, 3);
          return 'grabbed ${dragged(s, it, onto: plain)}';
        },
        // 🗣️F-330 (유저 2026-10-10) · I-98 (10-14): a hop inside one attach
        // group trades the pictures — 「내부 그림만 바꿔치기 하는 느낌」.
        'its first block dragged onto its family\'s synced row': (
          s,
          it,
          _,
          synced,
        ) {
          select(s, it, 0, 3);
          return 'grabbed ${dragged(s, it, onto: synced)}';
        },
        'its family\'s synced row\'s first block dragged onto it': (
          s,
          it,
          _,
          synced,
        ) {
          select(s, synced, 0, 3);
          return 'grabbed ${dragged(s, synced, onto: it)}';
        },
        'its first block dragged along it, four frames on': (s, it, _, _) {
          select(s, it, 0, 3);
          return 'grabbed ${dragged(s, it, onto: it, frames: 4)}';
        },
        'a sweep from it onto the plain row': (s, it, plain, _) {
          s.clearTimelineSelections();
          sweep(s, it, from: 0, to: 4, over: plain);
          return 'swept';
        },
        'a sweep from the plain row onto it': (s, it, plain, _) {
          s.clearTimelineSelections();
          sweep(s, plain, from: 0, to: 4, over: it);
          return 'swept';
        },
        for (final panels in [false, true]) ...{
          'its second block\'s trailing edge dragged two on, standing'
              '${panels ? ' — on the panels' : ''}': (s, it, _, _) {
            standOn(s, it, 4);
            final ok = edgeDragged(
              s,
              it,
              4,
              TimelineBlockEdge.end,
              frames: 2,
              onThePanels: panels,
            );
            return 'gripped $ok';
          },
          'its first two blocks selected, the first\'s trailing edge dragged '
              'two on${panels ? ' — on the panels' : ''}': (s, it, _, _) {
            select(s, it, 0, 7);
            final ok = edgeDragged(
              s,
              it,
              0,
              TimelineBlockEdge.end,
              frames: 2,
              onThePanels: panels,
            );
            return 'gripped $ok';
          },
          'its last blocks selected, the last\'s trailing edge dragged one '
              'on${panels ? ' — on the panels, the cut\'s end' : ''}': (
            s,
            it,
            _,
            _,
          ) {
            select(s, it, 4, s.requireActiveCut.duration - 1);
            final ok = edgeDragged(
              s,
              it,
              lastOf(s, it),
              TimelineBlockEdge.end,
              frames: 1,
              onThePanels: panels,
            );
            return 'gripped $ok';
          },
          'a band over it and the plain row, its first block\'s trailing '
              'edge dragged one on${panels ? ' — on the panels' : ''}': (
            s,
            it,
            plain,
            _,
          ) {
            s.clearTimelineSelections();
            sweep(s, it, from: 0, to: 4, over: plain);
            final ok = edgeDragged(
              s,
              it,
              0,
              TimelineBlockEdge.end,
              frames: 1,
              onThePanels: panels,
            );
            return 'gripped $ok';
          },
          // Longer, not shorter: a conte's cut rides its row's end
          // (F-91), which a drawing's cut does not — [answerOf] reads past
          // the cut, never short of it.
          'its first two blocks selected, comma 5'
              '${panels ? ' — on the panels' : ''}': (s, it, _, _) {
            select(s, it, 0, 7);
            final bar = pillFor(s, it, onThePanels: panels);
            final lit = bar.canSetComma;
            bar.setComma(5);
            return 'comma $lit';
          },
          'its second block selected, X'
              '${panels ? ' — on the panels' : ''}': (s, it, _, _) {
            select(s, it, 4, 7);
            final bar = pillFor(s, it, onThePanels: panels);
            final lit = bar.canBlankExposure;
            bar.blankExposure();
            return 'x $lit';
          },
        },
        'its first two blocks selected, the second\'s leading edge dragged '
            'one back': (s, it, _, _) {
          select(s, it, 0, 7);
          final ok = edgeDragged(
            s,
            it,
            4,
            TimelineBlockEdge.start,
            frames: -1,
          );
          return 'gripped $ok';
        },
      };

  /// THE CONTE'S OWN RULES — the cells where the conte answers what a
  /// drawing does not, each because someone said so: what is pressed
  /// there instead, said as what it lights and leaves.
  ///
  /// 🗣️F-107 (유저 2026-09-12): 「콘티레이어에선 불가능한 버튼 비활성화.
  /// 우선 프레임의 x버튼」 — an X makes an empty cell, which a covering row
  /// has none of: on the conte the X is dark and nothing moves, by either
  /// panel's pill — and on its free row, which keeps its law (F-650). (Its
  /// synced row answers as a drawing's.)
  ///
  /// 🗣️F-756 (유저 2026-12-30): 「제대로 둘이 버튼 나누게. 패널길이변경은
  /// 지금처럼, 컷길이 변경은 …」 — on the panels the last one's trailing edge
  /// is the CUT's end, which acts on no band (F-619-Q1): the last panel takes
  /// what the cut grew by, whatever is selected with it.
  final kept = <(String, String), String Function(
    EditorSessionManager s,
    LayerId it,
    LayerId plain,
    LayerId synced,
  )>{
    for (final verb in verbs.keys)
      if (verb.startsWith('its second block selected, X'))
        for (final role in const ['base', 'free'])
          (verb, role): (s, it, _, _) {
            select(s, it, 4, 7);
            return 'x false';
          },
    (
      'its last blocks selected, the last\'s trailing edge dragged one on '
          '— on the panels, the cut\'s end',
      'base',
    ): (s, it, _, _) {
      final ok = edgeDragged(
        s,
        it,
        lastOf(s, it),
        TimelineBlockEdge.end,
        frames: 1,
      );
      select(s, it, 4, s.requireActiveCut.duration - 1);
      return 'gripped $ok';
    },
  };

  /// [verb] pressed on the row of [role] of the family on [base]: what was
  /// lit, then what shows — the base's rows read as a base of [kind] holds
  /// them ([answerOf]). [instead] presses that in its place.
  String answer(
    LayerId Function(EditorSessionManager s, List<int> frames) base,
    String verb,
    String role, {
    LayerKind? kind,
    String Function(
      EditorSessionManager s,
      LayerId it,
      LayerId plain,
      LayerId synced,
    )?
    instead,
  }) {
    final (:s, :rows) = familyOn(base);
    final pictures = picturesOf(s, rows);
    final lit = (instead ?? verbs[verb]!)(
      s,
      rows[role]!,
      rows['plain']!,
      rows['synced']!,
    );
    return '$lit\n${answerOf(s, rows, pictures, kind: kind)}';
  }

  test('⛔전제: the two families stand alike before anything is pressed, '
      'and the one is the conte\'s', () {
    final drawing = familyOn(drawingCoveringTheCut);
    final conte = familyOn(conteRow);

    expect(
      conte.s.layerById(conte.rows['base']!)!.kind,
      LayerKind.storyboard,
    );
    expect(
      drawing.s.layerById(drawing.rows['base']!)!.kind,
      LayerKind.animation,
    );
    expect(
      conte.s.layerById(conte.rows['free']!)!.kind,
      LayerKind.storyboard,
      reason: 'the row riding the conte is gripped on the panels',
    );
    expect(
      answerOf(conte.s, conte.rows, picturesOf(conte.s, conte.rows)),
      answerOf(drawing.s, drawing.rows, picturesOf(drawing.s, drawing.rows)),
    );
  });

  for (final verb in verbs.keys) {
    group(verb, () {
      for (final role in roles.skip(1)) {
        final instead = kept[(verb, role)];
        if (instead != null) {
          test('on the conte\'s $role row, the conte\'s own rule', () {
            expect(
              answer(conteRow, verb, role),
              answer(conteRow, verb, role, instead: instead),
            );
          });
          continue;
        }
        test('on the conte\'s $role row as on a drawing\'s', () {
          expect(
            answer(conteRow, verb, role),
            answer(
              drawingCoveringTheCut,
              verb,
              role,
              kind: LayerKind.storyboard,
            ),
          );
        });
      }
    });
  }
}
