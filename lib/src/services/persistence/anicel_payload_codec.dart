import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../native/native_scratch.dart' show withNativeBytes;
import '../../native/qa_cel_compressor.dart';
import 'zstd_payload.dart';

/// Which compressor wrote a payload.
///
/// 🚨★★★**deflate is the FLOOR and that is not a fallback to apologise
/// for.** `dart:io` has zlib, so every build can read a deflate payload.
/// zstd is written wherever the engine does not refuse it. ⛔A file this
/// app writes must never need a library that might not be there.
/// ↩️zstd was written only where the C engine loaded, until the connection
/// round put the compressor in the engine the app ships with
/// (connection-round-checklist H, 2026-11-08).
const int anicelCodecDeflate = 0;
const int anicelCodecZstd = 1;

/// A payload pressed as it comes, by the best codec this build has for it —
/// zstd at its one level (native/compress's `compress` keeps the record of
/// why there is one, 🗣️유저 2026-08-30 「9로통일」), deflate where it
/// refuses.
///
/// 🚨ONE place picks the codec ([PayloadPress.new]). It was about to be
/// written twice — once for cel blobs and once for the project manifest —
/// and two copies of "zstd unless it refuses, else deflate" is exactly the
/// kind of pair that drifts when one of them learns something.
///
/// 🚨NEITHER HOLDS THE PAYLOAD. A cel poured past its paper is hundreds of
/// megabytes, and pressing one asked for it whole three times over beside
/// the picture itself (card
/// `saving-one-big-picture-asks-for-three-to-four-times-its-size`,
/// 검증/서피스 2026-12-26).
sealed class PayloadPress {
  /// The press of a payload of [length] bytes.
  factory PayloadPress(int length) => switch (QaCelPress.open(length)) {
    final press? => _ZstdPress(press),
    null => _DeflatePress(),
  };

  PayloadPress._();

  /// Which codec presses it: [anicelCodecZstd] or [anicelCodecDeflate].
  int get codec;

  /// The payload's next [length] bytes, at [bytes]: read before this
  /// returns.
  void addAt(Pointer<Uint8> bytes, int length);

  /// The payload's next [bytes].
  void add(Uint8List bytes) {
    for (var at = 0; at < bytes.length; at += _piece) {
      final piece = Uint8List.sublistView(
        bytes,
        at,
        math.min(at + _piece, bytes.length),
      );
      withNativeBytes(piece, (data) => addAt(data, piece.length));
    }
  }

  /// The most of a Dart list copied for the engine at once.
  static const int _piece = 1 << 20;

  /// The payload pressed, in pieces, in their order — the whole of it having
  /// come.
  List<Uint8List> close();

  /// Gives back what is held, [close]d or not.
  void letGo();
}

final class _ZstdPress extends PayloadPress {
  _ZstdPress(this._press) : super._();

  final QaCelPress _press;

  @override
  int get codec => anicelCodecZstd;

  @override
  void addAt(Pointer<Uint8> bytes, int length) => _press.add(bytes, length);

  @override
  List<Uint8List> close() => _press.close();

  @override
  void letGo() => _press.letGo();
}

/// Level 9 for deflate: inflate is the same speed whatever level wrote the
/// stream, and every encode site runs off the UI thread, so the level is
/// paid once where nobody is waiting.
final class _DeflatePress extends PayloadPress {
  _DeflatePress() : super._();

  final List<Uint8List> _pressed = [];
  late final ByteConversionSink _press = ZLibCodec(level: 9).encoder
      .startChunkedConversion(
        ChunkedConversionSink.withCallback(
          (pieces) => _pressed.addAll(pieces.map(Uint8List.fromList)),
        ),
      );

  @override
  int get codec => anicelCodecDeflate;

  @override
  void addAt(Pointer<Uint8> bytes, int length) =>
      _press.add(bytes.asTypedList(length));

  @override
  List<Uint8List> close() {
    _press.close();
    return _pressed;
  }

  @override
  void letGo() {}
}

/// [bytes] pressed ([PayloadPress]), saying by which codec.
({int codec, Uint8List bytes}) compressAnicelPayload(Uint8List bytes) {
  final press = PayloadPress(bytes.length);
  try {
    press.add(bytes);
    return (codec: press.codec, bytes: inOneList(press.close()));
  } finally {
    press.letGo();
  }
}

/// [pieces] laid end to end.
Uint8List inOneList(List<Uint8List> pieces) {
  final whole = BytesBuilder(copy: false);
  pieces.forEach(whole.add);
  return whole.takeBytes();
}

/// The inverse, kept: a copy of the bytes for a caller that holds on to
/// them ([readAnicelPayload] hands them only while its reader runs).
Uint8List decompressAnicelPayload(int codec, Uint8List payload) =>
    readAnicelPayload(codec, payload, Uint8List.fromList);

/// What [read] makes of [payload] decompressed, the bytes handed to it only
/// while it runs — a zstd payload's are native and freed when it returns
/// ([QaCelCompressor.takeFrame] has why) — so [read] copies what it keeps.
/// Throws when [codec] is zstd and this build cannot read it — the file is
/// fine, this BUILD cannot open it, and saying so beats a zlib error about
/// a zstd frame.
///
/// 🧪In a debug build the bytes are spoiled when [read] returns, deflate's
/// as zstd's: a view of them kept past it reads [spoiledPayloadByte]
/// rather than the picture, so a test that keeps one fails on either codec
/// — not only on the one whose bytes are freed under it, and not by luck.
/// ⛔Spoiled around the codecs, not inside either: a test can read a kept
/// view only where it is not freed (deflate's), so a spoiling one codec
/// skipped would show on no test.
R readAnicelPayload<R>(
  int codec,
  Uint8List payload,
  R Function(Uint8List bytes) read,
) => _decompressed(codec, payload, (bytes) {
  try {
    return read(bytes);
  } finally {
    assert(spoilPayload(bytes));
  }
});

/// [payload] decompressed by the codec that wrote it into a native block of
/// its own, the taker's to free ([TakenBytes]) — for a reader that hands
/// the bytes on where they lie rather than copying what it keeps
/// ([readAnicelPayload]): a look's cel laid in place
/// (`AnicelCelBlob.laidInPlace`). Throws as [readAnicelPayload] does.
///
/// ⚠️A deflate payload inflates onto the Dart heap and is copied into the
/// block once, whole — the floor ([anicelCodecDeflate]), which no build
/// that ships the engine writes.
TakenBytes takeAnicelPayload(int codec, Uint8List payload) {
  if (codec == anicelCodecZstd) {
    return takeZstdPayload(payload, 'payload');
  }
  final inflated = _inflated(payload);
  // One byte at the least: C may answer a malloc of 0 with null, which
  // package:ffi throws for.
  final block = malloc<Uint8>(math.max(1, inflated.length));
  block.asTypedList(inflated.length).setAll(0, inflated);
  return (block: block, length: inflated.length);
}

/// [read] handed [payload] decompressed by the codec that wrote it.
R _decompressed<R>(
  int codec,
  Uint8List payload,
  R Function(Uint8List bytes) read,
) => codec == anicelCodecZstd
    ? readZstdPayload(payload, 'payload', read)
    : read(_inflated(payload));

/// What a decompressed payload's bytes read once its reader has returned,
/// in a debug build ([readAnicelPayload]).
const int spoiledPayloadByte = 0xDD;

/// Fills [bytes] with it: for an `assert`, which only a debug build asks.
bool spoilPayload(Uint8List bytes) {
  bytes.fillRange(0, bytes.length, spoiledPayloadByte);
  return true;
}

Uint8List _inflated(Uint8List payload) {
  final List<int> inflated;
  try {
    inflated = ZLibDecoder().convert(payload);
  } on FormatException catch (error) {
    // 🚨zlib answers「Filter error, bad data」, which names ITS OWN internal
    // filter and says nothing about the file. That string went straight to
    // the screen — `_showFileError` writes `'$error'` — and 유저 2026-08-31
    // met it on a project with nothing in it to act on.
    //
    // The zstd arm above already answers in the app's terms. This makes
    // both do it, and keeps zlib's own words at the end for the person
    // reading a bug report rather than a dialog.
    throw FormatException(
      'this project could not be decompressed — the file is damaged, or it '
      'was written by a build this one cannot read (${error.message})',
    );
  }
  return inflated is Uint8List ? inflated : Uint8List.fromList(inflated);
}
