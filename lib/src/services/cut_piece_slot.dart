import 'package:flutter/foundation.dart';

import '../models/brush_stamp_image.dart';
import '../models/cut_piece.dart';
import '../native/engine_stamp_pictures.dart';

/// The one piece the cut tool is holding.
///
/// ONE slot, deliberately. The user's objection to the first design was that
/// cutting would grow the brush tip library every time; Photoshop, Clip
/// Studio and TVPaint all answer that the same way — the everyday piece is
/// transient and unnamed, and getting into a library is a separate explicit
/// command. TVPaint's `Tool History` is the counter-example that proves it:
/// it accumulates unnamed near-duplicates automatically and its own users
/// gave up on it as a store.
///
/// Lifetime (유저 확정 2026-08-12): the piece survives switching tools,
/// frames, cuts — and PROJECTS. "다른 프로젝트에 붙여넣고 싶을 수 있으니."
/// Only quitting the app loses it. So this must NOT be cleared alongside the
/// frame/layer clipboards on project load, and it must never hold a
/// reference into the project it came from — [CutPiece] is a raw pixel copy
/// for exactly that reason.
class CutPieceSlot extends ChangeNotifier {
  CutPieceSlot() {
    census.add(this);
  }

  CutPiece? _piece;

  CutPiece? get piece => _piece;

  bool get isEmpty => _piece == null;
  bool get isNotEmpty => _piece != null;

  /// What the held piece costs resident — as much of its picture as is here
  /// ([EngineStampPictures.bytesHere], asked without reading it, as every
  /// holder of a stamp counts one). A cut from the media viewer holds its
  /// source at full size (I-14), so this can be the largest single picture
  /// the app keeps.
  int get pieceBytes => switch (_piece) {
    final piece? => EngineStampPictures.bytesHere(piece.image),
    null => 0,
  };

  /// Every slot alive — one per app — for [allPieceBytes].
  static final Set<CutPieceSlot> census = <CutPieceSlot>{};

  /// What every held piece costs, read by the memory census directly.
  ///
  /// 🚨The slot is the APP's, shared by every open project (I-7), so it is
  /// counted once, the way the process-wide holders are
  /// (`StaticRaster.censusBytes`). It used to be PUSHED onto the session,
  /// the one thing the census could reach — with a session per tab that is
  /// one tab's row, or every tab's.
  static int get allPieceBytes {
    var total = 0;
    for (final slot in census) {
      total += slot.pieceBytes;
    }
    return total;
  }

  /// The picture of every held piece — counted on this row, so on no other
  /// (`EngineTileLedger.recordsHold`).
  static Iterable<BrushStampImage> get allPieces => [
    for (final slot in census) ?slot._piece?.image,
  ];

  @override
  void dispose() {
    census.remove(this);
    super.dispose();
  }

  /// Fills the slot, replacing whatever was held.
  ///
  /// Replacing is the whole of "cut again" (유저: "잘라내기 할 때마다 가지고
  /// 있는 찍기 팁 교체야") — there is no accumulate mode and no combine mode,
  /// because the cut drag makes no selection for a mode to combine WITH.
  ///
  /// ⛔ITS OWN BYTES, read ahead: the hand outlives the cel its piece was cut
  /// from, and a stamp the engine keeps is taken again off that cel on the
  /// next engine (`EngineStampPictures.lifted`) — holding the cel's every
  /// tile for as long as the piece lives. ↩️Read at the cut, waited for,
  /// till 2026-12-10 ([EngineStampPictures.readAhead] has why).
  void hold(CutPiece piece) {
    EngineStampPictures.readAhead(piece.image);
    _piece = piece;
    notifyListeners();
  }

  /// Re-poses the held piece. No-op when the slot is empty, so the settings
  /// panel can wire its knobs without null-guarding each one.
  void updatePose({bool? flipHorizontal, bool? flipVertical, int? scalePercent}) {
    final current = _piece;
    if (current == null) {
      return;
    }
    final next = current.copyWith(
      flipHorizontal: flipHorizontal,
      flipVertical: flipVertical,
      scalePercent: scalePercent,
    );
    if (next.flipHorizontal == current.flipHorizontal &&
        next.flipVertical == current.flipVertical &&
        next.scalePercent == current.scalePercent) {
      return;
    }
    _piece = next;
    notifyListeners();
  }

  /// Drops the pose, keeps the pixels — the Reset button.
  void resetPose() {
    final current = _piece;
    if (current == null || !current.isPosed) {
      return;
    }
    _piece = current.reset();
    notifyListeners();
  }

  /// Installed by the mounted canvas panel, which is the only thing that
  /// can reach a cel to write into. Null while no canvas is up.
  ///
  /// The same imperative-channel shape the selection commands already use:
  /// the tool settings panel and the canvas live in different subtrees, and
  /// threading a callback down and an action back up through both would be
  /// more wiring than a slot the canvas fills in.
  ///
  /// TS8: it takes no `behind` any more. 위/아래 was a COMPOSITE ORDER and
  /// the stamp has a blend mode now, so the panel that owns the pixels
  /// reads the order from there — one verb, and the two buttons that used
  /// to spell `color`/`behind` by hand became one.
  void Function()? pasteAtOriginHandler;

  /// True when a canvas is mounted AND something is held — what the paste
  /// button gates on.
  bool get canPasteAtOrigin => pasteAtOriginHandler != null && isNotEmpty;

  void pasteAtOrigin() => pasteAtOriginHandler?.call();

  /// Empties the slot. Nothing in the shipped UI calls this yet: the piece
  /// is meant to sit there until the next cut replaces it, and a stray
  /// "scrape an empty area" must NOT wipe it — the slot is a long-term
  /// holder, not a scratch buffer. Kept for tests and for a future explicit
  /// clear command.
  @visibleForTesting
  void clear() {
    if (_piece == null) {
      return;
    }
    _piece = null;
    notifyListeners();
  }
}
