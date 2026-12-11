import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_page_painter.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/canvas_letter_faces.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppTypography;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';

/// 🗣️I-215 (유저 2026-12-10): 「폰트는 그냥 모든 텍스트에 적용되고」 — the
/// conte page on screen prints its words in the work's family, as its PDF
/// does, and is painted again when the family changes.
void main() {
  setUpAll(loadTheAppFaces);

  ConteSheetSource sheetIn(String? family) => ConteSheetSource(
    fontFamily: family,
    cuts: [
      ConteCutSource(
        cutId: const CutId('a'),
        name: 'WAVE',
        durationFrames: 24,
        cumulativeEndFrames: 24,
        cells: [
          const ConteCellSource(
            startFrame: 0,
            endFrameExclusive: 24,
            pictureFrame: 0,
            action: 'Wake up, walk away. Wave.',
          ),
        ],
      ),
    ],
  );

  ContePagePainter painterOf(ConteSheetSource source) => ContePagePainter(
    page: layoutConteSheet(source).single,
    source: source,
    words: conteWordsIn(AppLanguage.ja),
  );

  Future<Uint8List> pixelsOf(WidgetTester tester, String? family) async {
    final source = sheetIn(family);
    final metrics = layoutConteSheet(source).single.metrics;
    final width = metrics.pageWidth.round();
    final height = metrics.pageHeight.round();
    final recorder = ui.PictureRecorder();
    painterOf(
      source,
    ).paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
    final picture = recorder.endRecording();
    return (await tester.runAsync(() async {
      final image = await picture.toImage(width, height);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
  }

  int differing(Uint8List a, Uint8List b) {
    var count = 0;
    for (var i = 0; i < a.length; i += 4) {
      if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]) {
        count += 1;
      }
    }
    return count;
  }

  testWidgets('the page\'s words are printed in the work\'s family',
      (tester) async {
    const other = 'Nanum Gothic';
    expect(
      AppTypography.documentFallback.first,
      other,
      reason: '⛔전제: a face of the app\'s, held in every test',
    );
    final app = await pixelsOf(tester, null);
    final again = await pixelsOf(tester, null);
    final own = await pixelsOf(tester, other);
    expect(differing(app, again), 0, reason: '⛔전제: one page prints alike');
    expect(differing(app, own), greaterThan(0));
  });

  test('a page whose family changes is painted again', () {
    expect(
      painterOf(sheetIn('Nanum Gothic')).shouldRepaint(painterOf(sheetIn(null))),
      isTrue,
    );
    expect(
      painterOf(sheetIn(null)).shouldRepaint(painterOf(sheetIn(null))),
      isFalse,
      reason: '⛔전제: one alike is not',
    );
  });

  testWidgets('the paper is painted again when a face arrives in the engine',
      (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final view = ValueNotifier<CanvasViewport?>(null);
    addTearDown(view.dispose);
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final tool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(tool.dispose);
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConteTabHost(
            session: session,
            thumbnails: null,
            viewportController: view,
            inkController: ink,
            brushToolState: tool,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Iterable<RenderCustomPaint> pages() => tester.allRenderObjects
        .whereType<RenderCustomPaint>()
        .where((paint) => paint.painter is ContePagePainter);
    expect(pages(), isNotEmpty, reason: '⛔전제: the paper is up');
    expect(pages().any((paint) => paint.debugNeedsPaint), isFalse);

    final before = CanvasLetterFaces.current;
    addTearDown(() => CanvasLetterFaces.current = before);
    CanvasLetterFaces.current = CanvasLetterFaces();
    expect(pages().every((paint) => paint.debugNeedsPaint), isTrue);
  });
}
