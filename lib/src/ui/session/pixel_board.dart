import 'package:flutter/foundation.dart';

import '../../models/bitmap_surface.dart';
import '../../models/cut_piece.dart';
import '../../native/engine_stamp_pictures.dart';
import 'outgoing_copy.dart';
import 'outside_picture.dart';
import 'pixel_clip.dart';

/// 픽셀 복사's board (I-55): the pixels the last 픽셀 복사 — or 픽셀 잘라내기
/// (I-90) — read, at the cel coordinates they were read from.
///
/// 🗣️유저 2026-10-01: 「이렇게 복사한건 커서 프리뷰로 등록하는게아니야. 프레임
/// 복사처럼 클립보드로 내부에서 들고있는느낌? 다만 프레임 복사랑 같은
/// 클립보드 기억하는게아니야 … 픽셀복사는 독립적인 기억영역」 — so a board of
/// its own on the app's clipboard, beside the frame and layer boards, and
/// ⛔NOT the cut tool's slot either: 「픽셀복사/붙여넣기랑 잘라내기도구의
/// 전체잘라내기는 로직적으론 비슷한거 사용할지라도 다른 버튼인건 인지」. The
/// two share the read (`PixelVerbs._standingCut`) and nothing they hold.
///
/// 🗣️유저 2027-01-01: 「일단 한장만 따로들고 나머지 원래그림 가리키는게 전혀
/// 통일안되서 별로고, 복사한 당시를 따로 드는게 직관적인 복사라고
/// 생각하는데」 — so every piece is held ONE way, however many were picked:
/// as the tiles its cel was made of when it was copied. They are values,
/// written by nothing after, and the board's for as long as it holds them
/// (`BrushFrameStore.pictureForACopy`): the cel drawn over, cleared, its
/// row, cut or project gone, a paste lays what was copied. ⛔Not its own
/// bytes beside them: 🧮a range of 200 pictures 2500 × 1800 px is 3.6 GB,
/// where the tiles are mostly the cels' own. ↩️The one piece a copy took
/// held its bytes till then.
///
/// Pasting leaves it full (유저 2026-08-12: 「붙여넣는다고 들고있는거
/// 삭제시키지않음 … 여기 붙여넣고 저기 또 붙여넣고」).
class PixelBoard extends ChangeNotifier {
  PixelBoard(this._outgoing);

  final OutgoingCopy _outgoing;

  PixelClip? _clip;
  CutPiece? _forOthers;
  List<BitmapSurface> _heldOf = const [];

  /// What a pixel paste lays.
  PixelClip? get clip => _clip;

  /// The piece of it the other programs are given, which take one picture:
  /// the cel's stood on, where it was copied.
  CutPiece? get piece => _forOthers;

  /// The picture copied elsewhere, where that came after this board's last
  /// copy: what a pixel paste lays then, in place of [clip].
  final OutsidePicture outside = OutsidePicture();

  /// The pictures its pieces are of, by value — what the memory census
  /// weighs (`AppClipboard.heldPictures`).
  Iterable<BitmapSurface> get heldPictures => _heldOf;

  /// Replaces what the board holds — the whole of 「copy again」. [of] is the
  /// pictures its pieces were read off, which each is taken off again as it
  /// is laid.
  void hold(
    PixelClip clip, {
    required CutPiece forOthers,
    required Iterable<BitmapSurface> of,
  }) {
    _clip = clip;
    _forOthers = forOthers;
    _heldOf = of.toList();
    for (final piece in clip.pieces) {
      EngineStampPictures.letGo(piece.image);
    }
    outside.letGo();
    _outgoing.copied(picture: () async => forOthers.image);
    notifyListeners();
  }

  /// What the held pieces cost resident beside [heldPictures] — as much of
  /// their picture as is here ([EngineStampPictures.bytesHere]). ↩️Till
  /// 2026-12-02 it asked the picture for its bytes, and so read back from
  /// the engine what it counted (F-627).
  int get heldBytes => (_clip?.pieces ?? const <CutPiece>{}).fold(
    0,
    (sum, piece) => sum + EngineStampPictures.bytesHere(piece.image),
  );
}
