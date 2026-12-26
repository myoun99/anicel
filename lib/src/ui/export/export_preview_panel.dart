import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../models/project_frame_rate.dart';
import '../../services/brush_frame_store.dart' show CelUnreadableNow;
import '../../services/media/viewer_document.dart';
import '../brush/brush_canvas_panel.dart';
import '../canvas/refused_frame_pill.dart';
import '../canvas/unread_cels_pill.dart';
import '../canvas/viewport_pages_painter.dart';
import '../editor_session_manager.dart';
import '../media/document_preview_panel.dart';
import '../media/media_run.dart';
import '../media/page_rasters.dart';
import '../media/viewer_pages_and_run.dart';
import '../media/viewer_sound.dart';
import '../told_outside_the_build.dart';
import '../widgets/empty_state_text.dart';
import '../widgets/page_turn_bar.dart';
import '../widgets/transport_bar.dart';
import 'export_preview_document.dart';

/// THE EXPORT WINDOW'S PREVIEW — a canvas-base panel showing the file the
/// window would write.
///
/// 🗣️F-289 (유저 2026-10-06): the preview is the panel the viewer is — its
/// pill (fit, zoom, settings), both scrollbars always, 100% a pixel of the
/// file to a pixel of the screen — and it wears what its document is
/// ([ExportPreviewShape]): 「이 캔버스 베이스패널은 형식에 따라
/// 나누기로하자」. The file's name stands at the picture's lower left
/// whatever the tab (「그냥 제안한대로 동영상뷰어던 뭐던 해당 위치 고정으로
/// 두자」).
///
/// 🚨THE VIEWER'S PAGES AND RUN — the same code, not a second player. The
/// file under preview is a [ViewerDocument] ([ExportPreviewDocument]); its
/// pages are kept by the viewer's cache ([PageRasters]), drawn by the
/// viewer's painter ([ViewportPagesPainter]) and played by the viewer's run
/// ([MediaRun]) — whose wait for a frame that has not landed was written
/// once, there. No sound: a sequence plays silent here.
///
/// ↩️A picture fitted into a well, a scrub bar and two lines of text stood
/// here, each tab's picture rendered to fit one fixed box
/// (`ExportPreviewController`).
class ExportPreviewPanel extends StatefulWidget {
  const ExportPreviewPanel({
    super.key,
    required this.session,
    required this.shape,
    required this.document,
    required this.page,
    required this.onPage,
    required this.nothingToShow,
    this.range,
    this.fileName,
    this.fileAbsent = false,
    this.enabled = true,
    this.bottomBarLeading = const <Widget>[],
    this.flip,
  });

  /// The session the window exports from: the memory census this panel's
  /// pages are counted in, and the warnings they hear.
  final EditorSessionManager session;

  /// What the tab's file is — the band under the preview, there with a file
  /// to show or none yet.
  final ExportPreviewShape shape;

  /// The file under preview, or null while the tab has nothing to write.
  final ExportPreviewDocument? document;

  /// The page of it the window stands on.
  final int page;

  /// A hand — or the run — moved to a page.
  final ValueChanged<int> onPage;

  /// What the panel says while there is no document.
  final String nothingToShow;

  /// The span IN/OUT keep, on the one tab that trims.
  final TransportRange? range;

  /// The name the page shown is written under.
  final String? fileName;

  /// Whether [fileName] names a picture the run does not write
  /// ([BrushCanvasPanel.documentAbsent]).
  final bool fileAbsent;

  /// False while an export runs: nothing here turns the picture, which
  /// shows what the run under way is writing.
  final bool enabled;

  /// The head of the pill ([DocumentPreviewPanel.bottomBarLeading]).
  final List<Widget> bottomBarLeading;

  /// What one finger flips through ([DocumentPreviewPanel.flip]).
  final PreviewFlip? flip;

  @override
  State<ExportPreviewPanel> createState() => ExportPreviewPanelState();
}

class ExportPreviewPanelState extends State<ExportPreviewPanel>
    with TickerProviderStateMixin
    implements MediaRunSurface {
  /// Where this panel's pages are counted in the memory census
  /// (`RenderCaches.viewerRasterBytesByViewer`).
  static const String _censusKey = 'export-preview';

  /// The renders out with the document, for [debugSettle].
  final List<Future<void>> _asks = [];

  late final ViewerPagesAndRun _pagesAndRun = ViewerPagesAndRun(
    surface: this,
    sound: ViewerSound.ofSession(widget.session),
    report: (bytes) =>
        widget.session.renderCaches.viewerRasterBytesByViewer[_censusKey] =
            bytes,
  );
  PageRasters get _rasters => _pagesAndRun.rasters;
  MediaRun get _run => _pagesAndRun.run;

  late int _page = widget.page;

  /// The pages whose render was stopped, each with what stopped it — a
  /// picture that would not read ([CelUnreadableNow]), or the graphics
  /// device, standing ([GpuRefused]) — what the panel warns of over the page
  /// stood on ([_warning]), in the canvas's words.
  ///
  /// 🐛Nothing was said of one, and nothing was on its way: the preview of a
  /// film whose linked movie's file was gone said it was loading on every
  /// frame, while the canvas said why (검증/서피스 2026-12-22, card
  /// the-export-preview-spins-on-a-lost-movie).
  final Map<int, Object> _stoppedBy = {};

  /// What tells that a picture kept unread may read now: its kept bytes
  /// read again — a drawing's, or a sheet's handwriting — or its movie asked
  /// for anew.
  late final Listenable _picturesMoved = () {
    final caches = widget.session.renderCaches;
    return Listenable.merge([
      for (final store in [
        caches.brushFrameStore,
        caches.conteInkRowStore,
        caches.timesheetInkStore,
      ]) ...[store.refusedThisMomentMoved, store.celPixelRevision],
    ]);
  }();

  @override
  void initState() {
    super.initState();
    widget.session.memoryPressureTicks.addListener(_onMemoryPressure);
    _picturesMoved.addListener(_heardPicturesMoved);
  }

  /// A page's render, asked for when [clears] of these had gone, came — or
  /// was stopped by [error].
  void _heardAnswer(int page, Object? error, {required int clears}) {
    if (!mounted || clears != _rasters.clears) {
      return;
    }
    if (error is CelUnreadableNow ||
        error is GpuRefused && error.ofTheJobItself) {
      setState(() => _stoppedBy[page] = error!);
    } else {
      // Its landing draws the panel again.
      _stoppedBy.remove(page);
    }
  }

  /// A page a picture stopped is asked for again once that picture can be
  /// had: the page stood on comes up where it stands. ⛔Only then: a render
  /// tells its own refusal here, and asking at every word of one would ask
  /// for ever.
  void _heardPicturesMoved() => tellOutsideTheBuild(() {
    final caches = widget.session.renderCaches;
    if (mounted &&
        _stoppedBy.values.whereType<CelUnreadableNow>().any(
          (miss) => !caches.storeOf(miss.cel).cannotBeHadNow(miss.cel),
        )) {
      setState(_askAgain);
    }
  });

  /// 🚨TURNING A PAGE IS ASKING AGAIN, as in the viewer
  /// (`MediaViewerTabHost`'s `_forgetRefusals`).
  void _askAgain() {
    _stoppedBy.clear();
    _rasters.forgetRefusals();
  }

  @override
  void didUpdateWidget(ExportPreviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final was = oldWidget.document;
    final now = widget.document;
    final page = _pageIn(now, widget.page);
    if (page != _page) {
      _askAgain();
    }
    _page = page;
    if (was?.subject != now?.subject || was?.look != now?.look) {
      _heardAnother();
    }
    if (!widget.enabled && _run.playing) {
      _run.stop();
    }
  }

  /// The document is another one — another subject, or the same one drawn
  /// another way: nothing of the last is kept, and the panel says it is
  /// loading until a page of this one lands ([_pictureUp]).
  ///
  /// ↩️The same sheet drawn another way kept the picture that was up until
  /// the new one landed — F-315 (유저 2026-10-08) asked for the loading
  /// widget in its place: 「준비안된상태면 지금 이전그림 보여주는데 그게아니라
  /// … 로딩창같은거 해당패널중앙에 위젯 띄우도록」.
  void _heardAnother() {
    _run.stop();
    _stoppedBy.clear();
    _rasters.clear();
  }

  @override
  void dispose() {
    widget.session.memoryPressureTicks.removeListener(_onMemoryPressure);
    _picturesMoved.removeListener(_heardPicturesMoved);
    _run.dispose();
    _rasters.clear();
    widget.session.renderCaches.viewerRasterBytesByViewer.remove(_censusKey);
    super.dispose();
  }

  void _onMemoryPressure() => _rasters.heardMemoryPressure(keeping: _page);

  static int _pageIn(ExportPreviewDocument? document, int page) =>
      document == null || document.pageCount <= 0
      ? 0
      : page.clamp(0, document.pageCount - 1);

  // --- The run's surface ([MediaRunSurface]) -------------------------------

  @override
  TickerProvider get vsync => this;

  @override
  ProjectFrameRate get frameRate =>
      widget.session.projectSettings.projectFrameRate;

  /// The document as the page cache and the run ask it — each render asked
  /// of it remembered until it answers ([debugSettle]).
  @override
  ViewerDocument? get document {
    final shown = widget.document;
    if (shown == null) {
      return null;
    }
    final clears = _rasters.clears;
    return _AskedDocument(
      shown,
      _asks,
      onAnswer: (page, error) => _heardAnswer(page, error, clears: clears),
    );
  }

  @override
  int get page => _page;

  @override
  void turnToPage(int page) {
    final next = _pageIn(widget.document, page);
    if (next == _page) {
      return;
    }
    _page = next;
    widget.onPage(next);
  }

  /// A sequence plays silent here, for now: the design as it was closed on
  /// the card (F-289, 2026-10-06) leaves the preview's sound for later.
  @override
  String? get soundPath => null;

  @override
  ViewerLoudness get loudness => const ViewerLoudness();

  /// Test seam: asks for the page a move waits for — the page stood on
  /// where none does — and completes once it has landed: called inside
  /// `tester.runAsync`, where time is real. (A render asked for under a
  /// test's faked clock never answers, so what is out is turned away and
  /// asked again from here; the move that waited for it lands as it is
  /// turned away, its picture asked here.)
  ///
  /// 🔬F-617 (2026-11-19, master red on the Cels tab's film test): ↩️it
  /// asked for the page stood on alone. A hand's seek to a frame not yet
  /// drawn stands on the frame shown until its picture comes, and under a
  /// test's faked clock that picture never came (measured: frame 0 after
  /// 5 s faked and 3 s real); turned away, the move landed on frame 1 and
  /// no one asked for its picture (frame 1, nothing drawn).
  @visibleForTesting
  Future<void> debugSettle() async {
    final scale = _rasters.scale;
    if (widget.document == null || scale == null) {
      return;
    }
    final page = _run.moves.waitsFor.value ?? _page;
    _rasters.turnAway();
    _asks.clear();
    _rasters.ensureRendered(page, scale);
    while (_asks.isNotEmpty) {
      final out = [..._asks];
      _asks.clear();
      await Future.wait(out);
      // The landing is a turn behind the answer it waits on.
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Test seam: whether a render is out with the document ([_asks]) —
  /// what a test that opened the preview waits out before it ends
  /// (test/helpers/export_preview_probe.dart).
  @visibleForTesting
  bool get debugAsking => _asks.isNotEmpty;

  /// Test seam: the picture drawn, and what stands under it.
  @visibleForTesting
  ({ui.Image? image, bool checkered}) get debugPicture => (
    image: _pictureUp(),
    checkered: widget.document?.opensAlpha ?? false,
  );

  /// The picture that is up: the page stood on, at whatever scale it
  /// landed — and none until it lands, while the panel says it is loading
  /// ([ViewerPageLoading]).
  ///
  /// ↩️Until it landed, the last page drawn stood in for it, so a hand
  /// running along the track saw the last frame that had landed (F-315: a
  /// press on 「다음」 showed the drawing before).
  ui.Image? _pictureUp() => _rasters.imageOf(_page);

  /// The warning of what stopped the page stood on, on the canvas's own
  /// pills ([UnreadPicturesPill], [RefusedFrameWarning]) — null where the
  /// page is up.
  Widget? _warning() => switch (_stoppedBy[_page]) {
    _ when _pictureUp() != null => null,
    final CelUnreadableNow miss => UnreadPicturesPill(
      session: widget.session,
      cels: [miss.cel],
      misses: () => [miss],
    ),
    final GpuRefused why => RefusedFrameWarning([
      (why: why, again: () => setState(_askAgain)),
    ]),
    _ => null,
  };

  // --- What the panel wears ------------------------------------------------

  /// The band under the document: the transport of one that runs
  /// ([_player]), the page turner of a book, a still's under one picture
  /// ([exportStillBand]) — the turner in it, under a file of pages among
  /// pictures — each its place kept, empty, while there is nothing to write
  /// ([ExportPreviewShape]).
  CanvasTransportBand _transport(
    BuildContext context,
    ExportPreviewDocument? document,
  ) => switch (widget.shape) {
    ExportPreviewShape.runs => _player(context),
    ExportPreviewShape.book => CanvasTransportBand.ofPages(
      context,
      keyPrefix: 'export-preview',
      page: viewerPage(_page, document?.pageCount ?? 0),
      onTurnTo: widget.enabled ? turnToPage : null,
    ),
    ExportPreviewShape.single => exportStillBand(
      context,
      widget.session,
      range: widget.range,
    ),
    ExportPreviewShape.turned => exportStillBand(
      context,
      widget.session,
      turner: exportPageTurner(
        viewerPage(_page, document?.pageCount ?? 0),
        onTurnTo: widget.enabled ? turnToPage : null,
      ),
    ),
  };

  /// The transport under a document that runs — there whatever its length
  /// (a cut of one frame keeps the rows, with nowhere to go).
  CanvasTransportBand _player(BuildContext context) {
    final range = widget.range;
    return CanvasTransportBand(
      height: TransportBar.heightIn(context, range: range != null),
      child: _run.transportBar(
        rate: widget.session.projectSettings.projectFrameRate,
        rulerView: widget.session.panelViews.rulerView,
        keyPrefix: 'export-transport',
        enabled: widget.enabled,
        range: range,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final document = widget.document;
    return DocumentPreviewPanel(
      keyPrefix: 'export-preview',
      pagesAndRun: _pagesAndRun,
      document: document,
      page: _page,
      nothing: _nothing(),
      ground: document?.opensAlpha ?? false
          ? ViewportPageGround.checker
          : ViewportPageGround.none,
      transport: _transport(context, document),
      documentName: widget.fileName,
      documentAbsent: widget.fileAbsent,
      bottomBarLeading: widget.bottomBarLeading,
      flip: widget.flip,
      warning: _warning(),
    );
  }

  /// What the panel says in the picture's place while there is no document.
  Widget _nothing() => Padding(
    padding: const EdgeInsets.all(24),
    child: EmptyStateText(
      widget.nothingToShow,
      key: const ValueKey<String>('export-preview-empty'),
      place: EmptyStatePlace.stage,
    ),
  );
}

/// A document as it is ASKED: every render asked of it is remembered until
/// it answers, so a test can wait for the pictures
/// ([ExportPreviewPanelState.debugSettle]), and [onAnswer] told as it does,
/// with the error where one stopped it.
class _AskedDocument implements ViewerDocument {
  const _AskedDocument(this._document, this._asks, {required this.onAnswer});

  final ExportPreviewDocument _document;
  final List<Future<void>> _asks;
  final void Function(int page, Object? error) onAnswer;

  @override
  int get pageCount => _document.pageCount;

  @override
  double? get framesPerSecond => _document.framesPerSecond;

  @override
  ui.Size pageSize(int pageIndex) => _document.pageSize(pageIndex);

  @override
  bool get drawnAtAnySize => _document.drawnAtAnySize;

  @override
  Future<ui.Image> renderPage(
    int pageIndex, {
    required int width,
    required int height,
  }) {
    final render = _document.renderPage(
      pageIndex,
      width: width,
      height: height,
    );
    final asked = render.then<void>(
      (_) => onAnswer(pageIndex, null),
      onError: (Object error) => onAnswer(pageIndex, error),
    );
    _asks.add(asked);
    unawaited(asked.whenComplete(() => _asks.remove(asked)));
    return render;
  }

  @override
  Future<Uint8List> readRegionRgba(
    int pageIndex,
    ({int left, int top, int width, int height}) box,
  ) => _document.readRegionRgba(pageIndex, box);

  @override
  Future<void> dispose() => _document.dispose();
}

/// The export window's band under ONE picture: the bar of a still, which
/// keeps its height and holds nothing ([TransportBar], one frame) — the
/// viewer's under a still, the same bar. The pictures beside it are the
/// list's to turn, so the run's count of them is not asked.
///
/// 🗣️H92-Q1 (「자리는 남기고 비운다」): every picture of one page the window
/// shows stands over it — a cel's ([ExportPreviewPanel]) and a page of a
/// cut's papers as it is edited (`ExportPaperPanel`) — so the Cels list
/// moving between them moves no picture's place. ↩️The papers stood on no
/// band, their picture 80 px taller than the film's and a cel's beside them
/// (검증/서피스 2026-12-16, card a-still-picture-preview-shows-no-playbar).
///
/// ⚠️Wired here, not by [MediaRun.transportBar] (its ⛔ONE WIRING), on
/// purpose: that wiring hands a bar a RUN's answers, and under one picture
/// nothing runs — a cel's neighbours are the list's to turn, and a paper
/// has no run at all — so the bar is told one frame and nothing to move
/// (검증/메인PC 2026-12-16 asked which). A third such bar makes it the
/// bar's own.
///
/// [turner] stands in it under a file of pages ([exportPageTurner]): the
/// place is the still's, so turning to such a file and off it moves nothing
/// either.
CanvasTransportBand exportStillBand(
  BuildContext context,
  EditorSessionManager session, {
  TransportRange? range,
  PageTurnBar? turner,
}) => CanvasTransportBand(
  height: TransportBar.heightIn(context, range: range != null),
  child: turner ?? TransportBar(
    keyPrefix: 'export-transport',
    frameCount: 1,
    framesPerSecond: session.projectSettings.projectFrameRate.countingBase,
    rulerView: session.panelViews.rulerView,
    currentFrame: 0,
    playing: false,
    onSeek: null,
    onStep: null,
    onPlayPause: null,
    range: range,
  ),
);

/// The page turner under a file of pages the Cels list stands on, [page]
/// the one shown of it — the books' own ([PageTurnBar]) — or none, for a
/// file that is one picture or one page.
PageTurnBar? exportPageTurner(
  TurnedPage? page, {
  required ValueChanged<int>? onTurnTo,
}) => page == null || page.count <= 1
    ? null
    : PageTurnBar(
        keyPrefix: 'export-preview',
        page: page,
        onTurnTo: onTurnTo,
      );
