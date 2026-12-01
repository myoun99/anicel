import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/clipboard/layer_copy_payload.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/services/project_lookup.dart'
    show projectLayersAnywhere;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/layer_clipboard.dart';
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart'
    show seekStoryboardGlobalFrame;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

/// 🗣️a-cut-of-a-selected-conte-row-takes-the-frame-Q2 (유저 2026-12-01,
/// 「둘다 추천대로」 — a): 「S행째 — 보드가 S행도 담는다」 — S행을 선택하고
/// 잘라내기 = S행을 트랙에서 들어내 손에 든다, 복사 = 손에 든다. 붙여넣기는
/// 서 있는 트랙의 S행들 사이, 서 있는 행 위에 내려놓는다(컷 레이어 붙여넣기와
/// 같은 법).
///
/// ↩️The row board held the cut's rows alone: an S row selected, the pill's
/// copy and cut took the block under it on either panel, while Delete took
/// the row (F-359).
void main() {
  LayerClipboard rowsOf(EditorSessionManager s) => s.layerClipboard;

  final panels = <String, ToolbarPanelContext Function(EditorSessionManager)>{
    'the timeline': TimelineToolbarPanelContext.new,
    'the conte panel': StoryboardToolbarPanelContext.new,
  };

  List<Layer> sRows(EditorSessionManager s) => s.activeTrack.seLayers;

  Layer sRow(EditorSessionManager s, LayerId id) =>
      sRows(s).firstWhere((row) => row.id == id);

  /// The rows named, selected the way a rail press selects them.
  void select(EditorSessionManager s, List<LayerId> ids) {
    s.rowSelectionVerbs.beginRowSelection(LayerRowAddress(ids.first));
    s.rowSelectionVerbs.rowSelection.value = [
      for (final id in ids) LayerRowAddress(id),
    ];
  }

  /// A film whose track holds S1 · S2 — S1 with a sound 「a」 on frames 3–4,
  /// its speaker off, its level at half and its tag's line hidden — and a
  /// cut whose row A is stood on.
  ({EditorSessionManager s, LayerId a, LayerId s1, LayerId s2}) aFilm() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final a = s.activeLayerId!;
    final s1 = sRows(s)[0].id;
    final s2 = sRows(s)[1].id;
    s.selectLayer(s1);
    s.selectFrameIndex(3);
    s.seEntries.createSeEntryAtCurrentFrame(name: 'a', lengthFrames: 2);
    final plain = sRow(s, s1);
    s.historyManager.execute(
      UpdateLayerTimelineCommand(
        repository: s.repository,
        before: plain,
        after: plain.copyWith(
          muted: true,
          seSound: const SeSound(totalVolume: 0.5),
          seNameTag: const SeNameTag(showLine: false),
        ),
      ),
    );
    s.selectLayer(a);
    expect(sRows(s), hasLength(2), reason: '⛔전제: the track\'s floor');
    return (s: s, a: a, s1: s1, s2: s2);
  }

  /// Every row id the project holds, each once.
  void idsAreOnce(EditorSessionManager s) {
    final ids = [
      for (final row in projectLayersAnywhere(s.repository.requireProject()))
        row.id,
    ];
    expect(ids.toSet(), hasLength(ids.length), reason: 'an id twice: $ids');
  }

  for (final MapEntry(key: panel, value: pill) in panels.entries) {
    group('on $panel, an S row selected', () {
      test('🎯the copy takes the ROW: the board holds it, and the frame '
          'board lets go', () {
        final f = aFilm();
        select(f.s, [f.s1]);

        expect(pill(f.s).canCopyFrame, isTrue);
        pill(f.s).copyFrame();

        expect(rowsOf(f.s).hasLayerClipboard, isTrue);
        expect(
          f.s.clipboard.copiedFrameStatusText,
          'Copy: -',
          reason: '↩️the block under it was what went in hand',
        );
      });

      test('🎯잘라내기 lifts it off its track, in hand — one undo puts it '
          'back', () {
        final f = aFilm();
        f.s.layerStack.addSeLane();
        final steps = f.s.historyManager.undoCount;
        select(f.s, [f.s1]);

        expect(pill(f.s).canCutRun, isTrue);
        pill(f.s).cutRun();

        expect([for (final row in sRows(f.s)) row.id], isNot(contains(f.s1)));
        expect(rowsOf(f.s).hasLayerClipboard, isTrue);
        expect(f.s.historyManager.undoCount, steps + 1);

        f.s.undo();
        expect([for (final row in sRows(f.s)) row.id], contains(f.s1));
      });

      test('at the track\'s floor of two, 잘라내기 is dark and lifts '
          'nothing — the copy still takes the row', () {
        final f = aFilm();
        select(f.s, [f.s1]);

        expect(pill(f.s).canCutRun, isFalse);
        expect(pill(f.s).canCopyFrame, isTrue);
        pill(f.s).cutRun();
        expect(sRows(f.s), hasLength(2));
      });

      test('its paste lands it among the track\'s S rows, right above the '
          'S row stood on', () {
        final f = aFilm();
        select(f.s, [f.s1]);
        pill(f.s).copyFrame();
        f.s.clearRowSelection();
        f.s.selectLayer(f.s1);

        expect(pill(f.s).canPasteIndependentFrame, isTrue);
        pill(f.s).pasteIndependentFrame();

        final rows = sRows(f.s);
        expect(rows, hasLength(3));
        expect([rows.first.id, rows.last.id], [f.s1, f.s2]);
        expect(rows[1].name, rows.first.name);
      });
    });
  }

  test('two of three S rows cut: the floor keeps one on the track, and the '
      'hand holds only the one that went', () {
    final f = aFilm();
    f.s.layerStack.addSeLane();
    select(f.s, [f.s1, f.s2]);

    TimelineToolbarPanelContext(f.s).cutRun();

    expect(sRows(f.s), hasLength(2), reason: '⛔전제: the floor of two');
    f.s.clearRowSelection();
    rowsOf(f.s).pasteRows();
    expect(sRows(f.s), hasLength(3), reason: 'one row in hand, not two');
  });

  test('the payload keeps an S row\'s speaker, sound and tag through a '
      're-spelling', () {
    final f = aFilm();
    final payload = copyLayerToPayload(
      sRow(f.s, f.s1),
    ).copyWith(timeline: const {});

    expect(payload.muted, isTrue);
    expect(payload.seSound.totalVolume, 0.5);
    expect(payload.seNameTag?.showLine, isFalse);
  });

  group('a paste of an S row', () {
    test('🎯lands among the track\'s S rows right above the S row stood on, '
        'with all it held — one undo', () {
      final f = aFilm();
      select(f.s, [f.s1]);
      final pill = TimelineToolbarPanelContext(f.s);
      pill.copyFrame();
      f.s.clearRowSelection();
      f.s.selectLayer(f.s1);
      final steps = f.s.historyManager.undoCount;
      final source = sRow(f.s, f.s1);

      expect(pill.canPasteIndependentFrame, isTrue);
      pill.pasteIndependentFrame();

      final rows = sRows(f.s);
      expect(rows, hasLength(3));
      expect(rows[0].id, f.s1);
      expect(rows[2].id, f.s2, reason: 'above S1, under S2');
      final pasted = rows[1];
      expect(pasted.kind, LayerKind.se);
      expect(pasted.name, source.name);
      expect(pasted.timeline.keys, source.timeline.keys);
      expect(
        [for (final cel in pasted.frames) cel.name],
        [for (final cel in source.frames) cel.name],
      );
      expect(
        {for (final cel in pasted.frames) cel.id}.intersection({
          for (final cel in source.frames) cel.id,
        }),
        isEmpty,
        reason: 'cels of its own',
      );
      expect(pasted.muted, isTrue);
      expect(pasted.seSound.totalVolume, 0.5);
      expect(pasted.seNameTag?.showLine, isFalse);
      expect(
        f.s.requireActiveCut.layers.any((row) => row.id == pasted.id),
        isFalse,
        reason: 'the track\'s, in no cut',
      );
      expect(f.s.historyManager.undoCount, steps + 1);
      idsAreOnce(f.s);

      f.s.undo();
      expect(sRows(f.s), hasLength(2));
    });

    test('🎯beside a row of the cut, each lands in its own place — the S row '
        'on the track over its rows, the cut\'s row over the row stood on — '
        'with ids of their own, as ONE step', () {
      final f = aFilm();
      final cutRows = f.s.requireActiveCut.layers.length;
      select(f.s, [f.a, f.s1]);
      final pill = TimelineToolbarPanelContext(f.s);
      pill.copyFrame();
      f.s.clearRowSelection();
      f.s.selectLayer(f.a);
      final steps = f.s.historyManager.undoCount;

      pill.pasteIndependentFrame();

      final stack = f.s.requireActiveCut.layers;
      expect(stack, hasLength(cutRows + 1));
      final under = stack.indexWhere((row) => row.id == f.a);
      expect(stack[under + 1].name, 'A');
      expect(sRows(f.s), hasLength(3));
      expect(sRows(f.s).last.name, sRow(f.s, f.s1).name, reason: 'the top');
      idsAreOnce(f.s);

      expect(f.s.historyManager.undoCount, steps + 1);
      f.s.undo();
      expect(sRows(f.s), hasLength(2));
      expect(f.s.requireActiveCut.layers, hasLength(cutRows));
    });

    test('beside a base and its attach row, the attach row rides the base '
        'it came down with, right over it', () {
      final f = aFilm();
      f.s.createDrawingAtCurrentFrame();
      f.s.folders.addAttachedLayer(AttachedPlacement.above);
      f.s.selectLayer(f.a);
      select(f.s, [f.a, f.s1]);
      final pill = TimelineToolbarPanelContext(f.s);
      pill.copyFrame();
      f.s.clearRowSelection();
      f.s.selectLayer(f.a);
      final before = {for (final row in f.s.requireActiveCut.layers) row.id};

      pill.pasteIndependentFrame();

      final stack = f.s.requireActiveCut.layers;
      final base = stack.indexWhere(
        (row) => !before.contains(row.id) && row.attachedToLayerId == null,
      );
      expect(base, isNot(-1));
      expect(stack[base + 1].attachedToLayerId, stack[base].id);
      expect(sRows(f.s), hasLength(3));
    });
  });

  group('parked in a gap — a gap holds the track\'s S rows as a cut does', () {
    void park(EditorSessionManager s) {
      seekStoryboardGlobalFrame(s, s.activeCutOrNull!.duration + 12);
      expect(s.activeCutOrNull, isNull, reason: '⛔전제: in the gap');
    }

    test('a selected S row is copied', () {
      final f = aFilm();
      park(f.s);
      select(f.s, [f.s1]);

      expect(rowsOf(f.s).canCopySelectedRows, isTrue);
      rowsOf(f.s).copySelectedRows();

      expect(rowsOf(f.s).hasLayerClipboard, isTrue);
    });

    test('an S row in hand lands on the track — one undo', () {
      final f = aFilm();
      select(f.s, [f.s1]);
      rowsOf(f.s).copySelectedRows();
      f.s.clearRowSelection();
      park(f.s);
      final steps = f.s.historyManager.undoCount;

      expect(rowsOf(f.s).canPasteRows, isTrue);
      rowsOf(f.s).pasteRows();

      expect(sRows(f.s), hasLength(3));
      expect(f.s.historyManager.undoCount, steps + 1);
      idsAreOnce(f.s);
    });
  });
}
