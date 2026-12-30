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
  String? _words;

  /// Whether the clipboard gives nothing when it is asked for the picture it
  /// says it has.
  bool letsGoOfNothing = false;

  @override
  int change = 7;

  @override
  bool get hasPicture => _picture != null;

  @override
  bool get hasWords => _words != null;

  /// Another program copies a picture — its PNG file's bytes — and [words]
  /// beside it, as a browser does the picture's address.
  void copiedElsewhere(Uint8List picture, {String? words}) =>
      _take(picture, words: words);

  /// Another program copies a text.
  void textCopiedElsewhere([String text = 'nothing of the app\'s']) =>
      _take(null, words: text);

  /// Another program copies what is neither.
  void otherCopiedElsewhere() => _take(null);

  void _take(Uint8List? picture, {String? words}) {
    _picture = picture;
    _words = words;
    change += 1;
    notifyListeners();
  }

  /// What this app put on it last, for the others.
  StraightPicture? givenOut;

  /// The words this app put on it last, for the others.
  String? wordsGivenOut;

  /// How often its text was read.
  int timesRead = 0;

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

  @override
  Future<int?> writeWords(String words) async {
    wordsGivenOut = words;
    _take(null, words: words);
    return change;
  }

  @override
  Future<String?> readWords() async {
    timesRead += 1;
    return letsGoOfNothing ? null : _words;
  }
}
