import 'dart:async';

import '../native/screen_texture.dart' show ScreenTexture;
import 'engine_screen_texture.dart';

/// The texture a screen's picture is seen through ([now]): the screen's
/// own ([own]) once that shows a frame of the screen's ([ownUp]), and till
/// then the picture it stands on — the canvas's that another screen left
/// up ([PicturesLeftUp]), taken as its own texture where that is the one
/// it would open ([takeWhatIsLeftUp]) or stood on beside it ([stoodOn]),
/// or the texture the screen grew past ([standOn]).
///
/// ↩️Its screen's box kept all of this itself till 2026-12-01
/// (`_RenderFrameScreen`, frame_picture_view.dart): which texture is
/// stood on, beside where a frame stands and what a paint draws.
final class PictureSeenThrough {
  PictureSeenThrough(this.own);

  /// The screen's own texture.
  final EngineScreenTexture own;

  /// Where the canvas's picture is left up and taken — the screen's where
  /// its picture is the canvas's own, on its paper ([PicturesLeftUp]).
  PicturesLeftUp? leftUp;

  /// What is stood on till the screen has put a picture up: the canvas's
  /// that another screen left up ([PicturesLeftUp]), or the texture the
  /// screen grew past ([standOn]).
  ScreenTexture? _standIn;

  /// The texture the screen took over from the one before it
  /// ([EngineScreenTexture.took]), and the number of the last frame asked
  /// of it till then ([ScreenTexture.askedLast]): a frame up on it by that
  /// number or one before is the picture left up, not the screen's own
  /// ([ownUp]). ⛔By the number, not by what the frame was drawn for: a
  /// frame the screen before it had asked for and the GPU had not finished
  /// goes up after the taking, and is no more this screen's. It is of that
  /// texture alone ([ownUp] asks which is open): one opened after — the
  /// screen grown past it, another engine's — is this screen's from its
  /// first frame.
  ({ScreenTexture texture, int through})? _tookOver;

  /// Whether the screen's own texture shows a frame of the screen's.
  bool get ownUp {
    final texture = own.texture;
    if (texture == null || !texture.showsAFrame) {
      return false;
    }
    final tookOver = _tookOver;
    return tookOver == null ||
        !identical(tookOver.texture, texture) ||
        texture.shownAsked > tookOver.through;
  }

  /// The screen's own texture, where what is up on it is still the picture
  /// the screen before it left ([_tookOver]): stood on as one left up
  /// beside it is ([_standIn]).
  ScreenTexture? get _leftOnOwn {
    final texture = own.texture;
    return texture != null && texture.showsAFrame && !ownUp ? texture : null;
  }

  /// Whether the screen stands on a picture it did not put up.
  bool get standsIn => _standIn != null || _leftOnOwn != null;

  /// The texture the screen's picture is seen through now: its own once it
  /// has put one up, else the picture it stands in on.
  ScreenTexture? get now => ownUp ? own.texture : _standIn ?? own.texture;

  /// The canvas's picture left up this frame ([PicturesLeftUp]) is this
  /// screen's, where it has neither a texture nor a picture to stand on:
  /// its own texture where it is the one it would open
  /// ([EngineScreenTexture.took]) — nothing is opened then —, else what it
  /// stands on till its own shows a frame ([_standIn]). Whether one was
  /// taken.
  bool takeWhatIsLeftUp() {
    if (own.texture != null || _standIn != null) {
      return false;
    }
    final left = leftUp?.take();
    if (left == null) {
      return false;
    }
    if (own.took(left)) {
      _tookOver = (texture: left, through: left.askedLast);
    } else {
      _standIn = left;
    }
    return true;
  }

  /// The picture stood on at a paint, the screen's own not up — on the
  /// texture it took over ([_leftOnOwn]), or on one beside its own; null
  /// where there is none.
  ScreenTexture? stoodOn() =>
      // The last: one left after the screen was sized, its own texture
      // still to come.
      _standIn ?? _leftOnOwn ?? (_standIn = leftUp?.take());

  /// [outgrown] — the texture the screen's picture was seen through, which
  /// it has grown past — stands in till the one opened in its place shows
  /// a frame ([_standIn]): that one shows nothing till then.
  void standOn(ScreenTexture outgrown) {
    final standIn = _standIn;
    _standIn = outgrown;
    unawaited(standIn?.free());
  }

  /// Frees the picture stood on beside the screen's own; whether there was
  /// one.
  bool letGoOfTheStandIn() {
    final standIn = _standIn;
    if (standIn == null) {
      return false;
    }
    _standIn = null;
    unawaited(standIn.free());
    return true;
  }

  /// Lets go of the screen — what it shows left up for the screen that
  /// takes its place, where its picture is the canvas's own
  /// ([PicturesLeftUp]).
  void leaveWhatIsUp() {
    final leftUp = this.leftUp;
    final standIn = _standIn;
    _standIn = null;
    if (leftUp == null) {
      own.stop();
      unawaited(standIn?.free());
      return;
    }
    final kept = own.stopLeavingItsFrame();
    if (kept != null) {
      unawaited(standIn?.free());
    }
    final left = kept ?? standIn;
    if (left != null) {
      leftUp.left(left);
    }
  }
}
