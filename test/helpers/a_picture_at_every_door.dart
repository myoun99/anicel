/// The three doors that ask the engine's codec for a picture, and read it
/// themselves where the codec refuses it (`byEngineElsePackage`, F-663):
/// the import, the viewer and the import window's rows, a brush tip.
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
/// pixels, and the brush tip's alpha against what [fourByFour] lays as one.
typedef ReadAtEveryDoor = ({
  Type imported,
  Uint8List importedRgba,
  Type viewed,
  Uint8List viewedRgba,
  Uint8List tipAlpha,
});

/// The alpha a brush tip of [picture]'s pixels holds.
Uint8List tipAlphaOf(StillPixels picture) =>
    brushTipCoverageOfRgba(picture.pixels);

/// [bytes] through each door — the viewer's from a file in [dir].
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
  final document = (await tester.runAsync(
    () => ImageViewerDocument.open(MediaFileBytes(file.path)),
  ))!;
  final Uint8List viewedRgba;
  try {
    final size = document.pageSize(0);
    viewedRgba = (await tester.runAsync(
      () => document.readRegionRgba(0, (
        left: 0,
        top: 0,
        width: size.width.toInt(),
        height: size.height.toInt(),
      )),
    ))!;
  } finally {
    await tester.runAsync(document.dispose);
  }

  final tip = (await tester.runAsync(
    () => decodeBrushTipImage(bytes, id: 'tip'),
  ))!;
  return (
    imported: picture.runtimeType,
    importedRgba: importedRgba,
    viewed: document.runtimeType,
    viewedRgba: viewedRgba,
    tipAlpha: tip.alpha,
  );
}

/// Whether each door refuses [bytes] — the viewer's from a file in [dir].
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
    await refused(() => decodeBrushTipImage(bytes, id: 'tip')),
  ];
}
