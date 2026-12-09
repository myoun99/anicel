import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/media/image_viewer_document.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/media_facts.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/services/photoshop/psd_reader.dart'
    show psdHeaderLength;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/fake_pdf_document.dart';
import '../../helpers/fake_video_backend.dart';
import '../../helpers/psd_fixture.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_file_itself.dart';
import '../../helpers/three_frame_gif.dart';

/// 🚨A file says its size in pixels without being decoded (F-375,
/// 2026-10-17): what the import window's resolution column asks of every
/// row, so a batch of large pictures costs their headers, not their pixels.
///
/// Every kind the window lists: a picture its own pixels, a Photoshop
/// document its canvas, a movie its frame, a PDF its first page as the
/// renderer draws it 1:1 — and a sound none.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anicel-pixel-size');
  });

  tearDown(() {
    debugVideoDecodeBackend = null;
    PdfRenderService.debugResetForTests();
    deleteTempQuietly(dir);
  });

  String write(String name, List<int> bytes) {
    final file = File('${dir.path}${Platform.pathSeparator}$name')
      ..writeAsBytesSync(bytes);
    return file.path;
  }

  (int, int)? said(CanvasSize? size) =>
      size == null ? null : (size.width, size.height);

  Future<(int, int)?> sizeOf(
    WidgetTester tester,
    MediaAssetKind kind,
    String path, {
    HoldMediaBytes hold = theFileItself,
  }) async => said(
    await tester.runAsync<CanvasSize?>(
      () async => (await readMediaFacts(kind, path, hold))?.size,
    ),
  );

  /// [bytes] stored seven bytes into a file of their own, as a carried
  /// file sits inside the project — read through what the hold hands back,
  /// never by a path of their own. The entry says it is [length] bytes
  /// long, which may run on past what is there.
  HoldMediaBytes inside(List<int> bytes, {int? length}) {
    final archive = write('project.anicel', [
      ...List.filled(7, 0x2A),
      ...bytes,
    ]);
    return (path) async => HeldMediaBytes(
      source: MediaArchiveBytes(
        archivePath: archive,
        dataOffset: 7,
        length: length ?? bytes.length,
      ),
      release: () {},
      moved: const Stream<HeldBytesMove>.empty(),
      again: () => throw UnimplementedError(),
    );
  }

  testWidgets('a picture says its own pixels — from a file of its own and '
      'from inside the project', (tester) async {
    final png = (await tester.runAsync(
      () => writeSolidPng(dir, 'a.png', width: 37, height: 23),
    ))!;
    expect(await sizeOf(tester, MediaAssetKind.image, png), (37, 23));

    expect(
      await sizeOf(
        tester,
        MediaAssetKind.image,
        'carried.png',
        hold: inside(File(png).readAsBytesSync()),
      ),
      (37, 23),
    );
  });

  // 🗣️F-637 (2026-12-02): a numbered run's row stands once the sizes of
  // its pictures are read, so a picture beside the row is asked its size
  // alone ([readPictureSize]).
  group('a picture asked its size alone', () {
    Future<(int, int)?> sizeAlone(
      WidgetTester tester,
      String path, {
      HoldMediaBytes hold = theFileItself,
    }) async =>
        said(
          await tester.runAsync<CanvasSize?>(
            () => readPictureSize(path, hold),
          ),
        );

    testWidgets('🚨reads it off the FRONT of the file — a PNG, a JPEG, a GIF '
        'and a TGA (🗣️F-679 — no codec reads one; the app reads its header) '
        'inside the project too large to read whole answer as their '
        'whole reads do', (tester) async {
      final files = (await tester.runAsync(
        () async => [
          await writeSolidPng(dir, 'a.png', width: 37, height: 23),
          write('b.jpg', img.encodeJpg(img.Image(width: 41, height: 29))),
          await writeThreeFrameGif(dir, 'c.gif'),
          write('d.tga', img.encodeTga(img.Image(width: 43, height: 31))),
        ],
      ))!;
      for (final path in files) {
        final whole = await sizeOf(tester, MediaAssetKind.image, path);
        expect(whole, isNotNull, reason: 'CONTROL: $path reads whole');
        // An entry that says it runs on for a terabyte past the picture.
        final huge = inside(File(path).readAsBytesSync(), length: 1 << 40);
        final carried = 'carried${path.substring(path.lastIndexOf('.'))}';

        expect(
          await sizeAlone(tester, carried, hold: huge),
          whole,
          reason: path,
        );
        expect(
          await sizeOf(tester, MediaAssetKind.image, carried, hold: huge),
          isNull,
          reason: 'CONTROL: $path cannot be read whole from there',
        );
      }
    });

    testWidgets('and off the whole file where its front holds none — a JPEG '
        'whose notes run on past it', (tester) async {
      final jpeg = img.encodeJpg(img.Image(width: 41, height: 29));
      // A comment holds 65,533 bytes at most: two put the picture's size
      // past the front.
      final note = [0xFF, 0xFE, 0xFF, 0xFF, ...List.filled(0xFFFD, 0x20)];
      final noted = write('noted.jpg', [
        ...jpeg.sublist(0, 2),
        ...note,
        ...note,
        ...jpeg.sublist(2),
      ]);
      final front = File(
        noted,
      ).readAsBytesSync().sublist(0, ImageViewerDocument.sizeFront);
      final described = await tester.runAsync(() async {
        try {
          (await ui.ImageDescriptor.encoded(
            await ui.ImmutableBuffer.fromUint8List(front),
          )).dispose();
          return true;
        } on Object {
          return false;
        }
      });
      expect(described, isFalse, reason: 'CONTROL: the front holds no size');

      expect(await sizeAlone(tester, noted), (41, 29));
    });
  });

  testWidgets('🚨a Photoshop document says its canvas from its HEADER — '
      'a file that is nothing but the header still answers, and so does one '
      'inside the project too large to read whole', (tester) async {
    final head = buildPsd(width: 640, height: 480).sublist(0, psdHeaderLength);
    final psd = write('only-the-head.psd', head);
    // An entry that says it runs on for a terabyte past its header.
    final huge = inside(head, length: 1 << 40);

    expect(await sizeOf(tester, MediaAssetKind.image, psd), (640, 480));
    expect(
      await sizeOf(tester, MediaAssetKind.image, 'carried.psd', hold: huge),
      (640, 480),
    );

    // CONTROL: neither can be read whole — the answers above came from the
    // header alone, never from a whole read.
    final opened = await tester.runAsync(() async {
      try {
        return await ImageViewerDocument.open(MediaFileBytes(psd));
      } on FormatException {
        return null;
      }
    });
    expect(opened, isNull, reason: 'a header is not a document');
    final whole = await tester.runAsync(() async {
      try {
        return await readHeldMediaBytes(huge, 'carried.psd');
      } on OutOfMemoryError {
        return null;
      }
    });
    expect(whole, isNull, reason: 'a terabyte is never held');
  });

  testWidgets('a movie says its frame as its decoder reads it', (
    tester,
  ) async {
    final backend = FakeVideoBackend(width: 1920, height: 1080);
    debugVideoDecodeBackend = backend;
    final movie = write('cut.mp4', standInMovieBytes);

    expect(await sizeOf(tester, MediaAssetKind.video, movie), (1920, 1080));
    expect([for (final at in backend.openedAt) at.path], [movie]);
  });

  testWidgets('a movie says its frames and its own rate as its decoder names '
      'them — the fraction its frames are counted in the project\'s by', (
    tester,
  ) async {
    debugVideoDecodeBackend = FakeVideoBackend(
      width: 1920,
      height: 1080,
      frameCount: 90,
      fpsNumerator: 30000,
      fpsDenominator: 1001,
    );
    final movie = write('cut.mp4', standInMovieBytes);
    final facts = await tester.runAsync(
      () => readMediaFacts(MediaAssetKind.video, movie, theFileItself),
    );
    expect(facts?.pictures, 90);
    expect(facts?.rate, (numerator: 30000, denominator: 1001));
  });

  testWidgets('a PDF says its first page as the renderer draws it 1:1, and '
      'the document is closed after', (tester) async {
    final pdf = FakePdfDocument(
      pageSizes: const [ui.Size(595.3, 841.9), ui.Size(100, 100)],
    );
    PdfRenderService.debugOpenerOverride = (source) async => pdf;
    final path = write('conte.pdf', const [0x25, 0x50, 0x44, 0x46]);

    expect(await sizeOf(tester, MediaAssetKind.pdf, path), (595, 842));
    expect(pdf.disposed, isTrue);
  });

  testWidgets('every kind gives back the bytes it held once it has its '
      'answer — a list of files asks of every row, and holds none', (
    tester,
  ) async {
    debugVideoDecodeBackend = FakeVideoBackend(width: 64, height: 36);
    PdfRenderService.debugOpenerOverride = (source) async =>
        FakePdfDocument(pageSizes: const [ui.Size(100, 50)]);
    final png = (await tester.runAsync(
      () => writeSolidPng(dir, 'a.png', width: 4, height: 4),
    ))!;
    final files = {
      MediaAssetKind.image: png,
      MediaAssetKind.video: write('cut.mp4', standInMovieBytes),
      MediaAssetKind.pdf: write('conte.pdf', const [0x25, 0x50, 0x44, 0x46]),
    };
    for (final MapEntry(key: kind, value: path) in files.entries) {
      var held = 0;
      Future<HeldMediaBytes> counted(String path) async {
        held += 1;
        final file = await theFileItself(path);
        return HeldMediaBytes(
          source: file.source,
          release: () => held -= 1,
          moved: file.moved,
          again: file.again,
        );
      }

      expect(
        await sizeOf(tester, kind, path, hold: counted),
        isNotNull,
        reason: '$kind',
      );
      expect(held, 0, reason: '$kind: given back');
    }
  });

  // 🗣️F-429 · card 「파일마다 배치 기본값」-Q4: a row of ONE picture is
  // asked what kind of layer it comes in as, so the list asks how many a
  // file holds on the same read as its size.
  testWidgets('and how many pictures it holds — a still one, a GIF its '
      'frames, a Photoshop document one, a movie its frames, a PDF its '
      'pages', (tester) async {
    debugVideoDecodeBackend = FakeVideoBackend(frameCount: 40);
    PdfRenderService.debugOpenerOverride = (source) async => FakePdfDocument(
      pageSizes: const [ui.Size(100, 50), ui.Size(100, 50), ui.Size(9, 9)],
    );
    final files = await tester.runAsync(
      () async => {
        (MediaAssetKind.image, await writeSolidPng(dir, 'a.png')): 1,
        (MediaAssetKind.image, await writeThreeFrameGif(dir, 'b.gif')): 3,
        (
          MediaAssetKind.image,
          write('c.psd', buildPsd(width: 8, height: 8)),
        ): 1,
        (MediaAssetKind.video, write('cut.mp4', standInMovieBytes)): 40,
        (
          MediaAssetKind.pdf,
          write('conte.pdf', const [0x25, 0x50, 0x44, 0x46]),
        ): 3,
      },
    );
    for (final MapEntry(key: (kind, path), value: pictures)
        in files!.entries) {
      final facts = await tester.runAsync(
        () => readMediaFacts(kind, path, theFileItself),
      );
      expect(facts?.pictures, pictures, reason: path);
    }
  });

  testWidgets('a sound has none — and neither has a file that cannot be '
      'read', (tester) async {
    final sound = write('se.wav', const [0x52, 0x49, 0x46, 0x46]);
    expect(await sizeOf(tester, MediaAssetKind.audio, sound), isNull);

    final broken = write('broken.png', Uint8List(64));
    expect(await sizeOf(tester, MediaAssetKind.image, broken), isNull);
    expect(
      await sizeOf(tester, MediaAssetKind.image, '${dir.path}/gone.png'),
      isNull,
    );
  });
}
