import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/brush/canvas_stage.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_preview_document.dart';
import 'package:anicel/src/ui/export/export_preview_panel.dart';
import 'package:anicel/src/ui/media/media_viewer_tab_host.dart';
import 'package:anicel/src/ui/media/viewer_sound.dart';
import 'package:anicel/src/ui/playback/audio_windowed_upload.dart'
    show OutputComing;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/empty_state_text.dart';

import '../../helpers/fake_pdf_document.dart';
import '../../helpers/recording_viewer_sound.dart';

/// 🗣️F-515 (유저 2026-10-31): 「배경이면 바닥이나 상단에 도킹된 패널 …
/// 그걸 기준으로 영역 정하도록」 — what a canvas panel says at its middle,
/// the line of a panel with nothing to show and the mark of a page still
/// to come, stands at the middle of what is seen of it ([StandsOnTheStage]):
/// a viewer lying on the floor under the timeline says it above the
/// timeline, not half behind it
/// (an-empty-viewer-on-the-floor-says-so-behind-the-timeline, 2026-12-12).
void main() {
  late EditorSessionManager session;
  late MediaViewerSlot slot;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    slot = MediaViewerSlot();
  });

  tearDown(() {
    PdfRenderService.debugResetForTests();
    slot.dispose();
    session.dispose();
  });

  const panelSize = Size(900, 600);

  /// What the timeline floating over the floor covers of it — its foot.
  const timelineOver = 260.0;

  /// The viewer as it lies on the floor, the timeline over its foot — of
  /// [on], or the test's session, its sound [sound]'s.
  Future<void> pumpViewerOnTheFloor(
    WidgetTester tester, {
    EditorSessionManager? on,
    ViewerSound? sound,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: panelSize,
              child: CanvasFloorInsets(
                insets: const EdgeInsets.only(bottom: timelineOver),
                child: MediaViewerTabHost(
                  viewerId: 'media-viewer',
                  session: on ?? session,
                  request: slot.request,
                  position: slot.position,
                  sound: sound,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// A session whose conform store reads any sound as two seconds of one.
  EditorSessionManager heardSession() {
    final heard = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: AudioConformStore(
        resolveConformPath: (_) => null,
        runner: (request) async => ConformResult(
          outcome: ConformOutcome.built,
          peaks: AudioPeaks(
            bucketsPerSecond: 80,
            peaks: Float32List.fromList([
              for (var bucket = 0; bucket < 160; bucket += 1)
                if (bucket.isEven) 0.9 else 0.2,
            ]),
          ),
          samples: Float32List(2 * 48000),
          channels: 1,
          sampleRate: 48000,
          frames: 2 * 48000,
        ),
        log: (_) {},
      ),
    );
    addTearDown(heard.dispose);
    return heard;
  }

  /// [heard]'s viewer on the floor, a sound open in it as its face.
  Future<void> pumpASoundOnTheFloor(
    WidgetTester tester,
    EditorSessionManager heard, {
    ViewerSound? sound,
  }) async {
    await pumpViewerOnTheFloor(tester, on: heard, sound: sound);
    slot.request.value = const MediaViewerRequest(
      path: 'C:/work/line.wav',
      kind: MediaAssetKind.audio,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('media-viewer-face')),
      findsOneWidget,
      reason: 'the premise: the sound stands as its face',
    );
  }

  /// The stage [found] stands on, in the window's coordinates: its panel's
  /// ([CanvasStage]), which is in the content's own.
  Rect stageOf(WidgetTester tester, Finder found) {
    final stage = tester
        .element(found)
        .getInheritedWidgetOfExactType<CanvasStage>()!;
    final content = tester.getRect(find.byWidget(stage.child).first);
    expect(
      (stage.rect.center - (content.center - content.topLeft)).distance,
      greaterThan(4),
      reason: 'the premise: what is seen is not the panel, its middle not '
          'the panel\'s',
    );
    return stage.rect.shift(content.topLeft);
  }

  /// [found] stands at the middle of its stage.
  void expectAtTheStagesMiddle(WidgetTester tester, Finder found) {
    final stage = stageOf(tester, found);
    final at = tester.getCenter(found);
    expect(at.dx, moreOrLessEquals(stage.center.dx, epsilon: 0.5));
    expect(at.dy, moreOrLessEquals(stage.center.dy, epsilon: 0.5));
  }

  Rect panelOf(WidgetTester tester) => tester.getRect(
    find.byKey(const ValueKey<String>('canvas-editor-panel-shell')),
  );

  testWidgets('🚨a viewer on the floor with nothing to view says so above '
      'the timeline over it, at the middle of what is seen', (tester) async {
    await pumpViewerOnTheFloor(tester);
    final message = find.byKey(const ValueKey<String>('media-viewer-message'));
    expect(message, findsOneWidget);

    expectAtTheStagesMiddle(tester, message);
    expect(
      tester.getRect(find.text(AppText.strings.mediaViewerEmpty)).bottom,
      lessThan(panelOf(tester).bottom - timelineOver),
      reason: 'the line clear of the timeline over the floor',
    );
  });

  testWidgets('a page on its way stands its mark at the middle of what is '
      'seen of the viewer on the floor', (tester) async {
    final fake = FakePdfDocument(
      pageSizes: List<ui.Size>.filled(2, const ui.Size(595, 842)),
    )..holdRender(0);
    final opened = Completer<FakePdfDocument>();
    PdfRenderService.debugOpenerOverride = (_) => opened.future;
    await pumpViewerOnTheFloor(tester);
    slot.request.value = const MediaViewerRequest(
      path: 'C:/work/conte.pdf',
      kind: MediaAssetKind.pdf,
    );
    await tester.pump();
    final loading = find.byKey(const ValueKey<String>('media-viewer-loading'));
    expect(loading, findsOneWidget, reason: 'the file is opening');
    expectAtTheStagesMiddle(tester, loading);

    opened.complete(fake);
    for (var i = 0; i < 4; i += 1) {
      await tester.pump();
    }
    expect(loading, findsOneWidget, reason: 'the page is held');
    expectAtTheStagesMiddle(tester, loading);
    fake.releaseRender(0);
    for (var i = 0; i < 4; i += 1) {
      await tester.pump();
    }
  });

  /// The export window's preview over [document].
  Future<void> pumpExportPreview(
    WidgetTester tester,
    ExportPreviewDocument? document,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: panelSize,
              child: ExportPreviewPanel(
                session: session,
                shape: ExportPreviewShape.runs,
                document: document,
                page: 0,
                onPage: (_) {},
                nothingToShow: 'Nothing to write',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  // 🚨F-71-Q7 took a sound's scrollbars, not its transport: the floor's
  // went with its panbars' capsules, and a sound laid there had nothing to
  // press play on (a-sound-viewer-on-the-floor-has-no-transport).
  testWidgets('🚨a sound laid on the floor stands its transport over the '
      'timeline over it, and its face over its transport', (tester) async {
    await pumpASoundOnTheFloor(tester, heardSession());

    expect(
      find.byKey(const ValueKey<String>('media-viewer-transport-play')),
      findsOneWidget,
    );
    final transport = tester.getRect(
      find.byKey(const ValueKey<String>('canvas-transport')),
    );
    expect(
      transport.bottom,
      lessThanOrEqualTo(panelOf(tester).bottom - timelineOver),
      reason: 'the transport clear of the timeline over the floor',
    );
    expect(
      tester
          .getRect(find.byKey(const ValueKey<String>('media-viewer-face')))
          .bottom,
      lessThanOrEqualTo(transport.top),
      reason: 'what is seen framed clear of the transport standing there',
    );
  });

  testWidgets('a run waiting for its sound stands its mark at the middle of '
      'what is seen of the viewer on the floor, over the face', (
    tester,
  ) async {
    final heard = heardSession();
    final sound = RecordingViewerSound(heard.audioConformStore)
      ..answers = const OutputComing();
    await pumpASoundOnTheFloor(tester, heard, sound: sound);

    final play = find.byKey(
      const ValueKey<String>('media-viewer-transport-play'),
    );
    await tester.tap(play);
    await tester.pump();
    final loading = find.byKey(const ValueKey<String>('media-viewer-loading'));
    expect(loading, findsOneWidget, reason: 'the run waits for its sound');
    expectAtTheStagesMiddle(tester, loading);

    await tester.tap(play);
    await tester.pump();
  });

  testWidgets('the export window\'s preview with nothing to write says so at '
      'the middle of what is seen, under the pill\'s band', (tester) async {
    await pumpExportPreview(tester, null);

    expectAtTheStagesMiddle(
      tester,
      find.byKey(const ValueKey<String>('export-preview-empty')),
    );
  });

  testWidgets('the export window\'s page on its way stands its mark at the '
      'middle of what is seen, over its transport', (tester) async {
    final asked = <Completer<ui.Image?>>[];
    await pumpExportPreview(
      tester,
      ExportPreviewDocument(
        subject: 'file',
        look: 'plain',
        pageCount: 4,
        framesPerSecond: 24,
        sizeOf: (_) => const CanvasSize(width: 64, height: 36),
        renderAt: (page, size) {
          final answer = Completer<ui.Image?>();
          asked.add(answer);
          return answer.future;
        },
      ),
    );
    final loading = find.byKey(
      const ValueKey<String>('export-preview-loading'),
    );
    expect(loading, findsOneWidget, reason: 'the page is asked, not drawn');
    expectAtTheStagesMiddle(tester, loading);
    for (final answer in asked) {
      answer.complete(null);
    }
  });

  testWidgets('a timesheet on the floor with no cut under the playhead says '
      'so above the timeline over it', (tester) async {
    final inkController = TimesheetInkController(store: BrushFrameStore());
    addTearDown(inkController.dispose);
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(brushTool.dispose);
    session.cutVerbs.createCut();
    final track = session.repository.requireProject().tracks.first;
    session.repository.updateCutLeadingGap(
      cutId: track.cuts[1].id,
      leadingGapFrames: 4,
    );
    session.selectGlobalFrame(track.cuts[0].duration + 1);

    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: panelSize,
              child: CanvasFloorInsets(
                insets: const EdgeInsets.only(bottom: timelineOver),
                child: TimesheetTabHost(
                  session: session,
                  viewport: CanvasViewport(),
                  onViewportChanged: (_) {},
                  inkController: inkController,
                  brushToolState: brushTool,
                  brushAllowed: false,
                  onBrushAllowedChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final line = find.descendant(
      of: find.byKey(const ValueKey<String>('timesheet-empty-no-cut')),
      matching: find.byType(EmptyStateText),
    );
    expect(line, findsOneWidget, reason: 'the premise: the gap\'s panel');
    expectAtTheStagesMiddle(tester, line);
    expect(
      tester.getRect(find.text(AppText.strings.noCutSelected)).bottom,
      lessThan(panelOf(tester).bottom - timelineOver),
      reason: 'the line clear of the timeline over the floor',
    );
  });
}
