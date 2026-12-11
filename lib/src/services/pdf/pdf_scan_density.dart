import 'dart:ffi';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium;
import 'package:pdfrx/pdfrx.dart' as pdfrx;

import '../media/media_byte_source.dart';

/// Where a page object stands, as the PDF writes it — `[a b c d e f]`, the
/// unit square of a picture carried to its place.
typedef PdfPlacement = ({
  double a,
  double b,
  double c,
  double d,
  double e,
  double f,
});

/// A page's own place: nothing moved.
const PdfPlacement onItsPage = (a: 1, b: 0, c: 0, d: 1, e: 0, f: 0);

/// [inner] where [outer] puts what holds it — a picture in a form, the form
/// on its page.
PdfPlacement placedWithin(PdfPlacement inner, PdfPlacement outer) => (
  a: inner.a * outer.a + inner.b * outer.c,
  b: inner.a * outer.b + inner.b * outer.d,
  c: inner.c * outer.a + inner.d * outer.c,
  d: inner.c * outer.b + inner.d * outer.d,
  e: inner.e * outer.a + inner.f * outer.c + outer.e,
  f: inner.e * outer.b + inner.f * outer.d + outer.f,
);

/// One picture on a page: its own pixels, and where they stand.
typedef PdfPagePicture = ({int width, int height, PdfPlacement placed});

/// What is drawn of a page, in its points.
typedef PdfPageBox = ({double left, double bottom, double right, double top});

/// How many of its own pixels a page holds a point: the most any picture
/// laid over the WHOLE page carries, and one — a pixel a point, the size a
/// PDF was read at before — where no picture covers it, or none carries more.
///
/// 🗣️F-694 (유저 2026-12-11): 「pdf 임포트시 해상도가 이상한듯. 스캐너 통해
/// … 스캔한거고, 포토샵에서 넣으면 2480x3507인데 애니셀은 해상도 595 842로
/// 잡힘」. A scanned page IS its scan: the scanner wrote a 2480×3507 picture
/// and named the page's size from it at 300 dpi, so the page's own size is
/// the scan's pixels, as a picture's is. ↩️Every page was its points, one
/// pixel each — the scan read at a quarter of its width.
///
/// ⚠️Only a picture over the whole page speaks for it: a logo on a page of
/// words carries nothing of the page's resolution. Of several over it —
/// a scanner that keeps the paper and the ink apart, the ink finer — the
/// finest, so no pixel of any is lost. A page of only vectors stays at its
/// points: it has no resolution of its own, and nobody asked it to change.
double pdfPagePixelsPerPoint(
  PdfPageBox box,
  Iterable<PdfPagePicture> pictures,
) {
  var finest = 1.0;
  for (final picture in pictures) {
    final placed = picture.placed;
    final area = (placed.a * placed.d - placed.b * placed.c).abs();
    if (area == 0 || !_covers(placed, box)) {
      continue;
    }
    finest = math.max(
      finest,
      math.sqrt(picture.width * picture.height / area),
    );
  }
  return finest;
}

/// Whether [placed]'s square reaches every edge of [box], both read to the
/// whole point — a page's size is rounded to its pixels the same way.
bool _covers(PdfPlacement placed, PdfPageBox box) {
  final xs = [
    placed.e,
    placed.a + placed.e,
    placed.c + placed.e,
    placed.a + placed.c + placed.e,
  ];
  final ys = [
    placed.f,
    placed.b + placed.f,
    placed.d + placed.f,
    placed.b + placed.d + placed.f,
  ];
  return xs.reduce(math.min).round() <= box.left.round() &&
      ys.reduce(math.min).round() <= box.bottom.round() &&
      xs.reduce(math.max).round() >= box.right.round() &&
      ys.reduce(math.max).round() >= box.top.round();
}

typedef _ReadBlock =
    Int Function(
      Pointer<Void> param,
      UnsignedLong position,
      Pointer<UnsignedChar> buffer,
      UnsignedLong size,
    );

/// [pdfPagesPixelsPerPoint] on pdfrx's worker — the one thread PDFium is
/// called from, as two threads must not.
Future<List<double>> pdfPagesPixelsPerPointOnPdfrx(MediaByteSource source) =>
    pdfrx.PdfrxEntryFunctions.instance.compute(_onTheWorker, (
      source: source,
      module: pdfrx.Pdfrx.pdfiumModulePath,
    ));

List<double> _onTheWorker(({MediaByteSource source, String? module}) asked) =>
    pdfPagesPixelsPerPoint(
      pdfium.getPdfium(modulePath: asked.module),
      asked.source,
    );

/// Each page's [pdfPagePixelsPerPoint], [source] read through [pdf] — on
/// the thread that calls PDFium ([pdfPagesPixelsPerPointOnPdfrx]). It reads
/// what it walks: the file's index and each page's objects, never a
/// picture's pixels.
List<double> pdfPagesPixelsPerPoint(
  pdfium.PDFium pdf,
  MediaByteSource source,
) {
  final reader = source.openWindowReader();
  // PDFium takes any non-zero for a read done: all of the window, or 0
  // (`readPdfWindow`).
  final read = NativeCallable<_ReadBlock>.isolateLocal((
    Pointer<Void> _,
    int position,
    Pointer<UnsignedChar> buffer,
    int size,
  ) {
    final window = buffer.cast<Uint8>().asTypedList(size);
    return reader.readIntoSync(window, position, size) == size ? 1 : 0;
  }, exceptionalReturn: 0);
  try {
    return using((arena) {
      final access = arena<pdfium.FPDF_FILEACCESS>();
      access.ref
        ..m_FileLen = source.lengthSync()
        ..m_GetBlock = read.nativeFunction
        ..m_Param = nullptr;
      final document = pdf.FPDF_LoadCustomDocument(access, nullptr);
      if (document == nullptr) {
        throw StateError('PDFium could not open $source again to read it.');
      }
      try {
        final walk = _PageWalk(pdf, arena);
        return [
          for (var page = 0; page < pdf.FPDF_GetPageCount(document); page++)
            walk.pixelsPerPoint(document, page),
        ];
      } finally {
        pdf.FPDF_CloseDocument(document);
      }
    });
  } finally {
    read.close();
    reader.close();
  }
}

/// One walk's PDFium, and the places it reads answers into.
final class _PageWalk {
  _PageWalk(this._pdf, Arena arena)
    : _box = arena<pdfium.FS_RECTF>(),
      _matrix = arena<pdfium.FS_MATRIX>(),
      _width = arena<UnsignedInt>(),
      _height = arena<UnsignedInt>();

  final pdfium.PDFium _pdf;
  final Pointer<pdfium.FS_RECTF> _box;
  final Pointer<pdfium.FS_MATRIX> _matrix;
  final Pointer<UnsignedInt> _width;
  final Pointer<UnsignedInt> _height;

  double pixelsPerPoint(pdfium.FPDF_DOCUMENT document, int index) {
    final page = _pdf.FPDF_LoadPage(document, index);
    if (page == nullptr) {
      throw StateError('PDFium could not load page $index.');
    }
    try {
      _pdf.FPDF_GetPageBoundingBox(page, _box);
      final box = _box.ref;
      final pictures = <PdfPagePicture>[];
      _picturesIn(
        _pdf.FPDFPage_CountObjects(page),
        (at) => _pdf.FPDFPage_GetObject(page, at),
        onItsPage,
        pictures,
      );
      return pdfPagePixelsPerPoint((
        left: box.left,
        bottom: box.bottom,
        right: box.right,
        top: box.top,
      ), pictures);
    } finally {
      _pdf.FPDF_ClosePage(page);
    }
  }

  /// The pictures among [count] objects, [within] where what holds them
  /// stands — a form's own are read inside it.
  void _picturesIn(
    int count,
    pdfium.FPDF_PAGEOBJECT Function(int at) objectAt,
    PdfPlacement within,
    List<PdfPagePicture> into,
  ) {
    for (var at = 0; at < count; at++) {
      final object = objectAt(at);
      // Its kind first: a page of strokes is thousands of paths, and only
      // a picture or a form holding one is placed at all.
      final kind = object == nullptr ? 0 : _pdf.FPDFPageObj_GetType(object);
      if ((kind != pdfium.FPDF_PAGEOBJ_IMAGE &&
              kind != pdfium.FPDF_PAGEOBJ_FORM) ||
          _pdf.FPDFPageObj_GetMatrix(object, _matrix) == 0) {
        continue;
      }
      final m = _matrix.ref;
      final placed = placedWithin(
        (a: m.a, b: m.b, c: m.c, d: m.d, e: m.e, f: m.f),
        within,
      );
      if (kind == pdfium.FPDF_PAGEOBJ_FORM) {
        _picturesIn(
          _pdf.FPDFFormObj_CountObjects(object),
          (inner) => _pdf.FPDFFormObj_GetObject(object, inner),
          placed,
          into,
        );
      } else if (_pdf.FPDFImageObj_GetImagePixelSize(object, _width, _height) !=
          0) {
        into.add((width: _width.value, height: _height.value, placed: placed));
      }
    }
  }
}
