import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:collection/collection.dart' show mergeSort;
import 'package:flutter/foundation.dart'
    show ValueListenable, VoidCallback, visibleForTesting;

import '../../models/attached_layer_resolve.dart' show attachedRowAsShown;
import '../../models/bitmap_surface.dart';
import '../../models/bitmap_tile.dart' show inkBoundsIn;
import '../../models/brush_blend_mode.dart';
import '../../models/brush_frame_key.dart';
import '../../models/brush_stamp_image.dart';
import '../../models/canvas_size.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/cut_piece.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer_folder.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/media_asset.dart' show MediaFitMode;
import '../../models/pixel_clipboard_verb.dart';
import '../../models/pixel_verb_settings.dart';
import '../../models/pixel_verb_subject.dart';
import '../../native/engine_stamp_pictures.dart' show EngineStampPictures;
import '../../models/timeline_row_address.dart' show CelNodeHeld;
import '../../native/os_clipboard.dart';
import '../../services/brush_frame_editing_coordinator.dart';
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection.dart' show SelectionMaskOptions;
import '../../services/canvas_selection_region.dart';
import '../../services/cel_layers_laid.dart' show celLayersShown;
import '../../services/canvas_selection_shape.dart';
import '../../services/cel_pixel_overwrite.dart';
import '../../services/cel_pixel_region.dart';
import '../../services/command.dart'
    show Command, PressedStep, WorkAhead, WorksAheadCommand, oneStepOf;
import '../../services/commands/cel_pixel_overwrite_command.dart';
import '../../services/cut_frame_composite_plan.dart' show layerPlacementAt;
import '../../services/cut_piece_lift.dart'
    show
        CutRead,
        buildCutPieceFromPicture,
        cutPixelsTaken,
        readCutPiece,
        readCutPieceAhead;
import '../../services/cut_piece_stamp.dart' show buildCutPasteDab;
import '../../services/layer_pose_matrix.dart' show LayerPlacement;
import '../../services/media/viewer_document.dart' show cropStraightRgba;
import '../../services/import/image_frames.dart' show decodeStillPicture;
import '../../services/import/raster_cel_import.dart' show fitPose;
import '../../services/piece_landing.dart';
import '../../services/project_lookup.dart' show cutHoldingTheWriteOf;
import '../../services/selection_nudge.dart';
import '../../services/selection_placement.dart' show stampInArtwork;
import '../brush/cut_into_the_hand.dart';
import '../text/app_strings.dart';
import '../widgets/cursor_notice.dart' show cursorNotices;
import 'active_cut_controllers.dart';
import 'pixel_board.dart';
import 'pixel_clip.dart';
import 'pixel_editing.dart';
import 'range_selections.dart' show BandRow;
import 'render_caches.dart';
import 'session_roles.dart';
import 'visibility_solo.dart';

/// The canvas-side facts a PIXEL VERB press needs, read together at the
/// moment of the press.
///
/// 🚨★★★**ONE MEMBER, NOT THREE.** They were three fields on
/// `SessionInternals`, published by one method and read by one collaborator
/// — and the comment over the publisher already called them 「the canvas-side
/// facts the PIXEL verbs need」, which is a name. Adding the mask as a fourth
/// field would have widened the seam that ratchet was closing; folding them
/// narrowed it by two. ↪ The member then moved into the one collaborator
/// that reads it — `CellVerbs`, whose pixel half is now
/// [PixelVerbs.pixelVerbCanvas].
///
/// ⚠️Read at the PRESS, all three at once: the marquee survives tool
/// switches, the colour changes under the pointer, and the tool settings
/// panel can move the mask while the popover is open, so a value captured
/// when the editor opened would be none of them.
typedef PixelVerbCanvas = ({
  CanvasSelectionRegion? region,
  int argb,
  SelectionMaskOptions mask,
});

/// A frame of the film a verb is pressed on, of a cut the session need not
/// stand on — a picture of the conte.
typedef FilmFrame = ({Cut cut, int frame});

/// What a cut of what is shown read ([PixelVerbs.cutShown]): the frame it
/// was pressed on — null, the one stood on —, the cels it
/// would clear, the area it cut — drawn on the canvas — and the piece, null
/// when the area held nothing.
typedef _ShownCut = ({
  FilmFrame? on,
  List<BrushFrameKey> shown,
  CanvasSelectionRegion region,
  CutPiece? piece,
});

/// A row a pixel verb may reach ([PixelVerbs._reachableRow]): its id, and
/// the row as its cut shows it — what its frames are found through.
typedef _ReachedRow = ({LayerId id, Layer shown});

/// A line picked: a row, or what is [held] of one of its cels — a line the
/// layer panel has under it.
typedef _PickedLine = ({Layer row, CelNodeHeld? held});

/// What a read off a cel reads ([PixelVerbs._cutAskedOf]): the cel, its
/// surface, and the region it reads through at its softness.
typedef _CutAsked = ({
  BrushFrameKey key,
  CanvasSelectionRegion region,
  BitmapSurface surface,
  SelectionMaskOptions options,
});

/// What was read off a cel.
typedef _CelCut = ({BrushFrameKey key, CutRead read});

/// The reads a press asks of cels, by the physical cel: each told ahead of
/// its step with no wait for the GPU here ([readCutPieceAhead]) — or, where
/// the step is taken before that is told, read where it stands, waited for
/// (`StepUnderWay`).
class _CutsAsked {
  _CutsAsked(this._asked);

  final Map<BrushFrameKey, _CutAsked> _asked;

  final _told = <BrushFrameKey, CutRead?>{};

  Future<void> ahead(void Function(double done) report) async {
    for (final MapEntry(key: cel, value: asked) in _asked.entries) {
      _told[cel] = await readCutPieceAhead(
        region: asked.region,
        surface: asked.surface,
        options: asked.options,
      );
      report(_told.length / _asked.length);
    }
  }

  /// What was read, in the order it was asked — none of a cel whose region
  /// held nothing.
  Map<BrushFrameKey, _CelCut> taken() => {
    for (final MapEntry(key: cel, value: asked) in _asked.entries)
      if (_told.putIfAbsent(
            cel,
            () => readCutPiece(
              region: asked.region,
              surface: asked.surface,
              options: asked.options,
            ),
          )
          case final read?)
        cel: (key: asked.key, read: read),
  };
}

/// How many times a row was asked whether a pixel verb reaches it — a
/// test's count of what a range walk asks ONCE a row.
@visibleForTesting
int debugRowsReached = 0;

/// How many cels were asked whether they hold a drawing
/// ([PixelVerbs._holdsADrawing]) — a test's count of what a transform asks
/// of the cels the canvas shows alone.
@visibleForTesting
int debugDrawingsAsked = 0;

/// The PIXEL VERBS — what the 색 편집 list does to the pixels of the cels
/// (색 변환, 픽셀 비우기, 픽셀 잘라내기 · 복사, 위 · 아래 붙여넣기) and 전체
/// 잘라내기 — with the cels they act on, as their own object.
///
/// 🚨Carved out of `CellVerbs` (2026-10-01) when I-55 doubled the family
/// and pushed that class past the long-class line. The cell verbs delete
/// and unlink cels and never read a pixel; these never delete a cel — and
/// the two halves shared no member, so the cut moved no rule.
class PixelVerbs {
  PixelVerbs({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ActiveCutControllers controllers,
    required PixelEditing pixelEditing,
    required RenderCaches renderCaches,
    required PixelBoard pixelBoard,
    required VisibilitySolo solo,
    required ValueListenable<bool> brushInputActive,
    required List<BandRow> Function() bandRows,
    required List<LayerId> Function() pickedRows,
    required List<CelNodeHeld> Function() pickedCelNodes,
    required List<LayerId> Function() rowsDrawn,
    required bool Function(CutId cut, LayerId row, FrameId cel)
    liveStrokeDraws,
  }) : _project = project,
       _selection = selection,
       _controllers = controllers,
       _pixelEditing = pixelEditing,
       _renderCaches = renderCaches,
       _pixelBoard = pixelBoard,
       _solo = solo,
       _brushInputActive = brushInputActive,
       _bandRows = bandRows,
       _pickedRows = pickedRows,
       _pickedCelNodes = pickedCelNodes,
       _rowsDrawn = rowsDrawn,
       _liveStrokeDraws = liveStrokeDraws;

  /// Whether a stroke is live — the list's rows wait for it to land
  /// ([canRunPixelVerb]).
  final ValueListenable<bool> _brushInputActive;

  /// The live cell band's rows ([RangeSelections.cellBandRows]) — what a
  /// band names for the ladder ([_cellsTheLadderNames]).
  final List<BandRow> Function() _bandRows;

  /// The picked LAYER rows, as the layers a verb acts on
  /// ([RowSelection.selectedLayerIds]).
  final List<LayerId> Function() _pickedRows;

  /// The lines of the layer panel picked besides them: cels, and layers and
  /// folders inside one ([RowSelection.selectedCelNodes]).
  final List<CelNodeHeld> Function() _pickedCelNodes;

  /// The rows that hold cels as the panel worked in draws them, top to
  /// bottom ([FrameClipboard.celRowsDrawn]) — what a clip's rows are laid
  /// down and picked rows are read in the order of.
  final List<LayerId> Function() _rowsDrawn;

  /// Whether a live stroke draws a cel — which its block counts as drawn
  /// from pen-down, and so does the list's head ([canOpenColourEdit]).
  final bool Function(CutId cut, LayerId row, FrameId cel) _liveStrokeDraws;

  /// The eyes an edit asks — the user's and the screen's, not the solo's
  /// alone ([_celOf]).
  final VisibilitySolo _solo;

  /// 픽셀 복사's board — the app clipboard's, one for every open project.
  final PixelBoard _pixelBoard;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ActiveCutControllers _controllers;
  final PixelEditing _pixelEditing;
  final RenderCaches _renderCaches;

  /// The canvas-side facts a pixel-verb press needs, published by whoever
  /// owns them — see [PixelVerbCanvas].
  ///
  /// ⛔A getter, not a copy. The marquee is a document-level fact that
  /// survives tool switches (`CanvasSelectionCommands.region`), the colour
  /// changes under the pointer, and the mask moves with the tool settings
  /// panel — so a snapshot taken when the toolbar was built would act on a
  /// selection the user has since redrawn, in a colour they have left.
  ///
  /// 🚨The colour's ALPHA is ignored downstream — RGB only (유저 확정).
  PixelVerbCanvas Function()? pixelVerbCanvas;

  /// The colour a press would work with now ([_commandFor]) — what 대상 색
  /// 변환's colour window copies in by 「현재 색 반영」, so a colour the
  /// eyedropper took off the canvas becomes the target.
  int get currentArgb => pixelVerbCanvas?.call().argb ?? 0xFF000000;

  /// WHICH cels the PIXEL verbs would act on — see [PixelVerbSubject].
  PixelVerbSubject get pixelVerbSubject => _subjectOn(_holdsADrawing);

  /// [pixelVerbSubject], with each cel the ladder names asked [drawn].
  PixelVerbSubject _subjectOn(bool Function(BrushFrameKey key) drawn) {
    if (!_cellsTheLadderNames().any(drawn)) {
      return PixelVerbSubject.nothing;
    }
    return _bandRows().isNotEmpty
        ? PixelVerbSubject.range
        : _pickedLines().isNotEmpty
        ? PixelVerbSubject.rows
        : PixelVerbSubject.standing;
  }

  /// The cels a pixel verb would touch: a live frame range's whole block,
  /// the picked rows' at the playhead and what the picked lines of the layer
  /// panel hold, or the one cel you are standing on — each with a drawing in
  /// it.
  List<BrushFrameKey> pixelVerbCellKeys() => [
    for (final key in _cellsTheLadderNames())
      if (_holdsADrawing(key)) key,
  ];

  /// The cels a TRANSFORM's confirm lands on: [pixelVerbCellKeys]'s, with a
  /// FOLDER row standing for every drawing row inside it.
  ///
  /// 🗣️유저 2026-10-02 (I-37): 「폴더 전체를 하나로 들도록」 · I-37-Q1
  /// (10-09): 「변형만」 — the transform reaches into a folder; every other
  /// pixel verb still refuses one.
  List<BrushFrameKey> transformCellKeys() => _transformCels();

  /// [transformCellKeys] — of [among]'s alone where it is given: a cel
  /// [among] leaves out is never asked whether it holds a drawing.
  ///
  /// 🗣️관제 2026-11-20 (card opening-a-transform-box-holds-the-ui-over-
  /// half-a-second, ⓐ): ↩️what a transform lifts where you stand asked
  /// every cel a range names — 2,232 over 62 rows × 36 frames — and kept
  /// the 62 the canvas shows: 10 of Ctrl+T's 75 ms on the UI thread (공통
  /// 2026-11-20, 메인 PC 테스트 VM, S5_BA cut 352).
  List<BrushFrameKey> _transformCels({Set<BrushFrameKey>? among}) => [
    for (final key in _cellsTheLadderNames(intoFolders: true))
      if ((among?.contains(key) ?? true) && _holdsADrawing(key)) key,
  ];

  /// What a transform lifts where you stand: of the cels its confirm lands
  /// on ([transformCellKeys]), every one the canvas shows at the playhead,
  /// and the cel you stand on — each marked `live` when it is that one,
  /// which the canvas draws itself. Null when that cel is all there is.
  ///
  /// So stood on a FOLDER it is the cel of each drawing row inside it, none
  /// live (I-37: 「폴더 전체를 하나로 들도록」), and with a frame RANGE across
  /// rows it is each row's cel at the playhead (F-329).
  ///
  /// 🗣️F-329 (유저 2026-10-10): 「세로로 선택범위 작동해서 여러 행의 프레임
  /// 변형도구 사용시, 확정하면 같이 적용되는거 잘 되있는데, 다른 레이어는
  /// 확정해야 바껴서, 변형중에도 라이브로 선택된 다른행의 프레임도
  /// 변형중인거 보이도록」. ↩️Only a folder's rows were lifted
  /// (`folderCelsUnderfoot`); a range's other rows changed at the confirm
  /// alone, though it lands on them by the same move.
  List<({BrushFrameKey key, bool live})>? transformCelsUnderfoot() {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return null;
    }
    // A cel the ladder names that is not shown lands at the confirm.
    final shown = _celsTheCanvasShows(cut);
    final standing = _standingCel(cut);
    final lifted = {
      ?standing,
      ..._transformCels(among: shown),
    };
    if (lifted.isEmpty || (lifted.length == 1 && lifted.single == standing)) {
      return null;
    }
    return [for (final key in lifted) (key: key, live: key == standing)];
  }

  /// The cels the canvas shows at the playhead that a pixel verb may reach —
  /// the solo's eyes, since the solo is what is on screen.
  ///
  /// ★ONE WALK, THREE ASKERS (2026-11-05): what a transform lifts beside
  /// the row it stands on, what the colour edit list previews (I-164) and
  /// what 「표시」's 원본 삭제 clears (I-163) each walked the rows for it.
  ///
  /// [frameIndex] is another frame than the playhead's, of a cut the session
  /// need not stand on ([cutShown]).
  Set<BrushFrameKey> _celsTheCanvasShows(Cut cut, [int? frameIndex]) => {
    for (final layer in cut.layers)
      if (_reachableRow(cut, layer) case final row?)
        ..._picturesAt(cut, row, frameIndex),
  };

  /// 🚨A PIXEL VERB NEEDS A DRAWING TO ACT ON. 유저 2026-08-27: 「색변환은
  /// 레이어에 그림이 존재 해야 활성화시키는게 맞고. 픽셀삭제는 그림이
  /// 있어야 활성화시키는게 맞고」.
  ///
  /// ⛔A frame EXISTING is not a drawing existing, and that gap is the
  /// whole bug: 픽셀 비우기 leaves the frame and its tiles in place with
  /// every alpha at zero, so the walk kept naming a cel with nothing in
  /// it and the buttons stayed lit over an empty block. This is the same
  /// question the block's tint asks of the store, which is why it is that
  /// call and not a second rule of its own — the tint's other half, the live
  /// stroke, is [_showsADrawing]'s.
  ///
  /// ⛔A PASTE does not ask it (I-55): a blank cel is exactly where a paste
  /// goes — which is why this is the verb's filter over the ladder and not
  /// a rung of the ladder itself.
  bool _holdsADrawing(BrushFrameKey key) {
    debugDrawingsAsked += 1;
    return _renderCaches.brushFrameStore.celHasRenderableContent(key);
  }

  /// Whether [key] shows a drawing as its block does: the store's, or a live
  /// stroke's from pen-down ([_liveStrokeDraws]) — what the list's head asks
  /// ([canOpenColourEdit]).
  bool _showsADrawing(BrushFrameKey key) =>
      _liveStrokeDraws(key.cutId, key.layerId, key.pictureId.cel) ||
      _holdsADrawing(key);

  /// The cels the ladder names, before a verb asks what is in them.
  ///
  /// 🗣️A range's, else the picked rows' at the playhead, else the one stood
  /// on — 유저 2027-01-01 (places-that-act-on-one-of-several-picked-Q1):
  /// 「서있거나 선택한 대상에 라고 확장하면될듯. 모두적용」. ↩️Picked rows were
  /// no rung (유저 2026-08-26: 「조작은 무조건 서있는 레이어에」). A line of
  /// the layer panel picked is picked as a row is ([_pickedLines]).
  ///
  /// ⛔NO DEDUPE HERE. Whatever lands on the cels skips one it has done,
  /// keyed by `frameStore.canonicalKeyOf` — `CelPixelOverwriteCommand`, a
  /// transform's landings, the paste — which is the RIGHT key, because it
  /// resolves links, and mine could only compare (layer, frame) ids. Two
  /// mechanisms for one invariant is the shape the F-20 bug came in; the one
  /// that owns the surfaces owns this.
  ///
  /// [intoFolders] lets a folder row name the cels of the drawing rows
  /// inside it — the transform's ladder ([transformCellKeys]).
  ///
  /// 🗣️conte-band-pixel-verbs-and-attach-snap (유저 2026-12-04: 「콘티패널
  /// 콘티레이어, 여러행+블록 선택하고 변형도구로 일괄변형 안되는거같은데 …
  /// 픽셀지우기같은게 첫프레임만 작동함」): a band names the cels of the live
  /// CELL band's rows ([_bandRows]) — the cut's band, or the track's over a
  /// conte row, in each cut it reaches. ↩️The cut's band alone was read,
  /// and the conte panel's band is the track's (I-73-cross-cut-sweep): over
  /// it a verb found no band and took the cel stood on.
  List<BrushFrameKey> _cellsTheLadderNames({bool intoFolders = false}) {
    final standing = _project.activeCutOrNull;
    if (standing == null) {
      return const [];
    }
    final band = _bandRows();
    if (band.isEmpty) {
      final cut = _asAnEditSees(standing);
      final picked = _pickedLines();
      return [
        for (final (:row, :held) in picked.isEmpty ? _lineStoodOn() : picked)
          ...switch (held) {
            null => _rowCels(cut, row, intoFolders: intoFolders),
            final held => _picturesIn(cut, row, held),
          },
      ];
    }
    return [
      for (final (:cut, :row) in _inItsCuts(band, standing))
        ..._bandRowCels(cut, row, intoFolders: intoFolders),
    ];
  }

  /// The rows of [band], each with the cut that holds it, as an edit sees
  /// it.
  List<({Cut cut, BandRow row})> _inItsCuts(List<BandRow> band, Cut standing) {
    final project = _project.repository.requireProject();
    final seen = <CutId, Cut>{};
    return [
      for (final row in band)
        if (cutHoldingTheWriteOf(
              project,
              row.layer.id,
              standing: standing.id,
            )
            case final cut?)
          (cut: seen[cut.id] ??= _asAnEditSees(cut), row: row),
    ];
  }

  /// The ladder's cels where they stand — by the row, by the cel along it —,
  /// for what holds or lays several in their order ([PixelClip]): a band's
  /// rows, each its cels in the band; else the picked rows, or the one stood
  /// on and, for a clip [rows] deep, the rows drawn below it, each its cels
  /// from the playhead on. What is picked under a row in the layer panel is
  /// that row's: its cels along it, their pictures in them.
  ///
  /// ↩️Each line picked there was a row of its own, and the layers of one cel
  /// copied, pasted with none picked — a hand gone to another frame holds
  /// none (`RowSelection.letGoOfCelNodesBut`) —, went down into the cels of
  /// the ROWS below the one stood on (read, 2027-01-01).
  ///
  /// A row no verb may reach keeps its seat and has no cels, as in the frame
  /// clipboard (`FrameClipboard._seatsOf`).
  List<PixelRowSeats> _seats({int rows = 1}) {
    final standing = _project.activeCutOrNull;
    if (standing == null) {
      return const [];
    }
    final band = _bandRows();
    if (band.isNotEmpty) {
      return [
        for (final line in _linesOf(_inItsCuts(band, standing)))
          (_) => [for (final (:cut, :row) in line) ..._celsAcross(cut, row)],
      ];
    }
    final cut = _asAnEditSees(standing);
    final lines = <LayerId, List<_PickedLine>>{};
    for (final line in _linesPressed(rows)) {
      (lines[line.row.id] ??= []).add(line);
    }
    return [
      for (final its in lines.values)
        if (its.every((line) => line.held == null))
          (cels) => _celsFromThePlayhead(cut, its.first.row, cels)
        else
          (_) => _celsPicked(cut, its),
    ];
  }

  /// The cels [lines] of one row are picked of, as the layer panel lists
  /// them, each by those of its pictures that are.
  List<List<BrushFrameKey>> _celsPicked(Cut cut, List<_PickedLine> lines) {
    final layer = lines.first.row;
    final row = _reachableRow(cut, layer);
    if (row == null) {
      return const [];
    }
    final picked = {
      for (final (row: _, :held) in lines)
        ...switch (held) {
          null => [?_pictureStoodOnIn(cut, layer)],
          final held => _picturesIn(cut, layer, held),
        },
    };
    final cels = {
      for (final key in picked) key.pictureId.cel,
      for (final line in lines) ?line.held?.cel,
    };
    return [
      for (final (:cel, at: _) in celsFirstShownIn(row.shown))
        if (cels.contains(cel))
          [
            for (final key in _topDown(
              _shownIn(cut, row, row.shown.frameById(cel)!),
            ))
              if (picked.contains(key)) key,
          ],
    ];
  }

  /// [pictures] of a cel in the order a clip holds them: as the layer panel
  /// lists them, from the top — as rows go down the timeline.
  static List<BrushFrameKey> _topDown(List<BrushFrameKey> pictures) =>
      pictures.reversed.toList();

  /// [pieces] of a band joined into the rows they are of: a conte row's in
  /// each cut are one line (I-73-cross-cut-sweep), and a line holds a cut
  /// once.
  static List<List<({Cut cut, BandRow row})>> _linesOf(
    List<({Cut cut, BandRow row})> pieces,
  ) {
    final lines = <List<({Cut cut, BandRow row})>>[];
    for (final piece in pieces) {
      if (lines.isEmpty ||
          lines.last.any((before) => before.cut.id == piece.cut.id)) {
        lines.add([]);
      }
      lines.last.add(piece);
    }
    return lines;
  }

  /// The lines a press with no band over it names: the picked ones as they
  /// are drawn, or [count] rows from the one stood on down.
  List<_PickedLine> _linesPressed(int count) {
    final drawn = _rowsDrawn();
    final picked = _pickedLines();
    if (picked.isNotEmpty) {
      int seat(_PickedLine line) => switch (drawn.indexOf(line.row.id)) {
        -1 => drawn.length,
        final at => at,
      };
      mergeSort(picked, compare: (a, b) => seat(a).compareTo(seat(b)));
      return picked;
    }
    final stood = _standingLayer();
    final at = stood == null ? -1 : drawn.indexOf(stood.id);
    return [
      ..._lineStoodOn(),
      if (at != -1)
        for (final id in drawn.skip(at + 1).take(count - 1))
          if (_project.layers.byId(id) case final row?) (row: row, held: null),
    ];
  }

  /// The cels [band]'s row shows in [cut] over its frames, one a block, each
  /// whole ([_picturesAt]).
  List<List<BrushFrameKey>> _celsAcross(Cut cut, BandRow band) {
    final row = _reachableRow(cut, band.layer);
    return [
      if (row != null)
        for (final i in _framesABlockIsMetAt(row, band.start, band.endExclusive))
          _topDown(_picturesAt(cut, row, i)),
    ];
  }

  /// [layer]'s cel at the playhead and those after it, one for each of
  /// [cels], each by as many pictures as that says: the one a hand stands on
  /// in it ([_pictureStoodOnIn]) and those under it. The first seat is the
  /// playhead's, cel or none — and none at all for a clip's row that holds no
  /// cel, which keeps its seat among the rows alone.
  List<List<BrushFrameKey>> _celsFromThePlayhead(
    Cut cut,
    Layer layer,
    List<int> cels,
  ) {
    final row = _reachableRow(cut, layer);
    final from = _selection.currentFrameIndex;
    final frames = [
      if (cels.isNotEmpty) from,
      if (row != null && cels.length > 1)
        ..._framesABlockIsMetAt(
          row,
          from,
          cut.duration,
        ).where((i) => i > from).take(cels.length - 1),
    ];
    return [
      for (final (index, i) in frames.indexed)
        _picturesFromTheOneStoodOn(cut, layer, i, cels[index]),
    ];
  }

  /// The picture a hand stands on in [layer]'s cel at [frameIndex] and those
  /// that show under it, [count] in all — none where that one does not show.
  List<BrushFrameKey> _picturesFromTheOneStoodOn(
    Cut cut,
    Layer layer,
    int frameIndex,
    int count,
  ) {
    final row = _reachableRow(cut, layer);
    final stood = _pictureStoodOnIn(cut, layer, frameIndex);
    return row == null || stood == null
        ? const []
        : _topDown(
            _picturesAt(cut, row, frameIndex),
          ).skipWhile((key) => key != stood).take(count).toList();
  }

  /// The first frame of each block [row] shows from [start] to [end] — two
  /// blocks of one cel are two, as a timeline's clip holds them. What a hold
  /// or a repeat shows of a cel already met is no block of its own.
  Iterable<int> _framesABlockIsMetAt(
    _ReachedRow row,
    int start,
    int end,
  ) sync* {
    final met = <FrameId>{};
    for (var i = start; i < end;) {
      final block = _controllers.timelineController.blockForLayerAt(
        layer: row.shown,
        frameIndex: i,
      );
      if (block == null) {
        i += 1;
        continue;
      }
      if (met.add(block.frameId) || !block.entry.ghost) {
        yield i;
      }
      i = block.endIndexExclusive;
    }
  }

  /// The cels [row] of a band holds in [cut], as an edit sees it.
  List<BrushFrameKey> _bandRowCels(
    Cut cut,
    BandRow row, {
    required bool intoFolders,
  }) => _rowCelsAcross(
    cut,
    _rowsReached(cut, row.layer, intoFolders: intoFolders),
    row.start,
    row.endExclusive,
  );

  /// The cels of the rows [reached] at every frame from [start] to [end],
  /// frame by frame, each whole ([_picturesAt]) — the rows asked ONCE, not
  /// once a frame.
  ///
  /// 🔬2026-11-20 (opening-a-transform-box…): a range of 62 rows × 36
  /// frames asked each row whether it is reached 2,232 times — a search
  /// of the stack, its folders' eyes and a synced row's display copy at
  /// every frame — and a box at rest asks for its cels several times a
  /// build.
  List<BrushFrameKey> _rowCelsAcross(
    Cut cut,
    List<_ReachedRow> reached,
    int start,
    int end,
  ) => [
    for (var i = start; i < end; i++)
      for (final row in reached) ..._picturesAt(cut, row, i),
  ];

  /// The picked lines of the open cut: the rows in the order they were
  /// picked, and the layer panel's under each of theirs from the top — none
  /// that goes along with another picked, as a layer does with its folder, a
  /// folder with its cel, and the picture a row is stood on with its cel.
  List<_PickedLine> _pickedLines() {
    final held = <({LayerId row, FrameId cel}), List<CelNodePlace>>{};
    for (final (:row, :cel, :at) in _pickedCelNodes()) {
      (held[(row: row, cel: cel)] ??= []).add(at);
    }
    final whole = {
      for (final MapEntry(:key, :value) in held.entries)
        if (value.any((at) => at.isEmpty)) key.row,
    };
    return [
      for (final id in _pickedRows())
        if (!whole.contains(id))
          if (_project.layers.byId(id) case final row?) (row: row, held: null),
      for (final MapEntry(key: (:row, :cel), value: places) in held.entries)
        if (_project.layers.byId(row) case final layer?)
          for (final at in celPlacesTaken(places).reversed)
            (row: layer, held: (row: row, cel: cel, at: at)),
    ];
  }

  /// The row stood on, as the one line a press names where none is picked.
  List<_PickedLine> _lineStoodOn() => [
    if (_standingLayer() case final row?) (row: row, held: null),
  ];

  /// The pictures of what is [held] of a cel of [layer], of those that show:
  /// a cel's all, a folder's in it, a layer's own.
  List<BrushFrameKey> _picturesIn(Cut cut, Layer layer, CelNodeHeld held) {
    final row = _reachableRow(cut, layer);
    final cel = row?.shown.frameById(held.cel);
    return row == null || cel == null
        ? const []
        : _shownIn(cut, row, cel, at: held.at);
  }

  /// The row you are standing on: the ACTIVE layer.
  ///
  /// The playhead rung reads the ACTIVE layer, which F-20 (#1216) made the
  /// one answer — a stored verb row naming a different layer is stale.
  Layer? _standingLayer() {
    final activeId = _selection.activeLayerId;
    return activeId == null ? null : _project.layers.byId(activeId);
  }

  /// The cel you are standing on: the ACTIVE layer's, at the playhead.
  BrushFrameKey? _standingCel(Cut cut) => switch (_standingLayer()) {
    null => null,
    final layer => _pictureStoodOnIn(_asAnEditSees(cut), layer),
  };

  /// [cut] with each eye as an edit sees it — on where the user set it on
  /// or the screen shows it ([VisibilitySolo.layersAsAnEditSees]: the solo
  /// is display, F-399, and what it shows is on screen, F-458).
  Cut _asAnEditSees(Cut cut) {
    final layers = _solo.layersAsAnEditSees(cut.layers);
    return identical(layers, cut.layers) ? cut : cut.copyWith(layers: layers);
  }

  /// The picture stood on of [layer]'s cel at the playhead — or, a FOLDER
  /// reached [intoFolders], the cel of each row inside it there, whole: a
  /// hand stands on none of them.
  List<BrushFrameKey> _rowCels(
    Cut cut,
    Layer layer, {
    required bool intoFolders,
  }) => intoFolders && layer.kind.groupsLayers
      ? [
          for (final row in _rowsReached(cut, layer, intoFolders: true))
            ..._picturesAt(cut, row, null),
        ]
      : [?_pictureStoodOnIn(cut, layer)];

  /// The rows [layer] reaches in [cut] — itself, or a FOLDER reached
  /// [intoFolders], each row inside it — that a pixel verb may reach.
  List<_ReachedRow> _rowsReached(
    Cut cut,
    Layer layer, {
    required bool intoFolders,
  }) => [
    for (final member
        in intoFolders && layer.kind.groupsLayers
            ? cut.layers.subtreeMembersOf(layer.id)
            : [layer])
      ?_reachableRow(cut, member),
  ];

  /// The picture a hand stands on of [layer]'s cel at [frameIndex] (the
  /// playhead when null), if a pixel verb may reach it: with no range — of a
  /// picked row, or the one stood on — a verb is that picture's, and with one
  /// the cel's whole ([_picturesAt]) — 유저 2026-12-29, card
  /// a-cel-holds-layers-of-its-own.
  ///
  /// ⛔None where that layer's eye is shut, for [_reachableRow]'s reason: a
  /// pixel verb acts on what you can see. ↩️The row's eyes alone were asked,
  /// and the selection's pill cut a layer that did not show (검증/서피스
  /// 2026-12-31).
  BrushFrameKey? _pictureStoodOnIn(Cut cut, Layer layer, [int? frameIndex]) {
    final row = _reachableRow(cut, layer);
    final cel = row == null ? null : _celAt(row, frameIndex);
    return cel == null || !_project.standingCelLayers.showsIn(row!.id, cel)
        ? null
        : _project.brushFrameKeyForCut(
            cut,
            row.id,
            _project.standingCelLayers.pictureIn(row.id, cel),
          );
  }

  /// Every picture [row]'s cel shows at [frameIndex] (the playhead when
  /// null) — none of a layer whose eye is shut ([_pictureStoodOnIn]).
  List<BrushFrameKey> _picturesAt(
    Cut cut,
    _ReachedRow row,
    int? frameIndex,
  ) => switch (_celAt(row, frameIndex)) {
    null => const [],
    final cel => _shownIn(cut, row, cel),
  };

  /// The pictures of [row]'s [cel] that show, of what stands at [at] in it —
  /// the whole cel, at no place.
  List<BrushFrameKey> _shownIn(
    Cut cut,
    _ReachedRow row,
    Frame cel, {
    CelNodePlace at = const [],
  }) => [
    for (final number in celLayersShown(cel.layers))
      if (at.isEmpty || celPlaceIsIn(cel.layers.placeOf(number)!, at))
        _project.brushFrameKeyForCut(
          cut,
          row.id,
          PictureId.at(cel.id, number),
        ),
  ];

  /// [row]'s cel at [frameIndex] (the playhead when null).
  Frame? _celAt(_ReachedRow row, int? frameIndex) =>
      _controllers.timelineController.resolveFrameForLayer(
        layer: row.shown,
        frameIndex: frameIndex,
      );

  /// [layer], if a pixel verb may reach it in [cut], as [cut] shows it —
  /// the half of [_pictureStoodOnIn] that is the row's, whatever the frame.
  ///
  /// [cut]'s eyes say what is switched on: an edit's ([_asAnEditSees]),
  /// or the solo's for what the canvas shows. [layer] is asked by its id
  /// there — a row handed in from the session wears the solo's.
  _ReachedRow? _reachableRow(Cut cut, Layer layer) {
    debugRowsReached += 1;
    // 🚨HIDDEN ROWS ARE NOT TOUCHED. 유저 2026-08-27: 「해당 두 버튼은
    // 비지블이 on인 레이어만 활성화되야함. **기본적으로 그림 조작하는건
    // 그런느낌인거지**」 — the reason is general, so it is stated as the
    // general thing: a pixel verb acts on what you can see.
    //
    // ⛔The row's own eye flag is NOT that question. It is half of it; the
    // other half is whether a folder above the row is switched off, and
    // `rowVisible` is the one door that folds both. Ratcheted by
    // `hidden_folder_is_hidden_test`, which caught this line reading the
    // raw flag — ⚠️and counts it in COMMENTS too, so the flag's name
    // cannot be written here even to say not to use it.
    if (!layerAcceptsBrushInput(layer) ||
        !cut.layers.rowVisible(cut.layers.byId(layer.id) ?? layer)) {
      return null;
    }
    // 🗣️F-564 (유저 2026-11-04): 「일반행끼리는 라이브로도 상자가 두 그림
    // 선택되서 되는데, 어태치 싱크행끼리라던가는 … 라이브로 안보임. 확정해야
    // 다른 행도 바뀜」. A synced row's cels are found through the row as a cut
    // SHOWS it ([attachedRowAsShown], the door F-183 put the onion skin
    // through) — its stored timeline is empty by design. ↩️The rows handed in
    // as stored — the canvas's own, to say what it shows, and a folder's
    // members — named no cel of a synced row: the box lifted none while it
    // was open, and a folder's left out at the confirm too.
    return (id: layer.id, shown: attachedRowAsShown(layer, cut.layers));
  }

  /// Whether a pixel verb has anything to do — the buttons' gate, and the
  /// same question the press runs (T25: one answer behind both).
  ///
  /// 🗣️pen-up-dock-tail-Q2 (유저 2026-10-24): 「획 도중에는 메뉴 줄을
  /// 막는다」 — every row of the list waits while a stroke is live. A verb
  /// works on the store's pixels, and the store takes the stroke when the
  /// pen lifts: pressed under the pen, it would work on the cel as it was
  /// before the line began.
  bool get canRunPixelVerb =>
      !_brushInputActive.value && _anOverwriteCould(pixelVerbSubject);

  /// Whether the overwrite verbs have [subject] to work on.
  bool _anOverwriteCould(PixelVerbSubject subject) =>
      _pixelEditing.coordinator != null && subject != PixelVerbSubject.nothing;

  /// Whether the 색 편집 list has a row that can run — its head's gate.
  ///
  /// ⛔The head RUNS NOTHING (I-8-Q3/Q4), so it opens when any of its rows
  /// could. Since I-55 the list holds two kinds of verb, and a head that
  /// read the overwrite verbs alone would lock the clipboard rows out
  /// of a blank cel — which is exactly where a paste goes.
  ///
  /// 🗣️pen-up-dock-tail-Q2 (유저 2026-10-24): 「블록과 같이 펜을 댈 때
  /// 켜고」 — the rows are asked of a cel as its block shows it
  /// ([_showsADrawing]), and the stroke's wait is theirs alone. ↩️The head
  /// asked the rows' own gates, which learn of a first stroke at pen-up: the
  /// block went white at pen-down and the head lit a stroke later, so every
  /// first stroke on an empty cel built the bar again as the pen lifted, and
  /// the timeline dock drew whole for four more frames.
  bool get canOpenColourEdit => canNudge || _canPastePixels;

  /// Whether the shared pill's ▲▼◀▶ have a picture to slide ([nudgeStep]) —
  /// asked as the head beside them asks, of a cel as its block shows it.
  bool get canNudge => _anOverwriteCould(_subjectOn(_showsADrawing));

  /// A pixel verb of the colour edit list ([CelPixelVerb]) — one operation
  /// with the channel, the value and the pixels swapped, so one method.
  ///
  /// 🚨The colour's ALPHA is ignored, RGB only (유저 확정): 「알파만 남기고
  /// 색을 그대로 바꿔버리는거야. 그냥 진짜 색을 변환. 해당색으로. **문답무용**」.
  /// ⛔Do not ask whether turning a painted cel into a silhouette is alright —
  /// that IS the wanted behaviour, and the user said so having used it in
  /// TVPaint for years.
  ///
  /// One undo step across every cel, however many the ladder named.
  ///
  /// The press: its command built once, as it is pressed, the [step] that
  /// takes it and the work it has [ahead] of it — each cel's pass, for the
  /// door that stands it behind the app's wait window
  /// ([CelPixelOverwriteCommand.workAhead], 🗣️F-615). A press the row
  /// could not run is a step that does nothing.
  PressedStep pixelVerbStep(CelPixelVerb verb) {
    final keys = canRunPixelVerb ? pixelVerbCellKeys() : const <Never>[];
    // Every cel it writes is asked first ([PixelEditing.mayEdit]).
    final command = keys.isEmpty || !_pixelEditing.mayEdit(keys)
        ? null
        : _commandFor(verb, keys);
    if (command == null) {
      return (ahead: null, step: () {});
    }
    return (
      ahead: command.workAhead(undo: false),
      step: () => _project.historyManager.execute(command),
    );
  }

  /// What [verb]'s row would do to the cels of [pixelVerbCellKeys] the
  /// canvas shows, written nowhere — the colour edit list's preview
  /// (I-164), by its press's own command ([CelPixelOverwriteCommand.
  /// preview]). Empty where the row could not run.
  Map<BrushFrameKey, BitmapSurface> previewOf(CelPixelVerb verb) {
    final cut = _project.activeCutOrNull;
    if (cut == null || !canRunPixelVerb) {
      return const {};
    }
    final shown = _celsTheCanvasShows(cut);
    final coordinator = _pixelEditing.coordinator;
    final keys = [
      for (final key in pixelVerbCellKeys())
        // A cel whose picture would not read shows nothing to work it on.
        if (shown.contains(key) &&
            coordinator?.whyAnEditOfItIsRefused(key) == null)
          key,
    ];
    return keys.isEmpty
        ? const {}
        : _commandFor(verb, keys)?.preview() ?? const {};
  }

  /// [verb]'s command over [keys], as a press runs it — null with no
  /// coordinator.
  CelPixelOverwriteCommand? _commandFor(
    CelPixelVerb verb,
    List<BrushFrameKey> keys,
  ) {
    final coordinator = _pixelEditing.coordinator;
    if (coordinator == null) {
      return null;
    }
    // Read ONCE, at the moment of the press — see [PixelVerbCanvas].
    final canvas = pixelVerbCanvas?.call();
    return CelPixelOverwriteCommand.forVerb(
      coordinator: coordinator,
      targets: _targetsFor(keys, canvas?.region),
      verb: verb,
      // 🚨WITHOUT THIS THE CANVAS DOES NOT REDRAW. The sink is optional on
      // `restoreSurfaceSnapshot`, and omitting it silently falls to a
      // no-op — the pixels change, every cache keeps serving the old
      // composite, and the edit appears only after leaving the frame and
      // coming back. 유저 2026-08-27: 「버튼 누르면 작동은하는데 캔버스쪽에서
      // 라이브로 갱신안되서 다른 프레임 갔다가 와야 반영되있어. 이런 캔버스
      // 조작은 바로바로 반영되야지」.
      cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
      // Read at the MOMENT OF THE PRESS — the bar does not hold the brush
      // colour, it asks for it. ⛔The fallback is the brush's own default,
      // not white or transparent: a press with no publisher wired must
      // still do the thing the user asked for, in the colour they would
      // have got.
      argb: canvas?.argb ?? 0xFF000000,
      // 🚨THE SELECTION'S SOFTNESS TRAVELS WITH IT. A Ctrl+T lift on the
      // same marquee already honoured 확장·페더·AA and these verbs did
      // not, so one outline meant two things. Read at the press for
      // the same reason the colour is (the panel can change it while the
      // popover is open). ⛔The fallback is `none`, which is also every
      // option's own default — a host with nothing wired behaves exactly
      // as it did. 유저 확정 2026-09-09 (`pixel-verbs-mask-options` = 가).
      options: canvas?.mask ?? SelectionMaskOptions.none,
      // What the list's knobs hold (I-13) — read at the press too, since
      // a knob turns while the list is open.
      settings: PixelVerbSettings.settings.value,
    );
  }

  /// Where [key]'s row stands on the canvas at the frame you stand on — the
  /// placement the stack PAINTS it with ([layerPlacementAt]) — or null for
  /// an unplaced row, or a key on no row of the open cut.
  ///
  /// ⛔ONE ANSWER for every verb that restates a canvas outline on the cels a
  /// range names: the pixel verbs ([_targetsFor]) and the other cels a
  /// transform's confirm lands on (a-marquee-on-a-posed-row ④ — each cel
  /// crosses through its OWN row's placement, not the standing row's). The
  /// raw track value read before missed the anchor, the fx switch and every
  /// folder above the row.
  LayerPlacement? placementOf(BrushFrameKey key) => _placementOn(key, null);

  /// [placementOf] on the frame [on] — null, the one stood on.
  LayerPlacement? _placementOn(BrushFrameKey key, FilmFrame? on) {
    final cut = on?.cut ?? _project.activeCutOrNull;
    final layer = cut?.layers.byId(key.layerId);
    if (cut == null || layer == null) {
      return null;
    }
    return layerPlacementAt(
      cut: cut,
      layer: layer,
      frameIndex: on?.frame ?? _selection.currentFrameIndex,
    );
  }

  /// The cels a press names, each carrying the marquee restated in its own
  /// layer's artwork space.
  ///
  /// 🚨THE SPACE AXIS, and it is one law for every cel the ladder named:
  /// 「선택 있으면 그 영역, 없으면 전체(페이스트보드 포함)」 — said three
  /// times now across ③·⑤·색 변환, so it is a law and not a preference.
  List<CelPixelTarget> _targetsFor(
    List<BrushFrameKey> keys,
    CanvasSelectionRegion? region, {
    FilmFrame? on,
  }) => [
    for (final key in keys)
      CelPixelTarget(
        key: key,
        region: region == null ? null : _onTheRow(key, region, on: on),
      ),
  ];

  /// [region] — drawn on the canvas — restated in [key]'s row's artwork.
  ///
  /// ⚠️Mapped into each layer's OWN artwork space: a posed layer draws its
  /// pixels somewhere else than the marquee was drawn, and the region has
  /// to follow. An unposed layer — the overwhelming majority — gets it
  /// back unchanged. Null when the row's pose is singular.
  CanvasSelectionRegion? _onTheRow(
    BrushFrameKey key,
    CanvasSelectionRegion region, {
    FilmFrame? on,
  }) => regionInArtworkSpace(
    region: region,
    placement: _placementOn(key, on),
  );

  // --- 픽셀 잘라내기 (I-90) · 복사 · 붙여넣기 (I-55) · 전체 잘라내기 (I-28) ------

  /// The cel you stand on, with a drawing in it — what 전체 잘라내기 reads,
  /// and whose piece of a copy the other programs are given — or null.
  BrushFrameKey? _standingDrawing() {
    final cut = _project.activeCutOrNull;
    if (cut == null || _pixelEditing.coordinator == null) {
      return null;
    }
    final key = _standingCel(cut);
    return key != null && _holdsADrawing(key) ? key : null;
  }

  /// The cel 전체 잘라내기 reads, for the wait window's measure
  /// (`reachesManyBlocks`).
  Iterable<BrushFrameKey> cutWholeCels() => [?_standingDrawing()];

  /// What [key]'s pixels are read by as a piece — what 픽셀 복사 (I-55) puts
  /// on the pixel board, a piece of every cel picked, and 전체 잘라내기
  /// (I-28) puts in the cut tool's hand, of the one stood on. Read now: its
  /// surface, and the region it reads through at its softness — null where
  /// there is none.
  ///
  /// 🗣️유저 2026-10-01: 「픽셀복사는 화면 전체(현재 셀의 그림 존재하는것들.
  /// 잘라내기도구의 전체 잘라내기랑 정확히 동일 …), 다만 선택도구로 선택한게
  /// 있으면 선택된곳만 복사」 · 「로직적으론 비슷한거 사용할지라도 다른
  /// 버튼인건 인지」 — ONE read behind two buttons, which keep what it returns
  /// in two different holders.
  ///
  /// Through [selection] restated on the row, at the selection's [options];
  /// else the cel's WHOLE picture — the box the transform frames with
  /// nothing selected ([CanvasSelectionShape.wholePicture]). Raw cel
  /// pixels, no layer transform (유저 08-12 C1), in cel coordinates (C10).
  ///
  /// The cel and the selection are read at the press, and the piece ahead of
  /// the step ([_CutsAsked]).
  ///
  /// 🗣️card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ③
  /// (브러시/렌더링 2026-12-10): the press waited for the lift to say
  /// whether it took anything — 🔬24–43 ms of a copy on the desktop's VM.
  /// One block's step, as a confirm's (a-single-cel-confirm-still-waits-
  /// for-the-gpu-in-its-step-Q1 = a): what comes meanwhile takes it first.
  ///
  /// 🚨A cel whose picture would not read this moment is read of nothing:
  /// the press throws its `CelUnreadableNow` as it is made, holding
  /// nothing and taking nothing off the cel — made inside the door it is
  /// pressed through, which asks of it (`takePastAnUnreadPicture` — -Q3 a:
  /// 취소 · 다시 읽기, made anew once it reads). ↩️It was read as nothing
  /// to read (e97309d79, till that window was decided): a copy held
  /// nothing, the board kept the last piece, and 전체 잘라내기 said there
  /// was nothing to cut.
  _CutAsked? _cutAskedOf(
    BrushFrameKey key, {
    BitmapSurface? of,
    CanvasSelectionRegion? selection,
    SelectionMaskOptions options = SelectionMaskOptions.none,
  }) {
    final coordinator = _pixelEditing.coordinator;
    if (coordinator == null) {
      return null;
    }
    final surface = of ?? coordinator.currentSurfaceOf(key);
    final region = selection == null
        ? wholePictureOf(surface)
        : _onTheRow(key, selection);
    if (region == null) {
      return null;
    }
    return (
      key: key,
      region: region,
      surface: surface,
      // The softness is the SELECTION's: a whole picture has none.
      options: selection == null ? SelectionMaskOptions.none : options,
    );
  }

  /// What takes [cuts] off the cels they were read off, as one undo — the
  /// cut that takes what it cuts (I-90, [cutPixelsTaken]).
  Command? _takenOffTheCels(Iterable<_CelCut> cuts) =>
      switch (_pixelEditing.coordinator) {
        null => null,
        final coordinator => oneStepOf('Cut pixels', [
          for (final (:key, :read) in cuts)
            cutPixelsTaken(
              coordinator: coordinator,
              key: key,
              read: read,
              // Without the hub the canvas keeps the old composite until you
              // leave the frame (see [pixelVerbStep]).
              cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
            ),
        ]),
      };

  /// Where 전체 잘라내기 puts what it cuts: the cut tool's slot, published by
  /// the workspace that owns it — the session asks, the workspace holds.
  /// Null while no workspace is up, and the press then cuts nothing.
  void Function(CutPiece piece)? cutToolHand;

  /// 전체 잘라내기 (I-28): the standing cel's whole picture into the cut
  /// tool's hand — the read 픽셀 복사 makes, into the other holder.
  ///
  /// ⛔The marquee is not read. The cut tool cuts through its own outline,
  /// never the selection's, and 「전체」 is that outline opened to the whole
  /// picture (I-28-Q1 「지금 서 있는 셀의 그림 전체」).
  ///
  /// 🗣️유저 2026-10-01 (F-254): 「전체 잘라내기, 지금 작동안하는 그림없는
  /// 곳에선 아무메시지 안뜨는데 뜨도록. 내용은 잘라낼 대상이 존재하지
  /// 않습니다.」 — a press that found no picture says so where the user is
  /// looking, as every cut does ([cutIntoTheHand]).
  ///
  /// [takeWhatItCuts] is the cut tool's 「원본 삭제」 (I-90,
  /// `BrushToolState.cutDeletesSource`): the picture leaves the cel, as one
  /// undo, once it is in the hand.
  ///
  /// [source] is the cut tool's 대상 (I-163): under 「표시」 the whole is
  /// the whole of what the canvas SHOWS ([cutShown]), and the cut has its
  /// picture to work out [ahead] of the step that takes it; the cel's own
  /// pixels, the piece read off it ([_cutAskedOf]).
  PressedStep cutWhole({
    required CanvasReadSource source,
    required bool takeWhatItCuts,
  }) {
    if (source == CanvasReadSource.display) {
      return cutShown(null, takeWhatItCuts: takeWhatItCuts);
    }
    final standing = _standingDrawing();
    final asked = standing == null ? null : _cutAskedOf(standing);
    final cuts = _CutsAsked({?asked?.key: ?asked});
    return (
      ahead: asked == null ? null : cuts.ahead,
      step: () {
        final hand = cutToolHand;
        if (hand == null) {
          return;
        }
        final taken = cuts.taken().values;
        cutIntoTheHand(taken.firstOrNull?.read.piece, hand);
        if (takeWhatItCuts) {
          if (_takenOffTheCels(taken) case final take?) {
            _project.historyManager.execute(take);
          }
        }
      },
    );
  }

  /// What 「표시」 cuts out of (I-163): 「다른 이름으로 저장」's picture, held
  /// in memory instead of written — published by the workspace, which knows
  /// the guides' ink. Null while no workspace is up, and a 「표시」 cut then
  /// cuts nothing.
  Future<({int width, int height, Uint8List rgba})?> Function(FilmFrame? on)?
  shownPicture;

  /// The cut tool's 「표시」 (I-163): through [outline] — drawn on the
  /// canvas — or, with none, 전체 잘라내기's whole, out of what the canvas
  /// SHOWS, every row at once as 「다른 이름으로 저장」 draws it
  /// ([shownPicture]), into the cut tool's hand.
  ///
  /// 🗣️I-163 (유저 2026-11-05): 「표시」 is what is truly seen, the other
  /// layers with it · Q1 「다른 이름으로 저장 한 장으로 통일 (스포이드도)」 ·
  /// Q2 「보이는 레이어 전부의 그 영역」.
  ///
  /// ★The cut is the viewer's ([buildCutPieceFromPicture]) — a picture that
  /// is not a cel, cut at its own pixels. Those pixels are the canvas's, so
  /// the piece stands where it stood on the canvas, and the outline is cut
  /// to the canvas as the picture is (backlog-21: 「캔버스영역으로 클립하는건
  /// 당연」) — what is taken off is what was taken.
  ///
  /// [takeWhatItCuts] (「원본 삭제」) clears that area off every cel the
  /// canvas showed that a pixel verb may touch ([_celsShown]) — 픽셀
  /// 비우기, as one undo. 🗣️Q1's memo: 「잘라내기의 원본삭제는 fx같은
  /// 삭제불가능한건 삭제안한다거나 그런식」 — a row no verb touches keeps
  /// what it showed.
  ///
  /// The picture is rendered and cut [ahead], off the press, and the clear
  /// of each cel worked out after it ([CelPixelOverwriteCommand.workAhead],
  /// 🗣️F-615); the [step] puts the piece in the hand and takes it off the
  /// cels — the shape of every step with work ahead of it, for the door
  /// that stands them behind the app's wait window.
  ///
  /// [on] is the frame it is pressed on where that is not the one stood on —
  /// a picture of the conte's (🗣️유저 2026-12-30, sheets-ink-takes-the-canvas-
  /// tools-Q2: 「안에서 칠하는거면 표시나 레이어나 평소처럼 캔버스에서 하듯이」) —
  /// and [through] the editor its cels are cleared by: one of that frame's
  /// canvas size, to which cels of another are none of its own.
  ({WorkAhead ahead, VoidCallback step}) cutShown(
    CanvasSelectionRegion? outline, {
    required bool takeWhatItCuts,
    FilmFrame? on,
    BrushFrameEditingCoordinator? through,
  }) {
    _ShownCut? read;
    CelPixelOverwriteCommand? clear;
    return (
      ahead: (report) async {
        final shown = read = await _readShown(outline, on);
        clear = takeWhatItCuts
            ? _clearOf(shown, through ?? _pixelEditing.coordinator)
            : null;
        await clear?.workAhead(undo: false)?.call(report);
      },
      step: () => _takeShown(read, clear),
    );
  }

  /// 픽셀 비우기 of [read]'s area off the cels it named — null where it cut
  /// no piece, or with no [coordinator].
  CelPixelOverwriteCommand? _clearOf(
    _ShownCut? read,
    BrushFrameEditingCoordinator? coordinator,
  ) {
    if (read == null || read.piece == null || coordinator == null) {
      return null;
    }
    return CelPixelOverwriteCommand.clearPixels(
      coordinator: coordinator,
      targets: _targetsFor(read.shown, read.region, on: read.on),
      // Without the hub the canvas keeps the old composite until you
      // leave the frame (see [pixelVerbStep]).
      cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
    );
  }

  /// What [cutShown] works out ahead: the cels it would clear — named
  /// before the picture, which takes frames to come back — the outline cut
  /// to the picture, and the piece. Null when no picture came.
  Future<_ShownCut?> _readShown(
    CanvasSelectionRegion? outline,
    FilmFrame? on,
  ) async {
    final render = shownPicture;
    if (render == null) {
      return null;
    }
    final shown = _celsShown(on);
    final picture = await render(on);
    final region = picture == null
        ? null
        : (outline ?? _inkOf(picture))?.clippedTo(
            Rect.fromLTWH(
              0,
              0,
              picture.width.toDouble(),
              picture.height.toDouble(),
            ),
          );
    if (picture == null || region == null) {
      return null;
    }
    return (
      on: on,
      shown: shown,
      region: region,
      piece: await buildCutPieceFromPicture(
        region: region,
        picture: (width: picture.width, height: picture.height),
        readRgba: (box) async => cropStraightRgba(
          picture.rgba,
          sourceWidth: picture.width,
          box: box,
        ),
      ),
    );
  }

  /// [read]'s piece into the cut tool's hand and, with a [clear] (「원본
  /// 삭제」), its area off the cels it named.
  void _takeShown(_ShownCut? read, CelPixelOverwriteCommand? clear) {
    final hand = cutToolHand;
    if (hand == null) {
      return;
    }
    cutIntoTheHand(read?.piece, hand);
    if (clear != null) {
      _project.historyManager.execute(clear);
    }
  }

  /// The cels the canvas shows at the playhead that a pixel verb may touch,
  /// each with a drawing in it — what 「표시」's 원본 삭제 clears.
  ///
  /// What the canvas shows is what 「표시」 cut ([_celsTheCanvasShows], as
  /// [transformCelsUnderfoot] and the colour edit preview ask).
  List<BrushFrameKey> _celsShown(FilmFrame? on) {
    final cut = on?.cut ?? _project.activeCutOrNull;
    if (cut == null) {
      return const [];
    }
    return [
      for (final key in _celsTheCanvasShows(cut, on?.frame))
        if (_holdsADrawing(key)) key,
    ];
  }

  /// The box of [picture]'s ink as an outline — 전체 잘라내기's 「전체」 over
  /// a picture — or null when it shows nothing.
  static CanvasSelectionRegion? _inkOf(
    ({int width, int height, Uint8List rgba}) picture,
  ) {
    final ink = inkBoundsIn(
      picture.rgba,
      width: picture.width,
      height: picture.height,
    );
    if (ink == null) {
      return null;
    }
    return CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(
        left: ink.left.toDouble(),
        top: ink.top.toDouble(),
        right: ink.rightExclusive.toDouble(),
        bottom: ink.bottomExclusive.toDouble(),
      ),
    );
  }

  /// Whether the 색 편집 list's clipboard row [verb] has anything to do —
  /// its gate, and the question its press asks (T25: one answer behind both).
  /// It waits for a live stroke to land, as every row of the list does
  /// ([canRunPixelVerb]).
  bool canRunPixelClipboardVerb(PixelClipboardVerb verb) =>
      !_brushInputActive.value &&
      switch (verb) {
        PixelClipboardVerb.cut ||
        PixelClipboardVerb.copy => _anOverwriteCould(pixelVerbSubject),
        PixelClipboardVerb.pasteAbove ||
        PixelClipboardVerb.pasteBelow => _canPastePixels,
      };

  /// The cels the 색 편집 list's clipboard row [verb] reads or lands on, for
  /// the wait window's measure (`reachesManyBlocks`): the overwrite verbs'
  /// for a cut or a copy, and for a paste the cels its clip meets
  /// ([_boardOnItsSeats]) — of the picture copied elsewhere, every cel the
  /// ladder names.
  Iterable<BrushFrameKey> pixelClipboardVerbCels(PixelClipboardVerb verb) =>
      switch (verb) {
        PixelClipboardVerb.cut ||
        PixelClipboardVerb.copy => pixelVerbCellKeys(),
        PixelClipboardVerb.pasteAbove || PixelClipboardVerb.pasteBelow =>
          laysTheOutsidePicture(verb)
              ? _cellsTheLadderNames()
              : _boardOnItsSeats().keys,
      };

  /// Whether [verb] lays the picture copied elsewhere: a paste, and that was
  /// copied after the board's own piece ([PixelBoard.outside]).
  bool laysTheOutsidePicture(PixelClipboardVerb verb) =>
      switch (verb) {
        PixelClipboardVerb.cut || PixelClipboardVerb.copy => false,
        PixelClipboardVerb.pasteAbove || PixelClipboardVerb.pasteBelow => true,
      } &&
      _pixelBoard.outside.inHand;

  /// Both pastes' one gate: something on the board, and a cel the ladder
  /// names — a blank one will do.
  bool get _canPastePixels =>
      (_pixelBoard.clip != null || _pixelBoard.outside.inHand) &&
      _pixelEditing.coordinator != null &&
      _cellsTheLadderNames().isNotEmpty;

  /// The 색 편집 list's clipboard row [verb], pressed — the step it takes
  /// and what it works out ahead of it, as [pixelVerbStep]'s rows hand
  /// theirs to the door that stands them behind the wait window: a paste
  /// its cels' landings ([_land]), a copy its reads ([_CutsAsked]). A press
  /// the row could not run is a step that does nothing.
  PressedStep pixelClipboardVerbStep(PixelClipboardVerb verb) {
    if (!canRunPixelClipboardVerb(verb)) {
      return (ahead: null, step: () {});
    }
    return switch (verb) {
      PixelClipboardVerb.cut => _copyPixels(takeWhatItCopies: true),
      PixelClipboardVerb.copy => _copyPixels(),
      PixelClipboardVerb.pasteAbove => _paste(BrushBlendMode.color),
      PixelClipboardVerb.pasteBelow => _paste(BrushBlendMode.behind),
    };
  }

  /// What was copied last, in this board or elsewhere, laid in [blend]'s
  /// order.
  PressedStep _paste(BrushBlendMode blend) => _pixelBoard.outside.inHand
      ? _pasteOutsidePicture(blend)
      : _pastePixels(blend);

  /// 픽셀 위 / 아래 붙여넣기 of the picture copied elsewhere: laid on the
  /// canvas where an import stands one ([fitPose] — its own size, in the
  /// middle), over or under what the cels hold.
  ///
  /// ⚠️The step lays what was read AHEAD of it, and nothing without: a door
  /// that takes it waits for all of that (`workAheadBehindTheWaitWindow`).
  PressedStep _pasteOutsidePicture(BrushBlendMode blend) {
    final canvas = _project.requireActiveCut.canvasSize;
    PressedStep? lay;
    return (
      ahead: (report) async {
        final picture = (await decodeStillPicture(
          await OsClipboard.here.takePicture(),
        ))!;
        try {
          lay = canvasPictureStep(
            _standingOn(canvas, picture.size, await picture.straightRgba()),
            description: 'Paste pixels',
            blend: blend,
          );
        } finally {
          picture.dispose();
        }
        await lay?.ahead?.call(report);
      },
      step: () => lay?.step(),
    );
  }

  static CutPiece _standingOn(
    CanvasSize canvas,
    CanvasSize picture,
    Uint8List rgba,
  ) {
    final centre = fitPose(
      picture: picture,
      canvas: canvas,
      fit: MediaFitMode.born,
    ).center;
    return CutPiece(
      image: BrushStampImage(
        id: 'outside-${DateTime.now().microsecondsSinceEpoch}',
        width: picture.width,
        height: picture.height,
        rgba: rgba,
      ),
      originLeft: (centre.x - picture.width / 2).round(),
      originTop: (centre.y - picture.height / 2).round(),
    );
  }

  /// 픽셀 복사: every cel the ladder names onto the pixel board, each where it
  /// stands among them ([PixelClip]) — through the marquee the user drew, at
  /// its softness, both read at the press. A physical cel named twice is
  /// read once, as its first row shows it.
  ///
  /// ⛔Not the cursor: 「이렇게 복사한건 커서 프리뷰로 등록하는게아니야」 — the
  /// board holds it and nothing shows it.
  ///
  /// [takeWhatItCopies] is 픽셀 잘라내기 (I-90): what the board took leaves
  /// its cels, as one undo — 「원본대상 삭제하고 복사한단느낌. 진짜 단어 그대로
  /// 잘라내기」.
  PressedStep _copyPixels({bool takeWhatItCopies = false}) {
    final (:rows, :asked) = _askOfThePicked();
    final standing = _celForOthers(asked.keys);
    final cuts = _CutsAsked(asked);
    Command? taking;
    return (
      ahead: (report) async {
        final share = takeWhatItCopies ? 0.5 : 1.0;
        await cuts.ahead((done) => report(done * share));
        taking = takeWhatItCopies
            ? _takenOffTheCels(cuts.taken().values)
            : null;
        await _worksAheadOf(taking)?.call(
          (done) => report(share + done * (1 - share)),
        );
      },
      step: () {
        final taken = cuts.taken();
        if (taken.isEmpty) {
          return;
        }
        _pixelBoard.hold(
          PixelClip([
            for (final row in rows)
              [
                for (final cel in row)
                  [for (final picture in cel) taken[picture]?.read.piece],
              ],
          ]),
          forOthers: (taken[standing] ?? taken.values.first).read.piece,
          of: [for (final cel in taken.keys) asked[cel]!.surface],
        );
        final take = takeWhatItCopies
            ? taking ?? _takenOffTheCels(taken.values)
            : null;
        if (take != null) {
          _project.historyManager.execute(take);
        }
      },
    );
  }

  /// Which of [cels] the other programs are given the piece of: the one
  /// stood on, else the first.
  BrushFrameKey? _celForOthers(Iterable<BrushFrameKey> cels) {
    final standing = switch (_standingDrawing()) {
      null => null,
      final key => _renderCaches.brushFrameStore.canonicalKeyOf(key),
    };
    return cels.contains(standing) ? standing : cels.firstOrNull;
  }

  /// What a copy reads: the physical cels the ladder names, where they stand
  /// among its rows, and the read of each that holds a drawing — once, as
  /// the first row that names it shows it — off its picture as a copy
  /// takes one, which outlives its project
  /// ([BrushFrameStore.pictureForACopy]).
  ({
    List<List<List<BrushFrameKey>>> rows,
    Map<BrushFrameKey, _CutAsked> asked,
  })
  _askOfThePicked() {
    final canvas = pixelVerbCanvas?.call();
    final celOf = _renderCaches.brushFrameStore.canonicalKeyOf;
    final asked = <BrushFrameKey, _CutAsked>{};
    final rows = [for (final row in _seats()) row(const [1])];
    for (final key in rows.expand((row) => row).expand((cel) => cel)) {
      if (asked.containsKey(celOf(key)) || !_holdsADrawing(key)) {
        continue;
      }
      if (_cutAskedOf(
            key,
            of: _renderCaches.brushFrameStore.pictureForACopy(key)?.surface,
            selection: canvas?.region,
            options: canvas?.mask ?? SelectionMaskOptions.none,
          )
          case final read?) {
        asked[celOf(key)] = read;
      }
    }
    return (
      rows: [
        for (final row in rows)
          [
            for (final cel in row) [for (final key in cel) celOf(key)],
          ],
      ],
      asked: asked,
    );
  }

  /// 픽셀 위 / 아래 붙여넣기: the pixel board, back at the cel coordinates it
  /// was read from (유저 08-12 C9·C10), on every cel the ladder names — a
  /// frame range's whole block, or the cel you stand on (「변형도구처럼 여러
  /// 프레임 선택해서 동시 붙여넣기 가능」). Several pieces go one by one
  /// ([PixelClip.laidOn]); those that meet no cel are left out, and the
  /// paste says how many.
  ///
  /// [blend] is the ORDER: `color` lays it over, `behind` under (위/아래 =
  /// 합성순서, 유저 08-10). ONE landing per physical cel (C5: 「같은게 두개인곳에
  /// 붙여넣으면 한번만 발리도록」), and no cel is made (C6). Through the
  /// selection when there is one — each cel reading it on its own row —
  /// else the whole board (「선택도구 있으면 선택부분에만, 없으면 기억된
  /// 전체」). At 100%: a paste puts the pixels back, it does not press them.
  ///
  /// ★The landing is the piece door ([pieceLandings]) — the one the cut
  /// tool's stamp lands through too (F-293): one cel or a whole range, the
  /// same code answers (절대명령 2) — one undo.
  PressedStep _pastePixels(BrushBlendMode blend) {
    final clip = _pixelBoard.clip;
    final laid = _boardOnItsSeats();
    if (clip == null || !_pixelEditing.mayEdit(laid.keys)) {
      return (ahead: null, step: () {});
    }
    // ONE dab a piece, for every cel it lands on: the board goes back where
    // it was read from, whichever row takes it.
    final dabs = {
      for (final piece in clip.pieces) piece: buildCutPasteDab(piece),
    };
    final land = _land(
      PieceStamp(
        onTheRow: (_, key) => dabs[laid[key]],
        blend: blend,
        description: 'Paste pixels',
      ),
      cels: laid.keys.toList(),
    );
    final leftOut = clip.pieces.difference(laid.values.toSet()).length;
    return (
      ahead: land.ahead,
      step: () {
        land.step();
        for (final piece in clip.pieces) {
          EngineStampPictures.letGo(piece.image);
        }
        if (leftOut > 0) {
          cursorNotices.show(AppText.strings.noticePasteLeftOut(leftOut));
        }
      },
    );
  }

  /// The cels a paste of the pixel board lands on, each with its piece.
  Map<BrushFrameKey, CutPiece> _boardOnItsSeats() =>
      switch (_pixelBoard.clip) {
        null => const {},
        final clip => clip.laidOn(
          _seats(rows: clip.rows.length),
          celOf: _renderCaches.brushFrameStore.canonicalKeyOf,
        ),
      };

  /// A picture drawn ON THE CANVAS — [picture] at canvas coordinates —
  /// laid over every cel the ladder names, each where its row shows it, as
  /// one undo: 래스터라이즈's landing (vanishing-point-types-Q5, 유저 2026-10-16:
  /// 「지금 레이어의 지금 셀에」 — no new row).
  ///
  /// ★The paste's door ([_land]): a range, a selection and its softness
  /// answer here as they answer there (절대명령 2). Unlike the board, which
  /// holds CEL coordinates, the picture is the canvas's, so a posed row
  /// takes it through its placement ([stampInArtwork]) — the crossing a
  /// transform's landing makes.
  ///
  /// The press, as [pixelVerbStep]'s: the step that lays it, and each cel's
  /// landing to work out ahead of it.
  ///
  /// [blend] is the order, as the paste's is: over what is there, or under.
  PressedStep canvasPictureStep(
    CutPiece picture, {
    required String description,
    BrushBlendMode blend = BrushBlendMode.color,
  }) {
    final dab = buildCutPasteDab(picture);
    return _land(
      PieceStamp(
        onTheRow: (placement, _) => stampInArtwork(dab, placement),
        blend: blend,
        description: description,
      ),
    );
  }

  /// [stamp] through the piece door onto the ground a press reads
  /// ([pieceGround]) — onto [cels] alone where they are given —, as one undo:
  /// its landings named as it is pressed, the step that lands them, and each
  /// cel's landing worked out ahead of it
  /// (`BrushLiftMoveHistoryCommand.workAhead`, 🗣️F-615).
  /// No step where no canvas is up to land them.
  PressedStep _land(PieceStamp stamp, {List<BrushFrameKey>? cels}) {
    final coordinator = _pixelEditing.coordinator;
    final ground = pieceGround(cels: cels);
    // Every cel it lands on is asked first ([PixelEditing.mayEdit]).
    return _pressOf(
      coordinator == null || !_pixelEditing.mayEdit(ground.cels)
          ? null
          : oneStepOf(stamp.description, [
              for (final cel in pieceLandings(
                coordinator: coordinator,
                ground: ground,
                stamp: stamp,
                // Without the hub the canvas keeps the old composite until
                // you leave the frame (see [pixelVerbStep]).
                cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
              ).values)
                cel.landing,
            ]),
    );
  }

  /// 🗣️I-200 (유저 2026-12-08, through 관제): the selection pill's ▲▼◀▶ —
  /// the picture inside the marquee slid by [dx], [dy] on every cel the
  /// press names, as one undo, the marquee staying where it is
  /// ([SelectionNudge]: 「창처럼 — 개미행렬 안에서만 그림이
  /// 미끄러진다」), each cel lifted ahead of the step.
  ///
  /// 🗣️I-239 (유저 2027-01-02): 「편집버튼의 색편집버튼 오른쪽에 상하좌우 버튼
  /// 추가. 동작은 선택도구 사용시 등장하는 알약의 오른쪽 1px밀기등과 버튼 법
  /// 통일」 — the shared pill's four are these, and with no marquee each cel's
  /// whole picture slides. ↩️Nothing did.
  ///
  /// Its ground is the paste's ([pieceGround]): a range, a posed row and a
  /// marquee's softness answer here as they answer there (절대명령 2).
  PressedStep nudgeStep({required int dx, required int dy}) {
    final coordinator = _pixelEditing.coordinator;
    final ground = pieceGround();
    // Every cel it lands on is asked first ([PixelEditing.mayEdit]).
    if (coordinator == null ||
        !canRunPixelVerb ||
        !_pixelEditing.mayEdit(ground.cels)) {
      return (ahead: null, step: () {});
    }
    final nudge = SelectionNudge(
      coordinator: coordinator,
      ground: ground,
      by: (dx: dx, dy: dy),
      cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
    );
    return (
      ahead: nudge.workAhead,
      step: () => _project.historyManager.executeAsOneStep(
        'Nudge selection',
        nudge.landings(),
      ),
    );
  }

  /// [landing] as a press: the step that executes it, and the work it can
  /// do ahead of it — none, and no step, when nothing lands.
  PressedStep _pressOf(Command? landing) {
    if (landing == null) {
      return (ahead: null, step: () {});
    }
    return (
      ahead: _worksAheadOf(landing),
      step: () => _project.historyManager.execute(landing),
    );
  }

  /// What [landing] works out ahead of its step, where it does.
  static WorkAhead? _worksAheadOf(Command? landing) => switch (landing) {
    final WorksAheadCommand works => works.workAhead(undo: false),
    _ => null,
  };

  /// WHERE a held picture lands, read at the press — 픽셀 붙여넣기's ground
  /// and, handed to the canvas, the cut tool's stamp's (F-293: 「색편집의
  /// 픽셀붙여넣기랑 법 통일」).
  ///
  /// ⛔ONE reading for both. The canvas could assemble the same four facts
  /// from what it holds — and then a range, a row's placement or a marquee's
  /// softness could come to mean two things, by which button held the
  /// picture.
  ///
  /// The cels are the LADDER's, before a verb asks what is in them: a blank
  /// cel is exactly where a paste goes ([_holdsADrawing]) — or [cels], of a
  /// clip that names which it meets.
  PieceGround pieceGround({List<BrushFrameKey>? cels}) {
    // Read ONCE, at the moment of the press — see [PixelVerbCanvas].
    final canvas = pixelVerbCanvas?.call();
    return PieceGround(
      cels: cels ?? _cellsTheLadderNames(),
      placementOf: placementOf,
      selection: canvas?.region,
      options: canvas?.mask ?? SelectionMaskOptions.none,
    );
  }
}
