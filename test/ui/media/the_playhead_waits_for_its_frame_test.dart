import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/services/persistence/app_memory_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_viewer_tab_host.dart';
import 'package:anicel/src/ui/media/viewer_raster_budget.dart';

import '../../helpers/fake_pdf_document.dart';

/// 🚨★★★**THE PLAYHEAD WAITS. IT DOES NOT WALK PAST A FRAME THAT IS NOT
/// THERE, AND IT DOES NOT DRAW THE LAST ONE INSTEAD.**
///
/// 🪦This file replaces `the_viewer_does_not_flash_white_test`, which pinned
/// the opposite: 「turning to a page that has not rendered keeps the last
/// picture on screen」. That was a real answer to a real report — 유저
/// 2026-08-31, on a video reference: 「첫 재생때 … 흰 화면이 엄청나게
/// 깜빡이면서 재생됨」 — and it was the wrong one.
///
/// 유저 2026-08-31, on seeing it: 「직전그림을 유지하게 하는건 진짜 아니라고
/// 생각하거든? … 유지하지말고 **로드할때까지 멈춰있어야지**」, and then,
/// correcting the word: 「그림을 유지한다는게 아니라 **그 곳에 멈춘다**는거야」.
///
/// The reason is not taste. **A held picture cannot be told apart from a
/// hold the animator drew** — and telling those apart is the one judgement
/// a reference viewer exists to support. Parking the playhead makes the
/// screen honest again: the picture stays because the playhead is genuinely
/// on that frame.
///
/// 🗣️F-617 (유저 2026-11-19): a hand's step parks too — 「준비안되면 이전
/// 재생헤드에 서고 이전 그림 보여주게」: the playhead stays on the frame it
/// shows until the one it goes to has landed (`MediaRun.moves`).
///
/// ⚠️The CANVAS is the opposite and is also right. It judges timing against
/// sound, so it holds real time and drops frames — `AudioPlaybackSync` said
/// so in one line: 「frames drop, time never stretches」. A player looking at
/// reference has nothing riding on the clock, so it buffers. ↩️The canvas
/// waits too now, under one law with this viewer (F-365,
/// viewer-plays-by-the-one-playback-law) — for its sound as well
/// (playback-waits-for-its-sound), and the fallback that line was written
/// in is gone.
void main() {
  late EditorSessionManager session;
  late MediaViewerSlot slot;
  var opens = 0;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    slot = MediaViewerSlot();
    opens = 0;
  });

  tearDown(() {
    PdfRenderService.debugResetForTests();
    ViewerRasterBudget.debugPageBytesOverride = null;
    AppMemory.settings.value = const AppMemorySettings();
    slot.dispose();
    session.dispose();
  });

  /// Opens a document of [pages], the renders of [held] waiting for
  /// [FakePdfDocument.releaseRender] from the first — ⚠️held before it
  /// opens: a run that stands reads ahead (viewer-first-play-stalls-Q1), and
  /// a page held after the open has landed already.
  Future<FakePdfDocument> open(
    WidgetTester tester, {
    required int pages,
    double? framesPerSecond,
    Set<int> held = const {},
  }) async {
    opens += 1;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    slot.request.value = null;
    slot.position.value = 0;

    final fake = FakePdfDocument(
      pageSizes: List<ui.Size>.filled(pages, const ui.Size(595, 842)),
      framesPerSecond: framesPerSecond,
    );
    held.forEach(fake.holdRender);
    PdfRenderService.debugOpenerOverride = (_) async => fake;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: slot.position,
            builder: (context, position, _) => MediaViewerTabHost(
              viewerId: 'media-viewer',
              session: session,
              request: slot.request,
              position: slot.position,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    slot.request.value = MediaViewerRequest(
      path: 'C:/work/clip-$opens.pdf',
      kind: MediaAssetKind.pdf,
    );
    await tester.pumpAndSettle();
    return fake;
  }

  /// What the page painter was actually handed this frame.
  ///
  /// ⛔Read from the painter rather than from a golden: the question is
  ///「WHICH page reached the screen」, and a golden of one grey rectangle
  /// looks like a golden of another.
  ui.Image? drawnImage(WidgetTester tester) {
    final paint = tester.widget<CustomPaint>(
      find.byKey(const ValueKey<String>('media-viewer-page')),
    );
    // One page — a sound's waveform, a movie's frame: the painter's
    // pages are the ones on screen, and these documents show one.
    final pages =
        (paint.painter as dynamic).pages
            as List<({Rect rect, ui.Image? image})>;
    return pages.single.image;
  }

  // 🗣️F-617 (유저 2026-11-19): 「법을 그냥 타임라인 플립이랑 똑같이
  // 준비안되면 이전 재생헤드에 서고 이전 그림 보여주게 통일」. ↩️The playhead
  // went at once and drew NOTHING until its page landed — a black frame
  // under the hand (the old law: never page 0 on a playhead that says 1).
  testWidgets('🚨a step to a page whose raster has not landed stands on the '
      'page shown — the playhead with its picture — and goes once it lands',
      (tester) async {
    // A document that shows ONE page at a time — a movie's frame. A book's
    // pages each draw at their own place (F-201), so no page there can
    // stand in for another.
    final fake = await open(
      tester,
      pages: 3,
      framesPerSecond: 24,
      held: {1},
    );
    final first = drawnImage(tester);
    expect(first, isNotNull, reason: 'fixture: page 0 landed');

    await tester.tap(
      find.byKey(const ValueKey<String>('media-viewer-transport-step-forward')),
    );
    await tester.pump();

    expect(slot.position.value, 0, reason: 'the playhead went before page 1');
    expect(
      drawnImage(tester),
      same(first),
      reason: 'page 0 is drawn on the playhead that says 0',
    );

    fake.releaseRender(1);
    await tester.pumpAndSettle();
    expect(slot.position.value, 1);
    final second = drawnImage(tester);
    expect(second, isNotNull);
    expect(second, isNot(same(first)), reason: 'and page 1 lands as itself');
  });

  testWidgets('🚨playing does not advance onto a frame that has not landed, '
      'and carries on when the cushion refills', (tester) async {
    // 24fps so a tick is 41ms — short enough that the pumps below cross
    // several of them, which is the point: the playhead must STILL be where
    // it was.
    // Everything past the first page is held, so the buffer cannot fill.
    final fake = await open(
      tester,
      pages: 12,
      framesPerSecond: 24,
      held: {for (var page = 1; page < 12; page += 1) page},
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('media-viewer-transport-play')),
    );
    await tester.pump();
    final parkedAt = slot.position.value;

    // Ten ticks' worth of clock with nothing decoded.
    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 42));
    }
    expect(
      slot.position.value,
      parkedAt,
      reason:
          '🚨the wall clock ran and the playhead did not — 「로드할때까지 '
          '멈춰있어야지」. The old law would be ten frames further on, '
          'showing the same picture the whole way.',
    );
    expect(
      drawnImage(tester),
      isNotNull,
      reason:
          'and the picture IS there: the playhead is parked on a frame it '
          'has, which is why holding it is honest now',
    );

    // Let the buffer fill and the playhead carries on by itself.
    for (var page = 1; page < 12; page += 1) {
      fake.releaseRender(page);
    }
    await tester.pumpAndSettle();
    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 42));
    }
    expect(
      slot.position.value,
      greaterThan(parkedAt),
      reason: 'a parked playhead is parked, not stopped',
    );
  });

  // 🗣️F-499 (유저 2026-10-29): 「재생누르고 멈춰있을때 … 멈출땐 화면중앙에
  // 그림은 유지한채 로딩 ui 띄우도록? 미디어플레이어들이 하는거처럼」 — Q1
  // 「뷰어만」: the F-315 widget, over the picture the run is parked on.
  group('🗣️parked, it stands the loading widget in the middle', () {
    final loading = find.byKey(const ValueKey<String>('media-viewer-loading'));
    final play = find.byKey(
      const ValueKey<String>('media-viewer-transport-play'),
    );

    /// A run of twelve pages parked on the first, the rest not drawn.
    Future<FakePdfDocument> parked(WidgetTester tester) async {
      final fake = await open(
        tester,
        pages: 12,
        framesPerSecond: 24,
        held: {for (var page = 1; page < 12; page += 1) page},
      );
      expect(loading, findsNothing, reason: '⛔premise: page 0 landed');
      await tester.tap(play);
      await tester.pump();
      for (var frame = 0; frame < 3; frame += 1) {
        await tester.pump(const Duration(milliseconds: 42));
      }
      expect(loading, findsOneWidget, reason: 'the run waits');
      expect(drawnImage(tester), isNotNull, reason: 'over its picture');
      return fake;
    }

    testWidgets('and going on, takes it down', (tester) async {
      final fake = await parked(tester);
      final parkedAt = slot.position.value;
      for (var page = 1; page < 12; page += 1) {
        fake.releaseRender(page);
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 42));
      expect(slot.position.value, greaterThan(parkedAt), reason: 'premise');
      expect(loading, findsNothing);
    });

    testWidgets('and stopped there, takes it down', (tester) async {
      await parked(tester);
      await tester.tap(play);
      await tester.pump();
      expect(loading, findsNothing);
    });
  });

  testWidgets('🚨ONE frame landing does not unpark it — it waits for the '
      'cushion', (tester) async {
    final fake = await open(
      tester,
      pages: 12,
      framesPerSecond: 24,
      held: {for (var page = 1; page < 12; page += 1) page},
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('media-viewer-transport-play')),
    );
    await tester.pump();
    // Parked first: a frame that is ready before the first tick is simply
    // played, with no cushion to wait for.
    for (var frame = 0; frame < 3; frame += 1) {
      await tester.pump(const Duration(milliseconds: 42));
    }
    final parkedAt = slot.position.value;

    fake.releaseRender(1);
    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 42));
    }
    expect(
      fake.renderRequests.map((request) => request.$1),
      contains(2),
      reason: 'fixture: frame 1 landed and the read-ahead moved on',
    );
    expect(
      slot.position.value,
      parkedAt,
      reason:
          '🚨「로드가 안되고있으면 5초분만큼? 로드될떄까지 멈추는?」 — moving '
          'on ONE ready frame plays it, runs dry and parks again: a '
          'stutter, not playback',
    );
  });

  testWidgets('🚨a page that fills the budget alone still plays — a page at '
      'a time, and never onto a page it has not got', (tester) async {
    // Budgets count in pages at factor 1.
    AppMemory.settings.value = AppMemorySettings(
      allowanceBytes: session.deviceCacheBudgets.total,
    );
    final probe = await open(tester, pages: 1, framesPerSecond: 24);
    final (_, width, height) = probe.renderRequests.first;
    // The budget is four of these: one page, the one on screen — no cushion
    // at all (a page at the render cap on a device at the floor).
    ViewerRasterBudget.debugPageBytesOverride = width * height;

    await open(tester, pages: 6, framesPerSecond: 24);
    await tester.tap(
      find.byKey(const ValueKey<String>('media-viewer-transport-play')),
    );
    await tester.pump();
    var blank = 0;
    for (var tick = 0; tick < 40 && slot.position.value < 5; tick += 1) {
      await tester.pump(const Duration(milliseconds: 42));
      if (drawnImage(tester) == null) {
        blank += 1;
      }
    }
    expect(
      slot.position.value,
      5,
      reason:
          'it plays: a run that asked for nothing ahead would stand on its '
          'first page for good',
    );
    expect(
      blank,
      0,
      reason: '🚨and it never turns onto a page that has not landed',
    );
  });
}
