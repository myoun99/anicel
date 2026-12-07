import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:anicel/src/services/import/raster_cel_import.dart';
import 'package:anicel/src/services/media/image_viewer_document.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/temp_dir.dart';

/// 🗣️유저 2026-12-06 (F-663): 「임포트되는파일 최대한 확장」. A picture the
/// engine's codec refuses — no decoder of its own, nor of the platform's it
/// hands such a file to — is read by the app itself, at every door that
/// asks the codec: the import, the viewer, the import window's rows. (The
/// brush tip's door is pinned beside its other reads.)
///
/// A TGA is the file: the codec refuses it on Windows and Linux, where
/// these run — Skia reads none, nor does Windows Imaging Component.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anicel-the-app-reads');
  });

  tearDown(() => deleteTempQuietly(dir));

  const red = [200, 60, 30, 255];
  const clear = [0, 0, 0, 0];

  /// A 3×2 TGA, every pixel [red] but the last, [clear].
  Uint8List tga() {
    final picture = img.Image(width: 3, height: 2, numChannels: 4);
    for (final pixel in picture) {
      pixel
        ..r = red[0]
        ..g = red[1]
        ..b = red[2]
        ..a = red[3];
    }
    picture.setPixelRgba(2, 1, 0, 0, 0, 0);
    return img.encodeTga(picture);
  }

  /// [rgba]'s pixels, each as a list.
  List<List<int>> pixelsOf(Uint8List rgba) => [
    for (var at = 0; at < rgba.length; at += 4) rgba.sublist(at, at + 4),
  ];

  final expected = [red, red, red, red, red, clear];

  MediaFileBytes written() {
    final file = File('${dir.path}${Platform.pathSeparator}a.tga')
      ..writeAsBytesSync(tga());
    return MediaFileBytes(file.path);
  }

  testWidgets('the import lays it, as its file says', (tester) async {
    final frames = (await tester.runAsync(() => decodeImageFrames(tga())))!;
    expect(frames, hasLength(1));
    final picture = frames.single.picture;
    try {
      expect((picture.width, picture.height), (3, 2));
      final rgba = (await tester.runAsync(picture.straightRgba))!;
      expect(pixelsOf(rgba), expected);
    } finally {
      picture.dispose();
    }
  });

  testWidgets('the import window reads its size and its one picture off '
      'its header', (tester) async {
    final source = written();
    final facts = (await tester.runAsync(
      () => ImageViewerDocument.factsOf(source),
    ))!;
    expect((facts.size.width, facts.size.height, facts.pictures), (3, 2, 1));

    final size = (await tester.runAsync(
      () => ImageViewerDocument.sizeOf(source),
    ))!;
    expect((size.width, size.height), (3, 2));
  });

  testWidgets('the viewer opens it, its pixels as its file says', (
    tester,
  ) async {
    final document = (await tester.runAsync(
      () => ImageViewerDocument.open(written()),
    ))!;
    try {
      expect(document.pageCount, 1);
      expect(document.pageSize(0), const Size(3, 2));
      final rgba = (await tester.runAsync(
        () => document.readRegionRgba(0, (
          left: 0,
          top: 0,
          width: 3,
          height: 2,
        )),
      ))!;
      expect(pixelsOf(rgba), expected);
    } finally {
      await tester.runAsync(document.dispose);
    }
  });

  /// Whether the import refuses [bytes].
  Future<bool> refused(WidgetTester tester, Uint8List bytes) async =>
      (await tester.runAsync(() async {
        try {
          for (final frame in await decodeImageFrames(bytes)) {
            frame.picture.dispose();
          }
          return false;
        } on Object {
          return true;
        }
      }))!;

  /// [bytes] padded to 64, its seventeenth byte 24 — the bit depth a TGA's
  /// header keeps there.
  Uint8List withADepthAt16(List<int> bytes) =>
      Uint8List.fromList([...bytes, ...List.filled(64 - bytes.length, 0)])
        ..[16] = 24;

  testWidgets('🚨a PPM whose seventeenth byte reads as a bit depth is read as '
      'the PPM it is — not as a TGA', (tester) async {
    // P6, 3×2: its sixth pixel byte — the second pixel's blue — at 16.
    final ppm = Uint8List.fromList([
      ...'P6\n3 2\n255\n'.codeUnits,
      for (var i = 0; i < 6; i += 1) ...[200, 60, 24],
    ]);
    expect(ppm[16], 24);
    final frames = (await tester.runAsync(() => decodeImageFrames(ppm)))!;
    final picture = frames.single.picture;
    try {
      expect((picture.width, picture.height), (3, 2));
      final rgba = (await tester.runAsync(picture.straightRgba))!;
      expect(pixelsOf(rgba), List.filled(6, [200, 60, 24, 255]));
    } finally {
      picture.dispose();
    }
  });

  testWidgets('⛔and a file no reader takes is still refused — junk, or a '
      'JPEG XL codestream where no decoder reads one, its seventeenth byte '
      'a bit depth', (tester) async {
    expect(await refused(tester, Uint8List.fromList(List.filled(64, 0x2A))),
        isTrue);
    expect(await refused(tester, withADepthAt16([0xFF, 0x0A])), isTrue);
  });
}
