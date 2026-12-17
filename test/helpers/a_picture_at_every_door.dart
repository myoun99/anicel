/// The three doors that ask the engine's codec for a picture, and read it
/// themselves where the codec refuses it (`byEngineElsePackage`, F-663):
/// the import, the viewer and the import window's rows, a brush tip.
///
/// The viewer by both of its roads: a file whole, and bytes — a picture
/// inside a saved project, as a project opened again hands its pool's
/// (🔬검증/메인PC 12-15: the bytes road could leave the app's reader and
/// every test stayed green, the viewer here opening files only).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/brush_tip_coverage.dart';
import 'package:anicel/src/services/brush_tip_image_codec.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart';
import 'package:anicel/src/services/media/image_viewer_document.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/still_file_writing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 4×4 picture, straight RGBA: opaque colours, its last pixel clear — no
/// alpha a premultiply could round, so every reader gives it back exactly.
StillPixels fourByFour() {
  final pixels = Uint8List(4 * 4 * 4);
  for (var y = 0; y < 4; y += 1) {
    for (var x = 0; x < 4; x += 1) {
      if (x == 3 && y == 3) {
        continue;
      }
      pixels.setAll((y * 4 + x) * 4, [
        20 + x * 60,
        10 + y * 60,
        200 - x * 40,
        255,
      ]);
    }
  }
  return (pixels: pixels, width: 4, height: 4, channels: 4);
}

/// What each door read of a file: what kind of picture the import made of
/// it and its pixels, what kind of document the viewer opened and its
/// pixels — from the file, and from the same bytes inside a project — and
/// the brush tip's alpha against what [fourByFour] lays as one.
typedef ReadAtEveryDoor = ({
  Type imported,
  Uint8List importedRgba,
  Type viewed,
  Uint8List viewedRgba,
  Type viewedFromBytes,
  Uint8List viewedFromBytesRgba,
  Uint8List tipAlpha,
});

/// [bytes] where a saved project holds a picture: behind other bytes of
/// its file, read as a window of it ([MediaArchiveBytes]) — the viewer's
/// road for a file it is not handed whole.
MediaByteSource insideAProject(Uint8List bytes, Directory dir) {
  const before = 7;
  final file = File('${dir.path}${Platform.pathSeparator}a.project')
    ..writeAsBytesSync([...List.filled(before, 0x50), ...bytes]);
  return MediaArchiveBytes(
    archivePath: file.path,
    dataOffset: before,
    length: bytes.length,
  );
}

/// What kind of document the viewer opens from [source], and its pixels.
Future<(Type, Uint8List)> _viewed(
  WidgetTester tester,
  MediaByteSource source,
) async {
  final document = (await tester.runAsync(
    () => ImageViewerDocument.open(source),
  ))!;
  try {
    final size = document.pageSize(0);
    final rgba = (await tester.runAsync(
      () => document.readRegionRgba(0, (
        left: 0,
        top: 0,
        width: size.width.toInt(),
        height: size.height.toInt(),
      )),
    ))!;
    return (document.runtimeType, rgba);
  } finally {
    await tester.runAsync(document.dispose);
  }
}

/// The alpha a brush tip of [picture]'s pixels holds.
Uint8List tipAlphaOf(StillPixels picture) =>
    brushTipCoverageOfRgba(picture.pixels);

/// [bytes] through each door — the viewer's from a file in [dir], and from
/// a project there.
Future<ReadAtEveryDoor> readAtEveryDoor(
  WidgetTester tester,
  Uint8List bytes,
  Directory dir,
) async {
  final frames = (await tester.runAsync(() => decodeImageFrames(bytes)))!;
  final picture = frames.single.picture;
  final Uint8List importedRgba;
  try {
    importedRgba = (await tester.runAsync(picture.straightRgba))!;
  } finally {
    picture.dispose();
  }

  final file = File('${dir.path}${Platform.pathSeparator}a.picture')
    ..writeAsBytesSync(bytes);
  final (viewed, viewedRgba) = await _viewed(
    tester,
    MediaFileBytes(file.path),
  );
  final (viewedFromBytes, viewedFromBytesRgba) = await _viewed(
    tester,
    insideAProject(bytes, dir),
  );

  final tip = (await tester.runAsync(
    () => decodeBrushTipImage(bytes, id: 'tip'),
  ))!;
  return (
    imported: picture.runtimeType,
    importedRgba: importedRgba,
    viewed: viewed,
    viewedRgba: viewedRgba,
    viewedFromBytes: viewedFromBytes,
    viewedFromBytesRgba: viewedFromBytesRgba,
    tipAlpha: tip.alpha,
  );
}

/// Whether each door refuses [bytes] — the import, the viewer from a file
/// in [dir] and from a project there, the brush tip.
Future<List<bool>> refusedAtEveryDoor(
  WidgetTester tester,
  Uint8List bytes,
  Directory dir,
) async {
  Future<bool> refused(Future<void> Function() read) async =>
      (await tester.runAsync(() async {
        try {
          await read();
          return false;
        } on Object {
          return true;
        }
      }))!;

  final file = File('${dir.path}${Platform.pathSeparator}a.picture')
    ..writeAsBytesSync(bytes);
  return [
    await refused(() async {
      for (final frame in await decodeImageFrames(bytes)) {
        frame.picture.dispose();
      }
    }),
    await refused(() async {
      await (await ImageViewerDocument.open(MediaFileBytes(file.path)))
          .dispose();
    }),
    await refused(() async {
      await (await ImageViewerDocument.open(insideAProject(bytes, dir)))
          .dispose();
    }),
    await refused(() => decodeBrushTipImage(bytes, id: 'tip')),
  ];
}
