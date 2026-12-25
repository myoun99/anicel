import '../../models/canvas_size.dart';
import '../../models/import/import_destination.dart';
import '../../models/layer_id.dart';
import '../../models/layer_mark.dart';

/// Where a placement lands, when a DROP decided it: a place in the ACTIVE
/// cut, or a NEW cut's place on the track — or, on a reference row, the
/// file it shows instead ([ReferenceSwapSpot], the one that lands without
/// the window).
///
/// "Where does this go" is two questions. Which cut — the active one or a
/// new one — is [ImportDestination], and the window asks it. Where in that
/// cut is this, and only a drop answers it: the place the file was let go
/// decides (유저 2026-09-11, 미디어 배치 라운드: 「떨어뜨린 자리가 곧 답」),
/// and the window shows that answer locked rather than asking again.
///
/// No spot at all is the import menu's answer: a new layer on top.
sealed class ImportLayerSpot {
  const ImportLayerSpot();

  /// Which cut the drop answered as well as where in it — or null when the
  /// drop left that question to the window, which then asks it.
  ///
  /// The ACTIVE cut for a place in the active cut's rows — a row's frames, a
  /// gap between its rows — and for an SE row's cell, whose sound lands on
  /// the track's SE rows and reads no destination at all (the answer there
  /// only keeps the window's Into column locked). A NEW cut for a place on
  /// the track's own frames ([NewCutSpot]). Either way the window shows the
  /// destination locked and the settings hold that one answer.
  ///
  /// ⚠️Null for the canvas ([AboveActiveLayerSpot]). Its first words were a
  /// DEFAULT, not an answer (「놓으면 활성 레이어 바로 위를 기본값으로 채운
  /// 배치 창이 열린다」), and 유저 2026-09-12: 「풀에서 캔버스에 배치시 새
  /// 레이어 고정이아니라 새 레이어/새 컷 고를수있게. 왜냐하면
  /// 스토리보드패널에서 캔버스에 떨굴때도 새 레이어 고정으로 되니까. 액티브
  /// 컷이 없는 상태에서 캔버스 떨구면 새 컷 고정이고, 있으면 새 레이어/새 컷
  /// 지정가능」.
  ImportDestination? get answeredDestination;

  /// The row whose cels the pictures become, where they make no row of their
  /// own: they are that row's pixels, so always baked, and nothing of a new
  /// row — its kind, its label — is asked. Null everywhere else.
  LayerId? get celsOf => null;

  /// Whether the pictures make no row of their own ([celsOf]) — the row they
  /// are cels of may be one that is not there yet ([CelsBesideSpot]).
  bool get makesNoRow => celsOf != null;

  /// Where the next file of the same drop lands once one [laid] frames
  /// here — one after another, in the pool's order (🗣️F-702-Q3 「고른 것
  /// 전부를 풀의 순서대로 이어 놓기」, Q9 「새 레이어 · 새 컷은 풀 순서대로
  /// 여럿」). A gap between rows is its own: the next new row goes into it
  /// under the last, so the first stands on top.
  ImportLayerSpot following(int laid) => this;
}

/// The files a drop of the pool carries, in the pool's order, and the one
/// the hand [held] among them — what a reference row takes alone
/// (🗣️F-702-Q9 「참조 행은 잡은 파일 하나」).
typedef DroppedFiles = ({String held, List<String> files});

/// Where a drop lands and the files that land there, in the pool's order.
typedef DropLanding = ({ImportLayerSpot spot, List<String> files});

/// What a drop of [dropped] lands as, each file asked where it lands alone
/// ([spotOf]): the files that land, in the pool's order (🗣️F-702-Q10
/// 「받을 수 있는 파일만 이어 놓고 나머지는 건너뜀」), and the drop's spot —
/// the first a file makes a row or a cut at, a sound's own rule
/// ([AboveActiveLayerSpot]) only where none does. Null where none lands.
DropLanding? landingOfEach(
  DroppedFiles dropped,
  ImportLayerSpot? Function(String path) spotOf,
) {
  ImportLayerSpot? spot;
  final files = <String>[];
  for (final path in dropped.files) {
    final at = spotOf(path);
    if (at == null) {
      continue;
    }
    if (spot == null || spot is AboveActiveLayerSpot) {
      spot = at;
    }
    files.add(path);
  }
  return spot == null ? null : (spot: spot, files: files);
}

/// A new layer directly above the active one — a drop on the canvas.
///
/// The slot is Add Layer's own (`newRowPlacementOn` — inside the active row
/// where it is a folder, F-492), not a second reading of "above".
final class AboveActiveLayerSpot extends ImportLayerSpot {
  const AboveActiveLayerSpot();

  @override
  ImportDestination? get answeredDestination => null;

  @override
  bool operator ==(Object other) => other is AboveActiveLayerSpot;

  @override
  int get hashCode => (AboveActiveLayerSpot).hashCode;
}

/// New frames on [layerId] from [frameIndex] on — a drop on a picture
/// row's frame area. Always baked: a row's cells are its own pixels, so
/// they cannot stay a reference to a file (08-14 「셀에 떨어뜨리면 항상
/// 굽기」, the same law).
final class RowFramesSpot extends ImportLayerSpot {
  const RowFramesSpot({required this.layerId, required this.frameIndex});

  final LayerId layerId;

  /// The cell the file was dropped on, zero-based.
  final int frameIndex;

  @override
  ImportDestination? get answeredDestination =>
      ImportDestination.activeCutLayer;

  @override
  LayerId get celsOf => layerId;

  @override
  RowFramesSpot following(int laid) =>
      RowFramesSpot(layerId: layerId, frameIndex: frameIndex + laid);

  @override
  bool operator ==(Object other) =>
      other is RowFramesSpot &&
      other.layerId == layerId &&
      other.frameIndex == frameIndex;

  @override
  int get hashCode => Object.hash(layerId, frameIndex);
}

/// The blank cels of [layerId] the pictures are the drawings of
/// (`rowOfTheBlankCelsOf`) — no drop's: what the import window answers first
/// for pictures of a row that is there and not drawn, and the row says.
final class BlankCelsSpot extends ImportLayerSpot {
  const BlankCelsSpot(this.layerId, {this.said = LayerMark.none});

  final LayerId layerId;

  /// The label the pictures' names say, which the row wears once they are its
  /// drawings, as one they came in as would — a sheet's row is born 원화, and
  /// these may be the LO (상담 2026-12-22).
  final LayerMark said;

  @override
  ImportDestination? get answeredDestination =>
      ImportDestination.activeCutLayer;

  @override
  LayerId get celsOf => layerId;
}

/// More cels of the row the pictures of [bringer] bring, coming in beside them
/// (`PiecesOfARow`) — no drop's, and nowhere to land yet: the row, called
/// [row], is there once they are in, and the pictures are frames of it then
/// ([RowFramesSpot]).
final class CelsBesideSpot extends ImportLayerSpot {
  const CelsBesideSpot(this.bringer, {required this.row});

  final String bringer;
  final String row;

  @override
  ImportDestination? get answeredDestination =>
      ImportDestination.activeCutLayer;

  @override
  bool get makesNoRow => true;
}

/// A SOUND let go on an SE row's empty cell: a new block on [layerId] from
/// [trackFrame] on, as long as the sound or up to the row's next block
/// (유저 2026-09-11, 미디어 배치 라운드: 「SE 행의 빈 칸 → 새 블록」) — on
/// the timeline's SE rows and on the storyboard's, between cuts too.
final class SeCellSpot extends ImportLayerSpot {
  const SeCellSpot({
    required this.layerId,
    required this.trackFrame,
    required this.shownCell,
  });

  final LayerId layerId;

  /// Where on the TRACK the block starts. The timeline works it out through
  /// the active cut's `TrackSeWindow` when it builds the spot; the
  /// storyboard's SE rows already speak track frames.
  final int trackFrame;

  /// The cell as the row showed it, zero-based — cut-local on the timeline,
  /// the track's own on the storyboard. The window's words read this.
  ///
  /// ⚠️Two fields because they are two questions. One `frameIndex` used to
  /// answer both, with the landing adding the active cut's start — which a
  /// cell between cuts has no cut to add.
  final int shownCell;

  @override
  ImportDestination? get answeredDestination =>
      ImportDestination.activeCutLayer;

  @override
  SeCellSpot following(int laid) => SeCellSpot(
    layerId: layerId,
    trackFrame: trackFrame + laid,
    shownCell: shownCell + laid,
  );

  @override
  bool operator ==(Object other) =>
      other is SeCellSpot &&
      other.layerId == layerId &&
      other.trackFrame == trackFrame &&
      other.shownCell == shownCell;

  @override
  int get hashCode => Object.hash(SeCellSpot, layerId, trackFrame, shownCell);
}

/// A file let go on a REFERENCE row's frame area: the row shows that file
/// instead of the one it pointed at — its name, its transform and its
/// frames stay (I-47, 유저 2026-09-25: 「기존의 트랜스폼값같은거
/// 안건들이고 진짜 참조대상만 변경하는느낌」; `referenceSwapFor` says which
/// rows take which files).
///
/// 🚨THE ONE SPOT THAT LANDS WITHOUT THE WINDOW (Q1 2026-09-27: 「창 없이
/// 바로 바꾼다 (언두 하나)」). Every other drop fills the placement window's
/// answers and the window asks them; a swap keeps every answer the row
/// already gave, so there is nothing left to ask.
final class ReferenceSwapSpot extends ImportLayerSpot {
  const ReferenceSwapSpot(this.layerId);

  final LayerId layerId;

  @override
  ImportDestination? get answeredDestination =>
      ImportDestination.activeCutLayer;

  @override
  bool operator ==(Object other) =>
      other is ReferenceSwapSpot && other.layerId == layerId;

  @override
  int get hashCode => Object.hash(ReferenceSwapSpot, layerId);
}

/// A new layer at the top of what the folder [folderId] holds — one an import
/// made for a bundle's rows (I-233). No drop lands here.
final class InFolderSpot extends ImportLayerSpot {
  const InFolderSpot(this.folderId);

  final LayerId folderId;

  @override
  ImportDestination? get answeredDestination =>
      ImportDestination.activeCutLayer;

  @override
  bool operator ==(Object other) =>
      other is InFolderSpot && other.folderId == folderId;

  @override
  int get hashCode => Object.hash(InFolderSpot, folderId);
}

/// A new layer at a gap between two rows of the layer area — where the
/// rail's own caret showed the line (유저 2026-09-11, 미디어 배치 라운드:
/// 「레이어 영역(가로선) → 새 레이어」). [insertionIndex] is the model index
/// that line named; `newRowPlacement` still says which folder the row
/// joins, as it does for every new row.
final class LayerSlotSpot extends ImportLayerSpot {
  const LayerSlotSpot(this.insertionIndex);

  final int insertionIndex;

  @override
  ImportDestination? get answeredDestination =>
      ImportDestination.activeCutLayer;

  @override
  bool operator ==(Object other) =>
      other is LayerSlotSpot && other.insertionIndex == insertionIndex;

  @override
  int get hashCode => Object.hash(LayerSlotSpot, insertionIndex);
}

/// A NEW cut on the active track, where Create Cut would put one at the
/// frame the drop stood on — a drop on the storyboard's frame area (유저
/// 2026-09-12: 「타임라인이랑 같은 법으로 프레임영역에 떨구면 프레임 블록
/// 만들듯이 컷 만들어지도록」). The place is Create Cut's own arithmetic
/// asked at that frame (`CutPlacement.cutCreationPlanAt`), not a second rule
/// for where a cut goes.
final class NewCutSpot extends ImportLayerSpot {
  const NewCutSpot({required this.index, required this.leadingGapFrames});

  /// The slot the new cut takes in the track's cut sequence.
  final int index;

  /// The walk-in distance into the gap the drop stood in — 0 on a cut.
  final int leadingGapFrames;

  @override
  ImportDestination? get answeredDestination => ImportDestination.newCut;

  /// The slot after the cut laid, right against it.
  @override
  NewCutSpot following(int laid) =>
      NewCutSpot(index: index + 1, leadingGapFrames: 0);

  @override
  bool operator ==(Object other) =>
      other is NewCutSpot &&
      other.index == index &&
      other.leadingGapFrames == leadingGapFrames;

  @override
  int get hashCode => Object.hash(NewCutSpot, index, leadingGapFrames);
}

/// A NEW cut made at [size], whatever the size of the file that makes it: a
/// bundle's, which is its cels' and not its first file's
/// (`sizeOfABundlesCut`). No drop lands here.
final class NewCutOfASizeSpot extends ImportLayerSpot {
  const NewCutOfASizeSpot(this.size, {this.at});

  final CanvasSize size;

  /// Where a drop put the files — null, where a new cut goes of itself.
  final ImportLayerSpot? at;

  @override
  ImportDestination? get answeredDestination => ImportDestination.newCut;

  @override
  bool operator ==(Object other) =>
      other is NewCutOfASizeSpot && other.size == size && other.at == at;

  @override
  int get hashCode => Object.hash(NewCutOfASizeSpot, size, at);
}
