import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// The analyzer's public door takes no store.
// ignore: implementation_imports
import 'package:analyzer/src/dart/analysis/byte_store.dart';

/// What the analyzer built in the runs before this one, in ONE file, read
/// whole as this opens and written whole by [keep].
///
/// ⚖️Not the analyzer's own `FileByteStore` (2027-01-02, 🔬the scan of the
/// lib's types on the main PC): that is a file for each of five thousand
/// things, which a cold disk took 96 s to open, and it writes them behind
/// the caller's back — a run that ended took the unwritten with it, and the
/// next built them again for eight minutes.
///
/// Two runs that end together leave the later one's file, and the other's
/// news is built again: nothing here is the only copy of anything.
class WhatTheAnalyzerBuilt implements ByteStore {
  WhatTheAnalyzerBuilt(this.file, {required this.most}) {
    _read();
  }

  final File file;

  /// The bytes the file holds at most. What this run asked for stays, and
  /// what it did not ask for goes first.
  final int most;

  final Map<String, Uint8List> _held = {};
  final Set<String> _asked = {};

  @override
  Uint8List? get(String key) {
    final bytes = _held[key];
    if (bytes != null) _asked.add(key);
    return bytes;
  }

  @override
  Uint8List putGet(String key, Uint8List bytes) {
    _asked.add(key);
    return _held[key] = bytes;
  }

  @override
  void release(Iterable<String> keys) {}

  /// Writes what is held beside the file and lays it in its place.
  void keep() {
    final out = BytesBuilder(copy: false)..add(_mark);
    void lay(String key) {
      final name = utf8.encode(key);
      final bytes = _held[key]!;
      if (out.length + 8 + name.length + bytes.length > most) return;
      out
        ..add(_number(name.length))
        ..add(name)
        ..add(_number(bytes.length))
        ..add(bytes);
    }

    _asked.forEach(lay);
    _held.keys.where((key) => !_asked.contains(key)).forEach(lay);
    file.parent.createSync(recursive: true);
    File('${file.path}.$pid')
      ..writeAsBytesSync(out.takeBytes())
      ..renameSync(file.path);
  }

  /// A file that is not there, or is not one of these to its end, holds
  /// nothing.
  void _read() {
    try {
      final all = file.readAsBytesSync();
      final numbers = ByteData.sublistView(all);
      if (String.fromCharCodes(all, 0, _mark.length) != _markWord) return;
      for (var at = _mark.length; at < all.length;) {
        final name = numbers.getUint32(at);
        final key = utf8.decode(Uint8List.sublistView(all, at += 4, at += name));
        final length = numbers.getUint32(at);
        _held[key] = Uint8List.sublistView(all, at += 4, at += length);
      }
    } on FileSystemException {
      // None kept yet.
    } on Object {
      _held.clear();
    }
  }

  static const _markWord = 'anicel analyzer 1\n';
  static final _mark = utf8.encode(_markWord);

  static Uint8List _number(int n) =>
      (ByteData(4)..setUint32(0, n)).buffer.asUint8List();
}
