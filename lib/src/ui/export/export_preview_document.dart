import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../models/canvas_size.dart';
import '../../services/media/viewer_document.dart';
import 'offscreen_raster.dart';

/// What the file a tab writes IS — which is what the panel showing it
/// wears (F-289, 유저 2026-10-06: 「이 캔버스 베이스패널은 형식에 따라
/// 나누기로하자」; of this window: the Sequence and Image tabs stand on the
/// transport, the Conte tab turns its pages, and a cel is one picture).
///
/// It is the TAB's, not a document's: the band under the preview keeps its
/// place while there is nothing to write too (🗣️H92-Q1 「자리는 남기고
/// 비운다」 · -Q2 「빈 자리로 남긴다」). ↩️Till 12-15 a document carried it,
/// and a tab with nothing to write had no band — the picture's place grew
/// by it, and shrank back once a cel was drawn (검증/서피스 12-15, card
/// a-still-picture-preview-shows-no-playbar).
enum ExportPreviewShape {
  /// It runs in time: the transport's rows stand under it.
  runs,

  /// It turns pages: the page turner stands under it, in the transport's
  /// place (F-383).
  book,

  /// One picture: the transport's place stands under it, empty — a still's
  /// ([TransportBar] of one frame). The pictures beside it are turned by
  /// the list they stand in, not by the band.
  single,

  /// One file of several pages among those pictures — a digital timesheet,
  /// of every sheet it holds: the still's place under it, with the book's
  /// page turner in it (F-730).
  turned,
}

/// THE FILE THE WINDOW WOULD WRITE, AS A DOCUMENT — its pages asked for one
/// at a time at the pixels the view draws them, as the viewer asks a file's
/// ([ViewerDocument]: 「보이는 것만, 보이는 해상도로」).
///
/// The export window's preview is a canvas-base panel (F-289), so what it
/// shows is a document like any the viewer opens: the same page cache
/// (`PageRasters`), the same run (`MediaRun`), the same painter. What is the
/// window's own is where a page comes from — [renderAt], the very render
/// the run writes its file through, at a size the view chose.
///
/// A page's own size ([pageSize]) is the size its FILE is written at, so
/// the panel's 100% is a pixel of the file to a pixel of the screen.
class ExportPreviewDocument implements ViewerDocument {
  const ExportPreviewDocument({
    required this.subject,
    required this.look,
    required this.pageCount,
    required this.sizeOf,
    required this.renderAt,
    this.framesPerSecond,
    this.opensAlpha = false,
  });

  /// WHAT is under preview — a tab's file, and where it has one, the scope
  /// or the cut it is of. A document of another subject is another thing to
  /// look at, and the panel shows nothing of the last: a picture from
  /// another tab is not to linger under this one's.
  final Object subject;

  /// Everything that decides what a page of this subject looks like — the
  /// pages it holds and each setting their pictures are drawn by. Two
  /// documents of one subject with equal looks draw the same pictures, and
  /// the panel keeps what it has rendered for as long as the look stands.
  final Object look;

  @override
  final int pageCount;

  /// The project's rate for a document that [ExportPreviewShape.runs], and
  /// null for one a hand turns.
  @override
  final double? framesPerSecond;

  /// Whether the file is written with open alpha — its preview stands on
  /// the transparency checker (유저 2026-09-09: 「투명이라는 의미의 체크무늬」).
  final bool opensAlpha;

  /// The pixels page [page]'s file is written at.
  final CanvasSize Function(int page) sizeOf;

  /// Page [page] as its file is written, at [size] — or null for a page
  /// with nothing on it.
  final Future<ui.Image?> Function(int page, CanvasSize size) renderAt;

  /// This document, its pictures decided by [more] as well — what decides
  /// them that the tab it is of does not see: the editor's history, which
  /// an undo pressed in the window moves (I-127).
  ExportPreviewDocument lookingAlso(Object more) => ExportPreviewDocument(
    subject: subject,
    look: (look, more),
    pageCount: pageCount,
    sizeOf: sizeOf,
    renderAt: renderAt,
    framesPerSecond: framesPerSecond,
    opensAlpha: opensAlpha,
  );

  @override
  ui.Size pageSize(int pageIndex) {
    final size = sizeOf(pageIndex);
    return ui.Size(size.width.toDouble(), size.height.toDouble());
  }

  /// The file's pixels: a page past the size it is written at shows no
  /// more than the file would.
  @override
  bool get drawnAtAnySize => false;

  /// A page with nothing on it lands as a clear picture: it is a page that
  /// was drawn, and what stands under it shows.
  @override
  Future<ui.Image> renderPage(
    int pageIndex, {
    required int width,
    required int height,
  }) async =>
      await renderAt(pageIndex, CanvasSize(width: width, height: height)) ??
      await rasterizeOffscreen(width: 1, height: 1, paint: (_) {});

  @override
  Future<Uint8List> readRegionRgba(
    int pageIndex,
    ({int left, int top, int width, int height}) box,
  ) => readRegionByRenderingPage(this, pageIndex, box);

  /// Nothing is held: every render's pictures are freed by the render.
  @override
  Future<void> dispose() async {}
}
