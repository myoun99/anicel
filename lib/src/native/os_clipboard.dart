import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/on_a_worker.dart';
import '../services/flutter_test_run.dart';
import '../services/media/dib_picture.dart';
import 'windows_clipboard.dart';

/// The OS's clipboard, as the app reads a PICTURE off it, or WORDS: whether
/// one is there, which of the clipboard's changes put it there, and it.
///
/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20):
/// 「윈도우에서 화면캡쳐해서 클립보드에 이미지 복사됫거나 하는등 os의
/// 클립보드의 이미지를 넣는 기능」. ⛔A paste in the app goes by no text of
/// its own copies (관제, the same card): they stay the values they are
/// (`AppClipboard`). As words they go to another person's
/// (`copy_in_words.dart`).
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

  static OsClipboard _ofThisMachine() => underFlutterTest
      ? _NoOsClipboard()
      : Platform.isWindows
      ? WindowsOsClipboard()
      : RunnerOsClipboard();

  /// The OS's number for what is on the clipboard now: another one after
  /// every copy, whichever program made it.
  int get change;

  /// Whether a picture is on it — asked without reading it.
  bool get hasPicture;

  /// Whether text is on it — asked without reading it.
  bool get hasWords;

  /// The text on it, or null: there is none, or the person would not let the
  /// app read it.
  Future<String?> readWords() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;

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
  Future<void> put(StraightPicture picture) => _knownAsOwn(putPicture(picture));

  /// Puts [words] on it so.
  Future<void> putWords(String words) => _knownAsOwn(writeWords(words));

  Future<void> _knownAsOwn(Future<int?> put) async {
    final change = await put;
    if (change != null) {
      _ownChange = change;
      // The OS may have told of it before its number was known here: whose
      // it is, is news too.
      notifyListeners();
    }
  }

  /// [put]'s write: the clipboard's number for it, null where it took none.
  @protected
  Future<int?> putPicture(StraightPicture picture);

  /// [putWords]' write: the clipboard's number for it.
  @protected
  Future<int?> writeWords(String words) async {
    await Clipboard.setData(ClipboardData(text: words));
    return change;
  }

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
  bool get hasWords => windowsClipboardHasWords();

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

/// The clipboard of the OSes whose runner speaks for it — the Mac, the iPad,
/// Android, Linux. Asked of each: `state`, the clipboard's number, whether a
/// picture is on it and whether `words` are; `read`, the picture as a PNG
/// file's bytes;
/// `put`, such bytes onto it, answered with the `state` after. Each says
/// `changed`, with its `state`, as the app comes to the front and as it
/// hears of a copy.
///
/// ⚠️What stands here is what the runner said last: a gate is answered at
/// once, and the runner is a message away.
///
/// ⛔`state` never READS the clipboard: the iPad asks the person before an
/// app may, and Android tells them one did — that is a paste's to bring on.
class RunnerOsClipboard extends OsClipboard {
  RunnerOsClipboard() {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        _heard(call.arguments);
      }
    });
    unawaited(_ask());
  }

  static const channel = MethodChannel(osClipboardChannel);

  int _change = 0;
  bool _hasPicture = false;
  bool _hasWords = false;

  Future<void> _ask() async {
    try {
      _heard(await channel.invokeMethod<Object>('state'));
    } on MissingPluginException {
      // A runner that says nothing has none.
    }
  }

  void _heard(Object? state) {
    if (state case {
      'change': final int change,
      'picture': final bool picture,
      'words': final bool words,
    } when (change, picture, words) != (_change, _hasPicture, _hasWords)) {
      _change = change;
      _hasPicture = picture;
      _hasWords = words;
      notifyListeners();
    }
  }

  @override
  int get change => _change;

  @override
  bool get hasPicture => _hasPicture;

  @override
  bool get hasWords => _hasWords;

  @override
  Future<Uint8List?> readPicture() => channel.invokeMethod<Uint8List>('read');

  @override
  Future<int?> putPicture(StraightPicture picture) async {
    final (:rgba, :width, :height) = picture;
    final png = await onAWorker(() => pngOfStraightRgba(rgba, width, height));
    final state = await channel.invokeMethod<Object>('put', png);
    _heard(state);
    return state == null ? null : _change;
  }

  /// ⚠️Where a runner numbers it only later — Linux as GTK tells of it,
  /// Android as the app has the front again — it is taken for a copy made
  /// elsewhere, and read back as what it is: this very copy.
  @override
  Future<int?> writeWords(String words) async {
    await super.writeWords(words);
    await _ask();
    return _change;
  }
}

/// Where the runner speaks of the OS's clipboard, spelled again in each:
/// Windows' says only that it changed ([WindowsOsClipboard]), the others all
/// there is to say ([RunnerOsClipboard]).
const String osClipboardChannel = 'anicel/os_clipboard';

/// Where the app reads no picture off the OS's clipboard.
class _NoOsClipboard extends OsClipboard {
  @override
  int get change => 0;

  @override
  bool get hasPicture => false;

  @override
  bool get hasWords => false;

  @override
  Future<Uint8List?> readPicture() async => null;

  @override
  Future<int?> putPicture(StraightPicture picture) async => null;
}
