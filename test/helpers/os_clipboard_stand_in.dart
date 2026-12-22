import 'dart:typed_data';

import 'package:anicel/src/native/os_clipboard.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the OS's clipboard while a test runs — empty, and told
/// what another program copies onto it.
OsClipboardStandIn standInForTheOsClipboard() {
  final clipboard = OsClipboardStandIn();
  OsClipboard.debugHere = clipboard;
  addTearDown(() => OsClipboard.debugHere = null);
  return clipboard;
}

class OsClipboardStandIn extends OsClipboard {
  Uint8List? _picture;

  /// Whether the clipboard gives nothing when it is asked for the picture it
  /// says it has.
  bool letsGoOfNothing = false;

  @override
  int change = 7;

  @override
  bool get hasPicture => _picture != null;

  /// Another program copies a picture — its PNG file's bytes.
  void copiedElsewhere(Uint8List picture) => _take(picture);

  /// Another program copies something that is no picture.
  void textCopiedElsewhere() => _take(null);

  void _take(Uint8List? picture) {
    _picture = picture;
    change += 1;
    notifyListeners();
  }

  /// What this app put on it last, for the others.
  StraightPicture? givenOut;

  /// What the clipboard waits for before it takes what it is given.
  Future<void>? takesAfter;

  @override
  Future<int?> putPicture(StraightPicture picture) async {
    await takesAfter;
    givenOut = picture;
    _take(Uint8List(1));
    return change;
  }

  @override
  Future<Uint8List?> readPicture() async => letsGoOfNothing ? null : _picture;
}
