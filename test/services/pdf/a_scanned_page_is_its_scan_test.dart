import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/pdf/pdf_scan_density.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
// The form a scan can sit in, which the package writes but does not
// show (as `pdf_whole_font.dart` builds its font).
// ignore: implementation_imports
import 'package:pdf/src/pdf/obj/formxobject.dart';
// ignore: implementation_imports
import 'package:pdf/src/priv.dart' show PdfArray;
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium;
import 'package:pdfrx/pdfrx.dart' as pdfrx;

import '../../helpers/temp_dir.dart';

/// F-694 (유저 2026-12-11): a scanned A4 page read at 595×842 where
/// Photoshop reads 2480×3507. A PDF written the way a scanner writes one —
/// a picture over the page, the page named from it at 300 dpi — is read
/// through PDFium itself, the engine the app reads it with.
void main() {
  late pdfium.PDFium pdf;
  late Directory folder;

  setUpAll(() {
    // Both reads — this thread's and pdfrx's worker's — open the one
    // PDFium this run built.
    pdfrx.Pdfrx.pdfiumModulePath = _pdfiumThisRunBuilt();
    pdf = pdfium.getPdfium(modulePath: pdfrx.Pdfrx.pdfiumModulePath)
      ..FPDF_InitLibrary();
  });
  setUp(() => folder = Directory.systemTemp.createTempSync('scanned_pdf'));
  tearDown(() => deleteTempQuietly(folder));

  /// Each page's size in its own pixels, out of [document] as written —
  /// read by PDFium on this thread, or by [read].
  Future<List<(int, int)>> pixelsOf(
    PdfDocument document, {
    Future<List<double>> Function(MediaByteSource source)? read,
  }) async {
    final file = File('${folder.path}/scan.pdf')
      ..writeAsBytesSync(await document.save());
    final pages = document.pdfPageList.pages;
    final source = MediaFileBytes(file.path);
    final at = read == null
        ? pdfPagesPixelsPerPoint(pdf, source)
        : await read(source);
    return [
      for (var page = 0; page < at.length; page++)
        (
          (pages[page].pageFormat.width * at[page]).round(),
          (pages[page].pageFormat.height * at[page]).round(),
        ),
    ];
  }

  PdfImage picture(PdfDocument document, int width, int height) => PdfImage(
    document,
    image: Uint8List(width * height * 3),
    width: width,
    height: height,
    alpha: false,
  );

  PdfPage page(PdfDocument document, double width, double height) =>
      PdfPage(document, pageFormat: PdfPageFormat(width, height));

  test("a scanned A4 page is the scan's own pixels, as Photoshop reads "
      'it', () async {
    final document = PdfDocument();
    // 2480×3507 at 300 dpi is 595.2×841.68 points: the page the scanner
    // names, and the 595×842 the app read.
    page(document, 595.2, 841.68).getGraphics().drawImage(
      picture(document, 2480, 3507),
      0,
      0,
      595.2,
      841.68,
    );
    expect(await pixelsOf(document), [(2480, 3507)]);
  });

  test('a page no picture covers stays at its points', () async {
    final document = PdfDocument();
    page(document, 72, 96).getGraphics()
      ..moveTo(0, 0)
      ..lineTo(72, 96)
      ..strokePath();
    // A logo finer than the page's points, on a page it does not cover.
    page(document, 72, 96).getGraphics().drawImage(
      picture(document, 600, 600),
      10,
      10,
      50,
      50,
    );
    expect(await pixelsOf(document), [(72, 96), (72, 96)]);
  });

  test('of two scans over a page, the finer: the ink over the paper', () async {
    final document = PdfDocument();
    page(document, 72, 96).getGraphics()
      ..drawImage(picture(document, 150, 200), 0, 0, 72, 96)
      ..drawImage(picture(document, 300, 400), 0, 0, 72, 96);
    // The finer laid first and the coarser over it: still the finer.
    page(document, 72, 96).getGraphics()
      ..drawImage(picture(document, 300, 400), 0, 0, 72, 96)
      ..drawImage(picture(document, 150, 200), 0, 0, 72, 96);
    expect(await pixelsOf(document), [(300, 400), (300, 400)]);
  });

  test('a scan inside a form is placed where the form stands', () async {
    final document = PdfDocument();
    final scan = picture(document, 300, 400);
    // The form draws the scan at half the page, and the page draws the
    // form at twice its size: only the two together cover the page.
    final form = PdfFormXObject(document)
      ..params['/BBox'] = PdfArray.fromNum(const [0, 0, 36, 48]);
    form.xobjects[scan.name] = scan;
    form.buf.putString('q 36 0 0 48 0 0 cm ${scan.name} Do Q');
    final onIt = page(document, 72, 96);
    onIt.getGraphics().drawXObject(form, 0, 0, w: 72, h: 96);
    // ⚠️The package names the form in the page's resources without its
    // slash, and PDFium finds no form to draw: named again, as a PDF is.
    onIt.xObjects['/${form.name}'] = onIt.xObjects.remove(form.name)!;
    expect(await pixelsOf(document), [(300, 400)]);
  });

  test('a scan coarser than the points never reads the page smaller', () async {
    final document = PdfDocument();
    page(document, 72, 96).getGraphics().drawImage(
      picture(document, 36, 48),
      0,
      0,
      72,
      96,
    );
    expect(await pixelsOf(document), [(72, 96)]);
  });

  test("the app's read, on pdfrx's own worker, reads the scan", () async {
    // The thread `PdfRenderService` reads every PDF on — what the walk is
    // handed to cross over to it must cross.
    await pdfrx.pdfrxInitialize(tmpPath: folder.path);
    final document = PdfDocument();
    page(document, 72, 96).getGraphics().drawImage(
      picture(document, 300, 400),
      0,
      0,
      72,
      96,
    );
    expect(
      await pixelsOf(document, read: pdfPagesPixelsPerPointOnPdfrx),
      [(300, 400)],
    );
  });
}

/// The PDFium `flutter test` built for this run, as its own map of the
/// run's native libraries names it.
///
/// ↩️`getPdfium()` alone till 12-11: it found the library only on Windows,
/// where the runner puts that folder on PATH. On Linux it looks beside
/// `flutter_tester`, and the bundle's Linux CI went red there (관제 12-11).
String _pdfiumThisRunBuilt() {
  final map = File(
    'build/native_assets/${Platform.operatingSystem}/native_assets.json',
  );
  final targets =
      (jsonDecode(map.readAsStringSync()) as Map)['native-assets'] as Map;
  final libraries = targets.values.single as Map;
  return (libraries['package:pdfium_dart/libpdfium'] as List)[1] as String;
}
