import 'dart:collection';

import '../../models/camera_instruction.dart';
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/cut_metadata.dart' show CutMetadata;
import '../../models/cut_position.dart';
import '../../models/frame_id.dart';
import '../../models/import/digital_sheet.dart';
import '../../models/inbetween_mark.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_link_registry.dart' show LayerLinkMember;
import '../../models/layer_section_defaults.dart';
import '../../models/sheet_laying_settings.dart' show RowsNotOnSheet;
import '../../models/sheet_memo_side.dart';
import '../../models/sheet_sources.dart' show SheetSources;
import '../../models/track_transitions.dart';
import '../../models/transition_geometry.dart';
import '../../services/commands/add_layer_command.dart' show AddLayerCommand;
import '../../services/commands/cut_command_input_planner.dart'
    show plannedAddLayerCommand;
import '../../services/commands/cut_insertion.dart' show CutLanding;
import '../../services/commands/track_se_layer_commands.dart';
import '../../services/commands/track_transition_commands.dart';
import '../../services/commands/update_layer_timeline_command.dart';
import '../../services/editing/run_id_mint.dart' show mintCutId;
import '../../services/import/digital_sheet_cameraworks.dart';
import '../../services/import/digital_sheet_cuts.dart' show sameCutNumber;
import '../../services/import/digital_sheet_directions.dart';
import '../../services/import/digital_sheet_lines.dart';
import '../../services/import/digital_sheet_rows.dart';
import '../../services/import/digital_sheet_transitions.dart';
import 'layer_id_mint.dart';
import 'session_roles.dart';

/// What laying a sheet could not keep ([DigitalSheetLaying.lay]).
typedef DigitalSheetLaid = ({
  /// The sounds no line of the cut plays any more, by their files.
  List<String> soundsLost,

  /// The pictures the cut's rows show no more
  /// ([DigitalSheetLaying.picturesOnNoFrame]).
  List<PicturesTakenOff> picturesOff,
});

/// What one press brings to the cut a sheet is laid on.
typedef BroughtTogether = ({
  /// The rows that came in with the sheets: a column goes to one of those
  /// before another of its name.
  Set<LayerId> rows,

  /// Every sheet laid on the cut, the one being laid with them: each leaves
  /// the others the rows that came in for them ([broughtForAnother]).
  List<DigitalSheet> sheets,

  /// Whether the cut came in by the same press and no sheet is laid on it yet:
  /// the lines its track has under it are other cuts'.
  bool cutIsNew,
});

/// What the rows of its cut a sheet does not name [become], and which those
/// are: the ones the person was asked of.
typedef RowsLeftOver = ({RowsNotOnSheet become, List<LayerId> rows});

/// A DIGITAL TIMESHEET LAID ON A CUT, whichever door it came by: the sheet
/// file itself, one beside pictures brought in, or the sheet of a cut that
/// is there (card a-digital-timesheet-comes-in-and-goes-out-whole).
///
/// 🗣️유저 2026-12-19: 「타임라인 재조정 … 카메라지시 반영까지 … 클튜참고해서」.
///
/// Each part is planned by itself, on models alone (`services/import/
/// digital_sheet_*.dart`); this reads them off the project, in an order
/// each one's answer needs, and files them as ONE undo step — the cut's
/// length with them, as Clip Studio's does.
class DigitalSheetLaying {
  DigitalSheetLaying({
    required ProjectAccess project,
    required ChangeSink changes,
    required FrameIds frameIds,
    required LayerIdMint layerIds,
    required void Function(List<LayerId> rows) hide,
    required bool Function(Cut cut, LayerId row, FrameId cel) holdsAPicture,
    required InbetweenMark Function() unnamedMark,
  }) : _project = project,
       _changes = changes,
       _frameIds = frameIds,
       _layerIds = layerIds,
       _hide = hide,
       _holdsAPicture = holdsAPicture,
       _unnamedMark = unnamedMark;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final FrameIds _frameIds;
  final LayerIdMint _layerIds;

  /// Turns the eyes of rows off, as the layer panel's do.
  final void Function(List<LayerId> rows) _hide;

  /// Whether a cel of a cut has a picture (`LayerStack.celHoldsAPicture`).
  final bool Function(Cut cut, LayerId row, FrameId cel) _holdsAPicture;

  /// The mark a drawing with no number wears on the app's own sheets.
  final InbetweenMark Function() _unnamedMark;

  /// The rows of [cutId] its sheet prints that [sheet] does not name — what
  /// [RowsNotOnSheet] is asked of.
  List<LayerId> rowsNotOn(DigitalSheet sheet, {required CutId cutId}) {
    final on = _rowsOf(_positionOf(cutId).cut);
    return [
      for (final (:of, :columns) in celBlocksSaid(sheet))
        ...rowsNotNamed(columns, block: of, on: on),
    ];
  }

  /// [sheet] laid on [cutId], [together] with what the press brought there —
  /// and [others] done to the rows it was asked of, and to no other: one the
  /// press brought, or another sheet of it made, came after the answer.
  DigitalSheetLaid lay(
    DigitalSheet sheet, {
    required CutId cutId,
    RowsLeftOver others = (become: RowsNotOnSheet.leave, rows: const []),
    BroughtTogether together = _alone,
  }) {
    late DigitalSheetLaid laid;
    _asOneStep(() {
      laid = _lay(sheet, cutId, together);
      // One another sheet's answer deleted from a cut 겸용 with this is gone.
      final left = [
        for (final row in _positionOf(cutId).cut.layers)
          if (others.rows.contains(row.id)) row.id,
      ];
      switch (others.become) {
        case RowsNotOnSheet.leave:
          break;
        case RowsNotOnSheet.hide:
          _hide(left);
        case RowsNotOnSheet.delete:
          for (final row in left) {
            _project.cutCommandCoordinator.deleteLayer(
              cutId: cutId,
              layerId: row,
            );
          }
      }
    });
    return laid;
  }

  /// A cut made for [sheet] at [landing], of [canvasSize] — null, at the open
  /// cut's canvas as every new cut's is.
  CutId makeCutFor(
    DigitalSheet sheet, {
    required CutLanding landing,
    CanvasSize? canvasSize,
  }) {
    final cutId = mintCutId();
    _asOneStep(
      () => _project.cutCommandCoordinator.createCut(
        cutId: cutId,
        trackId: landing.trackId,
        canvasSize: canvasSize,
        placement: (
          index: landing.index,
          leadingGapFrames: landing.leadingGapFrames,
          duration: sheet.duration,
        ),
      ),
    );
    return cutId;
  }

  /// A cut made for a sheet right after [of], 겸용 of it: the drawings its
  /// rows have, and a timing of its own to be laid.
  CutId makeLinkedCut({required CutId of}) {
    late CutId cutId;
    _asOneStep(
      () => cutId = _project.cutCommandCoordinator.createLinkedCut(
        sourceCutId: of,
      ),
    );
    return cutId;
  }

  /// How many of the pictures that came [off] the rows of [cutId] are on no
  /// frame now, row by row — one that a cut 겸용 with it shows is on its
  /// frames, so this is asked once every sheet of a press is laid.
  List<({String row, int count})> picturesOnNoFrame(
    CutId cutId,
    List<PicturesTakenOff> off,
  ) {
    final links = _project.repository.requireProject().linkRegistry;
    Layer? rowOf(CutId cut, LayerId row) =>
        _project.cutById(cut)?.layers.byId(row);
    Set<FrameId> shownOn(LayerId row) => {
      for (final (cut, row) in [
        (cutId, row),
        for (final use
            in links.groupOf(cutId: cutId, layerId: row)?.members ??
                const <LayerLinkMember>[])
          (use.cutId, use.layerId),
      ])
        if (rowOf(cut, row) case final layer?) ...celsShownOn(layer),
    };
    return [
      for (final (:row, :cels) in off)
        // Another sheet's answer may have deleted it since.
        if (rowOf(cutId, row) case final layer?)
          if (cels.difference(shownOn(row)).length case final count
              when count > 0)
            (row: layer.name, count: count),
    ];
  }

  void _asOneStep(void Function() body) {
    _project.historyManager.gestures.runAsOneStep('Lay timesheet', body);
    _changes
      ..refreshAfterCutCommand()
      ..notifyChanged();
  }

  /// A sheet laid by itself.
  static const BroughtTogether _alone = (
    rows: {},
    sheets: [],
    cutIsNew: false,
  );

  DigitalSheetLaid _lay(
    DigitalSheet sheet,
    CutId cutId,
    BroughtTogether together,
  ) {
    final words = _readCameraworks(sheet, cutId);
    final Cut(name: called, metadata: CutMetadata(:scene)) = _positionOf(
      cutId,
    ).cut;
    // A cut of the number already is not written over with the sheet's way of
    // writing it: `012` stays, laid by a sheet that says `12`.
    _project.cutCommandCoordinator
      ..updateCameraInstructionSet(words.vocabulary)
      ..nameCut(
        cutId: cutId,
        name: sheet.cut.isEmpty || sameCutNumber(sheet.cut, called)
            ? called
            : sheet.cut,
        scene: sheet.scene.isEmpty || sameCutNumber(sheet.scene, scene)
            ? null
            : sheet.scene,
      );
    final was = _positionOf(cutId);
    final drawn = _drawnFramesOf(was);
    final head = _layLengthAndTransitions(sheet, cutId, words);
    final picturesOff = _layCels(sheet, cutId, together);
    _layMemo(sheet.memo, cutId);
    _layDirections(words.directions, cutId);
    if (words.camera case final camera?) {
      _project.cutCommandCoordinator.updateCutCamera(
        cutId: cutId,
        camera: camera,
        description: 'Lay timesheet camera',
      );
    }
    final start = was.startFrame - head;
    final under = (start: start, end: start + sheet.duration);
    // A cut that came in with its sheet had no lines: the ones under it are
    // other cuts'.
    final anew = together.cutIsNew
        ? (start: start, end: start)
        : framesSaidAnew(
            cut: (
              start: was.startFrame,
              end: was.startFrame + was.cut.duration,
            ),
            drawn: drawn,
            sheet: under,
          );
    return (
      soundsLost: _layLines(sheet, cutId, (sheet: under, anew: anew)),
      picturesOff: picturesOff,
    );
  }

  CutPosition _positionOf(CutId cutId) =>
      cutPositionOf(_project.repository.requireProject(), cutId)!;

  /// The のりしろ [at]'s cut draws by its track's transitions as they are.
  CutTransitionHandles _handlesOf(CutPosition at) => cutTransitionHandles(
    cutStart: at.startFrame,
    cutEnd: at.startFrame + at.cut.duration,
    spans: trackTransitionSpans(
      at.track,
      _project.repository.requireProject().cameraInstructions,
    ),
  );

  CutOnItsTrack _onItsTrack(CutPosition at) => (
    row: at.track.transitionLayer.instructions,
    cutStart: at.startFrame,
    cutEnd: at.startFrame + at.cut.duration,
  );

  /// The frames of its track [at]'s cut is drawn for, its のりしろ with it.
  TrackFrames _drawnFramesOf(CutPosition at) {
    final handles = _handlesOf(at);
    return (
      start: at.startFrame - handles.head,
      end: at.startFrame + at.cut.duration + handles.tail,
    );
  }

  CameraworksRead _readCameraworks(DigitalSheet sheet, CutId cutId) {
    final at = _positionOf(cutId);
    final handles = _handlesOf(at);
    final project = _project.repository.requireProject();
    final cuts = at.track.cuts;
    return readCameraworks(
      sheet.cameraworks,
      duration: sheet.duration,
      vocabulary: project.cameraInstructions,
      cut: (
        canvas: at.cut.canvasSize,
        camera: at.cut.camera,
        frame: project.cameraSize,
        neighbours: (
          before:
              handles.head > 0 ||
              at.cutIndex > 0 && at.cut.leadingGapFrames == 0,
          after:
              handles.tail > 0 ||
              at.cutIndex + 1 < cuts.length &&
                  cuts[at.cutIndex + 1].leadingGapFrames == 0,
        ),
      ),
    );
  }

  /// The cut as long as [sheet] says, with the screen changes of [words]
  /// on its track — and how much before the cut's place the sheet's first
  /// frame is ([CutUnderSheet.head]).
  int _layLengthAndTransitions(
    DigitalSheet sheet,
    CutId cutId,
    CameraworksRead words,
  ) {
    final before = _positionOf(cutId);
    final under = cutUnderSheet(
      _onItsTrack(before),
      words,
      duration: sheet.duration,
      handles: _handlesOf(before),
    );
    if (under.length != before.cut.duration) {
      _project.cutCommandCoordinator.commitCutDurationDrag(
        beforeDurations: {cutId: before.cut.duration},
        afterDurations: {cutId: under.length},
      );
    }
    // Its spans rode the new length: read after it.
    final after = _positionOf(cutId);
    final row = after.track.transitionLayer;
    final laid = row.copyWith(
      instructions: rowWithSheetTransitions(
        _onItsTrack(after),
        words,
        head: under.head,
      ),
    );
    if (laid != row) {
      _project.historyManager.execute(
        UpdateTrackTransitionLayerCommand(
          repository: _project.repository,
          trackId: after.trackId,
          before: row,
          after: laid,
        ),
      );
    }
    return under.head;
  }

  /// [sheet]'s cel columns on their rows, block by block, and its books over
  /// the ACTION block's — and the pictures that came off their frames for it.
  List<PicturesTakenOff> _layCels(
    DigitalSheet sheet,
    CutId cutId,
    BroughtTogether together,
  ) {
    final all = [
      for (final each in {sheet, ...together.sheets}) ...celBlocksSaid(each),
    ];
    // The rows as [said]'s columns find them: not one that came in for
    // another's.
    RowsUnderASheet under(CelBlockSaid said) {
      final cut = _positionOf(cutId).cut;
      return _rowsOf(
        cut,
        brought: together.rows,
        spokenFor: broughtForAnother(
          said,
          all: all,
          rows: cut.layers.where((row) => together.rows.contains(row.id)),
        ),
      );
    }

    final off = <PicturesTakenOff>[];
    for (final said in celBlocksSaid(sheet)) {
      final on = under(said);
      final laid = layCelColumns(
        said.columns,
        block: said.of,
        on: on,
        playbackFrameCount: _positionOf(cutId).cut.duration,
        drawnFrameCount: sheet.duration,
        unnamedMark: _unnamedMark(),
        nextLayerId: _layerIds.mint,
        nextFrameId: _frameIds.mintFrameId,
      );
      off.addAll(picturesTakenOff(on, laid));
      _fileRows(on, laid, cutId);
    }
    final on = under((
      of: DigitalSheetBlock.action,
      columns: sheet.action ?? const [],
    ));
    final withBooks = layBooks(
      sheet,
      marked: SheetSources.of(cut: _positionOf(cutId).cut).actionBooks,
      on: on,
      nextLayerId: _layerIds.mint,
    );
    _fileRows(on, withBooks, cutId);
    return off;
  }

  RowsUnderASheet _rowsOf(
    Cut cut, {
    Set<LayerId> brought = const {},
    Set<LayerId> spokenFor = const {},
  }) => (
    layers: cut.layers,
    brought: brought,
    holdsAPicture: (row, cel) => _holdsAPicture(cut, row, cel),
    spokenFor: spokenFor,
  );

  /// The rows of a cut that were as they stand [on] it as they are [laid],
  /// each a step of its own.
  ///
  /// 🗣️(판단 = 관제 2026-12-22): a row a sheet makes in a 겸용 cut is every
  /// one's of them, and its timing this cut's alone ([AddLayerCommand]).
  void _fileRows(RowsUnderASheet on, List<Layer> laid, CutId cutId) {
    final before = {for (final layer in on.layers) layer.id: layer};
    for (final (index, layer) in laid.indexed) {
      final was = before[layer.id];
      if (was == null) {
        _addRow(layer, cutId, at: index);
      } else if (was != layer) {
        // Its kind first, which the rows it is linked to and the ones riding
        // it turn with (`UpdateLayerKindCommand`), and its label, which is
        // theirs as well.
        _project.cutCommandCoordinator
          ..updateLayerKind(
            cutId: cutId,
            layerId: layer.id,
            kind: layer.kind,
          )
          ..setLayerMark(cutId: cutId, layerId: layer.id, mark: layer.mark);
        _replaceRow(_positionOf(cutId).cut.layers.byId(layer.id)!, layer);
      }
    }
  }

  /// [memo] as the one memo of the cut's sheet, on its left: a sheet has
  /// one place for them all ([CutMetadata.writtenMemo]). One with nothing
  /// typed on it, or what the cut's say already, leaves them.
  void _layMemo(String memo, CutId cutId) {
    final metadata = _positionOf(cutId).cut.metadata;
    if (memo.isEmpty || memo == metadata.writtenMemo) {
      return;
    }
    for (final side in SheetMemoSide.values) {
      _project.cutCommandCoordinator.updateCutNote(
        cutId: cutId,
        side: side,
        note: side == SheetMemoSide.left ? memo : '',
      );
    }
  }

  void _addRow(Layer row, CutId cutId, {int? at}) =>
      _project.historyManager.execute(
        plannedAddLayerCommand(
          repository: _project.repository,
          cutId: cutId,
          layer: row,
          insertionIndex: at,
        ),
      );

  void _replaceRow(Layer before, Layer after) =>
      _project.historyManager.execute(
        UpdateLayerTimelineCommand(
          repository: _project.repository,
          before: before,
          after: after,
        ),
      );

  /// The direction rows saying [columns]: each on the row of its name, else
  /// on the next the sheet names none for, else on one made for it — as
  /// Clip Studio puts a camerawork in the camera folder there is, whatever
  /// its name (관제 2026-12-19). One whose every word went to the camera or
  /// the transitions asks for a row of its own name alone.
  void _layDirections(List<DirectionColumn> columns, CutId cutId) {
    final rows = [
      for (final layer in _positionOf(cutId).cut.layers)
        if (layer.kind == LayerKind.instruction) layer,
    ];
    final rowOf = rowsByName([
      for (final (:name, spans: _) in columns) name,
    ], rows);
    rows.removeWhere(rowOf.containsValue);
    for (final (index, (:name, :spans)) in columns.indexed) {
      final row =
          rowOf[index] ??
          (spans.isEmpty || rows.isEmpty ? null : rows.removeAt(0));
      if (row != null) {
        if (spans.isNotEmpty || emptyColumnSaysOf(row)) {
          _layDirection(row.id, spans, cutId);
        }
      } else if (spans.isNotEmpty) {
        final made = createInstructionLayer(
          cutId: cutId,
          name: name.isEmpty
              ? nextInstructionLayerName(_positionOf(cutId).cut.layers)
              : name,
        ).copyWith(id: _layerIds.mint());
        _addRow(made, cutId);
        _layDirection(made.id, spans, cutId);
      }
    }
  }

  void _layDirection(
    LayerId row,
    SplayTreeMap<int, InstructionEvent> spans,
    CutId cutId,
  ) => _project.cutCommandCoordinator.updateDirectionSpans(
    cutId: cutId,
    layerId: row,
    description: 'Lay timesheet directions',
    spans: (layer) => layDirections(
      layer,
      spans,
      defById: _project.repository
          .requireProject()
          .cameraInstructions
          .defById,
      nextFrameId: () => _frameIds.mintFrameId(row),
    ),
  );

  /// [sheet]'s lines on the track's SE rows: each column with a line on it
  /// on the row of its name, a nameless one on the next the sheet names
  /// none for, and on a row made where there is none. The sounds that lost
  /// their line are handed back.
  ///
  /// A column with nothing on it is left alone: a sheet that has no sound
  /// on it is how most programs print one, and an SE row holds the files.
  List<String> _layLines(
    DigitalSheet sheet,
    CutId cutId,
    ({TrackFrames sheet, TrackFrames anew}) over,
  ) {
    final said = [
      for (final column in sheet.dialogs)
        if (column.lines.isNotEmpty) column,
    ];
    final rows = [..._positionOf(cutId).track.seLayers];
    final rowOf = rowsByName([
      for (final (:name, lines: _) in said) name,
    ], rows);
    rows.removeWhere(rowOf.containsValue);
    final lost = <String>[];
    for (final (index, (:name, :lines)) in said.indexed) {
      final track = _positionOf(cutId).track;
      final row =
          rowOf[index] ??
          (name.isEmpty && rows.isNotEmpty ? rows.removeAt(0) : null);
      final made = row == null
          ? Layer(
              id: _layerIds.mint(),
              name: name.isEmpty ? nextSeLayerName(track.seLayers) : name,
              frames: const [],
              timeline: const {},
              kind: LayerKind.se,
            )
          : null;
      final before = row ?? made!;
      final laid = laySheetLines(
        before,
        lines,
        over: over,
        nextFrameId: () => _frameIds.mintFrameId(before.id),
      );
      lost.addAll(laid.soundsLost);
      if (made != null) {
        _project.historyManager.execute(
          AddTrackSeLayerCommand(
            repository: _project.repository,
            trackId: track.id,
            layer: laid.row,
          ),
        );
      } else if (laid.row != before) {
        _replaceRow(before, laid.row);
      }
    }
    return lost;
  }
}
