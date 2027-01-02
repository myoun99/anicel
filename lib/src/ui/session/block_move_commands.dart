import '../../models/attached_layer_resolve.dart'
    show attachedLayersOf, mirrorKeepingCelsBy;
import '../../models/cel_layers.dart' show CelLayers;
import '../../models/cel_pictures.dart';
import '../timeline/timeline_drag_preview.dart' show BlockMoveDragPreview;
import '../../models/cel_rekey.dart';
import '../../models/conte/conte_ink_keys.dart'
    show conteInkRowKey, writtenConteBlocks;
import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/brush_frame_key.dart';
import '../../models/drawing_block_move.dart';
import '../../models/timeline_exposure.dart';
import '../../services/command.dart';
import '../../services/commands/move_cel_pictures_command.dart';
import '../../services/commands/rekey_brush_frames_command.dart';
import '../../services/commands/update_layer_timeline_command.dart';
import '../../services/commands/link_mirror.dart' show linkMirrorTargets;
import '../../services/editing/run_id_mint.dart' show mintConteInkId;
import '../../services/project_lookup.dart'
    show cutHoldingTheWriteOf, requireCut;
import 'session_roles.dart';
import 'pixel_editing.dart';
import 'render_caches.dart';

/// The undo steps a block MOVE lands by — the rows it rewrites, the brush
/// frames its cels carry across, the pictures that change cels — for the
/// one drag that moves blocks, the frame-range move.
///
/// ↩️This was the DRAWING BLOCK MOVE DRAG's collaborator, carved out of
/// `EditorSessionManager` (the audit's SRP cut, 2026-09-02): the drag that
/// picked a block up by its body, and these, which its landing shared with
/// the range move. UI-R8 (#517, 2026-07-16 — 「TVPaint 식 프레임 블록
/// 조작」) took the last press that started it: a block moves by being
/// selected and dragged as a range. Only tests drove it after that, so it
/// went (2026-10-24, card the-whole-block-drag-has-no-door) and what it
/// shared stayed.
class BlockMoveCommands {
  BlockMoveCommands({
    required ProjectAccess project,
    required RenderCaches renderCaches,
    required PixelEditing pixelEditing,
  }) : _project = project,
       _renderCaches = renderCaches,
       _pixelEditing = pixelEditing;

  final ProjectAccess _project;
  final RenderCaches _renderCaches;
  final PixelEditing _pixelEditing;

  /// The single undo step a ONE-ROW move lands as: the source row's
  /// rewrite, the target row's rewrite when the move crossed rows, and the
  /// brush-frame rekey that carries the cels across with it. (The multi-row
  /// rigid move is a different shape: SE row pairs, instruction and camera
  /// riders — its cels cross by [celCarryCommands] all the same.)
  ///
  /// ↩️It took the undo LABEL: the drawing-block drag and the frame-range
  /// drag both landed exactly this way and differed in that and nothing
  /// else. One drag is left, so one label.
  /// ↩️And it derived the rows' run-edge ghosts itself. The plan's rows are
  /// ghost-free, and the repository derives every run edge at write time
  /// (its fifth invariant, which took over from each edit deriving its own)
  /// — so taking these away changed nothing a test could see (2026-10-24).
  Command singleRowMoveCommand(
    DrawingBlockMovePlan plan, {
    required Layer source,
  }) {
    final commands = <Command>[
      UpdateLayerTimelineCommand(
        repository: _project.repository,
        before: source,
        after: plan.sourceAfter,
      ),
      if (plan.targetBefore != null)
        UpdateLayerTimelineCommand(
          repository: _project.repository,
          before: plan.targetBefore!,
          after: plan.targetAfter!,
        ),
    ];
    if (plan.rekeys.isNotEmpty) {
      commands.addAll(celCarryCommands(_project.requireActiveCut, plan.rekeys));
    }
    // Never empty: the source row's rewrite is always the first.
    return oneStepOf('Move frame range', commands)!;
  }

  /// The brush-frame rekey that carries [rekeys]' cels onto the rows they
  /// land on in [cut] — every move that carries cels across lands its
  /// pixels by it, from the list its drag showed them by
  /// ([BlockMoveDragPreview.rekeys]) — and what the synced rows riding the
  /// ones they leave keep of them, in every cut with a use of those
  /// ([mirrorKeepingCelsBy]). After the rows are written: a row still
  /// showing the cel would have its link given again.
  List<Command> celCarryCommands(Cut cut, List<CelRekey> rekeys) {
    final called = <LayerId, Map<FrameId, FrameId>>{};
    for (final (:from, to: _, :frameId, :landsAs) in rekeys) {
      if (landsAs != frameId) {
        (called[from] ??= {})[frameId] = landsAs;
      }
    }
    final project = _project.repository.requireProject();
    return [
      _celRekeyCommand(cut, rekeys),
      for (final MapEntry(key: base, value: names) in called.entries)
        for (final use in linkMirrorTargets(
          project,
          cutId: cut.id,
          layerId: base,
        ))
          for (final row in attachedLayersOf(
            use.layerId,
            requireCut(project, use.cutId).layers,
          ))
            if (mirrorKeepingCelsBy(row, names) case final kept
                when !identical(kept, row))
              UpdateLayerTimelineCommand(
                repository: _project.repository,
                before: row,
                after: kept,
              ),
    ];
  }

  RekeyBrushFramesCommand _celRekeyCommand(Cut cut, List<CelRekey> rekeys) =>
      RekeyBrushFramesCommand(
        store: _renderCaches.brushFrameStore,
        pairs: [
          for (final rekey in rekeys)
            for (final picture in picturesOfCelOn(
              cut.layers.byId(rekey.from),
              rekey.frameId,
            ))
              (
                _project.brushFrameKeyForCut(cut, rekey.from, picture),
                _project.brushFrameKeyForCut(
                  cut,
                  rekey.to,
                  picture.of(rekey.landsAs),
                ),
              ),
        ],
      );

  /// The brush-frame rekey that carries [crossings]' cels into the cuts
  /// they join (I-73-cross-cut-sweep ②) — from the list the drag showed
  /// them by ([BlockMoveDragPreview.cutCrossings]) — each onto the paper of
  /// the cut it joins.
  RekeyBrushFramesCommand cutCrossingCommand(List<CelCutCrossing> crossings) =>
      RekeyBrushFramesCommand(
        store: _renderCaches.brushFrameStore,
        paperOf: (cel) => _project.cutById(cel.cutId)?.canvasSize,
        pairs: [
          for (final crossing in crossings)
            if ((
                  _project.cutById(crossing.from),
                  _project.cutById(crossing.to),
                )
                case (final from?, final to?))
              for (final picture in picturesOfCelOn(
                from.layers.byId(crossing.fromRow),
                crossing.cel,
              ))
                (
                  _project.brushFrameKeyForCut(from, crossing.fromRow, picture),
                  _project.brushFrameKeyForCut(to, crossing.toRow, picture),
                ),
        ],
      );

  /// The conte rows [rows] as a move that carries [crossings] into other
  /// cuts writes them, and what carries the handwriting of the blocks that
  /// cross: kept under the cut and the block's own id ([conteInkRowKey]), it
  /// goes to the cut its block goes to. Null where none is written on.
  ///
  /// Where a block of that cut writes under the same id — a duplicated cut's
  /// do, under those of the cut it was made of — the one that comes goes on
  /// under one of its own. ↩️Two had one writing, and the other was gone
  /// (2027-01-02).
  ///
  /// ↩️The block went with its id, and its writing stayed under the cut it
  /// had left: the conte showed it blank, and no block named it any more — a
  /// file opened again had let it go (2027-01-02, 1.0.1 too).
  ({List<({Layer before, Layer after})> rows, RekeyBrushFramesCommand? writing})
  handwritingCarried(
    List<({Layer before, Layer after})> rows,
    List<CelCutCrossing> crossings,
  ) {
    final project = _project.repository.requireProject();
    final taken = writtenConteBlocks(project);
    final pairs = <(BrushFrameKey, BrushFrameKey)>[];
    TimelineExposure arrived(TimelineExposure block, CelCutCrossing by) {
      final memo = block.memo;
      if (memo == null || memo.inkId.isEmpty) {
        return block;
      }
      final paper = project.linkRegistry.syncCanonicalOf(by.to);
      final ink = taken.add((paper, memo.inkId))
          ? memo.inkId
          : mintConteInkId();
      pairs.add((conteInkRowKey(by.from, memo.inkId), conteInkRowKey(by.to, ink)));
      return block.copyWith(memo: () => memo.copyWith(inkId: ink));
    }

    final arriving = {
      for (final crossing in crossings)
        (crossing.toRow, crossing.cel): crossing,
    };
    final written = [
      for (final (:before, :after) in rows)
        (
          before: before,
          after: after.copyWith(
            timeline: {
              for (final MapEntry(key: at, value: block)
                  in after.timeline.entries)
                at: switch (arriving[(after.id, block.frameId)]) {
                  final crossing? => arrived(block, crossing),
                  null => block,
                },
            },
          ),
        ),
    ];
    return (
      rows: written,
      writing: pairs.isEmpty
          ? null
          : RekeyBrushFramesCommand(
              store: _renderCaches.conteInkRowStore,
              pairs: pairs,
            ),
    );
  }

  /// What hangs [moves]' pictures in the cels they go to, the cels staying
  /// (F-330) — from the list its drag showed them by
  /// ([BlockMoveDragPreview.picturesMoved]) — with the layers each cel holds
  /// them in ([_layersMoved]). Null where they are no trade
  /// ([everyCelGivesOnce]), and while no canvas has built the editing
  /// coordinator, the one door a picture is written through.
  ///
  /// 🚨Every cut's of the step at once: a cel two linked cuts both show is
  /// one, and written a cut each its pictures traded, and traded back.
  Command? pictureMoveCommand(List<CelPictureMove> moves) {
    final coordinator = _pixelEditing.coordinator;
    final links = _project.repository.requireProject().linkRegistry;
    if (coordinator == null ||
        !everyCelGivesOnce(
          moves,
          bankOf: (row) =>
              links.groupOf(cutId: _cutOf(row).id, layerId: row)?.id ?? row,
        )) {
      return null;
    }
    final pictures = MoveCelPicturesCommand(
      coordinator: coordinator,
      moves: [
        for (final move in moves)
          for (final picture in picturesOfCelOn(
            _cutOf(move.fromRow).layers.byId(move.fromRow),
            move.fromCel,
          ))
            (
              _project.brushFrameKeyForCut(
                _cutOf(move.fromRow),
                move.fromRow,
                picture,
              ),
              _project.brushFrameKeyForCut(
                _cutOf(move.toRow),
                move.toRow,
                picture.of(move.toCel),
              ),
            ),
      ],
      cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
    );
    return oneStepOf(pictures.description, [
      pictures,
      ..._layersMoved(moves),
    ]);
  }

  /// The cut [row] stands in, stood in or not.
  Cut _cutOf(LayerId row) => cutHoldingTheWriteOf(
    _project.repository.requireProject(),
    row,
    standing: _project.activeCutOrNull?.id,
  )!;

  /// The write of each row whose cels hold other layers once [moves]'
  /// pictures hang in them — none where every cel holds one plain layer.
  Iterable<Command> _layersMoved(List<CelPictureMove> moves) sync* {
    final hung = <LayerId, Map<FrameId, CelLayers>>{};
    for (final (:fromRow, :fromCel, :toRow, :toCel) in moves) {
      if (_cutOf(fromRow).layers.byId(fromRow)?.frameById(fromCel)
          case final from?) {
        (hung[toRow] ??= {})[toCel] = from.layers;
      }
    }
    for (final MapEntry(key: row, value: layers) in hung.entries) {
      if (_cutOf(row).layers.byId(row) case final before?) {
        final step = _project.standingCelLayers.hangingStepOf(
          _project.repository,
          before,
          layers,
        );
        if (step != null) {
          yield step;
        }
      }
    }
  }
}
