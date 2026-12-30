// Where an import LANDS, and what it must know before it reads a byte.
//
// Its own object since round 8 (G1, 2026-09-06): the image, PSD and PDF
// doors each carried their own copy of the destination gate and of the
// six facts derived from it, and all three then called one landing verb.
// The gate is the law; three copies of it were three chances for one to
// slip behind a decode.

import '../../core/first_unused.dart';
import '../../models/canvas_size.dart';
import '../../models/block_row_swap.dart';
import '../../models/cel_bank_lanes.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/drawing_block_move.dart' show planDrawingRangeMove;
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_folder.dart' show createFolderLayer;
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_section_defaults.dart' show nextSeLayerName;
import '../../models/media_asset.dart';
import '../../models/new_row_placement.dart';
import '../../models/se_take_placement.dart';
import '../../models/timeline_coverage.dart' show drawingBlocks;
import '../../models/timeline_empty_gaps.dart' show emptyGapsBetween;
import '../../models/timeline_repeat.dart' show rederiveRunBehaviors;
import '../../services/commands/cut_command_input_planner.dart'
    show nextFolderName, planAddLayersCommandInput, plannedAddLayerCommand;
import '../../services/commands/cut_insertion.dart' show CutLanding;
import '../../services/commands/import_media_command.dart';
import '../../services/commands/track_se_layer_commands.dart';
import '../../services/commands/update_layer_timeline_command.dart';
import '../../services/editing/default_cut_helpers.dart'
    show createDefaultCut, defaultCutCanvasSize, importedCut;
import '../../services/import/import_layer_spot.dart';
import '../../services/import/media_import_planner.dart';
import '../../services/project_lookup.dart' show projectLayerIdValues;
import 'cut_placement.dart';
import 'layer_id_mint.dart';
import 'session_roles.dart';

/// The file an import lands, and what it is called where another project
/// keeps it ([ProjectImportDoors.readingFrom]) — null for this pool's name
/// for it.
typedef FileToLand = ({String path, String? named});

/// Where this import is landing, and the identity it lands under.
///
/// ⛔THE DESTINATION GATE RUNS BEFORE ANY READ. Each door said it in its
/// own words — "before any decode", "before any read", "before any native
/// work" — because a refused import must not have images, a PSD's bytes
/// or an open PDF document to leak. It is one law, so it is one object:
/// [ImportLanding.arriveAt] answers null when the destination refuses,
/// and every door's first statement is that answer.
class ImportArrival {
  ImportArrival({
    required this.targetCut,
    required this.canvasSize,
    required this.mint,
    required this.source,
    required this.displayName,
    required this.projectFps,
    this.spot,
    this.mark = LayerMark.none,
    this.newCutLanding,
  });

  /// The cut the layers join, or null when this import brings its own.
  ///
  /// ⛔This is also the answer to "which destination was asked for": the
  /// gate refuses [ImportDestination.activeCutLayer] with no active cut,
  /// so a non-null cut here IS that destination and a null one is the new
  /// cut. One field, one question — the destination used to be carried
  /// alongside and the two had to agree.
  ///
  /// A SOUND let go on an SE cell is the one arrival that asked for
  /// neither: its place is the track's SE rows
  /// ([ImportLanding.arriveOnSeRows]), and nothing that reads this field
  /// makes a cut for it.
  final Cut? targetCut;
  final CanvasSize canvasSize;
  final ImportIdMint mint;

  /// The source file, spelled the one way the project records paths.
  final String source;
  final String displayName;
  final int projectFps;

  /// Where in [targetCut] a DROP put this import — null for every entrance
  /// that is not a drop. The gate has already checked it: frames bound for
  /// a row that takes none never get this far.
  final ImportLayerSpot? spot;

  /// The colour label every row this import makes comes in wearing
  /// ([ImportLanding.land]) — the import window's answer for the file
  /// (🗣️H96), none from every entrance that asks none.
  final LayerMark mark;

  /// Where the new cut this import makes lands ([ImportLanding
  /// .newCutLanding]) — asked at the gate, before any read, so the place
  /// is the one the import began at. Null where it makes no cut.
  final CutLanding? newCutLanding;

  /// The one line the undo stack shows for this import, whichever way it
  /// lands.
  String get undoDescription => 'Import $displayName';

  /// The cut this import lands in — the target's own id, or a fresh one.
  ///
  /// ⚠️Minted on FIRST READ, which is after the decode in every door. A
  /// door that refuses its file (unreadable, undecodable, no pages) must
  /// not have spent a cut number on it.
  CutId get cutId => _cutId ??= targetCut?.id ?? mint.nextCutId();
  CutId? _cutId;

  /// How long a STILL holds: the cut it joins keeps its own length, and a
  /// new cut takes what the import window asked for, or a project second.
  int stillDuration({int? lengthFrames}) {
    final cut = targetCut;
    if (cut == null) {
      return lengthFrames ?? projectFps;
    }
    return stillHoldIn(cut);
  }

  /// The canvas its pictures are laid on, where it is known before the file
  /// is read: the cut it joins has one, and a bundle says its new cut's
  /// ([NewCutOfASizeSpot]). Null where the file's own size makes it.
  CanvasSize? get canvasKnown => switch ((targetCut, spot)) {
    (final cut?, _) => cut.canvasSize,
    (_, NewCutOfASizeSpot(:final size)) => size,
    _ => null,
  };

  /// This arrival on the canvas its pictures are laid on, now that the file
  /// is read and is of [size] — the destination gate has already run; only
  /// the canvas a NEW cut is made at changes.
  ///
  /// A new cut is made at its file's own size, so the 1:1 fit the window
  /// locks for it fills it exactly (유저 2026-09-11: 「새 컷 캔버스크기:
  /// 추천대로」) — but where its canvas is known ([canvasKnown]). The size is
  /// only known once the file has been read, which is why this exists
  /// instead of the gate answering it.
  ///
  /// An id already minted travels with the copy, so one import spends one
  /// cut number whichever of the two is read.
  ImportArrival withAFileOf(CanvasSize size) => ImportArrival(
    targetCut: targetCut,
    canvasSize: canvasKnown ?? size,
    mint: mint,
    source: source,
    displayName: displayName,
    projectFps: projectFps,
    spot: spot,
    mark: mark,
    newCutLanding: newCutLanding,
  ).._cutId = _cutId;
}

/// An import that landed ([ImportLanding.land]): the panels each of its
/// rows' 겸용 copies were born showing its pictures in, by row
/// ([ImportMediaCommand.picturedPanels]) — which the door gives those
/// pictures once it has laid them (🗣️I-120-Q29).
typedef ImportLanded = ({Map<LayerId, Map<FrameId, FrameId>> picturedPanels});

/// The gate every media-file import passes, the id mint it passes it
/// with, and the one landing both destinations go through.
class ImportLanding {
  ImportLanding({
    required ProjectAccess project,
    required SelectionAccess selection,
    required FrameIds frameIds,
    required TimelineAccess timeline,
    required LayerIdMint layerIds,
    required bool Function(LayerId layerId) acceptsPlacedFrames,
    required CutPlacement placement,
  }) : _project = project,
       _selection = selection,
       _frameIds = frameIds,
       _timeline = timeline,
       _layerIds = layerIds,
       _acceptsPlacedFrames = acceptsPlacedFrames,
       _placement = placement;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final FrameIds _frameIds;
  final TimelineAccess _timeline;
  final LayerIdMint _layerIds;
  final CutPlacement _placement;

  /// Which rows take dropped frames — the session's one answer.
  final bool Function(LayerId layerId) _acceptsPlacedFrames;

  int _importCutSequence = 0;

  /// The last spot a file landed at and the one the next file of the same
  /// drop takes ([ImportLayerSpot.following]).
  ({ImportLayerSpot at, ImportLayerSpot next})? _landedLast;

  /// Where the file after one aimed at [spot] lands: right after what it
  /// laid, where it landed there last — one after another, in the pool's
  /// order (🗣️F-702-Q3 「고른 것 전부를 풀의 순서대로 이어 놓기」, Q9 「새
  /// 컷은 풀 순서대로 여럿」) — and [spot] itself where it did not land, so
  /// a file that does not come in leaves no hole (Q10 「받을 수 있는 파일만
  /// 이어 놓고 나머지는 건너뜀」).
  ImportLayerSpot spotAfter(ImportLayerSpot spot) => switch (_landedLast) {
    (:final at, :final next) when at == spot => next,
    _ => spot,
  };

  /// [spot] laid [frames] — what [spotAfter] answers for it.
  void _laid(ImportLayerSpot? spot, int frames) {
    final at = spot is NewCutOfASizeSpot ? spot.at : spot;
    if (at != null) {
      _landedLast = (at: at, next: at.following(frames));
    }
  }

  /// Whether this import may land where it was aimed, and everything the
  /// door needs about the file once it may — or null when the destination
  /// refuses, which is the door's first `return`.
  ImportArrival? arriveAt(
    ImportDestination destination, {
    required FileToLand file,
    ImportLayerSpot? spot,
    LayerMark mark = LayerMark.none,
  }) {
    final Cut? targetCut;
    CutLanding? landing;
    switch (destination) {
      case ImportDestination.activeCutLayer:
        targetCut = _project.activeCutOrNull;
        if (targetCut == null) {
          return null;
        }
      case ImportDestination.newCut:
        targetCut = null;
        landing = newCutLanding(spot);
        if (landing == null) {
          return null;
        }
      // A landing lands in its own project: the import window opens the new
      // one and lands the file there as a new cut (I-156).
      case ImportDestination.newProject:
        return null;
    }
    // Pictures that become a row's cels are the gate's to refuse too: a row
    // that is not in this cut, or takes no frames, turns them away before
    // any read.
    if (spot?.celsOf case final row?) {
      final inCut = targetCut?.layers.any((layer) => layer.id == row) ?? false;
      if (!inCut || !_acceptsPlacedFrames(row)) {
        return null;
      }
    }
    return _arrival(
      targetCut: targetCut,
      file: file,
      spot: spot,
      mark: mark,
      newCutLanding: landing,
    );
  }

  /// A folder called [name] made at the top of the open cut's rows, for the
  /// rows of a bundle to land in ([InFolderSpot]) — one of no name takes the
  /// next a new folder does. Null with no cut open.
  LayerId? makeFolder(String name) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return null;
    }
    final id = _layerIds.mint();
    _project.historyManager.execute(
      plannedAddLayerCommand(
        repository: _project.repository,
        cutId: cut.id,
        layer: createFolderLayer(
          id: id,
          name: name.isEmpty ? nextFolderName(cut) : name,
        ),
      ),
    );
    return id;
  }

  /// Where a NEW cut this import makes lands: where a drop on the
  /// storyboard put it ([NewCutSpot]), and from every other entrance where
  /// the Create Cut button's new cut would ([CutPlacement
  /// .landingOfANewCut]) — the range, the parked playhead, right of the
  /// active cut. Null where a new cut has no place, as the button is then
  /// off: the gate refuses the import, and the import window cannot be
  /// answered 「새 컷으로」.
  ///
  /// 🗣️H107 (유저 2026-11-30): 「새 컷 규칙의 일부를 그대로 … 그 일부가
  /// 현재컷 다음에 생기는것 이라던가」, -Q2 「새 컷 버튼의 자리 규칙 전부
  /// (길이만 임포트 것)」 — its name the file's (-Q1). ↩️Every entrance but
  /// a drop appended at the track's end.
  CutLanding? newCutLanding(ImportLayerSpot? spot) => switch (spot) {
    NewCutOfASizeSpot(:final at?) => newCutLanding(at),
    NewCutSpot(:final index, :final leadingGapFrames) => (
      trackId: _selection.selectedTrackId,
      index: index,
      leadingGapFrames: leadingGapFrames,
    ),
    _ => _placement.landingOfANewCut(
      _project.cutCommandCoordinator.newCutIndexOn,
    ),
  };

  /// A SOUND's gate. Its place is the track's SE rows: let go on an SE row's
  /// cell ([SeCellSpot]) it needs that row on this track and no cut at all —
  /// the storyboard's SE rows have cells between cuts as well, and the
  /// timeline's law for an empty cell is the same law on that axis (유저
  /// 2026-09-12: 「기존 로직 최대한 재사용해서 법 늘리지 않으면서」).
  /// Anywhere else a sound starts at the active cut's first frame, so it
  /// asks for that cut as every placement does.
  ImportArrival? arriveOnSeRows({
    required FileToLand file,
    ImportLayerSpot? spot,
  }) {
    if (spot is! SeCellSpot) {
      return arriveAt(
        ImportDestination.activeCutLayer,
        file: file,
        spot: spot,
      );
    }
    final onThisTrack = _selection.activeTrack.seLayers.any(
      (layer) => layer.id == spot.layerId,
    );
    return onThisTrack
        ? _arrival(targetCut: null, file: file, spot: spot)
        : null;
  }

  /// Everything a door needs about the file once its gate let it through.
  ImportArrival _arrival({
    required Cut? targetCut,
    required FileToLand file,
    required ImportLayerSpot? spot,
    LayerMark mark = LayerMark.none,
    CutLanding? newCutLanding,
  }) {
    final source = normalizedMediaPath(file.path);
    return ImportArrival(
      newCutLanding: newCutLanding,
      targetCut: targetCut,
      canvasSize:
          targetCut?.canvasSize ??
          _project.activeCutOrNull?.canvasSize ??
          defaultCutCanvasSize,
      mint: idMint(),
      source: source,
      displayName:
          file.named ??
          mediaAssetNameFor(
            _project.repository.requireProject().mediaAssetByPath(source),
            source,
          ),
      projectFps: _project.repository.requireProject().fps,
      spot: spot,
      mark: mark,
    );
  }

  ImportIdMint idMint() {
    // ONE scan for the whole batch. An import mints an id per layer and per
    // cut it brings in, and scanning the project inside each of those turns
    // a 200-layer PSD landing in a heavy project into 200 walks of every
    // layer in it. The snapshot stays correct because the counters only
    // climb: an id minted a moment ago is not in this set, and it is not
    // reachable again either.
    final usedLayerIds = projectLayerIdValues(
      _project.repository.requireProject(),
    );
    final usedCutIds = {
      for (final track
          in _project.repository.requireProject().tracksOfEveryTimeline)
        for (final cut in track.cuts) cut.id.value,
    };
    return ImportIdMint(
      nextLayerId: () => _layerIds.mint(usedIds: usedLayerIds),
      // Through the MINT. A formatter stood beside it that read the count
      // without advancing it, and calling that left the wall clock as the
      // only thing telling two cels apart — and an import mints a whole
      // layer inside one clock tick. Every cel of that layer came out with
      // the SAME id, which is not "cels that look alike": it is one drawing
      // exposed N times. A 10-drawing layer arrived as one drawing. The
      // formatter is gone since 2026-09-26 (`run_id_mint.dart`).
      nextFrameId: _frameIds.mintFrameId,
      nextCutId: () {
        _importCutSequence = firstUnusedIndex(
          (index) => usedCutIds.contains('import-cut-$index'),
          firstIndex: _importCutSequence + 1,
        );
        return CutId('import-cut-$_importCutSequence');
      },
    );
  }

  /// Lands imported [layers] where [arrival] says: as rows in the cut
  /// that is already there, or as a NEW cut built from the default — and,
  /// when a drop chose the spot ([ImportArrival.spot]), directly above the
  /// active row or INTO the row it was dropped on.
  ///
  /// ⛔THREE IMPORTERS, ONE LANDING. Image, PSD and PDF each wrote both
  /// arms out with their own ImportMediaCommand, so a field the command
  /// grew reached one importer's new cut and not another's — and the two
  /// arms have to agree about the description the undo stack shows, which
  /// is the only thing the user sees of either.
  ///
  /// Answers null only when frames bound for a row could not be planned
  /// onto it.
  ImportLanded? land(
    List<Layer> layers, {
    required ImportArrival arrival,
    required int duration,
    List<MediaAsset> assets = const [],
  }) {
    final description = arrival.undoDescription;
    if (arrival.spot case final RowFramesSpot rowSpot) {
      // Frames put on a row make no row, nor a copy of one.
      return _landIntoRow(
            layers.single,
            spot: rowSpot,
            arrival: arrival,
            assets: assets,
          )
          ? (picturedPanels: const {})
          : null;
    }
    // Every row the import makes wears the label its file was given.
    final made = [
      for (final layer in layers) layer.copyWith(mark: arrival.mark),
    ];
    if (arrival.targetCut != null) {
      // A drop's spot aims the new rows — above the active row (inside it,
      // where it is a folder: [newRowPlacementOn]), or at the gap the
      // rail's caret showed — and they join the stack the way every new
      // row does ([newRowPlacement]): the folder of the row below, never
      // inside an attach group. No spot is the import menu's answer, the
      // top of the stack.
      final stack = _project.requireActiveCut.layers;
      final placement = switch (arrival.spot) {
        AboveActiveLayerSpot() => newRowPlacementOn(
          stack,
          _selection.activeLayerId,
        ),
        LayerSlotSpot(:final insertionIndex) => newRowPlacement(
          stack,
          insertionIndex,
        ),
        InFolderSpot(:final folderId) => newRowPlacementOn(stack, folderId),
        _ => null,
      };
      final folderId = placement?.folderId;
      // The batch's own top rows join; rows an imported folder holds keep
      // pointing at it.
      final rows = folderId == null
          ? made
          : [
              for (final layer in made)
                if (layer.folderId == null)
                  layer.copyWith(folderId: folderId)
                else
                  layer,
            ];
      final command = ImportMediaCommand(
        repository: _project.repository,
        editingSession: _timeline.editingSession,
        targetCutId: arrival.cutId,
        newLayers: rows,
        layerPlans: planAddLayersCommandInput(
          project: _project.repository.requireProject(),
          cutId: arrival.cutId,
          layers: rows,
        ),
        layerInsertionIndex: placement?.index,
        assetAdditions: assets,
        description: description,
      );
      _project.historyManager.execute(command);
      return (picturedPanels: command.picturedPanels);
    }
    final cut = importedCut(
      defaultCut: createDefaultCut(
        cutId: arrival.cutId,
        name: arrival.displayName,
        layerId: arrival.mint.nextLayerId(),
        canvasSize: arrival.canvasSize,
      ),
      layers: made,
      duration: duration,
    );
    // Where the gate placed it ([newCutLanding]): only a gate that let a new
    // cut through gets here.
    final landing =
        arrival.newCutLanding ??
        (throw StateError('a new cut lands where its gate placed it'));
    _project.historyManager.execute(
      ImportMediaCommand(
        repository: _project.repository,
        editingSession: _timeline.editingSession,
        trackId: landing.trackId,
        newCuts: [cut.copyWith(leadingGapFrames: landing.leadingGapFrames)],
        newCutIndex: landing.index,
        assetAdditions: assets,
        description: description,
      ),
    );
    _laid(arrival.spot, duration);
    // A new cut is no cut's 겸용 yet.
    return (picturedPanels: const {});
  }

  /// A drop on a picture row's frame area: [planned]'s cels land on that
  /// row from the dropped cell on (유저 2026-09-11: 「그 칸부터 새 프레임,
  /// 항상 굽기」).
  ///
  /// ⛔NOT A SECOND RULE for what is in the way. The blocks there move
  /// exactly as they move for a block dragged in from another row, because
  /// this IS that plan, with [planned] as the row the frames came from —
  /// the user's words when it was drawn: 「새로 만든 규칙이 아니라 … 지금
  /// 쓰는 계산 그대로다」. The row's rewrite and the pool's registration
  /// are ONE undo step.
  bool _landIntoRow(
    Layer planned, {
    required RowFramesSpot spot,
    required ImportArrival arrival,
    required List<MediaAsset> assets,
  }) {
    // The gate already turned away a row that takes no frames.
    final row = _project.layerById(spot.layerId);
    final blocks = drawingBlocks(planned.timeline);
    if (row == null || blocks.isEmpty) {
      return false;
    }
    final cutFrameCount = _project.activeCutFrameCount;
    final landed = planDrawingRangeMove(
      source: planned,
      target: row,
      rangeStartIndex: blocks.first.startIndex,
      rangeEndIndexExclusive: blocks.last.endIndexExclusive,
      frameDelta: spot.frameIndex - blocks.first.startIndex,
      // The planned row is this import's own; no lane shows its cels yet.
      sourceBank: CelBankLanes.unshared,
      // A file put on a row is an insertion, not a move (F-384-Q1).
      landing: const LandingPushesThem(),
      cutFrameCount: cutFrameCount,
    )?.targetAfter;
    if (landed == null) {
      return false;
    }
    _project.historyManager.executeAsOneStep(arrival.undoDescription, [
      UpdateLayerTimelineCommand(
        repository: _project.repository,
        before: row,
        after: rederiveRunBehaviors(
          landed,
          drawnFrameCount: _project.activeCutDrawnFrameCount,
        ),
      ),
      if (assets.isNotEmpty)
        ImportMediaCommand(
          repository: _project.repository,
          editingSession: _timeline.editingSession,
          assetAdditions: assets,
          description: arrival.undoDescription,
        ),
    ]);
    _laid(spot, blocks.last.endIndexExclusive - blocks.first.startIndex);
    return true;
  }

  /// A SOUND onto the track's SE rows: from the active cut's first frame —
  /// its OWN, where its first column plays — the first row with room for it
  /// ([firstSeRowFreeFor]) or a new row after the last — or, let go on an SE
  /// row's empty cell ([SeCellSpot]), that row
  /// from that cell. Its block is tagged 「SE」 and carries the file's name
  /// as its dialogue (유저 2026-09-11: 「블록의 이름을 SE(SE 고정 …), 대사를
  /// 파일 이름(확장자포함)으로」).
  ///
  /// 🔁The dialogue's EXTENSION was reversed 2026-09-12 (「풀에서 이름이랑
  /// 확장자 나누고 … 해당 이름 대로 레이어 이름이나 이름/대사 만들어진다」):
  /// the dialogue is the pool entry's name, which carries no extension
  /// ([mediaAssetNameFor]). The 「SE」 tag stands.
  ///
  /// ⛔NOT A SECOND WAY TO PUT A SOUND ON A ROW. The block and its clip land
  /// the way a recorded take lands — [planSeTakePlacement], the one planner
  /// for that — and the row's change and the pool's registration are ONE
  /// undo step, as a take's are.
  bool landSound({
    required ImportArrival arrival,
    required int offsetFrames,
    required int lengthFrames,
    List<MediaAsset> assets = const [],
  }) {
    if (lengthFrames < 1) {
      return false;
    }
    final track = _selection.activeTrack;
    final Layer? free;
    final int start;
    var length = lengthFrames;
    if (arrival.spot case final SeCellSpot cell) {
      // The row and the cell it was let go on (「SE 행의 빈 칸 → 새
      // 블록」); the next block bounds its length, as it bounds any entry
      // written onto a row. The spot already names the TRACK frame, so a
      // cell between cuts lands with no cut in hand.
      start = cell.trackFrame;
      free = track.seLayers
          .where((layer) => layer.id == cell.layerId)
          .firstOrNull;
      final gaps = free == null
          ? const <({int startIndex, int length})>[]
          : emptyGapsBetween(free, start, start + lengthFrames);
      if (gaps.isEmpty || gaps.first.startIndex != start) {
        return false;
      }
      length = gaps.first.length;
    } else {
      final cut = arrival.targetCut;
      if (cut == null) {
        return false;
      }
      // A movie's sound starts where its picture starts (「같은 시작 · 같은
      // 구간」): the cell a picture row's frames were dropped on, the cut's
      // first frame wherever a new row came in — a frame of the cut's own,
      // through the session's one lens onto the track.
      final pictureStart = switch (arrival.spot) {
        RowFramesSpot(:final frameIndex) => frameIndex,
        _ => 0,
      };
      start = _project.activeCutMediaStartFrame + pictureStart;
      free = firstSeRowFreeFor(
        track.seLayers,
        startFrame: start,
        lengthFrames: lengthFrames,
      );
    }
    final row =
        free ??
        Layer(
          id: _layerIds.mint(),
          name: nextSeLayerName(track.seLayers),
          frames: const [],
          timeline: const {},
          kind: LayerKind.se,
        );
    // The file's preset names the block — a pooled file's; one the pool
    // has not seen yet starts as every placed sound does.
    final block = placedSoundBlockOf(
      _project.repository.requireProject().mediaAssetByPath(arrival.source),
      named: arrival.displayName,
    );
    final plan = planSeTakePlacement(
      layer: row,
      startFrame: start,
      lengthFrames: length,
      filePath: arrival.source,
      takeFrameId: _frameIds.mintFrameId(row.id),
      newFrameId: () => _frameIds.mintFrameId(row.id),
      name: block.words,
      seName: block.seName,
      offsetFrames: offsetFrames,
    );
    if (plan == null) {
      return false;
    }
    _project.historyManager.executeAsOneStep(arrival.undoDescription, [
      if (free == null)
        AddTrackSeLayerCommand(
          repository: _project.repository,
          trackId: track.id,
          layer: plan.layer,
        )
      else
        UpdateLayerTimelineCommand(
          repository: _project.repository,
          before: free,
          after: plan.layer,
        ),
      if (assets.isNotEmpty)
        ImportMediaCommand(
          repository: _project.repository,
          editingSession: _timeline.editingSession,
          assetAdditions: assets,
          description: arrival.undoDescription,
        ),
    ]);
    // ⛔Only a block let go on an SE cell: a movie's sound follows its
    // picture, whose own landing said where the next one goes.
    if (arrival.spot case final SeCellSpot cell) {
      _laid(cell, length);
    }
    return true;
  }
}
