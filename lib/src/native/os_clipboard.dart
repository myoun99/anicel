import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/on_a_worker.dart';
import '../services/flutter_test_run.dart';
import '../services/media/dib_picture.dart';
import 'windows_clipboard.dart';

/// The OS's clipboard, as the app reads a PICTURE off it: whether one is
/// there, which of the clipboard's changes put it there, and the picture.
///
/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20):
/// 「윈도우에서 화면캡쳐해서 클립보드에 이미지 복사됫거나 하는등 os의
/// 클립보드의 이미지를 넣는 기능」. ⛔The app's own copies are not put
/// through it as text (관제, the same card): they stay the values they are
/// (`AppClipboard`).
///
/// It tells its listeners when the OS says the clipboard changed.
///
/// ⚠️Under `flutter test` there is nothing on it: what a test's gates say
/// would turn with whatever its machine's user copied last.
abstract class OsClipboard extends ChangeNotifier {
  static final OsClipboard _thisMachines = _ofThisMachine();

  /// This machine's.
  static OsClipboard get here => debugHere ?? _thisMachines;

  /// What stands in for this machine's in a test, or null.
  @visibleForTesting
  static OsClipboard? debugHere;

  static OsClipboard _ofThisMachine() => Platform.isWindows && !underFlutterTest
      ? WindowsOsClipboard()
      : _NoOsClipboard();

  /// The OS's number for what is on the clipboard now: another one after
  /// every copy, whichever program made it.
  int get change;

  /// Whether a picture is on it — asked without reading it.
  bool get hasPicture;

  /// The picture on it, as a PNG file's bytes. Throws [ClipboardGaveNoPicture]
  /// where it has none to give after all.
  Future<Uint8List> takePicture() async =>
      await readPicture() ?? (throw const ClipboardGaveNoPicture());

  /// The clipboard's number where what is on it is this app's own ([put]) —
  /// null where it put nothing yet.
  int? get ownChange => _ownChange;
  int? _ownChange;

  /// Puts [picture] on it for the other programs, in place of what is there.
  ///
  /// Nothing is said where the OS would not take it: the person copied it
  /// for this app, which has it.
  Future<void> put(StraightPicture picture) async =>
      _ownChange = await putPicture(picture) ?? _ownChange;

  /// [put]'s write: the clipboard's number for it, null where it took none.
  @protected
  Future<int?> putPicture(StraightPicture picture);

  /// [takePicture]'s read: null where there was none.
  @protected
  Future<Uint8List?> readPicture();
}

/// A picture's pixels: straight RGBA, top-down, row after row.
typedef StraightPicture = ({Uint8List rgba, int width, int height});

/// The OS's clipboard gave no picture, asked for the one it said it had: it
/// was copied over between the press and the read, or another program would
/// not let go of the clipboard.
class ClipboardGaveNoPicture implements Exception {
  const ClipboardGaveNoPicture();
}

/// Windows' clipboard: `user32` asked straight, and the runner saying when
/// it changed ([osClipboardChannel]).
class WindowsOsClipboard extends OsClipboard {
  WindowsOsClipboard() {
    ServicesBinding.instance.defaultBinaryMessenger.setMessageHandler(
      osClipboardChannel,
      (_) async {
        notifyListeners();
        return null;
      },
    );
  }

  @override
  int get change => windowsClipboardChange();

  @override
  bool get hasPicture => windowsClipboardHasPicture();

  @override
  Future<Uint8List?> readPicture() => onAWorker(
    () => switch (readWindowsClipboardPicture()) {
      null => null,
      (:final bytes, png: true) => bytes,
      (:final bytes, png: false) => pngOfDib(bytes),
    },
  );

  @override
  Future<int?> putPicture(StraightPicture picture) {
    final (:rgba, :width, :height) = picture;
    return onAWorker(
      () => putPictureOnWindowsClipboard(
        png: pngOfStraightRgba(rgba, width, height),
        dib: dibOverWhite(rgba, width, height),
      ),
    );
  }
}

/// Where the runner says the OS's clipboard changed, spelled again in
/// `windows/runner/flutter_window.cpp`.
const String osClipboardChannel = 'anicel/os_clipboard';

/// Where the app reads no picture off the OS's clipboard.
class _NoOsClipboard extends OsClipboard {
  @override
  int get change => 0;

  @override
  bool get hasPicture => false;

  @override
  Future<Uint8List?> readPicture() async => null;

  @override
  Future<int?> putPicture(StraightPicture picture) async => null;
}
