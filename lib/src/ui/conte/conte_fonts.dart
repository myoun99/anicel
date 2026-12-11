import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show FontWeight, TextStyle;

import '../../models/conte/conte_page_marks.dart' show conteLineHeight;
import '../sheet_painting.dart' show SheetTextStyle;
import '../text/canvas_letter_faces.dart';
import '../theme/app_theme.dart';

/// The conte's one text style: the sheet's ink, the app's BUNDLED faces
/// ([AppTypography.bundledFamily] and [AppTypography.documentFallback] — 유저
/// 2026-09-25: 「글꼴 앱에서 정한거 통일하는거 해주고」), the conte's line
/// ([conteLineHeight]), which the PDF sets its lines by too. The panel colours
/// it; the PDF only measures with it, so [color] stays optional.
///
/// ONE list of faces serves both surfaces: the PDF embeds the files
/// `pubspec.yaml` declares under these names, and the engine loaded those
/// same files at startup — shared faces are what make the shared wrap
/// (`conteWrappedLines`) one truth, the panel's breaks ARE the PDF's, on
/// every OS and in every UI language.
///
/// ↩️The conte had faces of its own (M PLUS 1p + IBM Plex Sans KR), loaded
/// into the engine by hand at startup because nothing else declared them.
///
/// 🗣️I-215 (유저 2026-12-10): 「폰트는 그냥 모든 텍스트에 적용되고」 — the
/// work's [family] (`TimesheetInfo.conteFontFamily`) stands before them,
/// by the engine's name for it ([CanvasLetterFaces.engineFamilyOf], the
/// canvas letters' law): the app's own faces catch what it lacks, in the
/// order the PDF embeds them, and set the words whole while it is not
/// here.
TextStyle conteTextStyle(
  double size, {
  bool bold = false,
  Color? color,
  String? family,
}) => TextStyle(
  color: color,
  fontSize: size,
  height: conteLineHeight,
  fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
  fontFamily:
      CanvasLetterFaces.current.engineFamilyOf(family) ??
      AppTypography.bundledFamily,
  fontFamilyFallback: family == null
      ? AppTypography.documentFallback
      : _behindAPickedFace,
);

/// What catches the letters a picked face lacks: the app's faces, its
/// first one included.
const List<String> _behindAPickedFace = [
  AppTypography.bundledFamily,
  ...AppTypography.documentFallback,
];

/// [conteTextStyle] in [family], as a printer of the sheet is handed it.
SheetTextStyle conteTextStyleIn(String? family) =>
    (size, {required bold, required color}) =>
        conteTextStyle(size, bold: bold, color: color, family: family);
