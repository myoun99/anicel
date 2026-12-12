import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/ui/export/export_settings_modules.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

/// 🗣️I-214 (유저 2026-12-10): 「출력의 형식쪽, 형식에 맞게 좀 더 옵션 추가. TGA로
/// 예를들면 압축/비압축같은게 있을거고」 → -Q1 = 1 「업계에 흔한 것만」: a TGA
/// compressed or not, a TIFF none / LZW / Deflate, a PNG fast ↔ small, and
/// every still that keeps alpha straight or premultiplied.
///
/// Each format's own row stands where that format is chosen — in the
/// Format module and in a paper document's alike, one widget for both
/// ([ExportStillFormatRows]) — and hands back the choice it asks for.
void main() {
  const capabilities = ExportFormatCapabilities(
    stills: ExportStillFormat.values,
    video: {
      ExportVideoContainer.mp4: [ExportVideoCodec.h264],
    },
  );

  const packing = [
    'export-format-quality',
    'export-format-png-level',
    'export-format-tga-rle-on',
    'export-format-tiff-lzw',
    'export-format-webp-lossy',
    'export-format-webp-quality',
  ];
  const alpha = 'export-format-alpha-premultiplied';

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  List<String> shown(List<String> keys) => [
    for (final key in keys)
      if (keyed(key).evaluate().isNotEmpty) key,
  ];

  Future<List<ExportFormatSelection>> pump(
    WidgetTester tester,
    ExportFormatSelection selection,
  ) async {
    final changed = <ExportFormatSelection>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExportFormatModule(
              selection: selection,
              capabilities: capabilities,
              enabled: true,
              onChanged: changed.add,
            ),
          ),
        ),
      ),
    );
    return changed;
  }

  ExportFormatSelection still(ExportStillFormat format) =>
      ExportFormatSelection(kind: ExportMediaKind.still, stillFormat: format);

  testWidgets('each still stands its own packing row, and the alpha\'s '
      'kind where it keeps alpha', (tester) async {
    final rows = <String, List<String>>{};
    for (final format in ExportStillFormat.values) {
      await pump(tester, still(format));
      rows[format.label] = shown([...packing, alpha]);
    }
    expect(rows, {
      'PNG': ['export-format-png-level', alpha],
      'JPG': ['export-format-quality'],
      'PSD': <String>[],
      'BMP': [alpha],
      'TGA': ['export-format-tga-rle-on', alpha],
      'TIFF': ['export-format-tiff-lzw', alpha],
      'WEBP': [
        'export-format-webp-lossy',
        'export-format-webp-quality',
        alpha,
      ],
    });

    await pump(
      tester,
      still(ExportStillFormat.tiff).copyWith(channels: ExportChannels.rgb),
    );
    expect(shown([alpha]), isEmpty, reason: 'RGB keeps no alpha');
    await pump(tester, const ExportFormatSelection());
    expect(shown([...packing, alpha]), isEmpty, reason: 'a movie');
  });

  testWidgets("every format's rows begin at one edge — a WebP's two as "
      'much as a lone one', (tester) async {
    for (final format in ExportStillFormat.values) {
      await pump(tester, still(format));
      final lefts = {
        for (final row in find.byType(ExportModuleRow).evaluate())
          (row.renderObject! as RenderBox).localToGlobal(Offset.zero).dx,
      };
      expect(lefts, hasLength(1), reason: format.label);
    }
  });

  testWidgets('each row hands back what it asks for, and the rest of the '
      'choice as it was', (tester) async {
    final tga = still(ExportStillFormat.tga).copyWith(jpgQuality: 70);
    var changed = await pump(tester, tga);
    await tester.tap(keyed('export-format-tga-rle-off'));
    expect(changed.single, tga.copyWith(tgaRunLength: false));

    changed = await pump(tester, still(ExportStillFormat.tiff));
    await tester.tap(keyed('export-format-tiff-none'));
    await tester.tap(keyed('export-format-alpha-premultiplied'));
    expect(changed, [
      still(
        ExportStillFormat.tiff,
      ).copyWith(tiffCompression: ExportTiffCompression.none),
      still(
        ExportStillFormat.tiff,
      ).copyWith(alphaKind: ExportAlphaKind.premultiplied),
    ]);
  });

  // 🗣️-Q2 = 1 (유저 2026-12-10 「libwebp 를 엔진에 넣는다」): a WebP lossless
  // or lossy, and the lossy one's quality — whose row stands for both, asked
  // only of the lossy (no UI that pops into existence).
  testWidgets('a WebP asks lossless or lossy, and its quality only while '
      'lossy — the row there all the same', (tester) async {
    final webp = still(ExportStillFormat.webp);
    FieldSlider quality() =>
        tester.widget<FieldSlider>(keyed('export-format-webp-quality'));

    var changed = await pump(tester, webp);
    expect(quality().onChanged, isNull, reason: 'lossless asks no quality');
    expect(quality().value, 75);
    await tester.tap(keyed('export-format-webp-lossy'));
    expect(changed.single, webp.copyWith(webpLossy: true));

    final lossy = webp.copyWith(webpLossy: true);
    changed = await pump(tester, lossy);
    quality().onChanged!(40);
    await tester.tap(keyed('export-format-webp-lossless'));
    expect(changed, [
      lossy.copyWith(webpQuality: 40),
      lossy.copyWith(webpLossy: false),
    ]);
  });

  testWidgets('a paper document written as a TIFF asks the same row', (
    tester,
  ) async {
    final changed = <ExportFormatSelection>[];
    final tiff = still(ExportStillFormat.tiff);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportPaperFormatModule(
            keyPrefix: 'export-sheet',
            caption: ExportCaption.image,
            image: tiff,
            onImageChanged: changed.add,
          ),
        ),
      ),
    );
    await tester.tap(keyed('export-sheet-tiff-lzw'));
    expect(
      changed.single,
      tiff.copyWith(tiffCompression: ExportTiffCompression.lzw),
    );
  });
}
