import 'dart:typed_data';

import '../../core/on_a_worker.dart';
import '../../core/turns.dart';
import '../../models/bitmap_tile.dart' show inkBoundsIn;
import '../../models/brush_stamp_image.dart';
import '../../native/engine_stamp_pictures.dart';
import '../../native/os_clipboard.dart';
import '../../services/media/viewer_document.dart' show cropStraightRgba;

/// The picture of the app's last copy, put on the OS's clipboard for the
/// other programs — a cel's, or the pixels 픽셀 복사 read.
///
/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20:
/// 「판단 알아서 클튜기준으로」) — 🔬Clip Studio Paint puts what it copies on
/// the OS's clipboard as a picture, beside its own. ⛔Never read back as a
/// copy of the app's: that stays the value it is (`AppClipboard`).
///
/// As large as it is drawn ([_drawnPartOf]), as that program's is.
///
/// ★PUT THERE AS THE APP LEAVES THE FRONT ([putOut]), not as it is copied:
/// no other program asks before that, a copy is taken many times a minute
/// while animating, and a cel's PNG is read off the GPU and deflated. ⛔Not
/// made as it is pasted: Windows asks for that inside a window message it
/// waits on, and Dart has no picture to hand it there without stopping the
/// app.
class OutgoingPicture {
  _Copy? _copied;

  /// One goes out at a time: a copy taken while the one before it is on its
  /// way out goes after it, and stays there.
  final Turns _out = Turns(1);

  /// The app took a copy: [picture] makes the picture of it — null where it
  /// shows none, and then nothing of it goes out.
  void copied(Future<BrushStampImage?> Function()? picture) =>
      _copied = picture == null
      ? null
      : _Copy(OsClipboard.here.change, picture);

  /// Puts the last copy's picture on the OS's clipboard — once, and not
  /// where something was copied elsewhere after it: whichever came last is
  /// what the OS's clipboard holds.
  Future<void> putOut() => _out.run(() async {
    final copied = _copied;
    if (copied == null) {
      return;
    }
    final stamp = await copied.picture();
    final drawn = stamp == null ? null : await _drawnPartOf(stamp);
    final clipboard = OsClipboard.here;
    final stillLast =
        clipboard.change == copied.change ||
        clipboard.change == clipboard.ownChange;
    if (stillLast && drawn != null) {
      await clipboard.put(drawn);
    }
    if (identical(_copied, copied)) {
      _copied = null;
    }
  });
}

/// A copy the app took: the OS clipboard's number then, and what makes its
/// picture. ⛔Not a record: whether the last one is still this one is a
/// question of identity, and a record has none to ask (AOT).
final class _Copy {
  _Copy(this.change, this.picture);

  final int change;
  final Future<BrushStampImage?> Function() picture;
}

/// [stamp]'s picture cut to its ink — null where it has none.
Future<StraightPicture?> _drawnPartOf(BrushStampImage stamp) async {
  final rgba = await EngineStampPictures.rgbaOnceTold(stamp);
  final (:width, :height) = (width: stamp.width, height: stamp.height);
  return onAWorker(() => _cutToInk(rgba, width, height));
}

StraightPicture? _cutToInk(Uint8List rgba, int width, int height) {
  final ink = inkBoundsIn(rgba, width: width, height: height);
  if (ink == null) {
    return null;
  }
  final box = (
    left: ink.left,
    top: ink.top,
    width: ink.rightExclusive - ink.left,
    height: ink.bottomExclusive - ink.top,
  );
  return (
    rgba: cropStraightRgba(rgba, sourceWidth: width, box: box),
    width: box.width,
    height: box.height,
  );
}
