import 'package:flutter/foundation.dart';

import '../../models/cut_piece.dart';
import '../../native/engine_stamp_pictures.dart';
import 'outgoing_copy.dart';
import 'outside_picture.dart';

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
/// Pasting leaves it full (유저 2026-08-12: 「붙여넣는다고 들고있는거
/// 삭제시키지않음 … 여기 붙여넣고 저기 또 붙여넣고」).
class PixelBoard extends ChangeNotifier {
  PixelBoard(this._outgoing);

  final OutgoingCopy _outgoing;

  CutPiece? _piece;

  CutPiece? get piece => _piece;

  /// The picture copied elsewhere, where that came after this board's last
  /// copy: what a pixel paste lays then, in place of [piece].
  final OutsidePicture outside = OutsidePicture();

  /// Replaces what the board holds — the whole of 「copy again」.
  void hold(CutPiece piece) {
    _piece = piece;
    outside.letGo();
    _outgoing.copied(picture: () async => piece.image);
    notifyListeners();
  }

  /// What the held pixels cost resident — as much of their picture as is
  /// here ([EngineStampPictures.bytesHere]). ↩️Till 2026-12-02 it asked
  /// the picture for its bytes, and so read back from the engine what it
  /// counted (F-627).
  int get heldBytes => switch (_piece) {
    final piece? => EngineStampPictures.bytesHere(piece.image),
    null => 0,
  };
}
