import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨NO PAINTER NAMES A BLEND THE ENGINE MIXES OVER ITS BACKDROP (board
/// the-xdts-overlap-grey-still-multiplies-on-the-engine, 관제 2026-12-13).
///
/// Vulkan mixes an advanced blend — multiply, screen, overlay and every
/// other past `modulate` — twice along the diagonal of the quad it draws
/// (flutter#179547), so the canvas composes each over its backdrop in its
/// own shader (a-blurred-folder-cut-by-the-view-moves-on-vulkan Q3 · Q4,
/// 유저 2026-10-16 · 10-22: 「골은 b」; `LayerBlendMode.paintBlendMode`
/// throws past normal). The XDTS sheet's O.L grey still multiplied on the
/// engine, one painter away from that law; it lays its multiply in
/// `modulate` and `dstOver` now. ⛔A behaviour test proves the painters it
/// knows of; this scan proves no other names one.
void main() {
  // Impeller's own split (impeller/geometry/color.h): the blends past
  // kModulate are the ones no pipeline lays.
  final advanced = RegExp(
    r'(^|[^A-Za-z])BlendMode\.(screen|overlay|darken|lighten|colorDodge|'
    'colorBurn|hardLight|softLight|difference|exclusion|multiply|hue|'
    r'saturation|color|luminosity)\b',
  );

  test('premise: the scan sees an engine blend, and not a mode of ours', () {
    expect(advanced.hasMatch('    ..blendMode = BlendMode.multiply;'), isTrue);
    expect(advanced.hasMatch('ui.BlendMode.screen'), isTrue);
    expect(advanced.hasMatch('SeparableBlendMode.multiply'), isFalse);
    expect(advanced.hasMatch('BlendMode.modulate'), isFalse);
  });

  test('no painter names a blend past modulate', () {
    expect(
      [
        for (final file in dartFilesUnder('lib'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (!line.trimLeft().startsWith('//') && advanced.hasMatch(line))
              '${libPath(file)}:${index + 1}',
      ],
      isEmpty,
      reason: 'lay it in a pipeline blend, or over its backdrop in the '
          'shader as the canvas does',
    );
  });
}
