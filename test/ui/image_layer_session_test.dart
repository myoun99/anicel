import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/pill_subject.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_repeat.dart'
    show TimelineRunEdgeMode;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_plan.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/storyboard_cursor.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

/// The IMAGE layer contract (§6-z23): one cel by definition, born
/// covering its cut, no second cel to create, an ordinary attach base.
/// The collaborator whose comma gate this ladder reaches — named so
/// `tool/mutation_run.dart` runs this file for it: neither of its other
/// namers ever has a live cell BAND, which is the rung asked here.
StoryboardCursor storyboardCursorOf(EditorSessionManager session) =>
    session.storyboardCursor;

void main() {
  test('addLayerOfKind(image) is born COVERING the cut — ONE real 1-frame '
      'cell plus a fixed end hold whose ghosts tile to the cut boundary '
      '(D22) — and create-drawing has nothing left to make', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final duration = s.requireActiveCut.duration;

    s.layerStack.addLayerOfKind(LayerKind.image);
    final layer = s.activeLayer!;
    expect(layer.kind, LayerKind.image);
    expect(layer.frames, hasLength(1));
    expect(layer.timeline[0]!.length, 1, reason: '「블록은 1칸」');
    expect(layer.timeline[0]!.ghost, isFalse);
    var covered = 0;
    for (final exposure in layer.timeline.values) {
      expect(exposure.frameId, layer.frames.single.id);
      covered += exposure.length!;
    }
    expect(covered, duration, reason: 'real + hold ghosts tile the cut');
    expect(layer.timeline[0]!.endEdge.mode, TimelineRunEdgeMode.hold);
    expect(layer.timeline[0]!.startEdge.isNone, isTrue);
    expect(
      layer.frames.single.name,
      isNull,
      reason:
          'no frame name by default — the layer name addresses the '
          'picture',
    );
    expect(s.frameVerbs.canCreateDrawingAtCurrentFrame, isFalse);
  });

  test('🗣️Add Layer names picture rows BG, then BOOK — BOOK again for '
      'the next, the same name stacked', () {
    // 유저 2026-09-25: 「BG가없으면 BG만들고, BG있으면 BOOK으로 쌓도록」.
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    expect(
      s.requireActiveCut.layers.map((layer) => layer.name),
      isNot(contains('BG')),
      reason: '⛔전제: the default cut holds no BG yet',
    );

    final names = <String>[];
    for (var i = 0; i < 3; i += 1) {
      s.layerStack.addLayerOfKind(LayerKind.image);
      names.add(s.activeLayer!.name);
    }
    expect(names, ['BG', 'BOOK', 'BOOK']);
  });

  test('🗣️an image row\'s unnamed cel names NO frame in the canvas title — '
      'no mark stands for the picture the layer is', () {
    // 유저 2026-09-25: 「이미지레이어는 프레임 이름 없으면 중간나누기 마크가
    // 아니라 이름을 안보이게」.
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.image);
    s.selectFrameIndex(0);
    expect(s.activeLayer!.frames.single.name, isNull, reason: '⛔전제');
    expect(s.canvasSelectionLabels.frameLabel, isEmpty);
    expect(s.canvasSelectionLabels.layerLabel, 'BG');
  });

  test('the image row is EDGE-LESS: the session refuses a comma/edge drag '
      'on its own block (D22)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.image);
    final imageId = s.activeLayer!.id;

    expect(
      s.edgeDrag.beginExposureEdgeDrag(
        layerId: imageId,
        blockStartIndex: 0,
        edge: TimelineBlockEdge.end,
      ),
      isFalse,
      reason: 'no grips in the chrome, no drag in the session — one answer',
    );
  });

  test('a BULK edge drag whose selection reaches the image row never '
      'retimes it — not even for one preview frame (D22 + ⛔먼저 옮기고 '
      '되돌리기 금지)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final celId = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();

    s.layerStack.addLayerOfKind(LayerKind.image);
    final imageId = s.activeLayer!.id;

    Layer imageRow() => s.layers.firstWhere((layer) => layer.id == imageId);
    int realLength() => imageRow().timeline[0]!.length!;
    expect(realLength(), 1);

    /// The image row's block as the ROW ACTUALLY RENDERS it mid-drag: the
    /// live preview channel wins over the stored layer while a drag is in
    /// flight, so reading [s.layers] alone would miss the stretch the user
    /// watches happen.
    int? previewedRealLength() {
      final preview = s.dragPreview.value;
      final layer = switch (preview) {
        ExposureEdgeDragPreview(:final previewLayer) =>
          previewLayer.id == imageId ? previewLayer : null,
        BlockMoveDragPreview(:final previewLayers) => previewLayers[imageId],
        _ => null,
      };
      return layer?.timeline[0]?.length;
    }

    // A selection spanning the cel row DOWN THROUGH the image row, then a
    // comma drag on the cel row's own block edge.
    s.updateFrameRangeSelectionDrag(
      layerId: celId,
      anchorIndex: 0,
      headIndex: 4,
      headLayerId: imageId,
    );
    expect(
      s.edgeDrag.beginExposureEdgeDrag(
        layerId: celId,
        blockStartIndex: 0,
        edge: TimelineBlockEdge.end,
      ),
      isTrue,
      reason: 'the DRAWING row still drags — only the image row stands down',
    );

    s.edgeDrag.updateExposureEdgeDrag(3);
    expect(
      previewedRealLength() ?? 1,
      1,
      reason:
          'the live PREVIEW must not stretch the picture: the write '
          'normalization would snap it back, and a frame of movement that '
          'gets reverted is exactly what the project bans',
    );
    expect(realLength(), 1);

    s.edgeDrag.endExposureEdgeDrag();
    expect(realLength(), 1, reason: 'and the commit leaves it alone too');
    var covered = 0;
    for (final exposure in imageRow().timeline.values) {
      covered += exposure.length!;
    }
    expect(
      covered,
      s.requireActiveCut.duration,
      reason: 'the hold ghosts still tile the cut after the drag',
    );
  });

  // ↩️「the image cel is not deletable by the CELL verb — one picture is the
  // row's definition, so the row is what you delete (D22)」 stood here, for
  // the playhead and for a band. F-98 (유저 2026-09-12 · 10-04: 「이미지
  // 레이어도 프레임이 없는 상태는 존재함 … 삭제가능하도록」) gave the row its
  // empty state: the delete, the row standing empty and what makes its
  // picture again are pinned in
  // `session/an_image_row_links_by_name_and_can_stand_empty_test.dart`.

  /// A picture row with NOTHING on it (F-98) — the row the band-claim tests
  /// below sweep: its band holds no block for any verb to take. ↩️They swept
  /// a row HOLDING its picture while the delete refused that row (D22).
  LayerId emptiedImageRow(EditorSessionManager s) {
    s.layerStack.addLayerOfKind(LayerKind.image);
    final id = s.activeLayer!.id;
    s.selectFrameIndex(0);
    s.cells.deleteCellAtCurrentFrame();
    expect(
      s.activeLayer!.timeline,
      isEmpty,
      reason: '⛔전제: the picture row stands empty',
    );
    return id;
  }

  test('a selection the verbs refuse is a NO-OP, never a redirect: a band '
      'over a row with nothing on it leaves the active drawing row alone '
      '(Delete AND comma)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final celId = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();

    final imageId = emptiedImageRow(s);
    // A cell band never moves the active layer, so sweeping the BG row
    // while a drawing row stays active is the ORDINARY case.
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.updateFrameRangeSelectionDrag(
      layerId: imageId,
      anchorIndex: 0,
      headIndex: 3,
    );

    Layer celRow() => s.layers.firstWhere((layer) => layer.id == celId);
    expect(celRow().frames, hasLength(1));

    expect(
      s.cells.canDeleteCellAtCurrentFrame,
      isFalse,
      reason:
          'the highlighted row IS the subject — with nothing deletable '
          'in it the button goes dark instead of retargeting',
    );
    s.cells.deleteCellAtCurrentFrame();
    expect(
      celRow().frames,
      hasLength(1),
      reason: 'the unselected active row must not lose its drawing',
    );

    expect(s.storyboardCursor.canSetCommaForTimelineCursor, isFalse);
    s.edgeDrag.setCommaForTimelineCursor(4);
    expect(
      celRow().timeline[0]!.length,
      1,
      reason: 'and the comma press must not retime it either',
    );
  });

  test('the STORYBOARD panel\'s delete ladder stops at the refused band '
      'too — a track-row cursor behind it means DELETE THE CUT', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final imageId = emptiedImageRow(s);
    final cutsBefore = s.activeTrack.cuts.length;

    // The storyboard cursor stands on the TRACK row (where the panel's
    // last delete rung means "the cut"), with a cell band on the image
    // row in front of it.
    s.selectRow(TrackRowAddress(s.activeTrack.id));
    s.updateFrameRangeSelectionDrag(
      layerId: imageId,
      anchorIndex: 0,
      headIndex: 3,
    );

    final panel = StoryboardToolbarPanelContext(s);
    expect(
      panel.deleteSubject,
      PillSubject.nothing,
      reason: 'the band owns the press; it must not reach the cut rung',
    );
    panel.deleteSelectionSubject();
    expect(
      s.activeTrack.cuts.length,
      cutsBefore,
      reason:
          'pressing Delete over a picture band must never destroy the '
          'cut, its layers and its artwork',
    );
  });

  test('the comma gate reads its OWN ladder, not the delete gate\'s lane '
      'rung: a blockless band with live lane keys leaves the buttons dark '
      'instead of lit-and-dead', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final celId = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();

    s.layerStack.addLayerOfKind(LayerKind.image);
    final imageId = s.activeLayer!.id;

    // The mixed cell→lane drag (R26 #3): a band over the image row that
    // holds no editable block, running on into its own lanes — whose keys
    // its ＋ makes.
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.updateFrameRangeSelectionDrag(
      layerId: imageId,
      anchorIndex: 0,
      headIndex: 3,
      spanRows: [
        LayerRowAddress(imageId),
        LaneRowAddress(imageId, 'anchor-point'),
        LaneRowAddress(imageId, 'position'),
      ],
    );
    s.cellInstances.createInstancesForSelection();

    expect(s.cells.cellSelectionClaimsSubject, isTrue);
    expect(
      s.storyboardCursor.canSetCommaForTimelineCursor,
      isFalse,
      reason:
          'the delete gate answers true here for the LANE KEYS, which '
          'the comma verb has no branch for — inheriting that lit a button '
          'whose press the band\'s claim then swallowed',
    );
    // And the press really is a no-op on the unswept active row.
    final before = s.layers
        .firstWhere((layer) => layer.id == celId)
        .timeline[0]!
        .length;
    s.edgeDrag.setCommaForTimelineCursor(4);
    expect(
      s.layers.firstWhere((layer) => layer.id == celId).timeline[0]!.length,
      before,
    );
  });

  // ↩️A pin stood here: 「잘라내기 stands down on the image row too — COPY
  // stays lit, since it never claims to remove the picture」, dark at 0 and
  // at 5 because 「what is cut has to be able to come back, and no paste
  // lands on an image row」. One lands now on a row standing empty
  // (image-row-cut-paste, 유저 2026-10-04), so the cut is lit — pinned with
  // the pastes in `session/a_picture_rows_picture_is_cut_and_pasted_test.dart`.

  test('the WHOLE shared-pill family reads the band\'s claim, not just '
      'Delete: Edit Instance and the storyboard comma answer with it', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final celId = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    s.frameVerbs.renameSelectedFrame('KEEP');

    final imageId = emptiedImageRow(s);
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.updateFrameRangeSelectionDrag(
      layerId: imageId,
      anchorIndex: 0,
      headIndex: 3,
    );

    expect(
      s.deleteSubject,
      PillSubject.nothing,
      reason: 'the band claims the press and holds nothing deletable',
    );
    expect(
      s.cellInstances.editInstanceSubject,
      PillSubject.nothing,
      reason:
          'Edit Instance is DOCUMENTED as the same ladder as Delete — '
          'two shared-pill verbs answering 「지금 무엇이 선택됐나」 '
          'differently is a rule the user would have to hold twice',
    );

    expect(
      storyboardCursorOf(s).canSetCommaForStoryboardCursor,
      isFalse,
      reason:
          'the storyboard panel\'s comma gate reads it too — its own '
          'dispatch already refuses this band',
    );

    // The STORYBOARD panel runs its own ladders and must give the same
    // answers — with the cursor on the track row, where its last rungs
    // mean "the cut".
    s.selectRow(TrackRowAddress(s.activeTrack.id));
    final panel = StoryboardToolbarPanelContext(s);
    expect(panel.deleteSubject, PillSubject.nothing);
    expect(
      panel.canEditInstance,
      isFalse,
      reason:
          'the panel\'s edit resolver is the same ladder as its '
          'delete — falling through would open the CUT rename for a band '
          'the user drew over a picture row',
    );
    expect(panel.editTarget, isNull);
  });

  test('X-here reads the band\'s claim too: with a blankable hold under '
      'the playhead, an image-only band still darkens it', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final celId = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    s.selectLayer(celId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    // A real HOLD, so X-here has something to blank — without this the
    // gate is already false and the pin would pass for the wrong reason.
    s.edgeDrag.setCommaForTimelineCursor(4);
    s.selectFrameIndex(2);
    expect(
      s.exposureVerbs.canBlankExposureAtCurrentFrame,
      isTrue,
      reason: 'the control: this row IS blankable at this frame',
    );

    s.layerStack.addLayerOfKind(LayerKind.image);
    final imageId = s.activeLayer!.id;
    s.selectLayer(celId);
    s.selectFrameIndex(2);
    s.updateFrameRangeSelectionDrag(
      layerId: imageId,
      anchorIndex: 0,
      headIndex: 3,
    );

    expect(
      s.exposureVerbs.canBlankExposureAtCurrentFrame,
      isFalse,
      reason:
          'X edits an EXISTING hold, so a band holding nothing ends '
          'the ladder instead of shortening the unswept active row\'s hold',
    );
    s.exposureVerbs.blankExposureAtCurrentFrame();
    expect(
      s.layers.firstWhere((layer) => layer.id == celId).timeline[0]!.length,
      4,
      reason: 'and the press really leaves that hold alone',
    );
  });

  test('a band naming OTHER rows ends every verb that has no band rung — '
      'the case a predicate one word too weak let through', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final rowA = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    s.selectLayer(rowA);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    s.edgeDrag.setCommaForTimelineCursor(4);

    // A SECOND drawing row, with a block of its own — so the band holds
    // real blocks and the collector answers non-null. That is exactly
    // where "a band that holds nothing" stopped guarding.
    s.layerStack.addLayerOfKind(LayerKind.animation);
    final rowB = s.activeLayer!.id;
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();

    // Row A is active; the band names row B only.
    s.selectLayer(rowA);
    s.selectFrameIndex(2);
    s.updateFrameRangeSelectionDrag(
      layerId: rowB,
      anchorIndex: 0,
      headIndex: 1,
    );
    expect(
      s.cells.canDeleteCellForSelection,
      isTrue,
      reason: 'the control: this band DOES hold editable blocks',
    );

    Map<int, int?> rowATimeline() => s.layers
        .firstWhere((layer) => layer.id == rowA)
        .timeline
        .map((key, value) => MapEntry(key, value.length));
    final before = rowATimeline();

    // A clip on the board so the paste gates have something to offer —
    // taken from ROW A, because the linked paste only re-exposes a cel on
    // the row it came from.
    s.selectLayer(rowA);
    s.selectFrameIndex(0);
    s.copyFrameAtCurrentFrame();
    s.selectFrameIndex(2);
    s.updateFrameRangeSelectionDrag(
      layerId: rowB,
      anchorIndex: 0,
      headIndex: 1,
    );

    // 🚨결정 9/14 (유저 확정 2026-08-22) — **X LEFT THIS LIST.** It has a
    // band rung now: 「지우기 눌렀다고해서 현재 행만 지우는게아니라 **선택된
    // 모든게** 지워지는걸 말하는거임. **복사든 뭐든 마찬가지**」. So it does
    // not refuse here — it acts on the SWEPT row, which is this test's own
    // axis read from the other side. What this test guards is unchanged and
    // is asserted below: the UNSWEPT active row must not move.
    expect(
      s.exposureVerbs.canBlankExposureAtCurrentFrame,
      isTrue,
      reason:
          'X serves the band now (결정 14 ①ⓑ) rather than ending the '
          'ladder — it was on this list only because it had no rung',
    );

    // 🗣️I-185 — **THE MARK LEFT THIS LIST TOO.** A head takes a mark now
    // (its drawing's, 「그림마다」), so the band's head on row B is a cell
    // the mark acts on: it serves the band, and acts THERE — never on the
    // cell under the playhead on row A, nor on row A's head.
    Layer row(LayerId id) => s.layers.firstWhere((layer) => layer.id == id);
    final rowABlock = row(rowA).timeline[0];
    expect(s.layerMarks.canToggleMarkAtCurrentFrame, isTrue);
    s.layerMarks.toggleMarkAtCurrentFrame(InbetweenMark.two);
    expect(
      s.frameVerbs.celForLayer(row(rowB), 0)?.headMark,
      InbetweenMark.two,
      reason: 'the swept head',
    );
    expect(row(rowA).timeline[0], rowABlock, reason: 'no dot on row A');
    expect(s.frameVerbs.celForLayer(row(rowA), 0)?.headMark, isNull);

    for (final (name, gate) in [
      ('잘라내기', s.clipboard.canCutRunAtCurrentFrame),
      ('rename', s.cellInstances.canEditCellInstanceAtCurrentFrame),
      ('독립 붙여넣기', s.canPasteIndependentFrameAtCurrentFrame),
      ('링크 붙여넣기', s.canPasteLinkedFrameAtCurrentFrame),
      ('복제', s.frameVerbs.canDuplicateActiveBlock),
      // 복사 too: it writes the CLIPBOARD, which is user state, and a
      // wrong subject banked there is laid down by the next paste.
      ('복사', s.canCopyFrameAtCurrentFrame),
    ]) {
      expect(
        gate,
        isFalse,
        reason:
            '$name has no rung that acts on a band, so it must not '
            'fall through to the playhead on the UNSWEPT active row',
      );
    }

    s.exposureVerbs.blankExposureAtCurrentFrame();
    s.clipboard.cutRunAtCurrentFrame();
    s.pasteIndependentFrameAtCurrentFrame();
    s.pasteLinkedFrameAtCurrentFrame();
    s.frameVerbs.duplicateActiveBlock(linked: false);
    s.frameVerbs.duplicateActiveBlock(linked: true);
    expect(
      rowATimeline(),
      before,
      reason:
          'and none of the presses touched the row the user did not '
          'sweep — including the X, which now acts but acts THERE',
    );
    // The other half of X's new law, stated here so this file cannot pass
    // by X quietly doing nothing at all: the swept row really was blanked.
    expect(
      s.layers.firstWhere((layer) => layer.id == rowB).timeline[0],
      isNull,
      reason:
          '결정 14 ①ⓑ — the band named row B, so row B is where the '
          'blank landed',
    );

    // THE OTHER HALF OF THE AXIS: a band that DOES cover the active row
    // is served, not refused — 범위 선택 후 잘라내기·붙여넣기 is the
    // documented way to use them, and blanket refusal broke it once.
    s.updateFrameRangeSelectionDrag(
      layerId: rowA,
      anchorIndex: 0,
      headIndex: 2,
    );
    expect(s.clipboard.canCutRunAtCurrentFrame, isTrue);
    expect(s.canPasteIndependentFrameAtCurrentFrame, isTrue);
    expect(s.canPasteLinkedFrameAtCurrentFrame, isTrue);
    expect(s.frameVerbs.canDuplicateActiveBlock, isTrue);
  });

  test('the image row refuses every verb that would mint or re-expose a '
      'second cel — duplicate and LINK paste join the standdown (D22)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.image);

    for (final frameIndex in [0, 5]) {
      s.selectFrameIndex(frameIndex);
      expect(
        s.frameVerbs.canDuplicateActiveBlock,
        isFalse,
        reason:
            'at $frameIndex: the independent half MINTS a cel the '
            'normalization then strands — a second cel is the one thing '
            'this row\'s definition rules out',
      );
    }

    // Copy fills the clipboard from the picture row (kept lit on purpose),
    // and the LINK paste that would re-expose it stands down.
    s.selectFrameIndex(0);
    expect(s.canCopyFrameAtCurrentFrame, isTrue);
    s.copyFrameAtCurrentFrame();
    expect(
      s.canPasteLinkedFrameAtCurrentFrame,
      isFalse,
      reason:
          'a second exposure has no place on a row that holds one block '
          '— the write would lay the row back as its one held picture',
    );
  });

  test('an image layer carries attach rows like any drawing base', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.image);
    expect(s.folders.canAddAttachedLayerToActive, isTrue);
    s.folders.addAttachedLayer(AttachedPlacement.above);
    expect(s.activeLayer!.attachedToLayerId, isNotNull);
  });

  // ↩️「two image rows with the same layer name LINK their single unnamed
  // cels by position (the image-layer exception to the
  // unnamed-never-conflicts rule)」 — §6-z23 ③, 2026-07-30. 유저 2026-09-12
  // (F-98): 「이미지 레이어는 이름이 없는 상태인데도 겸용컷이랑 링크되는데,
  // 그게아니라 애니메이션 레이어랑 똑같이 이름이 같아야만 링크되도록. 이름
  // 안정해지면 별개것임」, and 2026-10-04: 「이름이 없으면 독립적인
  // 그림이니까 링크 안되는게 맞음」.
  test('겸용: two image rows\' unnamed cels JOIN the bank as two pictures — '
      'the one rule every drawing row keeps (unnamed never conflicts)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.image);
    final imageName = s.activeLayer!.name;
    final origin = s.requireActiveCut;

    // A second cut with an image row of the SAME NAME and its own cel.
    s.cutVerbs.duplicateActiveCut();
    final target = s.requireActiveCut;
    expect(target.id, isNot(origin.id));

    final originImage = origin.layers.firstWhere(
      (l) => l.kind == LayerKind.image && l.name == imageName,
    );
    final targetImage = target.layers.firstWhere(
      (l) => l.kind == LayerKind.image && l.name == imageName,
    );
    // The duplicate minted fresh cel ids, both unnamed.
    expect(targetImage.frames.single.id, isNot(originImage.frames.single.id));
    expect(originImage.frames.single.name, isNull);

    final resolution = resolveLayerMerge(
      origin: originImage,
      target: targetImage,
    );
    expect(
      resolution.retargetedFrameIds,
      isEmpty,
      reason: 'no name, no identity to match on',
    );
    expect(resolution.joiningFrameIds, [targetImage.frames.single.id]);

    // The same answer a DRAWING layer's unnamed cels get.
    final originDrawing = Layer(
      id: originImage.id,
      name: 'A',
      frames: [
        Frame(id: originImage.frames.single.id, duration: 1),
      ],
      timeline: const {},
    );
    final targetDrawing = Layer(
      id: targetImage.id,
      name: 'A',
      frames: [
        Frame(id: targetImage.frames.single.id, duration: 1),
      ],
      timeline: const {},
    );
    final drawingResolution = resolveLayerMerge(
      origin: originDrawing,
      target: targetDrawing,
    );
    expect(drawingResolution.retargetedFrameIds, isEmpty);
    expect(drawingResolution.joiningFrameIds, [targetImage.frames.single.id]);
  });
}
