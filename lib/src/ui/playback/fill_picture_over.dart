import 'package:gpu_engine/gpu_engine.dart' show GpuFloodPicture;

import '../../models/canvas_point.dart';
import '../../models/cut.dart';

import '../../models/drawing_guide.dart' show SymmetryShape;
import '../../models/layer_id.dart';
import '../../native/engine_frame_tools.dart';
import '../../services/canvas_flood_fill.dart';
import '../../services/canvas_read_source.dart';
import '../../services/cut_frame_composite_plan.dart' show rowAsRead;
import '../../services/layer_pose_matrix.dart' show LayerPlacement;
import '../../services/playback/frame_demand.dart';
import '../canvas/canvas_layer_stack_view.dart';
import '../canvas/fx_plugin_stages.dart';
import '../editor_session_manager.dart';
import '../session/editing_canvas.dart';
import 'colour_on_frame.dart' show RowOfAFrame;
import 'frame_pictures.dart';

/// The range a fill pressed at [point] makes on the frame [session] stands
/// on ([fillRangeAt]): its cut's frame read by the fill's read source and
/// the row stood on ([fillReadsOf]) — the 「현재」 of that source is the
/// layer the eyedropper's reads (I-36) —, the fill past the canvas as far as
/// the project's pasteboard reaches (I-109), in [space]: the space [point]
/// is in, the artwork of the row the dab lands on where that is posed. The
/// picture is read in the space the seed arrives in, and the symmetry's
/// copies are made in it: one [space], handed on to both. Pressed [on]
/// another frame than [session] stands on — a picture of the conte — it is
/// that frame's and its row's.
///
/// ⛔ONE DOOR, a canvas's and a test's that presses a fill on a session: a
/// test that spelled the canvas's call again pinned its own spelling
/// (mutants FD23 · FD25 lived, 2026-11-12).
Future<FillRange?> fillRangeOn(
  EditorSessionManager session,
  CanvasPoint point, {
  required FloodFillOptions options,
  required LayerPlacement? space,
  double opacity = 1.0,
  SymmetryShape? symmetry,
  RowOfAFrame? on,
}) {
  final (cut: whole, :frameIndex, :row) =
      on ??
      (
        cut: session.requireActiveCut,
        frameIndex: session.currentFrameIndex,
        row: session.activeLayer?.id,
      );
  final cut = session.standingCelLayers.readBy(
    options.source,
    whole,
    row: row,
    frameIndex: frameIndex,
  );
  return fillRangeAt(
    canvasSize: cut.canvasSize,
    reads: fillReadsOf(
      pictures: session.playbackRig.framePictures,
      canvas: session.editingCanvas,
      cut: cut,
      frameIndex: frameIndex,
      source: options.source,
      activeLayerId: row,
      space: space,
    ),
    point: point,
    opacity: opacity,
    options: options,
    space: space,
    symmetry: symmetry,
    pasteboardReach: session.repository.requireProject().pasteboardReach,
  );
}

/// What a fill pressed on [cut]'s frame [frameIndex] reads ([FillReads]) in
/// the space its seed is in — the canvas, or [space], the artwork of the row
/// the dab lands on where that is posed: the frame as the canvas shows it
/// standing still, drawn of its cels as they are stored now
/// ([FramePictures.drawingNow]), where it draws ([fillDrawnOf]) and its
/// picture over a box of that space, kept on the engine
/// ([fillPictureOf]). Asked while the engine's tools are not open, it
/// throws: before the engine opens, once it would not, and after its device
/// was lost till the new one opens
/// ([EngineFramePictureStore.letGoWithItsTools]).
///
/// 🗣️lens-blur-sends-every-band-in-one-submit-Q3 b (유저 2026-12-18):
/// 「켠 채 읽는다(화면과 같은 그림)」 — each step run apart in it, a plug-in's
/// and a lens blur's, as it shows: recorded through them
/// ([FxPluginStages.recordedThrough]), a step kept or held answering at
/// once and one still to run waited for, as the effect chains' kernels
/// still to be compiled are. ↩️Drawn as if off, and null — nothing read —
/// while the kernels were compiling: a press could wait for nothing.
///
/// 🚨NO PAPER UNDER IT (board F-416, 🗣️유저 2026-10-20: 「레이어에 그린것도
/// 흰색일때 … 캔버스 전체를 칠해버리는거같음. 그림부분만 칠해야하는데」): the
/// paper is not drawn, so a fill neither stops at it nor runs through it
/// into what is drawn its colour. ↩️It was 「fill what you see」 — the layers
/// over the project's paper (R10-C, 07-12; an absent paper read as black
/// since 09-15) — and ink of the paper's colour was the paper: a fill on
/// white ink on a white paper took the whole canvas. Nor a ghost of the
/// onion: a ghost is editing scaffolding, and walls nothing.
///
/// WHICH rows is [source]'s answer, the one the eyedropper reads by too
/// (I-36): every row as the frame shows them — a letter bounds a fill as a
/// drawn line does (🗣️유저 2026-10-06: 「셀의 그림이랑 정확히 동일」), and a
/// row that clips to the one below walls it where it shows, where its base
/// is (I-92) —, or [activeLayerId]'s alone, as a chain that reads a row
/// reads it ([rowAsRead]): as it draws by itself, where it lies, on
/// nothing.
///
/// ⚠️COMPOSITED WHOLE AT EACH ASK (🔬the cost is on the fill's card). ↩️It
/// was composed tile by tile as the flood reached them (R11-③: an eager
/// full-canvas compose on the CPU froze the tap for seconds on big
/// canvases); on the GPU the whole frame is one run of the executor.
FillReads fillReadsOf({
  required FramePictures pictures,
  required EditingCanvas canvas,
  required Cut cut,
  required int frameIndex,
  required CanvasReadSource source,
  required LayerId? activeLayerId,
  required LayerPlacement? space,
}) {
  final tools = _toolsOpenFor(pictures);
  final shown = (
    cut: cut,
    frameIndex: frameIndex,
    paintPaper: false,
    ghosts: FrameGhosts.none,
  );
  final nodes = switch (layersReadBy(source, activeLayerId)) {
    null => pictures.stackOf(shown),
    final read => [
      for (final row in read)
        ...?switch (rowAsRead(cut: cut, row: row, frameIndex: frameIndex)) {
          final rows? => canvas.stackOfRows(cut, frameIndex, rows),
          null => null,
        },
    ],
  };
  final page = pictures.pageOf(shown);
  // A cel that cannot be read is drawn without, as the canvas shows the
  // frame — which said why when it drew it. ⛔Not as a screen LOOKS at it
  // (I-213 — 「표시」 of the finishing panel): a fill reads the rows' own
  // colours.
  final frame = pictures
      .drawingNow(
        nodes,
        shown,
        page: (
          canvasSize: page.canvasSize,
          pasteboardReach: page.pasteboardReach,
          paintPaper: page.paintPaper,
          paperBackground: page.paperBackground,
          look: null,
        ),
      )
      .frame;
  return (
    drawn: fillDrawnOf(frame, tools.letters, space: space),
    over: (box) => FxPluginStages.recordedThrough<GpuFloodPicture>(
      () => fillPictureOf(
        frame,
        tools.composite,
        tools.letters,
        box,
        space: space,
        // What the frame's chains put for the canvas is what they put here.
        holds: pictures.heldNodes,
      ),
      discard: (picture) => picture.free(),
    ),
  );
}

/// The engine's tools a fill reads [pictures] with — or a failure by name
/// where they are not open.
///
/// A launch holds the hand till the engine is open (`appEngineGetsReady`):
/// a fill asked before it came through a door left open, and says so by
/// name — 🗣️관제 2026-11-08: 「멈춘 화면보다 이름 있는 실패」. The words fit
/// the other two times the tools are not there: an engine that would not
/// open, and a lost device's till the new one opens. ↩️It filled nothing,
/// and said nothing (a test that pressed the bucket before the engine
/// opened went red as a fill that missed — card
/// a-fill-before-the-engine-tools-open-says-nothing); then it said 「before
/// the engine was open」 of all three (검증/메인PC 12-15, card
/// a-fill-says-before-the-engine-was-open-when-the-engine-was-lost).
EngineFrameTools _toolsOpenFor(FramePictures pictures) =>
    pictures.store.toolsOpen ??
    (throw StateError(
      'A fill asked for the frame\'s picture while the engine\'s tools were '
      'not open.',
    ));
