import 'dart:typed_data';

import '../../core/byte_needle.dart';

/// Whether [bytes] begin as a JPEG does: its start of image — what picks
/// the JPEG road where a file's colours are read (`colour_profile.dart`) and
/// where the file is (`readFileRows`).
bool startsLikeJpeg(Uint8List bytes) =>
    bytes.length >= 4 && bytes[0] == 0xff && bytes[1] == 0xd8;

/// One segment of a JPEG's head: its marker, and where its payload lies.
typedef JpegSegment = ({int marker, int start, int end});

/// The segments of the JPEG [bytes] in their order, up to its scan — none
/// where [bytes] are no JPEG, and none past one that runs off their end.
Iterable<JpegSegment> jpegSegments(Uint8List bytes) sync* {
  if (!startsLikeJpeg(bytes)) {
    return;
  }
  var at = 2;
  while (at + 4 <= bytes.length && bytes[at] == 0xff) {
    final marker = bytes[at + 1];
    if (marker == 0xff) {
      at += 1;
      continue;
    }
    if (marker == 0xd9 || marker == 0xda) {
      return;
    }
    if (marker == 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      at += 2;
      continue;
    }
    final end = at + 2 + (bytes[at + 2] << 8 | bytes[at + 3]);
    if (end > bytes.length) {
      return;
    }
    yield (marker: marker, start: at + 4, end: end);
    at = end;
  }
}

/// The JPEG [bytes]' `Exif` orientation, 1 to 8 — 1, as it lies, where it
/// says none.
int jpegOrientationOf(Uint8List bytes) {
  for (final (:marker, :start, :end) in jpegSegments(bytes)) {
    if (marker == 0xe1 &&
        bytesAreAt(bytes, 'Exif\u0000\u0000'.codeUnits, start)) {
      return _orientationIn(ByteData.sublistView(bytes, start + 6, end));
    }
  }
  return 1;
}

/// The orientation [tiff]'s first directory says — a TIFF's head, as an
/// `Exif` segment holds one.
int _orientationIn(ByteData tiff) {
  const orientation = 0x0112;
  const entryBytes = 12;
  if (tiff.lengthInBytes < 8) {
    return 1;
  }
  final order = tiff.getUint16(0) == 0x4949 ? Endian.little : Endian.big;
  final directory = tiff.getUint32(4, order);
  if (directory + 2 > tiff.lengthInBytes) {
    return 1;
  }
  final entries = tiff.getUint16(directory, order);
  for (var n = 0; n < entries; n += 1) {
    final at = directory + 2 + n * entryBytes;
    if (at + entryBytes > tiff.lengthInBytes) {
      return 1;
    }
    if (tiff.getUint16(at, order) == orientation) {
      final said = tiff.getUint16(at + 8, order);
      return said >= 1 && said <= 8 ? said : 1;
    }
  }
  return 1;
}

/// The JPEG [bytes] with nothing but what draws it: neither what a camera
/// or an editor wrote beside the picture — where it was taken, by what, its
/// thumbnail — nor what lies past its end, where a phone keeps the film of a
/// moving photo. Null where no scan follows its head, or none that ends.
Uint8List? jpegOfThePictureAlone(Uint8List bytes) {
  final alone = BytesBuilder(copy: false);
  var at = 2;
  for (final (:marker, :start, :end) in jpegSegments(bytes)) {
    if (_drawsThePicture(marker)) {
      alone.add(Uint8List.sublistView(bytes, start - _segmentHead, end));
    }
    at = end;
  }
  while (at < bytes.length && bytes[at] == 0xff) {
    at += 1;
  }
  if (at >= bytes.length || bytes[at] != 0xda) {
    return null;
  }
  final scan = at - 1;
  final end = _endOfThePicture(bytes, scan);
  return end == null
      ? null
      : (BytesBuilder(copy: false)
              ..add(const [0xff, 0xd8])
              ..add(alone.takeBytes())
              ..add(Uint8List.sublistView(bytes, scan, end)))
            .takeBytes();
}

/// A segment's marker and its length, before its payload.
const _segmentHead = 4;

/// Whether a segment of [marker] is read to draw the picture: its tables and
/// its frame, and the one that says what its channels are (`Adobe`'s). Not
/// `JFIF`'s, which may hold a thumbnail: what else it says is how many
/// pixels go to an inch.
bool _drawsThePicture(int marker) => marker < 0xe0 || marker == 0xee;

/// Where the picture whose first scan's marker is [at] ends — past its end
/// of image — or null where [bytes] run out before it.
int? _endOfThePicture(Uint8List bytes, int at) {
  while (at + 1 < bytes.length) {
    final marker = bytes[at + 1];
    if (bytes[at] != 0xff || marker == 0xff) {
      at += 1;
    } else if (marker == 0xd9) {
      return at + 2;
    } else if (marker <= 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      at += 2;
    } else if (at + _segmentHead <= bytes.length) {
      at += 2 + (bytes[at + 2] << 8 | bytes[at + 3]);
    } else {
      return null;
    }
  }
  return null;
}

/// Whether every reader shows the JPEG [bytes] alike with nothing but the
/// file: a whole picture a scan or a few carry (baseline or progressive),
/// eight bits a sample, grey or three channels of the kind a JPEG's are —
/// luma and two chromas.
///
/// ⛔Not four channels, a print's, nor three that are red, green and blue as
/// they lie: which one a file means is said by an `Adobe` segment, by its
/// channels' names, or by nothing, and readers take it apart from each other.
bool isACommonJpeg(Uint8List bytes) {
  Uint8List? frame;
  var lumaAndChroma = true;
  for (final (:marker, :start, :end) in jpegSegments(bytes)) {
    if (marker == 0xee &&
        end - start >= 12 &&
        bytesAreAt(bytes, 'Adobe'.codeUnits, start)) {
      lumaAndChroma = bytes[start + 11] == 1;
    }
    if (marker == 0xc0 || marker == 0xc2) {
      frame = Uint8List.sublistView(bytes, start, end);
    }
  }
  if (frame == null || frame.length < 6 || frame[0] != 8) {
    return false;
  }
  return switch (frame[5]) {
    1 => true,
    3 => lumaAndChroma && frame.length >= 15 && !_isNamedRgb(frame),
    _ => false,
  };
}

/// Whether the three channels of the frame header [frame] are named R, G
/// and B.
bool _isNamedRgb(Uint8List frame) =>
    frame[6] == 0x52 && frame[9] == 0x47 && frame[12] == 0x42;
