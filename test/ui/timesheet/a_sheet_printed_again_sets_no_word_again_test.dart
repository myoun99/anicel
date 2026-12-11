import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/envelope/cut_envelope_layout.dart';
import 'package:anicel/src/models/envelope/cut_envelope_presets.dart';
import 'package:anicel/src/models/envelope/cut_envelope_source.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/xdts_viewer_notation.dart'
    show xdtsViewerFramesOf, xdtsViewerNotation;
import 'package:anicel/src/ui/envelope/cut_envelope_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';

import '../../helpers/canvas_on_its_pixels.dart';

/// 🔬A SHEET PRINTED AGAIN SETS NONE OF ITS WORDS AGAIN (card
/// the-sheet-lays-its-own-words-every-paint, 12-11): the timesheet laid out
/// every word it wrote — a header's value, a cel's number, a ringed head,
/// a book's tag, the viewer's letters, a memo wrapped at its band, the
/// viewer's 止メ — and the envelope every box's line, afresh at every
/// paint, outside the one glyph cache every other painter sets its words
/// from (UI-R16). A sheet is printed again whenever what it prints moves:
/// a cut crossed, a value typed.
///
/// ⚠️The oracle is the paragraph PAINTED: a word from the cache is drawn as
/// the paragraph it was laid out as, and a word set afresh is a new one.
void main() {
  for (final kind in [
    TimesheetSheetKind.sixSeconds,
    TimesheetSheetKind.xdtsA3SixSeconds,
  ]) {
    test('the timesheet on ${kind.jsonValue} printed again draws the words '
        'it drew', () {
      final document = _sheet(kind);
      expect(document.books, isNotEmpty, reason: 'the premise: a book');
      expect(document.memoTextOf(0), isNotEmpty, reason: 'the premise: memo');
      if (document.xdtsForm?.writesAsTheViewer ?? false) {
        final held = document.columns.firstWhere(
          (column) => column.layerId == const LayerId('h'),
        );
        expect(
          held.kind,
          TimesheetColumnKind.action,
          reason: 'the premise: in the key block, which writes 止メ',
        );
        expect(
          xdtsViewerNotation(
            xdtsViewerFramesOf(held.cells, duration: 12),
            keyBlock: true,
            pageFrames: 144,
          ).words,
          isNotEmpty,
          reason: 'the premise: the viewer writes a 止メ',
        );
      }
      final layout = TimesheetDocumentLayout(document: document);
      Set<ui.Paragraph> printed() {
        final canvas = _Paragraphs();
        TimesheetDocumentPainter(
          words: timesheetWordsIn(AppLanguage.en),
          document: document,
          layout: layout,
          face: const TextStyle(fontFamily: 'BIZ UDPGothic'),
        ).paint(canvas, layout.documentSize);
        return canvas.drawn;
      }

      final first = printed();
      final again = printed();
      expect(first.length, greaterThan(40), reason: 'the premise: it wrote');
      expect(again.difference(first), isEmpty);
    });
  }

  test('the envelope printed again draws the words it drew', () {
    final layout = CutEnvelopeLayout.fit(
      form: CutEnvelopePresets.analog,
      paperWidth: 1280,
      paperHeight: 720,
    );
    Set<ui.Paragraph> printed() {
      final canvas = _Paragraphs();
      CutEnvelopePainter(
        layout: layout,
        source: const CutEnvelopeSource(title: 'Title', episode: '12'),
        face: const TextStyle(fontFamily: 'BIZ UDPGothic'),
      ).paint(canvas, const Size(1280, 720));
      return canvas.drawn;
    }

    final first = printed();
    final again = printed();
    expect(first.length, greaterThan(3), reason: 'the premise: it wrote');
    expect(again.difference(first), isEmpty);
  });
}

/// A cut that writes a header, a cel's numbers on two rows (one ringed), a
/// cel held throughout — a 止メ where the viewer writes it —, a book's tag,
/// an SE line and a memo wrapped at its band, on [kind]'s paper.
TimesheetDocument _sheet(TimesheetSheetKind kind) => TimesheetDocument.fromCut(
  cut: Cut(
    id: const CutId('cut-1'),
    name: '1',
    duration: 12,
    canvasSize: const CanvasSize(width: 1920, height: 1080),
    metadata: CutMetadata(
      sheetKind: kind,
      pageNotes: const ['a memo long enough to wrap across its band twice'],
    ),
    layers: [
      Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [
          // A drawing ringed by hand (I-185): its number set in its ring.
          Frame(
            id: const FrameId('a-f1'),
            duration: 1,
            name: '1',
            headMark: InbetweenMark.one,
          ),
          Frame(id: const FrameId('a-f2'), duration: 1),
        ],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          4: TimelineExposure.drawing(FrameId('a-f2'), length: 2),
        },
      ),
      Layer(
        id: const LayerId('h'),
        name: 'H',
        frames: [Frame(id: const FrameId('h-f1'), duration: 1, name: '5')],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('h-f1'), length: 12),
        },
      ),
      // A book between the cels (D24 · F-578, 美術): its tag over the ACTION
      // block.
      Layer(
        id: const LayerId('bg'),
        name: 'BG',
        kind: LayerKind.image,
        mark: const LayerMark(process: LayerProcess.art),
        frames: const [],
      ),
      Layer(id: const LayerId('b'), name: 'B', frames: const []),
      Layer(
        id: const LayerId('s'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(id: const FrameId('s-f1'), duration: 1, name: 'あいう'),
        ],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('s-f1'), length: 8),
        },
      ),
    ],
  ),
  projectName: 'P',
  fps: 24,
);

/// Every paragraph painted, by identity.
class _Paragraphs with CanvasOnItsPixels implements Canvas {
  final drawn = <ui.Paragraph>{};

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) =>
      drawn.add(paragraph);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
