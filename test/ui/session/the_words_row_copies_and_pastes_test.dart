import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_words_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart' show cursorNotices;

import '../../helpers/a_conte_with_words.dart';

/// 🗣️유저 2026-12-14 (card the-memo-row-takes-selection-range-verbs): 「나중엔
/// 메모행도 선택범위관련 동작 작동하게하고싶음」. Copy, cut and paste on the words
/// row take and lay the WORDS on the conte's panels and leave the panels, as
/// they take and hang the pictures of a synced row's blocks (F-545 · H101).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(cursorNotices.clear);
  tearDown(cursorNotices.clear);

  EditorSessionManager session([AppClipboard? board]) {
    final s = EditorSessionManager(
      initialProject: aConteWithWords(),
      appClipboard: board,
    );
    addTearDown(s.dispose);
    return s;
  }

  const soundRow = LayerRowAddress(LayerId('se-row-1'));

  /// Where the sounds of that row start.
  Iterable<int> soundsOf(EditorSessionManager s) =>
      s.activeTrack.seLayers.single.timeline.keys;

  /// The conte with an S row over it, a sound at [1, 4).
  EditorSessionManager withASound() {
    final s = EditorSessionManager(
      initialProject: aConteWithWords().withTracksOfEveryTimeline(
        (tracks) => [
          for (final track in tracks)
            track.copyWith(
              seLayers: [
                Layer(
                  id: soundRow.layerId,
                  name: 'S1',
                  kind: LayerKind.se,
                  frames: [Frame(id: const FrameId('f'), duration: 3)],
                  timeline: const {
                    1: TimelineExposure.drawing(FrameId('f'), length: 3),
                  },
                ),
              ],
            ),
        ],
      ),
    );
    addTearDown(s.dispose);
    return s;
  }

  /// The storyboard stood on [row] at [frame], no band up.
  StoryboardToolbarPanelContext standing(
    EditorSessionManager s,
    int frame, {
    TimelineRowAddress? row,
  }) {
    s.trackFrameRangeSelection.value = null;
    s.standOnRow(
      row ?? wordsRow,
      panel: WorkingPanel.storyboard,
      globalFrameIndex: frame,
    );
    return StoryboardToolbarPanelContext(s);
  }

  /// A band swept over [rows] — the words row, unsaid — stood on the first.
  StoryboardToolbarPanelContext swept(
    EditorSessionManager s,
    int start,
    int endExclusive, {
    List<TimelineRowAddress>? rows,
  }) {
    final span = rows ?? [wordsRow];
    final pill = standing(s, start, row: span.first);
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: wordsTrack,
      anchorRow: span.first,
      rows: span,
      startFrame: start,
      endFrameExclusive: endExclusive,
    );
    return pill;
  }

  const born = [
    ('a', 0, 4, '走る'),
    ('a', 4, 4, ''),
    ('c', 0, 8, '振り向く'),
  ];

  test('⛔premise: three panels, the second with nothing written', () {
    expect(panelsOf(session()), born);
  });

  test('🚨a band\'s copy takes the words of its panels in their order, and a '
      'paste lays them from the panel stood on — across the cuts, a panel '
      'with none emptying the one it lands on, in one undo', () {
    final s = session();
    final copied = swept(s, 0, 8);
    expect((copied.canCopyFrame, copied.canCutRun), (true, true));
    copied.copyFrame();
    expect(panelsOf(s), born, reason: 'a copy takes nothing off');

    final pill = standing(s, 5);
    expect(pill.canPasteIndependentFrame, isTrue);
    pill.pasteIndependentFrame();
    expect(panelsOf(s), [
      ('a', 0, 4, '走る'),
      ('a', 4, 4, '走る'),
      ('c', 0, 8, ''),
    ]);
    s.historyManager.undo();
    expect(panelsOf(s), born);
  });

  test('a cut takes the words and leaves the panels — and a paste puts them '
      'back', () {
    final s = session();
    swept(s, 0, 16).cutRun();
    expect(panelsOf(s), [
      for (final (cut, at, length, _) in born) (cut, at, length, ''),
    ]);
    expect(s.trackFrameRangeSelection.value, isNull);

    standing(s, 0).pasteIndependentFrame();
    expect(panelsOf(s), born);
    s.historyManager
      ..undo()
      ..undo();
    expect(panelsOf(s), born, reason: 'one undo each');
  });

  test('a panel whose words are cut is one nothing was written on', () {
    final s = session();
    swept(s, 0, 16).cutRun();
    expect(
      [
        for (final cut in s.activeTrack.cuts)
          for (final panel
              in storyboardLayerForCut(cut)?.timeline.values ??
                  const <TimelineExposure>[])
            panel.memo,
      ],
      [null, null, null],
    );
  });

  test('stood on a panel with no band, the three take and lay that panel\'s '
      'words — dark where nothing is written', () {
    final s = session();
    for (final frame in [5, 17]) {
      final pill = standing(s, frame);
      expect(
        (pill.canCopyFrame, pill.canCutRun),
        (false, false),
        reason: 'frame $frame',
      );
    }
    final pill = standing(s, 9);
    expect((pill.canCopyFrame, pill.canCutRun), (true, true));
    pill.cutRun();
    expect(wordsOf(s), ['走る', '', '']);

    standing(s, 6).pasteIndependentFrame();
    expect(wordsOf(s), ['走る', '振り向く', '']);
    standing(s, 0).pasteIndependentFrame();
    expect(wordsOf(s), ['振り向く', '振り向く', '']);
  });

  test('words a panel says already take no step', () {
    final s = session();
    standing(s, 0).copyFrame();
    standing(s, 0).pasteIndependentFrame();
    s.conteWords.write(
      cutId: const CutId('a'),
      cellIndex: 0,
      words: '走る',
    );
    expect(s.historyManager.canUndo, isFalse);
  });

  test('a paste over a band lays them on the band\'s panels and no further', () {
    final s = session();
    swept(s, 0, 16).copyFrame();
    final pill = swept(s, 4, 8);
    expect(pill.canPasteIndependentFrame, isTrue);
    pill.pasteIndependentFrame();
    expect(wordsOf(s), ['走る', '走る', '振り向く']);
    expect(s.trackFrameRangeSelection.value, isNull);
  });

  test('past the last panel there is none to write on, and the paste is '
      'dark', () {
    final s = session();
    standing(s, 0).copyFrame();
    expect(standing(s, 17).canPasteIndependentFrame, isFalse);
  });

  test('words are linked to nothing: the linked paste lays none', () {
    final s = session();
    standing(s, 0).copyFrame();
    expect(standing(s, 5).canPasteLinkedFrame, isFalse);
  });

  test('beside what a linked paste lays, the words of its copy are left out '
      '— and it says so', () {
    final s = session();
    const made = InstructionEvent(instructionId: 'fo', length: 4);
    s.selectCut(const CutId('a'));
    s.transitions.updateTransitionInstructions({1: made});
    final transition = LayerRowAddress(s.activeTrack.transitionLayer.id);
    swept(s, 0, 8, rows: [transition, wordsRow]).copyFrame();
    final pill = standing(s, 8, row: transition);
    expect(pill.canPasteLinkedFrame, isTrue, reason: '⛔premise');
    pill.pasteLinkedFrame();
    expect(
      s.activeTrack.transitionLayer.instructions,
      {1: made, 9: made},
      reason: '⛔premise: the span is laid',
    );
    expect(panelsOf(s), born);
    expect(
      cursorNotices.message,
      AppText.strings.noticePasteLeftOut(2),
      reason: "the two panels'",
    );
  });

  test('words no panel is there for are said to be left out, and words laid '
      'are not', () {
    final s = withASound();
    swept(s, 0, 4, rows: [soundRow, wordsRow]).copyFrame();
    standing(s, 8, row: soundRow).pasteIndependentFrame();
    expect(soundsOf(s), contains(9));
    expect(wordsOf(s), ['走る', '', '走る']);
    expect(cursorNotices.message, isNull);

    standing(s, 17, row: soundRow).pasteIndependentFrame();
    expect(soundsOf(s), contains(18), reason: 'past the last panel');
    expect(wordsOf(s), ['走る', '', '走る']);
    expect(cursorNotices.message, AppText.strings.noticePasteLeftOut(1));
  });

  test('they go to the words row wherever the storyboard is stood on, and '
      'nowhere in the timeline, which draws no such row', () {
    final s = session();
    standing(s, 0).copyFrame();
    final conte = standing(s, 5, row: conteRowOfWords);
    expect(conte.canPasteIndependentFrame, isTrue);
    expect(TimelineToolbarPanelContext(s).canPasteIndependentFrame, isFalse);
    conte.pasteIndependentFrame();
    expect(wordsOf(s), ['走る', '走る', '振り向く']);
    expect(panelsOf(s).length, 3, reason: 'no panel is laid');
  });

  test('a band over the conte row too takes the panels, which bring their '
      'words — the words row is laid none of its own', () {
    final s = session();
    swept(s, 0, 4, rows: [conteRowOfWords, wordsRow]).copyFrame();
    expect(standing(s, 5).canPasteIndependentFrame, isFalse);

    swept(
      s,
      8,
      16,
      rows: [conteRowOfWords, wordsRow],
    ).pasteIndependentFrame();
    expect(
      [
        for (final (cut, at, _, words) in panelsOf(s))
          if (words.isNotEmpty) (cut, at, words),
      ],
      [('a', 0, '走る'), ('c', 0, '走る')],
    );
  });

  test('a band over the transition row and the words row cuts both, and the '
      'paste lays both, in one undo each', () {
    final s = session();
    const made = InstructionEvent(instructionId: 'fo', length: 4);
    s.selectCut(const CutId('a'));
    s.transitions.updateTransitionInstructions({1: made});
    Map<int, InstructionEvent> spans() =>
        s.activeTrack.transitionLayer.instructions;
    final transition = LayerRowAddress(s.activeTrack.transitionLayer.id);

    swept(s, 0, 8, rows: [transition, wordsRow]).cutRun();
    expect(spans(), isEmpty);
    expect(wordsOf(s), ['', '', '振り向く']);
    s.historyManager.undo();
    expect(spans(), {1: made});
    expect(wordsOf(s), ['走る', '', '振り向く']);
    s.historyManager.redo();

    standing(s, 8, row: transition).pasteIndependentFrame();
    expect(spans(), {9: made});
    expect(wordsOf(s), ['', '', '走る']);
    s.historyManager.undo();
    expect(spans(), isEmpty);
    expect(wordsOf(s), ['', '', '振り向く']);
  });

  test('a band over another row of the track leaves the words alone', () {
    final s = session();
    const made = InstructionEvent(instructionId: 'fo', length: 4);
    s.selectCut(const CutId('a'));
    s.transitions.updateTransitionInstructions({1: made});
    final transition = LayerRowAddress(s.activeTrack.transitionLayer.id);
    swept(s, 0, 8, rows: [transition]).cutRun();
    expect(
      s.activeTrack.transitionLayer.instructions,
      isEmpty,
      reason: '⛔premise',
    );
    expect(panelsOf(s), born);
  });

  test('a band over another row, with nothing in it to move, carries no '
      'words', () {
    final s = session();
    final transition = LayerRowAddress(s.activeTrack.transitionLayer.id);
    swept(s, 0, 4, rows: [transition]);
    expect(
      s.rangeMove.beginTrackRangeMoveDrag(transition.layerId, 1),
      isFalse,
    );
  });

  test('beside blocks that move, words stay on their panels: the band slides '
      'the span and trades none', () {
    final s = session();
    const made = InstructionEvent(instructionId: 'fo', length: 2);
    s.selectCut(const CutId('a'));
    s.transitions.updateTransitionInstructions({1: made});
    final transition = LayerRowAddress(s.activeTrack.transitionLayer.id);
    swept(s, 0, 4, rows: [transition, wordsRow]);
    expect(
      s.rangeMove.beginTrackRangeMoveDrag(wordsRow.layerId, 1),
      isTrue,
    );
    s.rangeMove.updateFrameRangeMoveDrag(
      frameDelta: 4,
      targetLayerId: wordsRow.layerId,
    );
    s.rangeMove.endFrameRangeMoveDrag();
    expect(s.activeTrack.transitionLayer.instructions, {5: made});
    expect(panelsOf(s), born);
  });

  test('another project\'s conte takes them', () {
    final board = AppClipboard();
    final from = session(board);
    final to = session(board);
    standing(from, 9).copyFrame();
    standing(to, 5).pasteIndependentFrame();
    expect(wordsOf(to), ['走る', '振り向く', '振り向く']);
  });

  test('the panels\' time is the conte\'s: stood on the words row the shove '
      'is dark — and the timeline\'s row stays where it is', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.animation);
    s.selectFrameIndex(3);
    s.createDrawingAtCurrentFrame();
    s.selectFrameIndex(0);
    expect(s.blockShift.canPushBlocks(), isTrue, reason: '⛔premise');

    final row = LayerRowAddress(trackConteWordsRowId(s.activeTrack.id));
    s.standOnRow(row, panel: WorkingPanel.storyboard, globalFrameIndex: 0);
    final asked = StoryboardToolbarPanelContext(s).shiftCurrentRow;
    expect(asked, row, reason: '⛔premise');
    expect(
      (
        s.blockShift.canPushBlocks(currentRow: asked),
        s.blockShift.canPullBlocks(currentRow: asked),
      ),
      (false, false),
    );
  });
}
