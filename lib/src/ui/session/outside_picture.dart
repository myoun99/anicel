import '../../native/os_clipboard.dart';

/// The picture another program put on the OS's clipboard, as one of the
/// app's hands holds it: in hand until that hand takes a copy of the app's
/// own ([letGo]), and again once something is copied elsewhere after it.
///
/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20):
/// 「판단 알아서 클튜기준으로」 — 🔬Clip Studio Paint pastes whichever was
/// copied last, outside it or in it. Which came last is the OS's own number
/// for the clipboard ([OsClipboard.change]), never what stands on it: the
/// same picture copied again is a later copy.
///
/// ⚠️A hand's own: the pill's copy and 픽셀 복사 let nothing of each other's
/// go (`PixelBoard`), so each says for itself what it copied last.
class OutsidePicture {
  /// The clipboard's number when this hand last took a copy of the app's —
  /// null until it has: what was copied before the app started is the last
  /// copy there is.
  int? _letGoAt;

  /// ⚠️Never the app's own picture, which it put there for the others
  /// (`OutgoingPicture`): the hands hold their copies themselves.
  bool get inHand {
    final clipboard = OsClipboard.here;
    return clipboard.hasPicture &&
        clipboard.change != _letGoAt &&
        clipboard.change != clipboard.ownChange;
  }

  void letGo() => _letGoAt = OsClipboard.here.change;
}
