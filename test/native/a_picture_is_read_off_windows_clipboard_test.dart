@TestOn('windows')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/native/os_clipboard.dart';
import 'package:anicel/src/native/windows_clipboard.dart';
import 'package:anicel/src/services/media/dib_picture.dart';
import 'package:anicel/src/services/media/package_picture.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_clipboard_of_its_own.dart';

/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20):
/// 「윈도우에서 화면캡쳐해서 클립보드에 이미지 복사됫거나 하는등 os의
/// 클립보드의 이미지를 넣는 기능」 — Windows' own clipboard, read for real.
/// 🚨Never the one of whoever sits at this machine
/// ([standInAClipboardOfItsOwn]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cfText = 1;
  const cfDib = 8;
  late final int png;

  setUpAll(() {
    standInAClipboardOfItsOwn();
    png = clipboardFormatNamed('PNG');
  });
  tearDownAll(letTheClipboardGo);

  /// A DIB of [width] × [height] from its header's first kind, its rows from
  /// the bottom up, [bits] a pixel.
  Uint8List dib(
    int width,
    int height, {
    required List<int> pixels,
    int bits = 32,
    int compression = 0,
    List<int> masks = const [],
    List<int> colours = const [],
  }) {
    final header = ByteData(40)
      ..setUint32(0, 40, Endian.little)
      ..setInt32(4, width, Endian.little)
      ..setInt32(8, height, Endian.little)
      ..setUint16(12, 1, Endian.little)
      ..setUint16(14, bits, Endian.little)
      ..setUint32(16, compression, Endian.little);
    return Uint8List.fromList([
      ...header.buffer.asUint8List(),
      ...(Uint32List.fromList(masks).buffer.asUint8List()),
      ...colours,
      ...pixels,
    ]);
  }

  // Red over blue, as a bitmap says it: blue first, the bottom row first.
  final redOverBlue = dib(
    1,
    2,
    pixels: [255, 0, 0, 0, 0, 0, 255, 0],
  );

  Future<List<int>> pixelsRead(OsClipboard clipboard) async {
    final file = await clipboard.takePicture();
    expect(file.take(4), [0x89, 0x50, 0x4E, 0x47], reason: 'a PNG file');
    return readFramesByPackage(file).single.rgba;
  }

  test('a screen capture — a bitmap alone, its fourth byte empty — is read '
      'as the opaque picture it shows', () async {
    final clipboard = WindowsOsClipboard();
    copyToTheClipboard({cfDib: redOverBlue});

    expect(clipboard.hasPicture, isTrue);
    expect(
      await pixelsRead(clipboard),
      [255, 0, 0, 255, 0, 0, 255, 255],
    );
  });

  test('its other shapes: masks after the header, a palette, rows of three '
      'bytes padded to four', () async {
    final clipboard = WindowsOsClipboard();
    final want = [255, 0, 0, 255, 0, 0, 255, 255];
    for (final (shape, said) in [
      (
        'masks',
        dib(
          1,
          2,
          compression: 3,
          masks: [0xFF0000, 0xFF00, 0xFF],
          pixels: [255, 0, 0, 0, 0, 0, 255, 0],
        ),
      ),
      (
        'a palette of its full length',
        dib(
          1,
          2,
          bits: 8,
          colours: [
            0, 0, 255, 0, 255, 0, 0, 0, //
            ...List<int>.filled(254 * 4, 0),
          ],
          pixels: [1, 0, 0, 0, 0, 0, 0, 0],
        ),
      ),
      ('24 bits', dib(1, 2, bits: 24, pixels: [255, 0, 0, 9, 0, 0, 255, 9])),
    ]) {
      copyToTheClipboard({cfDib: said});
      expect(await pixelsRead(clipboard), want, reason: shape);
    }
  });

  test('where a program put a PNG beside its bitmap the PNG is read, its '
      'bytes as they are — it alone says what is clear', () async {
    final clipboard = WindowsOsClipboard();
    copyToTheClipboard({cfDib: redOverBlue});
    final file = await clipboard.takePicture();
    copyToTheClipboard({
      cfDib: dib(1, 1, pixels: [0, 255, 0, 0]),
      png: file,
    });

    expect((await clipboard.takePicture()).take(file.length), file);
  });

  test('text holds no picture, and none is given', () async {
    final clipboard = WindowsOsClipboard();
    copyToTheClipboard({cfText: Uint8List.fromList([65, 0])});

    expect(clipboard.hasPicture, isFalse);
    await expectLater(
      clipboard.takePicture(),
      throwsA(isA<ClipboardGaveNoPicture>()),
    );
  });

  test('every copy is another number, the same picture again too', () {
    final clipboard = WindowsOsClipboard();
    copyToTheClipboard({cfDib: redOverBlue});
    final first = clipboard.change;
    expect(clipboard.change, first);
    copyToTheClipboard({cfDib: redOverBlue});
    expect(clipboard.change, isNot(first));
  });

  test('🚨what the app puts there is read back whole, and is its own: a PNG '
      'with what is clear, and a bitmap over white beside it', () async {
    final clipboard = WindowsOsClipboard();
    copyToTheClipboard({cfText: Uint8List.fromList([65, 0])});
    expect(clipboard.ownChange, isNull);

    // Two by two: red, half blue; clear, black.
    const pixels = [
      255, 0, 0, 255, 0, 0, 255, 128, //
      0, 0, 0, 0, 0, 0, 0, 255,
    ];
    await clipboard.put(
      (rgba: Uint8List.fromList(pixels), width: 2, height: 2),
    );

    expect(clipboard.change, clipboard.ownChange);
    expect(clipboardHas(cfText), isFalse, reason: 'in place of what was there');
    expect(await pixelsRead(clipboard), pixels);
    final bitmap = clipboardBytesOf(cfDib);
    expect(
      readFramesByPackage(bmpFileOfDib(bitmap)).single.rgba,
      [
        255, 0, 0, 255, 127, 127, 255, 255, //
        255, 255, 255, 255, 0, 0, 0, 255,
      ],
    );

    copyToTheClipboard({cfDib: redOverBlue});
    expect(clipboard.change, isNot(clipboard.ownChange));
  });

  test('🚨it is let go of, read and put alike — open, it keeps every other '
      'program out', () {
    copyToTheClipboard({cfDib: redOverBlue});
    expect(readWindowsClipboardPicture(), isNotNull);
    expect(theClipboardWasLeftOpen(), isFalse, reason: 'read');
    expect(
      putPictureOnWindowsClipboard(png: Uint8List(1), dib: redOverBlue),
      isNotNull,
    );
    expect(theClipboardWasLeftOpen(), isFalse, reason: 'put');
  });

  test('read on a worker, where the app reads it', () async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final clipboard = WindowsOsClipboard();
    copyToTheClipboard({cfDib: redOverBlue});

    expect(
      await pixelsRead(clipboard),
      [255, 0, 0, 255, 0, 0, 255, 255],
    );
  });

  test('the runner says it changed on the app\'s channel', () async {
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();
    final channel = RegExp(
      r'kOsClipboardChannel\[\] = "([^"]*)";',
    ).firstMatch(runner)?.group(1);
    expect(channel, osClipboardChannel);
    expect(runner, contains('::AddClipboardFormatListener('));
    expect(runner, contains('case WM_CLIPBOARDUPDATE:'));

    var told = 0;
    WindowsOsClipboard().addListener(() => told += 1);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(channel!, null, (_) {});
    expect(told, 1);
  });
}
