import 'dart:typed_data';

/// Another program's WAV, chunk by chunk: `RIFF`, `WAVE`, then each of
/// [chunks] as its id, its little-endian size and its bytes — padded to an
/// even length, as RIFF pads.
///
/// ⛔Not `wav16Bytes`: that is the one header this app writes, and these
/// are the files other programs hand it — chunks before the samples,
/// extensible formats, odd sizes.
Uint8List foreignWav(List<(String, List<int>)> chunks) {
  final body = BytesBuilder()..add('WAVE'.codeUnits);
  for (final (id, bytes) in chunks) {
    final size = ByteData(4)..setUint32(0, bytes.length, Endian.little);
    body
      ..add(id.codeUnits)
      ..add(size.buffer.asUint8List())
      ..add(bytes);
    if (bytes.length.isOdd) {
      body.addByte(0);
    }
  }
  final riffSize = ByteData(4)..setUint32(0, body.length, Endian.little);
  return (BytesBuilder()
        ..add('RIFF'.codeUnits)
        ..add(riffSize.buffer.asUint8List())
        ..add(body.takeBytes()))
      .takeBytes();
}

/// A `fmt ` chunk's bytes. [tag] 1 is PCM; 0xFFFE is extensible, whose
/// [subFormat] (1 for PCM, 3 for float) then names what the samples are.
Uint8List fmtChunk({
  int tag = 1,
  required int channels,
  int bits = 16,
  int rate = 48000,
  int subFormat = 1,
}) {
  final extensible = tag == 0xFFFE;
  final frameBytes = channels * bits ~/ 8;
  final view = ByteData(extensible ? 40 : 16)
    ..setUint16(0, tag, Endian.little)
    ..setUint16(2, channels, Endian.little)
    ..setUint32(4, rate, Endian.little)
    ..setUint32(8, rate * frameBytes, Endian.little)
    ..setUint16(12, frameBytes, Endian.little)
    ..setUint16(14, bits, Endian.little);
  if (extensible) {
    view
      ..setUint16(16, 22, Endian.little)
      ..setUint16(18, bits, Endian.little)
      ..setUint16(24, subFormat, Endian.little);
  }
  return view.buffer.asUint8List();
}
