import 'dart:convert' show latin1;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/services/pdf/pdf_pressed_image.dart';
import 'package:anicel/src/ui/export/conte_pdf_pictures.dart';
import 'package:anicel/src/ui/sheet/sheet_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';

import '../../helpers/pdf_content.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_file_itself.dart';

/// Card a-photo-in-a-contes-pdf-weighs-many-times-its-file: a photo laid on
/// a conte lay in its PDF at four to six times its file's bytes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('anicel_pdf_photo'));
  tearDown(() => deleteTempQuietly(temp));

  /// 48 × 32, grey — and red where its first row begins.
  img.Image picture() {
    final picture = img.Image(width: 48, height: 32);
    img.fill(picture, color: img.ColorRgb8(128, 128, 128));
    return img.fillRect(
      picture,
      x1: 0,
      y1: 0,
      x2: 15,
      y2: 15,
      color: img.ColorRgb8(230, 20, 20),
    );
  }

  /// A segment of [marker] put in [jpeg] ahead of all it holds.
  Uint8List withSegment(Uint8List jpeg, int marker, List<int> payload) =>
      Uint8List.fromList([
        ...jpeg.sublist(0, 2),
        0xff,
        marker,
        (payload.length + 2) >> 8,
        (payload.length + 2) & 0xff,
        ...payload,
        ...jpeg.sublist(2),
      ]);

  Uint8List withProfile(Uint8List jpeg, List<int> profile) => withSegment(
    jpeg,
    0xe2,
    [...'ICC_PROFILE'.codeUnits, 0, 1, 1, ...profile],
  );

  /// A grey's ICC profile whose one curve is parametric: [type] of [p].
  List<int> greyProfile(int type, List<double> p) {
    List<int> u32(int v) => [
      for (final by in [24, 16, 8, 0]) v >> by & 255,
    ];
    final curve = [
      ...'para'.codeUnits, 0, 0, 0, 0, 0, type, 0, 0, //
      for (final v in p) ...u32((v * 65536).round() & 0xffffffff),
    ];
    return [
      ...List.filled(16, 0), ...'GRAY'.codeUnits, ...'XYZ '.codeUnits, //
      ...List.filled(12, 0), ...'acsp'.codeUnits, ...List.filled(88, 0),
      ...u32(1), ...'kTRC'.codeUnits, ...u32(144), ...u32(curve.length),
      ...curve,
    ];
  }

  String written(Uint8List bytes, [String name = 'photo.jpg']) {
    final path = '${temp.path}${Platform.pathSeparator}$name';
    File(path).writeAsBytesSync(bytes);
    return path;
  }

  Future<PdfPicture?> takenFrom(String path) async {
    final into = ContePdfPictures();
    await into.takeFile(theFileItself, path);
    await into.allIn();
    return into.images[path];
  }

  Future<({int width, int height, Uint8List rgba})> shown(String path) async {
    final image = (await readSheetImage(theFileItself, path, null))!;
    final read = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final size = (image.width, image.height);
    image.dispose();
    return (width: size.$1, height: size.$2, rgba: read!.buffer.asUint8List());
  }

  /// A page of [picture] alone, filling it: 100 × 80.
  Future<Uint8List> pageOf(PdfPicture picture) {
    final document = PdfDocument();
    final page = PdfPage(document, pageFormat: const PdfPageFormat(100, 80));
    page.getGraphics().drawImage(picture.into(document), 0, 0, 100, 80);
    return document.save();
  }

  test('🎯a photo lies in the PDF as its file keeps it — the picture, and '
      'nothing else the file says', () async {
    final file = Uint8List.fromList([
      ...withSegment(
        img.encodeJpg(picture()),
        0xfe,
        'where it was taken'.codeUnits,
      ),
      ...'the film of it'.codeUnits,
    ]);
    final pdf = await pageOf((await takenFrom(written(file)))!);

    final kept = pdfJpegIn(pdf);
    expect(kept.length, lessThan(file.length));
    expect(
      img.decodeJpg(kept)!.getBytes(),
      img.decodeJpg(file)!.getBytes(),
      reason: 'not a pixel written anew',
    );
    expect(pdfImageSizes(pdf), [(48, 32)]);
    final text = latin1.decode(pdf);
    expect(text, isNot(contains('where it was taken')));
    expect(text, isNot(contains('the film of it')));
  });

  test('🎯it stands on the page as the app stands it, however the camera was '
      'held', () async {
    for (var held = 1; held <= 8; held += 1) {
      final flat = picture()..exif.imageIfd.orientation = held;
      final path = written(img.encodeJpg(flat, quality: 100), 'held$held.jpg');
      final app = await shown(path);
      // Where the app shows its first row's first pixels: the red.
      bool red(int x, int y) {
        final at = (y * app.width + x) * 4;
        return app.rgba[at] > 180 && app.rgba[at + 1] < 80;
      }

      final right = app.width - 4;
      final bottom = app.height - 4;
      final corner = [
        (red(4, 4), const ui.Offset(0, 80)),
        (red(right, 4), const ui.Offset(100, 80)),
        (red(4, bottom), ui.Offset.zero),
        (red(right, bottom), const ui.Offset(100, 0)),
      ].where((at) => at.$1).single.$2;

      final taken = (await takenFrom(path))!;
      expect(taken, isA<JpegPicture>(), reason: 'held $held');
      final embedded = taken.into(PdfDocument());
      expect(
        (embedded.width, embedded.height),
        (app.width, app.height),
        reason: 'held $held',
      );
      final laid = pdfImageCorners(await pageOf(taken)).single;
      expect(laid.topLeft, corner, reason: 'held $held');
      // Its first row runs along the page where the app shows it lying.
      expect(
        (laid.topRight - laid.topLeft).dy == 0,
        app.width == 48,
        reason: 'held $held',
      );
    }
  });

  test('🎯one whose colours the app turns, or cannot read, is laid as the app '
      'shows it', () async {
    final plain = img.encodeJpg(picture(), quality: 100);
    for (final (name, file) in [
      ('turned', withProfile(plain, greyProfile(0, [1]))),
      ('not-read', withProfile(plain, [1, 2, 3, 4])),
      // Its channels said to be red, green and blue as they lie.
      (
        'told-otherwise',
        withSegment(plain, 0xee, [
          ...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, 0, //
        ]),
      ),
    ]) {
      final path = written(file, '$name.jpg');
      final app = await shown(path);
      final taken = await takenFrom(path);
      expect(taken, isA<PressedPicture>(), reason: name);
      expect(pressedPixels(taken! as PressedPicture).colour, [
        for (var at = 0; at < app.rgba.length; at += 4)
          ...app.rgba.sublist(at, at + 3),
      ], reason: name);
    }
  });

  test('one whose profile is sRGB\'s own is kept as its file', () async {
    final profile = greyProfile(3, [
      2.4,
      1 / 1.055,
      0.055 / 1.055,
      1 / 12.92,
      0.04045,
    ]);
    final path = written(withProfile(img.encodeJpg(picture()), profile));
    expect(await takenFrom(path), isA<JpegPicture>());
  });

  test('a picture of another kind is pressed, every pixel of it', () async {
    final path = written(img.encodePng(picture()), 'logo.png');
    final taken = await takenFrom(path);
    expect(taken, isA<PressedPicture>());
    expect(
      pressedPixels(taken! as PressedPicture).colour,
      picture().getBytes(),
    );
  });

  test('one the app cannot read, or not there, is none', () async {
    // A frame and a scan, and no table to read either by.
    final hollow = Uint8List.fromList([
      0xff, 0xd8, //
      0xff, 0xc0, 0, 17, 8, 0, 8, 0, 8, 3, 1, 0x11, 0, 2, 0x11, 0, 3, 0x11, 0,
      0xff, 0xda, 0, 12, 3, 1, 0, 2, 0, 3, 0, 0, 63, 0, 1, 2, 3, //
      0xff, 0xd9,
    ]);
    expect(await takenFrom(written(hollow)), isNull);
    expect(await takenFrom('${temp.path}/gone.jpg'), isNull);
  });
}
