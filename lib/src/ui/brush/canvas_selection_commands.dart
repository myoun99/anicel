import 'dart:async' show unawaited;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import '../../core/once_a_microtask.dart';
import '../../models/canvas_point.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/transform_values.dart';
import '../../services/canvas_selection.dart';
import '../../services/canvas_selection_region.dart';
import '../canvas/selection_drag.dart'
    show DrawnShapePath, TurningShape;
import 'transform_tool_options.dart';

/// How far 선택 반전 reaches (I-108): the wall it inverts within.
enum InvertReach {
  /// The canvas itself — 「용지 내」.
  canvas,

  /// Out to the pasteboard's wall — everything a selection tool can reach.
  pasteboard;

  Rect wallOf(PasteboardWall wall) => switch (this) {
    InvertReach.canvas => wall.canvas.canvasRect,
    InvertReach.pasteboard => wall.rect,
  };
}

/// A shape on the canvas, and whether a TOOL synthesized it rather than the
/// user choosing it (F-108) — one value, so neither travels without the
/// other ([CanvasSelectionDocument._shape]).
typedef LiveShape = ({CanvasSelectionRegion region, bool implicit});

/// [region] as a [LiveShape] — none for no region: nothing is implicit
/// about nothing, so clearing always clears both.
///
/// 🚨A shape that stands asks its runs ahead
/// (`CanvasSelectionRegion.askRunsAhead`, card the-ui-isolate-still-waits-
/// for-the-gpu-in-places-Q3 = A): its ants, a lift of it and a clip by it
/// read them, with no wait for the GPU here from the frame after. Here,
/// where each of its two holders makes it ([CanvasSelectionCommands
/// .setRegion] and the layer that owns the box), so none stands unasked.
LiveShape? liveShapeOf(
  CanvasSelectionRegion? region, {
  bool implicit = false,
}) {
  if (region == null) {
    return null;
  }
  unawaited(region.askRunsAhead());
  return (region: region, implicit: implicit);
}

/// The transform box's warp points as the tool settings list them (F-586):
/// each one's displacement from where it rests, in the order a list reads a
/// grid — row by row from the top, each row left to right (`BoxWarp
/// .asRead`) — and the ones in hand, by their place in that list.
@immutable
class WarpPointsShown {
  const WarpPointsShown({required this.offsets, this.inHand = const []});

  final List<CanvasPoint> offsets;
  final List<int> inHand;

  /// The [index]-th point's displacement, or null for one the box does not
  /// hold — the tool armed for a grid the box has not been brought to yet.
  CanvasPoint? offsetAt(int index) =>
      index < offsets.length ? offsets[index] : null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WarpPointsShown &&
          listEquals(other.offsets, offsets) &&
          listEquals(other.inHand, inHand);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(offsets), Object.hashAll(inHand));
}

/// ONE PROJECT's selection on its canvas: the marquee (or the box a tool
/// made) and an open polygon trace. The channel below shows the one of the
/// project on screen ([CanvasSelectionCommands.document]).
///
/// 🚨I-7 (a project per tab). The channel is the app's — its keys, its
/// bindings, the modes a tool remembers — and it held this state as the one
/// document there was. With a tab per project a marquee drawn in one would
/// have clipped the strokes of the next, so the state is the project's and
/// the channel is pointed at it; a tab keeps its marquee while another is
/// in front, the way it keeps its history.
final class CanvasSelectionDocument {
  /// R28-S (R26 #18 / R27 #19): the live selection REGION lives here, not
  /// inside the selection layer's State.
  ///
  /// The layer only mounts for the selection tools, so a layer-owned
  /// region evaporated the moment the user picked the brush — which is
  /// why "선택하고 다른 툴" had nothing to act on and the selection tool
  /// read as doing nothing at all. Owning it outside the layer (on the
  /// app's channel until I-7, on the project's document since) makes the
  /// region a DOCUMENT-level fact: it survives tool switches, the ants
  /// keep showing under every tool, and painting can clip to it.
  ///
  /// [LiveShape.implicit] says whether it is a shape a TOOL synthesized
  /// rather than one the user chose.
  ///
  /// 🚨★★★**ONE FIELD, NOT TWO** (F-401, 유저 2026-10-19: 「아직도 선택안하고
  /// 변형도구쓸때 개미행렬 작동하는 문제 … 구조/근본적으로 나눌거 나누고 법
  /// 통일/단순화」). The shape and its flag were two fields here and two
  /// more on the layer, and the layer, mounting again after a painting
  /// tool, took the shape and left the flag behind — the move tool's box
  /// came back as a selection the user never made. A [LiveShape] cannot be
  /// copied without what it is.
  ///
  /// 🚨★★★**F-108** (유저 2026-09-12: 「선택툴 안하고 그냥 변형사용시 … 변형
  /// 하고 확정하고 되돌리면 **선택툴의 개미행렬이 남아있음**. 그 상태에서
  /// 컨트롤d눌러야 되는 그런상황발생 … **법 통합하되 그런부분은 제대로
  /// 독립**」). R26 #13 had already decided that the move tool's implicit
  /// whole-picture box is not a selection, and the confirm and the revert
  /// both honoured it — but the box was written here all the same, and
  /// this is where the lift captures `regionBefore`. So the UNDO restored
  /// a selection the user never made, and it then clipped their strokes.
  ///
  /// ⛔**THE FIX IS THE NAMING, NOT A GUARD AT EACH READER.**
  /// [CanvasSelectionCommands.region] — the name every consumer outside
  /// the layer already reads — now means 「what the user selected」 and goes
  /// null while the shape is implicit. The raw geometry is
  /// [CanvasSelectionCommands.liveShape], and the only thing that wants it
  /// is the layer that draws the box. A new reader cannot pick the wrong
  /// one by accident, which is the whole point of splitting the two
  /// questions instead of adding a flag for readers to remember.
  LiveShape? _shape;

  /// The vertices of an OPEN polygon trace, oldest first; empty when none
  /// is being traced.
  ///
  /// Lives here rather than in the selection layer's State for the same
  /// reason the region does, but for a sharper case: an open trace has to
  /// survive a CUT change (유저 확정 — *"의미 잃어도 그거는 폴리곤을
  /// 완성하고 나서 결과를 어떻게 처리하느냐의 문제"*), and changing cuts
  /// remounts the layer outright. State kept down there would be gone.
  final List<CanvasPoint> _polygonPoints = [];

  /// Vertices taken back by undo, newest first — the redo side. Cleared by
  /// the next real vertex, the way every redo stack is.
  final List<CanvasPoint> _polygonRedo = [];

  /// The mode the open trace folds under once it closes, read at its FIRST
  /// vertex as a drag's is read at its press (I-110-Q1) — and kept here
  /// with the vertices, which outlive the layer that read it.
  SelectionCombineMode? _polygonCombine;

  /// Whether [_polygonCombine] took the add held at the first vertex —
  /// set and cleared with it.
  bool _polygonFoldsWithAdd = false;

  /// When the trace was last added to or taken back from, on one clock for
  /// every document: which of the open traces is the newest (`CanvasTraces`
  /// — a viewer keeps a trace of its own).
  int _traceTouchedAt = 0;

  /// The shape let go and not yet laid, waiting for its angle (I-190-Q5) —
  /// the other open trace, kept here with the polygon's for the polygon's
  /// reason: it stands between gestures.
  TurningShape? _turning;

  static int _traceClock = 0;

  void _touchTrace() => _traceTouchedAt = ++_traceClock;
}

/// The imperative selection channel (P9): the app-level shortcuts
/// (Ctrl+D deselect) call in; the mounted selection layer binds the
/// handlers. Unbound calls are no-ops and [hasSelection] is false.
///
/// R17-U: also a [ChangeNotifier] — the layer pings [notifySessionChanged]
/// on selection/transform mutations so the tool settings panel's numeric
/// fields track handle drags live (notification is coalesced and deferred
/// a microtask: mutations fire inside build/gesture phases).
class CanvasSelectionCommands extends ChangeNotifier {
  /// The selection of the project on screen — see [CanvasSelectionDocument].
  CanvasSelectionDocument _document = CanvasSelectionDocument();

  CanvasSelectionDocument get document => _document;

  /// Shows [next]'s selection — the shell's move when a project tab comes on
  /// screen, made AFTER the canvas has landed what it was holding: a landing
  /// writes the region it moved, and it must write the project it lifted
  /// from.
  set document(CanvasSelectionDocument next) {
    if (identical(next, _document)) {
      return;
    }
    _document = next;
    notifySessionChanged();
  }

  /// 🚨THE SELECTION — what the USER chose. Null while the live shape is a
  /// tool's own implicit target (F-108 — the document's implicit flag).
  CanvasSelectionRegion? get region {
    final shape = _document._shape;
    return shape == null || shape.implicit ? null : shape.region;
  }

  /// The live SHAPE on the canvas, selection or not — the marquee's
  /// outline, or the box the move tool synthesized with nothing selected —
  /// and which of the two it is.
  /// ⚠️GEOMETRY. The layer that owns the box reads this to stay in step
  /// with the channel; everyone else means [region].
  LiveShape? get liveShape => _document._shape;

  /// True when a region is selected — the single truth the shortcuts, the
  /// paint clip and the ants all read.
  bool get hasRegion => region != null;

  /// Installs [region] as the live shape. The mounted layer pushes every
  /// committed change through here, and the history command's execute/undo
  /// does the same — one write path, one truth.
  ///
  /// [implicit] marks a shape a tool synthesized (F-108): it draws and
  /// lifts like any other, and it is not a selection. ⛔The default is
  /// false because every OTHER writer is installing a real one — a history
  /// command replaying a selection, a host handing one in — and a shape
  /// that has to be declared implicit is one nobody can make by forgetting.
  void setRegion(CanvasSelectionRegion? region, {bool implicit = false}) {
    final next = liveShapeOf(region, implicit: implicit);
    if (_document._shape == next) {
      return;
    }
    _document._shape = next;
    notifySessionChanged();
  }

  List<CanvasPoint> get polygonPoints =>
      List<CanvasPoint>.unmodifiable(_document._polygonPoints);

  /// Whether a polygon trace is open. While true, undo/redo mean "take the
  /// last vertex back" / "put it back" rather than their document meanings,
  /// and the confirm action closes the trace instead of a transform box.
  bool get hasOpenPolygon => _document._polygonPoints.isNotEmpty;

  /// Whether a closed polygon could be made right now — three vertices is
  /// the least that encloses anything.
  bool get canClosePolygon => _document._polygonPoints.length >= 3;

  /// Whether [redoPolygonPoint] would put a vertex back — the question it
  /// answers by acting, asked without acting.
  bool get canRedoPolygonPoint => _document._polygonRedo.isNotEmpty;

  /// When the trace was last added to or taken back from — later is larger.
  int get traceTouchedAt => _document._traceTouchedAt;

  /// The mode the open trace folds under when it closes — null for a trace
  /// begun by a verb that folds nothing.
  SelectionCombineMode? get polygonCombine => _document._polygonCombine;

  /// Whether [polygonCombine] took the add held at the first vertex.
  bool get polygonFoldsWithAdd => _document._polygonFoldsWithAdd;

  /// [point] goes on the open trace; the FIRST vertex of a trace takes
  /// [combine] with it ([polygonCombine]), and [foldsWithAdd].
  void addPolygonPoint(
    CanvasPoint point, {
    SelectionCombineMode? combine,
    bool foldsWithAdd = false,
  }) {
    if (_document._polygonPoints.isEmpty) {
      _document._polygonCombine = combine;
      _document._polygonFoldsWithAdd = foldsWithAdd;
    }
    _document._polygonPoints.add(point);
    _document._polygonRedo.clear();
    _document._touchTrace();
    notifySessionChanged();
  }

  /// Takes the last vertex back. False when there was none — the caller
  /// then lets undo mean what it usually means, so undo never becomes a
  /// dead key just because a trace was open a moment ago.
  bool undoPolygonPoint() {
    if (_document._polygonPoints.isEmpty) {
      return false;
    }
    _document._polygonRedo.add(_document._polygonPoints.removeLast());
    _document._touchTrace();
    notifySessionChanged();
    return true;
  }

  bool redoPolygonPoint() {
    if (_document._polygonRedo.isEmpty) {
      return false;
    }
    _document._polygonPoints.add(_document._polygonRedo.removeLast());
    _document._touchTrace();
    notifySessionChanged();
    return true;
  }

  /// Closes an open trace, folding its outline in wherever the active verb
  /// puts outlines. True when there WAS one — the caller then stops,
  /// because the confirm it was serving has been spent here.
  ///
  /// Without a mounted layer to fold into, the trace is dropped rather
  /// than left hanging: a confirm has to end the thing it was pressed for.
  bool closePolygon() {
    if (!hasOpenPolygon) {
      return false;
    }
    final close = _closePolygon;
    if (close != null) {
      return close();
    }
    abandonPolygon();
    return true;
  }

  /// Closes the trace and hands back its outline, or null when there are
  /// too few vertices to enclose anything. Either way the trace is over.
  CanvasSelectionShape? takePolygonShape() {
    final closed = canClosePolygon
        ? CanvasSelectionShape(
            List<CanvasPoint>.of(_document._polygonPoints),
          )
        : null;
    abandonPolygon();
    return closed;
  }

  /// The shape let go and waiting for its angle, or null ([TurningShape]).
  TurningShape? get turningShape => _document._turning;

  /// [shape] waits for its angle — the trace open now.
  void holdTurningShape(TurningShape shape) {
    _document._turning = shape;
    _document._touchTrace();
    notifySessionChanged();
  }

  /// The shape waiting turns to stand where [hand] is on its middle.
  void turnTheShapeTo(CanvasPoint hand) {
    final turning = _document._turning;
    if (turning == null) {
      return;
    }
    _document._turning = turning.turnedTo(hand);
    notifySessionChanged();
  }

  /// Lays the shape waiting at the angle it stands at — through the layer
  /// that drew it, or, with none mounted, nowhere: a confirm has to end
  /// the thing it was pressed for. False when none was waiting.
  bool landTurningShape() {
    final turning = _document._turning;
    if (turning == null) {
      return false;
    }
    _document._turning = null;
    _document._touchTrace();
    notifySessionChanged();
    final draw = _drawTurned;
    if (draw != null) {
      draw(turning.copies());
    } else {
      _dropTurned?.call();
    }
    return true;
  }

  /// Takes the shape waiting back, laying nothing.
  void dropTurningShape() {
    if (_document._turning == null) {
      return;
    }
    _document._turning = null;
    _document._touchTrace();
    notifySessionChanged();
    _dropTurned?.call();
  }

  /// Whether a trace is open — a polygon being tapped out, or a shape
  /// waiting for its angle. While one is, 확정 ends it ([closeTrace]),
  /// undo takes it back a step ([undoTraceStep]) and Escape drops it
  /// ([abandonTrace]).
  bool get hasOpenTrace => hasOpenPolygon || _document._turning != null;

  /// 확정 on the open trace: the polygon closes, the shape waiting is laid.
  bool closeTrace() => hasOpenPolygon ? closePolygon() : landTurningShape();

  /// Undo on the open trace: the polygon's last vertex goes back; the shape
  /// waiting goes as a whole — it is one step, the drag that drew it.
  bool undoTraceStep() {
    if (hasOpenPolygon) {
      return undoPolygonPoint();
    }
    if (_document._turning == null) {
      return false;
    }
    dropTurningShape();
    return true;
  }

  /// Drops every open trace, laying nothing — a tool change, a shape change
  /// or Escape.
  void abandonTrace() {
    abandonPolygon();
    dropTurningShape();
  }

  /// Drops the trace with nothing committed — a tool change, a shape
  /// change, or Escape.
  void abandonPolygon() {
    if (_document._polygonPoints.isEmpty && _document._polygonRedo.isEmpty) {
      return;
    }
    _document._polygonPoints.clear();
    _document._polygonRedo.clear();
    _document._polygonCombine = null;
    _document._polygonFoldsWithAdd = false;
    notifySessionChanged();
  }

  bool Function()? _closePolygon;
  void Function(List<DrawnShapePath> copies)? _drawTurned;
  VoidCallback? _dropTurned;
  bool Function()? _hasSelection;
  VoidCallback? _deselect;
  bool Function()? _transformActive;
  VoidCallback? _beginTransform;
  VoidCallback? _cancelTransform;
  void Function(CanvasSelectionRegion? region)? _applyRegion;
  bool Function()? _movePending;
  bool Function()? _floatsCaughtUp;
  VoidCallback? _confirmPendingMove;
  void Function(VoidCallback then)? _landPendingMoveThen;
  TransformValues? Function()? _transformValues;
  void Function(TransformValues Function(TransformValues now) change)?
  _editTransformValues;
  void Function(int index, CanvasPoint Function(CanvasPoint now) change)?
  _editWarpPoint;
  bool Function()? _undoTransformStep;
  bool Function()? _canUndoTransformStep;
  VoidCallback? _beginTransformStep;
  void Function({required bool horizontal})? _flipTransform;
  VoidCallback? _resetTransform;
  bool Function()? _canResetTransform;
  VoidCallback? _applyTransform;
  bool Function()? _canApplyTransform;
  bool Function()? _canEditTransform;
  Object? _owner;

  /// ⚠️Owner-scoped — see `TimelineLayerNavCommands.bind` for the failure
  /// an unconditional `unbind()` produced (유저 #13, 2026-08-14).
  void bind(
    Object owner, {
    required bool Function() hasSelection,
    required VoidCallback deselect,
    bool Function()? closePolygon,
    void Function(List<DrawnShapePath> copies)? drawTurned,
    VoidCallback? dropTurned,
    bool Function()? transformActive,
    VoidCallback? beginTransform,
    VoidCallback? cancelTransform,
    void Function(CanvasSelectionRegion? region)? applyRegion,
    bool Function()? movePending,
    bool Function()? floatsCaughtUp,
    VoidCallback? confirmPendingMove,
    void Function(VoidCallback then)? landPendingMoveThen,
    TransformValues? Function()? transformValues,
    void Function(TransformValues Function(TransformValues now) change)?
    editTransformValues,
    void Function(int index, CanvasPoint Function(CanvasPoint now) change)?
    editWarpPoint,
    bool Function()? undoTransformStep,
    bool Function()? canUndoTransformStep,
    VoidCallback? beginTransformStep,
    void Function({required bool horizontal})? flipTransform,
    VoidCallback? resetTransform,
    bool Function()? canResetTransform,
    VoidCallback? applyTransform,
    bool Function()? canApplyTransform,
    bool Function()? canEditTransform,
  }) {
    _owner = owner;
    _flipTransform = flipTransform;
    _resetTransform = resetTransform;
    _canResetTransform = canResetTransform;
    _applyTransform = applyTransform;
    _canApplyTransform = canApplyTransform;
    _canEditTransform = canEditTransform;
    _hasSelection = hasSelection;
    _deselect = deselect;
    _closePolygon = closePolygon;
    _drawTurned = drawTurned;
    _dropTurned = dropTurned;
    _transformActive = transformActive;
    _beginTransform = beginTransform;
    _cancelTransform = cancelTransform;
    _applyRegion = applyRegion;
    _movePending = movePending;
    _floatsCaughtUp = floatsCaughtUp;
    _confirmPendingMove = confirmPendingMove;
    _landPendingMoveThen = landPendingMoveThen;
    _transformValues = transformValues;
    _editTransformValues = editTransformValues;
    _editWarpPoint = editWarpPoint;
    _undoTransformStep = undoTransformStep;
    _canUndoTransformStep = canUndoTransformStep;
    _beginTransformStep = beginTransformStep;
    notifySessionChanged();
  }

  void unbind(Object owner) {
    if (!identical(_owner, owner)) {
      return;
    }
    _owner = null;
    _hasSelection = null;
    _deselect = null;
    _closePolygon = null;
    _drawTurned = null;
    _dropTurned = null;
    _transformActive = null;
    _beginTransform = null;
    _cancelTransform = null;
    _applyRegion = null;
    _movePending = null;
    _floatsCaughtUp = null;
    _confirmPendingMove = null;
    _landPendingMoveThen = null;
    _transformValues = null;
    _editTransformValues = null;
    _editWarpPoint = null;
    _undoTransformStep = null;
    _canUndoTransformStep = null;
    _beginTransformStep = null;
    _flipTransform = null;
    _resetTransform = null;
    _canResetTransform = null;
    _applyTransform = null;
    _canApplyTransform = null;
    _canEditTransform = null;
    notifySessionChanged();
  }

  /// Coalesced, microtask-deferred change ping — safe to call from any
  /// phase (the layer mutates state inside builds and gesture handlers,
  /// where a synchronous notifyListeners could re-enter the build).
  void notifySessionChanged() => _sessionChanged.ask();

  late final _sessionChanged = OnceAMicrotask(() {
    if (!_disposed) {
      notifyListeners();
    }
  });

  /// ⚠️A ping can be on its way when the channel goes: the layer unbinds as
  /// it is let go of, and a viewer handed no channel lets go of its own
  /// (`MediaViewerTabHost.selection`) in the same unmount.
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    liveTransformValues.dispose();
    liveWarpPoints.dispose();
    super.dispose();
  }

  /// Adopts a committed region — the selection history command's
  /// execute/undo path (R11-⑧), and the layer's own commit path.
  ///
  /// The region lands here FIRST (so it holds even with no layer
  /// mounted — R28-S), then reaches the mounted layer so an open
  /// move/transform session can react.
  void applyRegion(CanvasSelectionRegion? region) {
    setRegion(region);
    _applyRegion?.call(region);
  }

  /// Whether a live selection exists.
  ///
  /// ↩️While true the arrow keys NUDGED the selection instead of flipping
  /// frames (Photoshop arbitration). 유저 2026-09-12: 「선택툴 선택한채로
  /// 화살표키누르면 그림 이동되는데 왜 멋대로 넣은거지? 기능부터 잔존코드 싹
  /// 삭제」 — the arrows walk the sheet whatever is selected, and the nudge
  /// is gone.
  bool get hasSelection => _hasSelection?.call() ?? false;

  /// Told that a hand is on this channel's selection — which makes it the
  /// one the app's verbs reach (`SelectionInHand`).
  VoidCallback? whenPressed;

  /// The wall of the canvas this channel's selection stands on, where it is
  /// not the cut's on screen: a sheet's paper, or the picture of it a
  /// selection was begun in.
  PasteboardWall Function()? itsWall;

  /// Records a region change as ONE undoable step. Set by the canvas
  /// panel (it owns the history manager); null applies changes directly.
  void Function(CanvasSelectionRegion? before, CanvasSelectionRegion? after)?
  regionHistoryRecorder;

  /// Ctrl+D. With a selection layer mounted it runs the layer's own
  /// deselect (which also ends any pending move session); with none —
  /// the brush is armed and the region is just showing its ants — the
  /// channel clears the region itself, through the same history recorder
  /// the layer uses. Ctrl+D never becomes a dead key just because the
  /// active tool is not a selection tool (R28-S).
  void deselect() {
    final layerDeselect = _deselect;
    if (layerDeselect != null) {
      layerDeselect();
      return;
    }
    final before = _document._shape?.region;
    if (before == null) {
      return;
    }
    final record = regionHistoryRecorder;
    if (record != null) {
      record(before, null);
      return;
    }
    setRegion(null);
  }

  /// 선택 반전 — 유저 2026-09-12 (I-23): 「선택반전기능. 내용은 선택되지
  /// 않은 부분을 선택함. 위치는 선택툴일때의 툴설정. 버튼.」 Selects what is
  /// NOT selected, out to [reach]'s wall of [pasteboard] — of [itsWall]
  /// where it stands on a canvas of its own.
  ///
  /// 🗣️TWO WALLS, ONE VERB (I-108, 유저 2026-10-18: 「용지 내에서만
  /// 작동하게하고싶을때의 방법이 필요하니 버튼 나눠서 용지 내 선택 반전, 용지
  /// 밖까지? 선택 반전 이렇게 버튼 두개로」). ↩️It reached the pasteboard's
  /// wall alone (I-23-Q1 「페이스트보드 벽까지」: 「선택도구로 사용할수있는
  /// 모든부분까지임」) — still [InvertReach.pasteboard], and its key's.
  ///
  /// ONE undo step, through [regionHistoryRecorder] like every selection
  /// change. An open box or a pending move lands FIRST, as its own entry:
  /// the inverse is of the selection that landing leaves, so one Ctrl+Z
  /// takes back the inverse and nothing else.
  ///
  /// ⚠️It reads [region], never [liveShape]: the move tool's implicit box
  /// is not a selection (F-108), and inverting it would invert something
  /// the user never chose. ⛔And it writes through [applyRegion], never a
  /// bare [setRegion] — the mounted layer has to hear it (see the note in
  /// `_adoptChannelRegion`).
  void invertSelection({
    required PasteboardWall pasteboard,
    required InvertReach reach,
  }) => landPendingMoveThen(() {
    final before = region;
    final after = CanvasSelectionRegion.invertedWithin(
      before,
      reach.wallOf(itsWall?.call() ?? pasteboard),
    );
    if (after == before) {
      return;
    }
    final record = regionHistoryRecorder;
    if (record != null) {
      record(before, after);
      return;
    }
    applyRegion(after);
  });

  /// Whether a free-transform session is open (Escape then cancels it, and
  /// 확정 answers with [applyTransform]).
  bool get transformActive => _transformActive?.call() ?? false;

  /// Ctrl+T: opens the free-transform box on the live selection.
  void beginTransform() => _beginTransform?.call();

  /// Escape: discards the open transform.
  void cancelTransform() => _cancelTransform?.call();

  /// Whether a TVP-style move session awaits its confirm (R16-①).
  bool get movePending => _movePending?.call() ?? false;

  /// Whether anything is open that a landing ends: the transform box, the
  /// move session it rides.
  bool get isOpen => transformActive || movePending;

  /// Whether every float the open box carries shows the resample its
  /// values ask for now ([FloatResamplePreview.caughtUp]), and the landing
  /// of where it is ([FloatLandsOn.landingCaughtUp]) — what a test
  /// waits for after a warp, rather than a time.
  @visibleForTesting
  bool get debugFloatsCaughtUp => _floatsCaughtUp?.call() ?? true;

  /// Lands the session — the open box, then the move it rides — as ONE undo
  /// entry, at once. Called by what has to land before it returns: the
  /// history manager's pre-undo/redo hook and a project switch. No-op
  /// without a session.
  void confirmPendingMove() => _confirmPendingMove?.call();

  /// Lands the session as 확정 lands it — behind the wait window where it
  /// lands on many cels — and then [then], once the window is down
  /// (🗣️F-615: every path that lands a session takes 확정's one door). A
  /// press lands this way; [confirmPendingMove] is for the hooks that have
  /// to land before they return. With no layer bound there is no session,
  /// and [then] follows at once.
  void landPendingMoveThen(VoidCallback then) {
    final land = _landPendingMoveThen;
    if (land == null) {
      then();
      return;
    }
    land(then);
  }

  /// The open transform box's values, or null when no box is up (the
  /// settings fields then show the identity).
  TransformValues? get transformValues => _transformValues?.call();

  /// 🚨★★★**THE SAME NUMBERS, LIVE — and a notifier so that only the DIGITS
  /// rebuild.**
  ///
  /// 🗣️유저 2026-09-18 (F-164): 「변형중에 툴도구의 X,Y값같은거 **실시간으로
  /// 바뀌게** 해주고. **무겁지 않을 구조로 패널리빌드하지말고 글자만 바꾸게**」.
  ///
  /// ⛔It is deliberately NOT a `notifyListeners` on this channel: that is
  /// how the settings panel already learns things, and it rebuilds the
  /// whole panel. A transform drag is a pointer-rate event, and the layer
  /// beside it learned this the hard way — 「a rebuild per pointer move on
  /// this layer is the R4 #3 hazard」 — which is why its own cursor band is
  /// a listenable the painter reads and not state anybody sets.
  ///
  /// ⚠️Same source as [transformValues], never a second computation: the
  /// layer publishes here with the value it would answer with.
  final ValueNotifier<TransformValues?> liveTransformValues =
      ValueNotifier<TransformValues?>(null);

  /// The layer publishing what the box is showing right now.
  ///
  /// ⚠️Nothing once the channel is gone: a layer on its way out says its
  /// box closed a frame later (it cannot speak from inside the unmount),
  /// and a viewer's own channel goes in that same unmount ([dispose]).
  void publishTransformValues(TransformValues? values) {
    if (_disposed) {
      return;
    }
    liveTransformValues.value = values;
  }

  /// Changes the open box's values (R17-U, the tool settings' numbers):
  /// [change] is handed what the box holds NOW and answers what it should
  /// hold. The layer opens a session if none is up, sets the affine, and
  /// shows the result on the float — Enter confirms, Escape reverts, as
  /// always.
  ///
  /// 🚨★★★**A WRITER NAMES THE ONE VALUE IT MEANS, AND RESTATES NONE.**
  /// ↩️This was `setTransformValues(tx, ty, rotationDegrees, scale)`: every
  /// write restated all four from the writer's own copy, and the scale it
  /// restated was ONE number. So a scrub on X after a 상하반전 put the
  /// picture back upright, and after a 좌우반전 clamped the −100% it had
  /// read to 1% (F-265 · F-256, measured 2026-10-06).
  ///
  /// ↩️The anchor had a verb of its own for exactly that reason, written
  /// down on 2026-09-22: folding it into the four 「would force every caller
  /// who only wanted to type an X to restate the anchor — and the version of
  /// that with a default would silently put the cross back in the middle」.
  /// That was true of every value, not only the anchor; with nothing to
  /// restate, the cross is written through this door like the rest.
  void editTransformValues(
    TransformValues Function(TransformValues now) change,
  ) => _editTransformValues?.call(change);

  /// The open box's warp points, live — [liveTransformValues]' other half,
  /// and a notifier for its reason: a point dragged on the canvas repaints
  /// its own two numbers and no row beside them. Null with no box up, or
  /// one whose mode holds no points; the list then shows each point at
  /// rest.
  ///
  /// 🗣️F-586 (유저 2026-11-12): 「다시말하지만 화면에서 조작하는건 설정쪽에서도
  /// 보여야함. 지금 중간 왼쪽아래 사각형 조작했는데 도구설정패널에서 바뀌는게
  /// 없는거 보고 확인함. 포인트별로 좌표 둔다거나」.
  final ValueNotifier<WarpPointsShown?> liveWarpPoints =
      ValueNotifier<WarpPointsShown?>(null);

  /// The layer publishing the points the box is showing right now — as
  /// [publishTransformValues] does its numbers, in the same breath.
  void publishWarpPoints(WarpPointsShown? points) {
    if (_disposed) {
      return;
    }
    liveWarpPoints.value = points;
  }

  /// Moves ONE of the open box's warp points — the [index]-th as
  /// [liveWarpPoints] lists them: [change] is handed where it stands now and
  /// answers where it should. The door [editTransformValues] is for the
  /// box's own numbers, with its law: a writer names the one point it
  /// means, and with no box open this opens one.
  void editWarpPoint(
    int index,
    CanvasPoint Function(CanvasPoint now) change,
  ) => _editWarpPoint?.call(index, change);

  /// Takes ONE operation back inside an open transform box.
  ///
  /// 🗣️유저 2026-09-20: 「**변형도구 사용시 변형에 대한 조작마다 언두로
  /// 기록**된단거야 … **확정하면 변형 하나로서의 언두만 작동**」.
  ///
  /// Returns false when there is nothing left to take — no box, or a box
  /// standing as it opened — and then undo means what it always means.
  /// ⛔Exactly [undoPolygonPoint]'s contract, because it is exactly the
  /// same question: 「is the key the user pressed about the thing they are
  /// in the middle of, or about the document?」
  bool undoTransformStep() => _undoTransformStep?.call() ?? false;

  /// Whether [undoTransformStep] would take an operation back — the
  /// question it answers by acting, asked without acting.
  bool get canUndoTransformStep => _canUndoTransformStep?.call() ?? false;

  /// Marks the start of an operation that is NOT a canvas gesture — a
  /// scrub on a tool-settings channel, or a typed value.
  ///
  /// ⚠️The canvas takes its own step when a drag begins, because it can
  /// see the press. A label scrub is one operation made of forty writes,
  /// and only the label knows where it started — so it says so.
  void beginTransformStep() => _beginTransformStep?.call();

  /// Mirrors the open box about its centre — a sign flip on one scale
  /// axis, not a new kind of transform. Works in every mode: 퍼스 and 메쉬
  /// carry their offsets through the same affine, so the warp mirrors with
  /// the picture instead of staying behind.
  ///
  /// With no box open this OPENS one, the way the numeric channels do.
  void flipTransform({required bool horizontal}) =>
      _flipTransform?.call(horizontal: horizontal);

  /// 리셋: every value, not just the numbers — the affine AND the
  /// perspective/mesh offsets (유저 확정 08-13: "리셋은 전부").
  void resetTransform() => _resetTransform?.call();

  /// Whether [resetTransform] would change anything — a button that asks is
  /// out where it would not (F-583) and lit where it would (I-176), as
  /// [canApplyTransform] is to 적용.
  bool get canResetTransform => _canResetTransform?.call() ?? false;

  /// 적용 — 확정 while a transform is in play (`ConfirmVerb`), so the tool
  /// settings button, the box's ✓ and Enter are one verb (유저 확정 08-13,
  /// and 09-24 confirm-button-Q2 「변형중이면 확정」):
  ///
  /// - the session holds changes → land it, one undo entry;
  /// - it holds none → **replay the last committed transform's values**
  ///   into the box, in whatever mode is armed now. It does NOT commit: the
  ///   recalled values land where they can be seen and adjusted, and a
  ///   second press applies them.
  void applyTransform() => _applyTransform?.call();

  /// Whether [applyTransform] has anything to do — the same answer the press
  /// acts on, so a button that asks is never lit for a no-op.
  bool get canApplyTransform => _canApplyTransform?.call() ?? false;

  /// Whether the transform tool would accept an edit right now.
  ///
  /// 유저 확정 08-13: picking the tool is always allowed even with an empty
  /// cel — the refusal moved from the tool switch to the edit itself, and
  /// it refuses QUIETLY (the controls go flat; no snackbar, because a
  /// snackbar per canvas tap on an empty layer is a nag, not an answer).
  bool get canEditTransform => _canEditTransform?.call() ?? false;

  /// The last committed transform PER MODE, replayed by [applyTransform]
  /// when there is nothing to commit.
  ///
  /// It lives HERE rather than in the canvas layer because the layer
  /// unmounts on every tool switch (R28-S) — a recall that forgets itself
  /// when you pick up the brush is not a recall.
  ///
  /// 🚨★★★KEYED BY MODE, 유저 2026-08-29: 「**툴마다 기억하는게 다름**:
  /// 일반변형 고른 상태로 엔터하면 직전 일반변형 값을 재현, 자유변형 고른
  /// 상태로 엔터하면 직전 자유변형을 재현」. One slot could only answer for
  /// whichever mode committed last, so arming 일반 and pressing Enter
  /// replayed a 퍼스 warp — or nothing, if the affine happened to be
  /// identity.
  ///
  /// ⛔THIS IS NOT THE AXIS 08-13 SETTLED. That day's 「전역 하나」 was about
  /// not keying the recall PER LAYER (「어떤 크기의 소재든 같은 값을
  /// 변형주도록」), and it still holds: no entry here is a layer's. Mode is a
  /// different question, and the user answered it separately.
  final Map<TransformMode, TransformRecall> transformRecalls =
      <TransformMode, TransformRecall>{};

  /// The recall the ARMED mode would replay, or null.
  TransformRecall? recallFor(TransformMode mode) => transformRecalls[mode];
}
