import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/canvas/viewport_pages_painter.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_preview_document.dart';
import 'package:anicel/src/ui/export/export_preview_panel.dart';
import 'package:anicel/src/ui/export/offscreen_raster.dart';
import 'package:anicel/src/ui/media/viewer_render_tier.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/widgets/page_turn_bar.dart';
import 'package:anicel/src/ui/widgets/transport_bar.dart';

import '../../helpers/export_preview_probe.dart';
import '../../helpers/text_finders.dart';

/// 🗣️F-289 (유저 2026-10-06): the export window's preview is a canvas-base
/// panel, and such a panel wears what its document is — 「이 캔버스
/// 베이스패널은 형식에 따라 나누기로하자 … pdf면 타임시트나 콘티용지패널이랑
/// 같은 알약쓰고, 한장짜리면 그 알약조차 없애고, 동영상같은거면 아래에
/// 재생ui 넣고」. ↩️The book's pill stood on the left edge; it lies in the
/// player's band now (F-383: 「알약말고 비디오파일일때 처럼 공간만들고」).
///
/// The panel alone, over documents made here: what it wears, the pixels it
/// asks a page at, what it shows while a page is on its way, and its run.
///
/// ⚠️A page lands when the TEST says so ([land]): a render left to the
/// raster's own timing lands between two pumps or does not, and every
/// 「still loading」 below would be measuring that.
void main() {
  late EditorSessionManager session;
  late ValueNotifier<int> at;

  /// Every ask made of the documents below, in order.
  final asks = <(int page, CanvasSize size)>[];

  /// The asks nothing has answered yet.
  final pending = <({int page, CanvasSize size, Completer<ui.Image?> answer})>[];

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    at = ValueNotifier<int>(0);
    asks.clear();
    pending.clear();
  });
  tearDown(() {
    at.dispose();
    session.dispose();
  });

  const small = CanvasSize(width: 64, height: 36);
  const transport = ValueKey<String>('canvas-transport');
  const turner = ValueKey<String>('export-preview-page-readout');
  final loading = find.byKey(const ValueKey<String>('export-preview-loading'));

  /// A document of [pages] pages whose renders wait for [land] — one that
  /// [runs] at a rate, or whose pages a hand turns.
  ExportPreviewDocument document({
    Object subject = 'file',
    Object look = 'plain',
    bool runs = true,
    int pages = 4,
    CanvasSize size = small,
    bool opensAlpha = false,
  }) => ExportPreviewDocument(
    subject: subject,
    look: look,
    pageCount: pages,
    framesPerSecond: runs ? 24 : null,
    opensAlpha: opensAlpha,
    sizeOf: (_) => size,
    renderAt: (page, size) {
      asks.add((page, size));
      final answer = Completer<ui.Image?>();
      pending.add((page: page, size: size, answer: answer));
      return answer.future;
    },
  );

  /// The panel over [shown], of a tab whose file is [shape], standing where
  /// [at] says — which a turn of the panel writes, as the window's own
  /// state does.
  Future<void> pump(
    WidgetTester tester,
    ExportPreviewDocument? shown, {
    ExportPreviewShape shape = ExportPreviewShape.runs,
    TransportRange? range,
    String? fileName,
    bool fileAbsent = false,
    bool enabled = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 600,
              height: 420,
              child: ValueListenableBuilder<int>(
                valueListenable: at,
                builder: (context, page, _) => ExportPreviewPanel(
                  session: session,
                  shape: shape,
                  document: shown,
                  page: page,
                  onPage: (next) => at.value = next,
                  nothingToShow: 'Nothing to write',
                  range: range,
                  fileName: fileName,
                  fileAbsent: fileAbsent,
                  enabled: enabled,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Answers the oldest ask out with a picture of its own, and draws what
  /// lands: the page it was of.
  Future<int> answerTheOldest(WidgetTester tester) async {
    final ask = pending.removeAt(0);
    final picture = await tester.runAsync(
      () => rasterizeOffscreen(
        width: ask.size.width,
        height: ask.size.height,
        paint: (canvas) => canvas.drawColor(
          Color.fromARGB(255, 40 + ask.page * 40, 0, 0),
          BlendMode.src,
        ),
      ),
    );
    ask.answer.complete(picture);
    await tester.pump();
    await tester.pump();
    return ask.page;
  }

  /// Answers what is out, oldest first — until nothing is out: what the
  /// read-ahead asks behind each landing too.
  Future<void> land(WidgetTester tester) async {
    while (pending.isNotEmpty) {
      await answerTheOldest(tester);
    }
  }

  /// Stands on [page] and lands its picture: the asks out before it, oldest
  /// first, and no more. ⚠️What the read-ahead asks behind it stays out — a
  /// run that stands reads ahead (🗣️유저 2026-12-03, viewer-first-play-
  /// stalls-Q1), and landing that too left no page on its way to stand
  /// before; [land] lands it.
  Future<ui.Image> landed(WidgetTester tester, int page) async {
    at.value = page;
    await tester.pump();
    while (pending.isNotEmpty && await answerTheOldest(tester) != page) {}
    return tester.exportPreviewImage!;
  }

  List<int> pagesAsked() => [for (final (page, _) in asks) page];

  ViewportPagesPainter painter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find.byKey(const ValueKey<String>('export-preview-page')),
              )
              .painter!
          as ViewportPagesPainter;

  group('the panel wears what its document is', () {
    test('a file of pages is turned through; one of one page, as a picture, '
      'has no turner', () {
    PageTurnBar? turner(TurnedPage? page) =>
        exportPageTurner(page, onTurnTo: (_) {});
    expect(turner(viewerPage(0, 2)), isNotNull);
    expect(turner(viewerPage(0, 1)), isNull);
    expect(turner(viewerPage(0, 0)), isNull);
  });

  testWidgets('🚨one that runs stands on its player, a book on its page '
        'turner in the same band; a single picture on a still\'s', (
      tester,
    ) async {
      await pump(tester, document());
      expect(find.byKey(transport), findsOneWidget);
      expect(tester.exportTransportBar, findsOneWidget);
      expect(find.byKey(turner), findsNothing);
      expect(
        tester.exportTransport.sound,
        isNull,
        reason: 'the export keeps no loudness of its own: its sound cell '
            'stays where it is, off',
      );

      await pump(
        tester,
        document(runs: false, pages: 3),
        shape: ExportPreviewShape.book,
      );
      expect(find.byKey(transport), findsOneWidget);
      expect(tester.exportTransportBar, findsNothing);
      expect(find.byKey(turner), findsOneWidget);

      await pump(
        tester,
        document(runs: false, pages: 3),
        shape: ExportPreviewShape.single,
      );
      expect(find.byKey(transport), findsOneWidget);
      expect(
        tester.exportTransport.frameCount,
        1,
        reason: 'the drawings of a row are each ONE picture — what turns '
            'from one to the next is the list under the panel, and the '
            'band under each is a still\'s, its place kept and empty '
            '(H92-Q1)',
      );
      expect(find.byKey(turner), findsNothing);
    });

    // 🗣️H92-Q1 「자리는 남기고 비운다」 · -Q2 「빈 자리로 남긴다」 — and the
    // UI law: no band that comes and goes. ↩️A tab with nothing to write
    // had no band, nor a cel's one picture (검증/서피스 12-15, card
    // a-still-picture-preview-shows-no-playbar).
    double band(WidgetTester tester) =>
        tester.getSize(find.byKey(transport)).height;

    for (final shape in ExportPreviewShape.values) {
      testWidgets('🚨a tab whose file is ${shape.name} keeps its band\'s '
          'place, as tall, while it has nothing to write', (tester) async {
        await pump(tester, null, shape: shape);
        expect(find.byKey(transport), findsOneWidget);
        final empty = band(tester);

        final runs = shape == ExportPreviewShape.runs;
        await pump(tester, document(runs: runs, pages: 3), shape: shape);
        expect(band(tester), empty);
      });
    }

    testWidgets('🚨a cel\'s one picture keeps the place a film\'s transport '
        'stands in: the Cels list turned from one to the other moves '
        'nothing', (tester) async {
      await pump(
        tester,
        document(runs: false, pages: 3),
        shape: ExportPreviewShape.single,
      );
      final cel = band(tester);

      await pump(tester, document(pages: 3));
      expect(band(tester), cel);
    });

    testWidgets('a run of ONE frame keeps its transport — the rows are there, '
        'with nowhere to go', (tester) async {
      await pump(tester, document(pages: 1));
      expect(find.byKey(transport), findsOneWidget);
      expect(tester.exportTransport.frameCount, 1);
      expect(tester.exportTransport.onPlayPause, isNull);
    });

    testWidgets('IN and OUT are a row of the transport where the window '
        'hands a span, and are not there where it does not', (tester) async {
      const range = ValueKey<String>('export-transport-range');
      await pump(tester, document());
      expect(find.byKey(range), findsNothing);

      await pump(
        tester,
        document(),
        range: TransportRange(inFrame: 1, outFrame: 2, onChanged: (_, _) {}),
      );
      expect(find.byKey(range), findsOneWidget);
    });

    testWidgets('the file\'s name is on the plate — in the ink of what is '
        'off while it names a picture the run does not write', (tester) async {
      Text plate() => tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('canvas-document-name')),
          matching: find.anyText(),
        ),
      );

      await pump(tester, document(), fileName: 'A1.png');
      expect(plate().data, 'A1.png');
      expect(plate().style!.color, AppColors.text);

      await pump(tester, document(), fileName: 'A1', fileAbsent: true);
      expect(plate().data, 'A1');
      expect(
        plate().style!.color,
        AppColors.text.withValues(alpha: AppColors.offAlpha),
      );
    });

    // ↩️It wore no band (H92-Q1 「자리는 남기고 비운다」 since, card
    // a-still-picture-preview-shows-no-playbar).
    testWidgets('with nothing to write the panel says so, keeps its band\'s '
        'place empty and names nothing', (tester) async {
      await pump(tester, null, fileName: 'A1.png');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('export-preview-empty')),
          matching: find.text('Nothing to write'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(transport), findsOneWidget);
      expect(tester.exportTransport.frameCount, 1, reason: 'a still\'s');
      expect(
        find.byKey(const ValueKey<String>('canvas-document-name')),
        findsNothing,
      );
      expect(
        tester
            .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel))
            .hasContentToView,
        isFalse,
      );
    });

    testWidgets('open alpha stands on the canvas\'s checker; an opaque file '
        'on nothing', (tester) async {
      await pump(tester, document(opensAlpha: true));
      expect(painter(tester).ground, ViewportPageGround.checker);
      await pump(tester, document());
      expect(painter(tester).ground, ViewportPageGround.none);
    });

    testWidgets('🗣️F-315: its 1:1 is on the pill, as the viewer\'s is', (
      tester,
    ) async {
      await pump(tester, document());
      expect(
        find.byKey(const ValueKey<String>('canvas-viewport-reset')),
        findsOneWidget,
        reason: 'it was one tap away, behind the gear',
      );
    });

    testWidgets('its stage is a canvas-base panel\'s: no pasteboard, on '
        'black (F-179 · F-272)', (tester) async {
      await pump(tester, document());
      expect(
        tester.widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel))
            .canvasBase,
        isTrue,
      );
    });
  });

  group('the pixels a page is asked at', () {
    testWidgets('🚨never more than the file has: a small file fitted large is '
        'asked at its own pixels', (tester) async {
      await pump(tester, document());
      expect(
        painter(tester).viewport.zoom * painter(tester).effectiveRatio,
        greaterThan(1),
        reason: 'LIVENESS — the fit magnifies it',
      );
      expect(asks, [(0, small)]);
    });

    testWidgets('a large file fitted small is asked at the share of its '
        'pixels the view draws — the viewer\'s ladder, never less than is '
        'drawn', (tester) async {
      const large = CanvasSize(width: 4000, height: 3000);
      await pump(tester, document(size: large));
      final shown = painter(tester);
      final coverage = shown.viewport.zoom * shown.effectiveRatio;
      expect(coverage, lessThan(0.5), reason: 'LIVENESS — the fit reduces it');

      final (_, asked) = asks.single;
      final scale = asked.width / large.width;
      expect(
        scale,
        viewerRenderScaleFor(
          coverage,
          const Size(4000, 3000),
          drawnAtAnySize: false,
        ),
      );
      expect(scale, greaterThanOrEqualTo(coverage));
      expect(scale, lessThan(1));
      expect(asked.height, (large.height * scale).round());
    });

    testWidgets('a page of another size is a view nobody has framed yet: it '
        'is fitted again', (tester) async {
      await pump(tester, document());
      final before = painter(tester).viewport.zoom;
      await pump(
        tester,
        document(size: const CanvasSize(width: 640, height: 360)),
      );
      expect(painter(tester).viewport.zoom, closeTo(before / 10, before / 100));
    });

    testWidgets('🚨and a view a hand HAS framed is not kept for a page of '
        'another size: that page is fitted too', (tester) async {
      await pump(tester, document());
      final fitted = painter(tester).viewport.zoom;
      // A scrub on the pill's zoom readout.
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('canvas-viewport-zoom-label')),
        ),
      );
      for (var step = 0; step < 6; step += 1) {
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
      expect(
        painter(tester).viewport.zoom,
        isNot(closeTo(fitted, fitted / 100)),
        reason: 'LIVENESS: the hand framed it',
      );

      await pump(
        tester,
        document(size: const CanvasSize(width: 640, height: 360)),
      );
      expect(painter(tester).viewport.zoom, closeTo(fitted / 10, fitted / 100));
    });
  });

  group('the picture that is up', () {
    testWidgets('one ask is out at a time, and it is the latest: frames a '
        'hand passes are not rendered', (tester) async {
      await pump(tester, document());
      for (final page in [1, 2, 3]) {
        at.value = page;
        await tester.pump();
      }
      expect(
        pagesAsked(),
        [0],
        reason: 'the first ask has not answered, and nothing queues behind it',
      );

      await land(tester);
      expect(pagesAsked(), [0, 3]);
    });

    // 🗣️F-617 (유저 2026-11-19): 「법을 그냥 타임라인 플립이랑 똑같이
    // 준비안되면 이전 재생헤드에 서고 이전 그림 보여주게 통일」 · 「첫 로딩?
    // 전엔 로딩창띄우고」. ↩️F-315 (10-08, 「준비안된상태면 지금 이전그림
    // 보여주는데 그게아니라 … 로딩창같은거」) took the frame before down
    // under a playhead that had gone on, and the ring stood in its place.
    testWidgets('🚨a hand on the transport: the playhead and the picture '
        'stand on the frame shown until the frame it goes to has landed, and '
        'go together — the first frame is waited for under the loading '
        'ring', (tester) async {
      await pump(tester, document());
      expect(loading, findsOneWidget, reason: 'nothing has landed yet');
      final first = await landed(tester, 0);
      expect(loading, findsNothing);

      tester.exportTransport.onSeek!(2);
      await tester.pump();
      expect(
        pagesAsked(),
        [0, 1],
        reason: 'the frame it goes to waits its turn behind the one read '
            'ahead — one ask out at a time (viewer-first-play-stalls-Q1: a '
            'run that stands reads ahead)',
      );
      expect(
        tester.exportTransport.currentFrame,
        0,
        reason: 'the playhead went before its picture',
      );
      expect(at.value, 0);
      expect(identical(tester.exportPreviewImage, first), isTrue);
      expect(loading, findsNothing);

      await land(tester);
      expect(tester.exportTransport.currentFrame, 2);
      expect(at.value, 2);
      expect(tester.exportPreviewImage, isNotNull);
      expect(identical(tester.exportPreviewImage, first), isFalse);
      expect(loading, findsNothing);

      // A frame already drawn is there the moment it is turned back to.
      tester.exportTransport.onSeek!(0);
      await tester.pump();
      expect(at.value, 0);
      expect(identical(tester.exportPreviewImage, first), isTrue);
      expect(pending, isEmpty, reason: 'and nothing is asked for it again');
    });

    testWidgets('🗣️F-617: every step pressed is a step taken — two pressed '
        'while a frame is on its way walk two, each once its frame is '
        'there; and a step stops at the end', (tester) async {
      await pump(tester, document(pages: 3));
      await landed(tester, 0);
      final forward = find.byKey(
        const ValueKey<String>('export-transport-step-forward'),
      );

      await tester.tap(forward);
      await tester.pump();
      await tester.tap(forward);
      await tester.pump();
      expect(at.value, 0, reason: 'frame 1 is on its way');
      expect(pagesAsked(), [0, 1], reason: 'the second waits its turn');

      await land(tester);
      expect(at.value, 2, reason: 'the second counted from where it stood');
      expect(pagesAsked(), [0, 1, 2]);

      await tester.tap(forward);
      await tester.pump();
      expect(at.value, 2);
      expect(pending, isEmpty);
    });

    testWidgets('🚨a hand running along the track while a frame is on its '
        'way sends ONE more: the last it stops on', (tester) async {
      await pump(tester, document(pages: 6));
      await landed(tester, 0);
      for (final frame in [1, 2, 3, 4, 5]) {
        tester.exportTransport.onSeek!(frame);
        await tester.pump();
      }
      expect(pagesAsked(), [0, 1], reason: 'one out at a time');

      await land(tester);
      expect(pagesAsked(), [0, 1, 5], reason: 'the frames passed are not');
      expect(at.value, 5);
    });

    testWidgets('🗣️F-617: a book\'s page lands at once, under the loading '
        'ring on that page alone (「pdf 볼때처럼 여러 페이지가 존재할땐 해당 '
        '페이지만 로딩창」)', (tester) async {
      await pump(
        tester,
        document(runs: false, pages: 3),
        shape: ExportPreviewShape.book,
      );
      await landed(tester, 0);
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preview-next-page-button')),
      );
      await tester.pump();
      expect(at.value, 1);
      expect(tester.exportPreviewImage, isNull);
      expect(loading, findsOneWidget);
    });

    testWidgets('🚨a move that waits when the document becomes another lands '
        'nowhere — and the steps after it are not kept waiting', (
      tester,
    ) async {
      await pump(tester, document());
      await landed(tester, 0);
      tester.exportTransport.onSeek!(2);
      await tester.pump();
      expect(at.value, 0, reason: 'frame 2 is on its way');

      await pump(tester, document(subject: 'another'));
      await land(tester);
      expect(at.value, 0, reason: 'a frame of the document gone');

      await tester.tap(
        find.byKey(const ValueKey<String>('export-transport-step-forward')),
      );
      await tester.pump();
      await land(tester);
      expect(at.value, 1);
    });

    testWidgets('🚨a setting that changes the LOOK takes the picture down: the '
        'panel says it is loading until the new one lands — through a second '
        'change too', (tester) async {
      await pump(tester, document(look: 'a'));
      final first = await landed(tester, 0);
      asks.clear();

      await pump(tester, document(look: 'b'));
      expect(
        tester.exportPreviewImage,
        isNull,
        reason: 'the look before stood in for it',
      );
      expect(loading, findsOneWidget);
      expect(asks, hasLength(1), reason: 'the page is owed a new render');

      await pump(tester, document(look: 'c'));
      expect(tester.exportPreviewImage, isNull);
      expect(loading, findsOneWidget);

      await land(tester);
      expect(tester.exportPreviewImage, isNotNull);
      expect(identical(tester.exportPreviewImage, first), isFalse);
      expect(loading, findsNothing);
    });

    testWidgets('after a change of look every page is owed a new render — a '
        'page drawn in the old look is not what a turn to it shows', (
      tester,
    ) async {
      await pump(tester, document(look: 'a'));
      final second = await landed(tester, 1);
      await landed(tester, 0);

      asks.clear();
      await pump(tester, document(look: 'b'));
      await land(tester);
      at.value = 1;
      await tester.pump();

      expect(identical(tester.exportPreviewImage, second), isFalse);
      // Asked in the new look — by the read-ahead behind page 0, as a run
      // that stands reads ahead (viewer-first-play-stalls-Q1): ↩️asked at
      // the turn to it, when nothing read ahead.
      expect(pagesAsked(), contains(1));
    });

    testWidgets('a look kept is nothing asked again', (tester) async {
      await pump(tester, document(look: ('a', 1)));
      await landed(tester, 0);
      asks.clear();
      await pump(tester, document(look: ('a', 1)));
      expect(asks, isEmpty);
    });

    testWidgets('another SUBJECT is another thing to look at: nothing of the '
        'last is kept — nor of a sheet of another size', (tester) async {
      await pump(tester, document(subject: 'sequence'));
      await landed(tester, 0);

      await pump(tester, document(subject: 'image'));
      expect(tester.exportPreviewImage, isNull);
      await land(tester);
      expect(tester.exportPreviewImage, isNotNull);

      await pump(
        tester,
        document(
          subject: 'image',
          look: 'paper',
          size: const CanvasSize(width: 36, height: 64),
        ),
      );
      expect(
        tester.exportPreviewImage,
        isNull,
        reason: 'a picture of another shape was drawn into this page',
      );
    });
  });

  group('the run', () {
    Future<void> pressPlay(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('export-transport-play')),
      );
      await tester.pump();
    }

    const frame = Duration(milliseconds: 42);

    testWidgets('plays the frames that have landed, one a tick, and stops '
        'on the last', (tester) async {
      await pump(tester, document(pages: 3));
      for (final page in [2, 1, 0]) {
        await landed(tester, page);
      }

      await pressPlay(tester);
      expect(tester.exportTransport.playing, isTrue);
      await tester.pump(frame);
      expect(at.value, 1);
      await tester.pump(frame);
      expect(at.value, 2);
      await tester.pump(frame);
      expect(tester.exportTransport.playing, isFalse);
      expect(at.value, 2);
    });

    testWidgets('🚨the playhead WAITS for a frame that has not landed', (
      tester,
    ) async {
      await pump(tester, document(pages: 3));
      await landed(tester, 0);

      await pressPlay(tester);
      for (var tick = 0; tick < 5; tick += 1) {
        await tester.pump(frame);
      }
      expect(tester.exportTransport.playing, isTrue);
      expect(at.value, 0, reason: 'it walked past a frame that is not there');
      await pressPlay(tester);
      expect(tester.exportTransport.playing, isFalse);
    });

    testWidgets('a run stops when the document becomes another', (
      tester,
    ) async {
      await pump(tester, document(pages: 3));
      for (final page in [1, 0]) {
        await landed(tester, page);
      }
      await pressPlay(tester);
      expect(tester.exportTransport.playing, isTrue);

      await pump(tester, document(subject: 'another', pages: 3));
      expect(tester.exportTransport.playing, isFalse);
    });

    testWidgets('a step on the transport is reported to the window', (
      tester,
    ) async {
      await pump(tester, document());
      await tester.tap(
        find.byKey(const ValueKey<String>('export-transport-step-forward')),
      );
      await tester.pump();
      expect(at.value, 1);
      expect(tester.exportTransport.currentFrame, 1);
    });

    testWidgets('a book\'s page is turned on its page turner', (tester) async {
      await pump(
        tester,
        document(runs: false, pages: 3),
        shape: ExportPreviewShape.book,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preview-next-page-button')),
      );
      await tester.pump();
      expect(at.value, 1);
    });

    testWidgets('while an export runs nothing here turns the picture: the '
        'transport takes no press, and a run under way stops', (tester) async {
      await pump(tester, document(pages: 3));
      for (final page in [1, 0]) {
        await landed(tester, page);
      }
      await pressPlay(tester);
      expect(tester.exportTransport.playing, isTrue);

      await pump(tester, document(pages: 3), enabled: false);
      expect(tester.exportTransport.playing, isFalse);
      expect(tester.exportTransport.onPlayPause, isNull);
      expect(tester.exportTransport.onSeek, isNull, reason: 'its track');
      expect(tester.exportTransport.onStep, isNull, reason: 'its steps');
      await tester.tap(
        find.byKey(const ValueKey<String>('export-transport-step-forward')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(at.value, 0);

      await pump(
        tester,
        document(runs: false, pages: 3),
        shape: ExportPreviewShape.book,
        enabled: false,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preview-next-page-button')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(at.value, 0);
    });
  });
}
