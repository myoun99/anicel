import 'imported_fonts.dart' show LetterFaceFile;

/// THE FILES OF A FAMILY A PRINTED DOCUMENT SETS ITS WORDS IN (I-215, the
/// conte's PDF): the upright face nearest a regular, and the one nearest a
/// bold — the faces a regular and a bold word are matched to — or null for
/// a family with no file here.
({LetterFaceFile regular, LetterFaceFile bold})? printedFaceFilesOf(
  List<LetterFaceFile> files,
) {
  if (files.isEmpty) {
    return null;
  }
  LetterFaceFile nearest(int weight) => files.reduce(
    (best, file) =>
        _farness(file, weight) < _farness(best, weight) ? file : best,
  );
  return (regular: nearest(400), bold: nearest(700));
}

/// How far [file] is from an upright face of [weight] — any upright one
/// nearer than every italic.
int _farness(LetterFaceFile file, int weight) =>
    (file.facts.italic ? 1000 : 0) + (file.facts.weight - weight).abs();

/// Whether a family set with [files] may ride in a printed document: each
/// file it would print with says so (`FontFaceFacts.ridesInPrintedDocuments`,
/// I-215-Q1) — false for a family with no file here.
bool ridesInPrint(List<LetterFaceFile> files) {
  final faces = printedFaceFilesOf(files);
  return faces != null &&
      faces.regular.facts.ridesInPrintedDocuments &&
      faces.bold.facts.ridesInPrintedDocuments;
}

/// Whether a family set with [files] is held here and LEFT OUT of a printed
/// document all the same — what its picker and the export window say
/// (I-215-Q1): a family with no file here is printed as it is shown, in
/// the app's faces, and says so where it is listed.
bool leftOutOfPrint(List<LetterFaceFile> files) =>
    files.isNotEmpty && !ridesInPrint(files);
