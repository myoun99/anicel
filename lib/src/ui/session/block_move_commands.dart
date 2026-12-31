import '../../models/cel_layers.dart' show CelLayers;
import '../../models/cel_pictures.dart';
import '../timeline/timeline_drag_preview.dart' show BlockMoveDragPreview;
import '../../models/cel_rekey.dart';
import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/drawing_block_move.dart';
import '../../services/command.dart';
import '../../services/commands/move_cel_pictures_command.dart';
import '../../services/commands/rekey_brush_frames_command.dart';
import '../../services/commands/update_layer_timeline_command.dart';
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
  /// riders — its cels cross by [celRekeyCommand] all the same.)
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
      commands.add(celRekeyCommand(_project.requireActiveCut, plan.rekeys));
    }
    // Never empty: the source row's rewrite is always the first.
    return oneStepOf('Move frame range', commands)!;
  }

  /// The brush-frame rekey that carries [rekeys]' cels onto the rows they
  /// land on in [cut] — every move that carries cels across lands its
  /// pixels by it, from the list its drag showed them by
  /// ([BlockMoveDragPreview.rekeys]).
  RekeyBrushFramesCommand celRekeyCommand(Cut cut, List<CelRekey> rekeys) =>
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
                _project.brushFrameKeyForCut(cut, rekey.to, picture),
              ),
        ],
      );

  /// The brush-frame rekey that carries [crossings]' cels into the cuts
  /// they join (I-73-cross-cut-sweep ②) — from the list the drag showed
  /// them by ([BlockMoveDragPreview.cutCrossings]).
  RekeyBrushFramesCommand cutCrossingCommand(List<CelCutCrossing> crossings) =>
      RekeyBrushFramesCommand(
        store: _renderCaches.brushFrameStore,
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

  /// What hangs [moves]' pictures in the cels of [cut] they go to, the cels
  /// staying (F-330) — from the list its drag showed them by
  /// ([BlockMoveDragPreview.picturesMoved]) — with the layers each cel holds
  /// them in ([_layersMoved]). Null while no canvas has built the editing
  /// coordinator, the one door a picture is written through.
  Command? pictureMoveCommand(
    Cut cut,
    List<CelPictureMove> moves,
  ) {
    final coordinator = _pixelEditing.coordinator;
    if (coordinator == null) {
      return null;
    }
    final pictures = MoveCelPicturesCommand(
      coordinator: coordinator,
      moves: [
        for (final move in moves)
          for (final picture in picturesOfCelOn(
            cut.layers.byId(move.fromRow),
            move.fromCel,
          ))
            (
              _project.brushFrameKeyForCut(cut, move.fromRow, picture),
              _project.brushFrameKeyForCut(
                cut,
                move.toRow,
                picture.of(move.toCel),
              ),
            ),
      ],
      cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
    );
    return oneStepOf(pictures.description, [
      pictures,
      ..._layersMoved(cut, moves),
    ]);
  }

  /// The write of each row of [cut] whose cels hold other layers once
  /// [moves]' pictures hang in them — none where every cel holds one plain
  /// layer.
  ///
  /// 🚨One write for the rows linked with each other: a write hands the
  /// others every cel of its row, as it was before the trade but for the
  /// ones it changes. ↩️Written a row each, the second took back what the
  /// first had given: two layers' pictures in a cel that said it held one,
  /// and a save and an open let the other go (상담 2027-01-01).
  Iterable<Command> _layersMoved(Cut cut, List<CelPictureMove> moves) sync* {
    final links = _project.repository.requireProject().linkRegistry;
    final writtenBy = <Object, LayerId>{};
    final hung = <LayerId, Map<FrameId, CelLayers>>{};
    for (final (:fromRow, :fromCel, :toRow, :toCel) in moves) {
      if (cut.layers.byId(fromRow)?.frameById(fromCel) case final from?) {
        final cels = links.groupOf(cutId: cut.id, layerId: toRow)?.id ?? toRow;
        final row = writtenBy[cels] ??= toRow;
        (hung[row] ??= {})[toCel] = from.layers;
      }
    }
    for (final MapEntry(key: row, value: layers) in hung.entries) {
      if (cut.layers.byId(row) case final before?) {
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
