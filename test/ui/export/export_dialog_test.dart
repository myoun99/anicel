import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_size_mode.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/xdts_sheet_form.dart';
import 'package:anicel/src/models/xdts_viewer_sheet.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/services/persistence/app_export_settings_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_job.dart'
    show untrimmedExport;
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/held_pictures.dart';
import 'package:anicel/src/ui/export/png_sequence_export_service.dart';
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/export_cels_board_probe.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/project_scratch_folder.dart' show deleteAfterSessionEnds;
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import 'fake_ffmpeg_process.dart';
import '../../helpers/temp_dir.dart';

import '../../helpers/files_written_under.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_scope_pick.dart';
import '../../helpers/export_tab_pick.dart';
import '../../helpers/the_tree_goes_first.dart';

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  opensTheEnginesScreens();
  late Directory temp;

  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('qa-export-dialog');
  });

  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  // Cels are numbered by their frame NAME (an unnamed frame is the
  // in-between mark and exports no file), so the fixture ids' digits double
  // as the cel numbers: 'f1' is cel 1.
  Frame frame(String id) => Frame(
    id: FrameId(id),
    duration: 1,
    name: id.replaceAll(RegExp('[^0-9]'), ''),
  );

  /// Two cuts (2 + 3 frames) on the active track, a third cut on another
  /// track that exports must never touch. The first cut's drawing layer
  /// carries two authored cels (no brush artwork — surfaces stay empty).
  EditorSessionManager exportSession({
    ProjectFrameRate frameRate = ProjectFrameRate.fps24,
    bool celsExposed = true,
    List<Layer> seLayers = const [],
    int moreCels = 0,
    TimesheetSheetKind sheetKind = TimesheetSheetKind.sixSeconds,
    String? logo,
    bool cutsLinked = false,
    String? direction,
  }) {
    return EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: const CanvasSize(width: 32, height: 18),
        frameRate: frameRate,
        timesheetInfo: TimesheetInfo(logoAssetPath: logo),
        // The two cuts of the active track as a 겸용 pair, their A rows one.
        linkRegistry: cutsLinked
            ? LayerLinkRegistry(
                groups: [
                  LayerLinkGroup(
                    id: 'pair',
                    members: const [
                      LayerLinkMember(
                        trackId: TrackId('track'),
                        cutId: CutId('cut'),
                        layerId: LayerId('layer'),
                      ),
                      LayerLinkMember(
                        trackId: TrackId('track'),
                        cutId: CutId('cut-b'),
                        layerId: LayerId('layer-b'),
                      ),
                    ],
                  ),
                ],
              )
            : null,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            seLayers: seLayers,
            cuts: [
              Cut(
                id: const CutId('cut'),
                name: 'Cut',
                duration: 2,
                canvasSize: const CanvasSize(width: 8, height: 8),
                metadata: CutMetadata(sheetKind: sheetKind),
                layers: [
                  Layer(
                    id: const LayerId('layer'),
                    name: 'A',
                    mark: const LayerMark(process: LayerProcess.key),
                    frames: [frame('f1'), frame('f2')],
                    timeline: celsExposed ? null : const {},
                  ),
                  for (var index = 0; index < moreCels; index += 1)
                    Layer(
                      id: LayerId('more-$index'),
                      name: 'K$index',
                      mark: const LayerMark(process: LayerProcess.key),
                      frames: const [],
                    ),
                  if (direction != null)
                    Layer(
                      id: const LayerId('direction'),
                      name: 'D',
                      kind: LayerKind.instruction,
                      frames: const [],
                      timeline: const {},
                      instructions: SplayTreeMap.of({
                        0: InstructionEvent(
                          instructionId: direction,
                          length: 1,
                        ),
                      }),
                    ),
                  createCameraLayer(cutId: const CutId('cut')),
                ],
              ),
              Cut(
                id: const CutId('cut-b'),
                name: 'Cut B',
                duration: 3,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  Layer(
                    id: const LayerId('layer-b'),
                    name: 'A',
                    mark: const LayerMark(process: LayerProcess.key),
                    frames: const [],
                  ),
                  createCameraLayer(cutId: const CutId('cut-b')),
                ],
              ),
            ],
          ),
          Track(
            id: const TrackId('other-track'),
            name: 'Other',
            cuts: [
              Cut(
                id: const CutId('cut-c'),
                name: 'Cut C',
                duration: 10,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [createCameraLayer(cutId: const CutId('cut-c'))],
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
  }

  Future<ExportDialogState> pumpDialog(
    WidgetTester tester,
    EditorSessionManager session, {
    ExportDirectoryPicker? exportDirectoryPicker,
    VideoExportService videoExportService = const VideoExportService(),
    AppExportSettingsStore? settingsStore,
    ExportFormatAvailability? formatAvailability,
    Key? dialogKey,
    TextStyle face = const TextStyle(),
  }) async {
    // A screen whose half (F-337) is room for the render queue beside the
    // least the preview takes (the Cels list with its attach column), so
    // the drawer stays open.
    await tester.binding.setSurfaceSize(const Size(1880, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // Unmount at teardown: the dialog's dispose cancels the preview
    // debounce timer — otherwise every test ends with a pending Timer.
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DefaultTextStyle.merge(
            style: face,
            child: ExportDialog(
              // A distinct key forces a COLD State — same-type pumps reuse
              // the element and skip initState (the store-restore path).
              key: dialogKey,
              session: session,
              exportDirectoryPicker: exportDirectoryPicker,
              videoExportService: videoExportService,
              settingsStore: settingsStore,
              // Permissive by default: the fake ffmpeg carries any pair in
              // tests; availability-gating gets its own dedicated test.
              formatAvailability:
                  formatAvailability ?? ExportFormatAvailability.permissive(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  /// The preview [tab] shows in the face [family], its bytes — of
  /// [session], or of a fresh [exportSession].
  Future<List<int>> previewIn(
    WidgetTester tester, {
    required String tab,
    required String family,
    EditorSessionManager? session,
  }) async {
    await pumpDialog(
      tester,
      session ?? exportSession(),
      face: TextStyle(fontFamily: family),
      dialogKey: ValueKey<String>(
        'preview-$tab-$family-'
        '${AppText.settings.value.notationLanguage.name}-'
        '${session == null ? '' : identityHashCode(session)}',
      ),
    );
    await switchTab(tester, tab);
    await tester.settleExportPreview();
    final image = tester.exportPreviewImage!;
    final bytes = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    return bytes!.buffer.asUint8List().toList();
  }

  bool exportEnabled(WidgetTester tester) {
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('export-run-button')),
    );
    return button.onPressed != null;
  }

  String statusText(WidgetTester tester) {
    final status = tester.widget<Text>(
      find.byKey(const ValueKey<String>('export-status')),
    );
    return status.data ?? '';
  }

  group('shell', () {
    testWidgets('R27 #31: the window OPENS while the playhead is parked in a '
        'gap — no active cut is a position, not a crash', (tester) async {
      final session = exportSession();
      // Park in the leading gap by seeking a global frame the axis has no
      // cut for: the session deselects the cut (UI-R9 #3 gap state).
      session.selectGlobalFrame(500);
      expect(session.activeCutOrNull, isNull);
      expect(session.activeCutSpan.exportAnchorIsFallback, isTrue);
      // …and the fallback is the FIRST cut on the axis, not "no film".
      expect(
        session.activeCutSpan.exportAnchorCutOrNull?.id,
        session.repository.requireProject().tracks.first.cuts.first.id,
      );

      final state = await pumpDialog(tester, session);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('export-dialog-no-cuts')),
        findsNothing,
      );
      // Gap-anchored windows open PROJECT-scoped: "active cut" would name
      // a cut the user is not standing on.
      expect(state.debugSpecs.sequence.scope, ExportScopeKind.project);
    });

    testWidgets('Export is live with no place chosen ahead: the window '
        'holds no location field, and asks when it is pressed', (tester) async {
      var asked = 0;
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async {
          asked += 1;
          return temp.path;
        },
      );
      expect(exportEnabled(tester), isTrue);
      expect(asked, 0);
      for (final gone in [
        'export-location-label',
        'export-browse-button',
        'export-hand-over-button',
      ]) {
        expect(find.byKey(ValueKey<String>(gone)), findsNothing, reason: gone);
      }

      await tester.runAsync(state.export);
      await tester.pump();
      expect(asked, 1);
    });

    testWidgets('the preview covers the active cut by default: its frames '
        'under the transport, at the pixels they are written at', (
      tester,
    ) async {
      await pumpDialog(tester, exportSession());
      expect(tester.exportTransport.frameCount, 2);
      expect(tester.exportPreviewPageSize, const Size(32, 18));
    });

    testWidgets('drawers collapse to strips and reopen', (tester) async {
      await pumpDialog(tester, exportSession());
      await tester.tap(
        find.byKey(const ValueKey<String>('export-presets-collapse')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('export-presets-strip')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('export-presets-strip')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('export-preset-save-current')),
        findsOneWidget,
      );
    });
  });

  group('sequence stills', () {
    testWidgets('numbered PNG files land in the location', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.runAsync(state.export);
      await tester.pump();

      expect(filesWrittenUnder(temp), ['Cut_0001.png', 'Cut_0002.png']);
      expect(statusText(tester), 'Exported 2 frames.');
    });

    testWidgets('🎯a frame that is the picture before it is written as the '
        'bytes before it — encoded once', (tester) async {
      // Out still, the tests' before it that were asked under their faked
      // clocks: what is done on the GPU goes on in those clocks' turns
      // (`GpuEngine.done`), and they are over. 🔬11-15, this file run whole:
      // 5 out through 400 turns, and 0 run alone.
      final outBefore = HeldPictures.debugOut;
      const cutId = CutId('cut');
      final session = EditorSessionManager(
        initialProject: Project(
          id: const ProjectId('held'),
          name: 'Held',
          cameraSize: const CanvasSize(width: 8, height: 8),
          tracks: [
            Track(
              id: const TrackId('track'),
              name: 'Track',
              cuts: [
                Cut(
                  id: cutId,
                  name: 'Cut',
                  duration: 2,
                  canvasSize: const CanvasSize(width: 8, height: 8),
                  layers: [
                    Layer(
                      id: const LayerId('layer'),
                      name: 'A',
                      frames: [frame('f1')],
                      timeline: const {
                        0: TimelineExposure.drawing(FrameId('f1'), length: 2),
                      },
                    ),
                    createCameraLayer(cutId: cutId),
                  ],
                ),
              ],
            ),
          ],
          createdAt: DateTime.utc(2026),
        ),
      );
      addTearDown(session.dispose);
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.png);
      // RGB: a PNG this app encodes itself (F-335), not the engine's.
      final rgb = find.byKey(
        const ValueKey<String>('export-format-channels-rgb'),
      );
      await tester.ensureVisible(rgb);
      await tester.tap(rgb);
      await tester.pump();
      // The preview's own pictures land in real time: landed before the run
      // is counted, they are no part of what the run held.
      await tester.settleExportPreview();
      // So does a render the preview asked for under the faked clock before
      // the format was picked, laid on the engine a step at a time: let land
      // too, or it lands while the run is counted.
      for (var turn = 0; HeldPictures.debugOut > outBefore && turn < 200;
          turn++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(
        HeldPictures.debugOut,
        outBefore,
        reason: 'the preview has nothing out',
      );
      final before = PngSequenceExportService.debugEncodes;
      final heldBefore = HeldPictures.debugHeld;
      await tester.runAsync(state.export);
      await tester.pump();

      final [first, second] = [
        for (final name in ['Cut_0001.png', 'Cut_0002.png'])
          File('${temp.path}${Platform.pathSeparator}$name').readAsBytesSync(),
      ];
      expect(second, first, reason: 'LIVENESS: one drawing held for both');
      expect(PngSequenceExportService.debugEncodes - before, 1);
      expect(
        HeldPictures.debugHeld,
        heldBefore,
        reason: 'the run let go of what it held',
      );
    });

    testWidgets('naming module renames the base', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('export-naming-base-field')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('export-naming-base-field')),
        'shot',
      );
      await tester.pump();
      await tester.runAsync(state.export);
      await tester.pump();

      expect(filesWrittenUnder(temp), ['shot_0001.png', 'shot_0002.png']);
    });

    testWidgets('IN trims the cut scope — and the stills are numbered '
        'through what is kept', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.typeExportRange(inFrame: '2');
      expect(
        state.debugTrim,
        (inFrame: 1, outFrame: null),
        reason: 'an end left at its end of the axis is no trim',
      );
      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), ['Cut_0001.png']);
    });

    testWidgets('IN and OUT cannot cross: the span that is kept is always '
        'one the export can run', (tester) async {
      final state = await pumpDialog(tester, exportSession());
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.typeExportRange(inFrame: '2');
      await tester.typeExportRange(outFrame: '1');
      final range = tester.exportTransport.range!;
      expect((range.inFrame, range.outFrame), (1, 1));
      expect(state.debugTrim.inFrame, 1);
    });

    testWidgets(
        'project scope walks the active track in order and forces camera',
        (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.pickExportProjectScope();
      final size = find.byKey(const ValueKey<String>('export-size'));
      await tester.ensureVisible(size);
      await tester.tap(size);
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('export-size-camera')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('export-size-canvas')),
        findsNothing,
        reason: 'a project scope forces the camera frame',
      );
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      await tester.runAsync(state.export);
      await tester.pump();

      expect(filesWrittenUnder(temp), [
        'Project_0001.png',
        'Project_0002.png',
        'Project_0003.png',
        'Project_0004.png',
        'Project_0005.png',
      ]);
    });
  });

  group('sequence video', () {
    testWidgets('MP4 pipes every planned frame to the encoder',
        (tester) async {
      var heldInTheRun = 0;
      final fake = FakeFfmpegProcess(
        onFrame: (_) => heldInTheRun = HeldPictures.debugHeld,
      );
      late List<String> capturedArgs;
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
        videoExportService: VideoExportService(
          processStarter: (executable, arguments) async {
            capturedArgs = arguments;
            return fake;
          },
        ),
      );
      await tester.runAsync(state.export);
      await tester.pump();

      // Raw, at the camera frame's own pixels: 32×18 of RGBA a frame.
      expect(fake.receivedFrameCount, 2);
      expect(fake.collectedStdin.length, 2 * 32 * 18 * 4);
      expect(capturedArgs, containsAllInOrder(['-video_size', '32x18']));
      expect(capturedArgs, contains('24'));
      // The pictures a run holds from one frame to the next are its own to
      // let go of.
      expect(heldInTheRun, greaterThan(0), reason: 'LIVENESS: it held some');
      expect(
        capturedArgs.last.replaceAll('\\', '/'),
        endsWith('/Cut.mp4'),
      );
      expect(statusText(tester), 'Exported video (2 frames).');
      // The window's preview of the film holds its frames as a run does
      // (export-film-preview-is-not-the-film), and lets go of them with the
      // window.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(HeldPictures.debugHeld, 0);
    });

    testWidgets('audio accordion reports the toggle in its summary',
        (tester) async {
      await pumpDialog(tester, exportSession());
      final audio = find.text('Audio');
      // It stands open (F-618 ②): folded, its head says what it does.
      await tester.ensureVisible(audio);
      await tester.tap(audio);
      await tester.pump();
      expect(find.textContaining('SE muxed'), findsOneWidget);
      await tester.tap(find.textContaining('Audio'));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('export-audio-toggle')),
      );
      await tester.pressRingIn(
        find.byKey(const ValueKey<String>('export-audio-toggle')),
      );
      await tester.pump();
      await tester.ensureVisible(audio);
      await tester.tap(audio);
      await tester.pump();
      expect(find.textContaining('Audio — Off'), findsOneWidget);
    });
  });

  group('image tab', () {
    testWidgets('exports the current frame as a single file', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'image');
      await tester.runAsync(state.export);
      await tester.pump();

      expect(filesWrittenUnder(temp), ['Cut.png']);
      expect(statusText(tester), 'Exported Cut.png.');
    });

    testWidgets('the size accordion offers the cut\'s canvas (one cut, no '
        'project scope) and the pick writes the spec', (tester) async {
      final state = await pumpDialog(tester, exportSession());
      await switchTab(tester, 'image');
      final size = find.byKey(const ValueKey<String>('export-size'));
      await tester.ensureVisible(size);
      expect(tester.widget<PanelFlyoutButton>(size).label, 'Camera 32×18');
      await tester.tap(size);
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      final canvasRow = find.byKey(
        const ValueKey<String>('export-size-canvas'),
      );
      expect(canvasRow, findsOneWidget);
      // The one canvas size on the table is the active cut's own.
      expect(find.textContaining('Canvas 8×8'), findsOneWidget);
      expect(state.debugSpecs.image.sizeMode, ExportSizeMode.camera);
      await tester.tap(canvasRow);
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      expect(state.debugSpecs.image.sizeMode, ExportSizeMode.canvas);
      expect(
        tester.widget<PanelFlyoutButton>(size).label,
        'Canvas 8×8',
        reason: 'the button says the answer in force, whole',
      );
    });
  });

  group('F-124: the window speaks the program language', () {
    // The English rows are the tests above; these read the same runs in
    // Korean. Every expectation is the Korean table's sentence spelled out,
    // so a surface that goes back to hardcoding English turns one red.
    setUp(
      () => AppText.settings.value = const AppLanguageSettings(
        programLanguage: AppLanguage.ko,
      ),
    );
    tearDown(() => AppText.settings.value = const AppLanguageSettings());

    testWidgets('sequence stills: the file bar, the plan, the presets and the '
        'finished sentence', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      // The tab opens on video — one file, so the first module names a
      // file; the still format numbers them, and the same place holds the
      // rule they are named by.
      expect(find.text('이름 — Cut.mp4'), findsNothing, reason: 'open');
      expect(find.text('이름'), findsOneWidget);
      expect(find.text('파일'), findsOneWidget);
      expect(find.text('프리셋 · 시퀀스'), findsOneWidget);
      expect(find.text('위치를 지정하고 출력합니다'), findsOneWidget);

      await pickExportStill(tester, ExportStillFormat.png);
      expect(find.text('이름'), findsNothing);
      expect(find.textContaining('이름 규칙'), findsOneWidget);
      await tester.runAsync(state.export);
      await tester.pump();
      expect(statusText(tester), '2프레임 내보냈습니다.');
    });

    testWidgets('image tab: the file label, the size list and the file '
        'sentence', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'image');
      expect(find.text('파일'), findsOneWidget);
      final size = find.byKey(const ValueKey<String>('export-size'));
      await tester.ensureVisible(size);
      expect(tester.widget<PanelFlyoutButton>(size).label, '카메라 32×18');
      await tester.tap(size);
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      expect(find.textContaining('캔버스 8×8'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      await tester.runAsync(state.export);
      await tester.pump();
      expect(statusText(tester), 'Cut.png 내보냈습니다.');
    });

    testWidgets('a sheet page is counted with the files of its run', (
      tester,
    ) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await tester.runAsync(state.export);
      await tester.pump();
      expect(statusText(tester), '파일 1개 내보냈습니다.');
    });

    testWidgets('…and so are the digital sheets', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'xdts');
      await tester.pickExportProjectScope();
      await tester.runAsync(state.export);
      await tester.pump();
      // Two cuts, each written as its 原画 and 動画 pair (I-162-Q6).
      expect(statusText(tester), '파일 4개 내보냈습니다.');
    });

    testWidgets('video: the audio summary and the finished sentence', (
      tester,
    ) async {
      final fake = FakeFfmpegProcess();
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
        videoExportService: VideoExportService(
          processStarter: (executable, arguments) async => fake,
        ),
      );
      // It stands open (F-618 ②): folded, its head says what it does.
      await tester.ensureVisible(find.text(AppText.strings.exAudio));
      await tester.tap(find.text(AppText.strings.exAudio));
      await tester.pump();
      expect(find.textContaining('SE 먹싱 · AAC'), findsOneWidget);

      await tester.runAsync(state.export);
      await tester.pump();
      expect(statusText(tester), '영상을 내보냈습니다(2프레임).');
    });

    testWidgets('a stopped video says how much it kept', (tester) async {
      late ExportDialogState state;
      final fake = FakeFfmpegProcess(
        onFrame: (framesSoFar) {
          if (framesSoFar >= 2) {
            state.cancelExport();
          }
        },
      );
      state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
        videoExportService: VideoExportService(
          processStarter: (executable, arguments) async => fake,
        ),
      );
      // The project's five frames, so stopping after two leaves work undone.
      await tester.pickExportProjectScope();
      await tester.runAsync(state.export);
      await tester.pump();
      expect(
        statusText(tester),
        '2프레임 내보낸 뒤 취소했습니다(중간까지의 영상은 남겼습니다).',
      );
    });

    testWidgets('the render queue: its header, a job, the job states and the '
        'resting sentence', (tester) async {
      // Job 1 aims inside a FILE, so its write fails; job 2 lands.
      final blocker = File('${temp.path}/blocker')..createSync();
      final asked = ['${blocker.path}/nested', temp.path];
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => asked.removeAt(0),
      );
      await pickExportStill(tester, ExportStillFormat.png);
      expect(find.text('렌더 대기열'), findsOneWidget);
      expect(find.text('모두 렌더'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('export-queue-add-button')),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('작업 1 · 시퀀스'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('export-queue-add-button')),
      );
      await tester.pump();
      await tester.pump();

      await tester.runAsync(state.runQueue);
      await tester.pump();
      expect(find.text('실패'), findsOneWidget);
      expect(find.text('완료'), findsOneWidget);
      expect(statusText(tester), '대기열: 작업 1개 완료, 1개 실패.');
    });
  });

  group('cels tab', () {
    void inkA(EditorSessionManager session, String cel) => inkCel(
      session,
      session.brushFrameKeyForCut(
        session.cutById(const CutId('cut'))!,
        const LayerId('layer'),
        PictureId.first(FrameId(cel)),
      ),
      canvasSize: const CanvasSize(width: 8, height: 8),
      at: CanvasPoint(x: 4, y: 4),
      size: 2,
    );

    // cels-tab-lists-a-blank-cel-as-written-Q1 (유저 2026-10-30: 「목록에서
    // 미리 뺀다」): the list answered by the frame and the run skipped a cel
    // with no ink after, so the count it showed was not the count written.
    testWidgets('🐞a cel the timeline greys is out of the list before the '
        'run — the first file named is the first one inked, and the run '
        'writes the count the list shows', (tester) async {
      final session = exportSession();
      addTearDown(session.dispose);
      inkA(session, 'f2');
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'cels');
      expect(tester.exportFirstFileName, 'A2.png');
      expect(
        [for (final (_, written) in tester.celsBoardBlocksOf('layer')) written],
        [false, true],
      );
      final counted = tester
          .widget<Text>(find.byKey(const ValueKey<String>('export-cels-count')))
          .data;
      expect(counted, '2 files', reason: 'A2 and the timesheet');

      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), ['A2.png', '_TSCut.png']);
      expect(statusText(tester), 'Exported 2 files.');
    });

    testWidgets('🚨a cel inked under the window joins the list — the '
        'project is the same one, and the list asks again', (tester) async {
      final session = exportSession();
      addTearDown(session.dispose);
      inkA(session, 'f2');
      final project = session.repository.requireProject();
      await pumpDialog(tester, session);
      await switchTab(tester, 'cels');
      expect(tester.exportFirstFileName, 'A2.png', reason: 'premise');

      inkA(session, 'f1');
      await tester.pump();
      expect(
        session.repository.requireProject(),
        same(project),
        reason: 'premise: the film is the one it was',
      );
      expect(tester.exportFirstFileName, 'A1.png');
      expect(
        [for (final (_, written) in tester.celsBoardBlocksOf('layer')) written],
        [true, true],
      );
    });
  });

  group('the timesheet kind', () {
    testWidgets('by default a sheet is a PNG a page, named TS and its cut '
        'behind the kind\'s prefix', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await tester.runAsync(state.export);
      await tester.pump();

      // The sheet is filed under the cut's NAME — its number, whatever the
      // user called it — not its position in the track (유저 2026-10-05:
      // 「타임시트는 기본적으로 파일이름 TS로서 출력. TS+컷번호 이런식」).
      expect(filesWrittenUnder(temp), ['_TSCut.png']);
      final bytes = File('${temp.path}/_TSCut.png').readAsBytesSync();
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(statusText(tester), 'Exported 1 file.');
    });

    // export-sheet-lacks-transitions (2026-09-30): the panel printed an O.L
    // and the のりしろ it asks for; the export gathered the sheet's inputs
    // on its own and stopped short of both, so its sheet came out as if
    // there were none.
    testWidgets('an O.L across the cut\'s end prints on the exported sheet',
        (tester) async {
      Future<List<int>> sheetPrinted({required bool withOl}) {
        final session = exportSession();
        addTearDown(session.dispose);
        if (withOl) {
          session.transitions.updateTransitionInstructions({
            1: const InstructionEvent(instructionId: 'ol', length: 2),
          });
        }
        return previewIn(
          tester,
          tab: 'timesheet',
          family: 'BIZ UDPGothic',
          session: session,
        );
      }

      expect(
        await sheetPrinted(withOl: true),
        isNot(await sheetPrinted(withOl: false)),
      );
    });

    // 유저 2026-09-26: 「다 통일해줘. 기능은 어차피 생길수있어」 — the sheet
    // exported no ink at all, where the conte's and the envelope's rode.
    testWidgets('what was written on the sheet rides its PNG, where it was '
        'written', (tester) async {
      final session = exportSession();
      addTearDown(session.dispose);
      session.renderCaches.timesheetInkStore.storeBakedSurface(
        timesheetInkPageKey(const CutId('cut'), 0),
        _redSurface(),
      );
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await tester.runAsync(state.export);
      await tester.pump();

      final image = (await tester.runAsync(
        () => decodeImageFromList(
          File('${temp.path}/_TSCut.png').readAsBytesSync(),
        ),
      ))!;
      addTearDown(image.dispose);
      final data = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      // F-294 (유저 2026-10-05: 「1x하더라도 100%크기인채로 출력해야」): a
      // sheet is its paper's own pixels.
      expect((image.width, image.height), (1754, 2480));
      // The page ink's surface pixel (0, 0) sits on the page's corner, and a
      // pixel of the ink is a pixel of the paper.
      expect(data.getUint8(0), greaterThan(200), reason: 'red, from the store');
      expect(data.getUint8(1), lessThan(80));
    });

    // 🗣️I-161-Q12 (유저 2026-11-07): 「TDTS 를 더한다」.
    testWidgets('TDTS: the timesheet is ONE file of both blocks, and the '
        'XDTS\'s ink row stands dead under it', (tester) async {
      final session = exportSession(direction: 'df');
      addTearDown(session.dispose);
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'tdts');
      expect(state.debugSpecs.cels.sheetFormat, ExportTimesheetFormat.tdts);
      final ink = find.byKey(const ValueKey<String>('export-tsformat-xdts-ink'));
      await tester.ensureVisible(ink);
      await tester.pump();
      expect(tester.booleanDotIn(ink).enabled, isFalse);

      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), ['_TSCut.tdts']);
      expect(
        File(
          '${temp.path}${Platform.pathSeparator}_TSCut.tdts',
        ).readAsLinesSync().first,
        'toeiDigitalTimeSheet Save Data',
      );
      // What it has no place for is said when the run ends (🗣️I-117-Q2).
      final notice = find.byKey(
        const ValueKey<String>('export-left-out-notice'),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining('"DF"'),
        ),
        findsOneWidget,
      );
    });

    // 🚨(관제 2026-12-20) A name the Toei's program does not know comes out
    // there as a fade's: said when the run ends, of the cut once — its
    // blocks' two files hold the same directions.
    testWidgets('XDTS: a direction the Toei\'s program has no name for is said '
        'when the run ends, once for the cut\'s two files', (tester) async {
      final session = exportSession(direction: 'df');
      addTearDown(session.dispose);
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'xdts');

      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), [
        '_TSCut_douga_ts.xdts',
        '_TSCut_genga_ts.xdts',
      ]);
      final notice = find.byKey(
        const ValueKey<String>('export-left-out-notice'),
      );
      await tester.pump();
      Finder inNotice(Finder finder) =>
          find.descendant(of: notice, matching: finder);
      expect(inNotice(find.textContaining('"DF"')), findsOneWidget);
      expect(inNotice(find.text('Cut')), findsOneWidget);
    });

    // 🗣️a-timesheet-exports-as-tdts-Q1 (유저 2026-12-18): 「겸용컷도
    // 있으니까 참고될거임」 — the samples' `12-57.tdts`.
    testWidgets('TDTS: a 겸용 pair is ONE file of a sheet each, in track '
        'order, called by the pair\'s name', (tester) async {
      final session = exportSession(cutsLinked: true);
      addTearDown(session.dispose);
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'tdts');

      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), ['_TSCut-Cut B.tdts']);
      final content = File(
        '${temp.path}${Platform.pathSeparator}_TSCut-Cut B.tdts',
      ).readAsStringSync();
      final sheets =
          (jsonDecode(content.substring(content.indexOf('\n') + 1))
                  as Map<String, dynamic>)['timeSheets']
              as List<dynamic>;
      expect(
        [
          for (final sheet in sheets.cast<Map<String, dynamic>>())
            (
              (sheet['header'] as Map<String, dynamic>)['cut'],
              ((sheet['timeTables'] as List<dynamic>).single
                  as Map<String, dynamic>)['duration'],
            ),
        ],
        [('Cut', 2), ('Cut B', 3)],
      );
    });

    // 🗣️I-161 (유저 2026-11-05): 「형식 xdts로하면 잉크 출력 on off버튼 둠 …
    // off는 … 일반 xdts로 출력하기위함」 · Q2 「우리 용지를 뷰어 용지 크기에
    // 맞춰 통째로 늘린다」.
    testWidgets('잉크 출력: the digital sheet writes the XDTS Viewer\'s folder '
        'beside it — each page\'s handwriting, the page laid whole on '
        'the viewer\'s paper, and the viewer\'s settings; off, the file '
        'alone', (tester) async {
      final session = exportSession();
      addTearDown(session.dispose);
      session.renderCaches.timesheetInkStore.storeBakedSurface(
        timesheetInkPageKey(const CutId('cut'), 0),
        _redSurface(),
      );
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      final ink = find.byKey(const ValueKey<String>('export-tsformat-xdts-ink'));
      expect(
        tester.booleanDotIn(ink).enabled,
        isFalse,
        reason: 'its row stands under a picture sheet, dead',
      );
      expect(
        find.ancestor(of: ink, matching: find.anyTooltip),
        findsNothing,
        reason: 'the viewer counts this project — no reason to give',
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('export-tsformat-xdts-sheet')),
          matching: find.anyTooltip,
        ),
        findsNothing,
      );
      await pickPaperFormat(tester, 'export-tsformat', 'xdts');
      await tester.runAsync(state.export);
      await tester.pump();
      expect(
        filesWrittenUnder(temp),
        ['_TSCut_douga_ts.xdts', '_TSCut_genga_ts.xdts'],
        reason: 'a plain XDTS: its blocks\' two files (I-162-Q6)',
      );

      // 🗣️I-161-Q8: the cut's own sheet's viewer sheet stands picked — the
      // app's 6-second sheet, the A3 — and the row is dead with no ink.
      PanelFlyoutButton sheetButton() => tester.widget<PanelFlyoutButton>(
        find.byKey(const ValueKey<String>('export-tsformat-xdts-sheet')),
      );
      expect(
        sheetButton().label,
        AppText.strings.xdtsViewerSheetName(XdtsViewerSheet.a3SixSeconds),
      );
      expect(sheetButton().enabled, isFalse);

      await tester.ensureVisible(ink);
      await tester.pump();
      expect(tester.booleanDotIn(ink).enabled, isTrue);
      await tester.pressRingIn(ink);
      await tester.pump();
      expect(state.debugSpecs.cels.sheetInk, isTrue);
      expect(sheetButton().enabled, isTrue);
      final partsBefore = state.debugSheetPartsMade;
      await tester.runAsync(state.export);
      await tester.pump();
      expect(
        state.debugSheetPartsMade - partsBefore,
        1,
        reason: 'the page\'s saved ink drawn once for the pair, not a file',
      );
      // One ink folder for the pair, beside both (I-162-Q6).
      expect(filesWrittenUnder(temp), [
        '_TSCut_douga_ts.xdts',
        '_TSCut_genga_ts.xdts',
        '_TSCut_xdts/1.png',
        '_TSCut_xdts/config.ini',
      ]);
      expect(
        File('${temp.path}/_TSCut_xdts/config.ini').readAsStringSync(),
        contains('TemplateName="A3 size, 6 seconds sheet"'),
      );

      final image = (await tester.runAsync(
        () => decodeImageFromList(
          File('${temp.path}/_TSCut_xdts/1.png').readAsBytesSync(),
        ),
      ))!;
      addTearDown(image.dispose);
      final data = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      // A3 at the viewer's 250 dpi.
      expect((image.width, image.height), (2923, 4134));
      expect(data.getUint8(0), greaterThan(200), reason: 'the ink, red');
      expect(data.getUint8(3), 255);
      final farOff = ((3000 * image.width) + 2000) * 4;
      expect(
        data.getUint8(farOff + 3),
        0,
        reason: 'no paper and no form: the viewer draws its own sheet under it',
      );

      // Another sheet picked: its paper, its name in the settings — the
      // folder written over (I-161-Q10).
      await pickFromExportList(
        tester,
        'export-tsformat-xdts-sheet',
        'export-tsformat-xdts-sheet-b4-3s',
      );
      expect(
        state.debugSpecs.cels.viewerSheet,
        XdtsViewerSheet.b4ThreeSeconds,
      );
      await tester.runAsync(state.export);
      await tester.pump();
      expect(
        File('${temp.path}/_TSCut_xdts/config.ini').readAsStringSync(),
        contains('TemplateName="B4 size, 3 seconds sheet"'),
      );
      final onB4 = (await tester.runAsync(
        () => decodeImageFromList(
          File('${temp.path}/_TSCut_xdts/1.png').readAsBytesSync(),
        ),
      ))!;
      addTearDown(onB4.dispose);
      expect((onB4.width, onB4.height), (2530, 3583));
    });

    // I-162 ② (타임라인/콘티 · 저장 2026-11-05): the viewer widens its
    // blocks for the tracks its files bring (`ExpandColumns=true`) — both,
    // for a 原画 · 動画 pair (I-162-Q6) — and its paper with them; an ink
    // page cut to the template's paper lands its values in other columns.
    testWidgets('잉크 출력: a cut with more cel tracks than the viewer\'s '
        'sheet holds lays its ink on the paper the viewer widens for '
        'them', (tester) async {
      final session = exportSession(moreCels: 9);
      addTearDown(session.dispose);
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'xdts');
      final ink = find.byKey(const ValueKey<String>('export-tsformat-xdts-ink'));
      await tester.ensureVisible(ink);
      await tester.pump();
      await tester.pressRingIn(ink);
      await tester.pump();
      await tester.runAsync(state.export);
      await tester.pump();
      final image = (await tester.runAsync(
        () => decodeImageFromList(
          File('${temp.path}/_TSCut_xdts/1.png').readAsBytesSync(),
        ),
      ))!;
      addTearDown(image.dispose);
      // Ten 原画 tracks on the A3 sheet: three 44-pixel ACTION columns past
      // its seven and two 79-pixel CELL ones past its eight, in each of its
      // two bodies.
      expect(
        (image.width, image.height),
        (2923 + 2 * (3 * 44 + 2 * 79), 4134),
      );
    });

    // 🗣️I-161-Q3 (유저 2026-11-05): 「데이터로서 내보낼수있는건 다
    // 내보내고싶음. 거기서 xdts뷰어용일때만 추가로 잉크로서 내보내게」.
    testWidgets('잉크 출력: the ink page carries what the viewer does not '
        'print of the sheet — a line of dialog — and nothing it does — the '
        'cel rows\' names', (tester) async {
      Future<List<int>> inkPage(EditorSessionManager session) async {
        addTearDown(session.dispose);
        AppExport.settings.value = AppExportSettings(
          lastSpecs: const ExportTabSpecs(
            cels: CelsExportSpec(
              sheetFormat: ExportTimesheetFormat.xdts,
              sheetInk: true,
            ),
          ),
        );
        final state = await pumpDialog(
          tester,
          session,
          exportDirectoryPicker: () async => temp.path,
        );
        await switchTab(tester, 'timesheet');
        await tester.runAsync(state.export);
        await tester.pump();
        return File('${temp.path}/_TSCut_xdts/1.png').readAsBytesSync();
      }

      final line = Layer(
        id: const LayerId('se'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(
            id: const FrameId('line'),
            duration: 2,
            name: 'こんにちは',
            seName: 'ミカ',
          ),
        ],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('line'), length: 2),
        },
      );
      // ⚠️By presence, not by spelling: the test face draws every letter
      // as the same square, so 「A」 and 「B」 are one picture.
      final plain = await inkPage(exportSession(celsExposed: false));
      expect(
        await inkPage(exportSession(celsExposed: false, seLayers: [line])),
        isNot(plain),
        reason: 'the dialog column is a blank grid in the viewer',
      );
      expect(
        await inkPage(exportSession()),
        plain,
        reason: 'the viewer prints the cels from the file',
      );
    });

    // 🗣️I-162-Q5 (유저 2026-11-05): 「회사 로고를 찍는다」 — the viewer told
    // to print none of its own (`LogoPath=`), the ink carries the work's.
    testWidgets('잉크 출력: a cut on an XDTS sheet carries the work\'s logo in '
        'the viewer\'s logo place, in the viewer\'s line colour — and the '
        'viewer is told to print none of its own', (tester) async {
      final black = (await tester.runAsync(
        () => writeSolidPng(temp, 'logo.png', rgba: 0x000000FF),
      ))!;
      AppExport.settings.value = AppExportSettings(
        lastSpecs: const ExportTabSpecs(
          cels: CelsExportSpec(
            sheetFormat: ExportTimesheetFormat.xdts,
            sheetInk: true,
          ),
        ),
      );
      // The logo is square: it fills the place's height from its left.
      final place = XdtsSheetForm(
        XdtsViewerSheet.a3SixSeconds,
        columns: 1,
      ).logo;
      Future<List<int>> logoPlaceOf(String? logo) async {
        final session = exportSession(
          sheetKind: TimesheetSheetKind.xdtsA3SixSeconds,
          logo: logo,
        );
        addTearDown(session.dispose);
        final state = await pumpDialog(
          tester,
          session,
          exportDirectoryPicker: () async => temp.path,
        );
        await switchTab(tester, 'timesheet');
        await tester.runAsync(state.export);
        await tester.pump();
        final image = (await tester.runAsync(
          () => decodeImageFromList(
            File('${temp.path}/_TSCut_xdts/1.png').readAsBytesSync(),
          ),
        ))!;
        addTearDown(image.dispose);
        final data = (await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        ))!;
        final x = place.left + place.height ~/ 2;
        final y = place.top + place.height ~/ 2;
        final at = (y * image.width + x) * 4;
        return [for (var i = 0; i < 4; i += 1) data.getUint8(at + i)];
      }

      expect(
        await logoPlaceOf(black),
        [0x9C, 0xC8, 0x62, 255],
        reason: 'a black logo, opaque in the line colour',
      );
      expect(
        File('${temp.path}/_TSCut_xdts/config.ini').readAsStringSync(),
        contains('LogoPath=\n'),
      );
      expect(
        (await logoPlaceOf(null))[3],
        0,
        reason: 'no logo, a blank place',
      );
    });

    // 🗣️I-161-Q7 (유저 2026-11-05): 「24fps 가 아니면 잉크 버튼을 회색으로」.
    testWidgets('잉크 출력: in a project the viewer does not count — 25 '
        'frames a second — the switch is dead and a sheet asked for its ink '
        'is written plain', (tester) async {
      final session = exportSession(
        frameRate: const ProjectFrameRate.integer(25),
      );
      addTearDown(session.dispose);
      // Kept on from a project the viewer counts.
      AppExport.settings.value = AppExportSettings(
        lastSpecs: const ExportTabSpecs(
          cels: CelsExportSpec(
            sheetFormat: ExportTimesheetFormat.xdts,
            sheetInk: true,
          ),
        ),
      );
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      final ink = find.byKey(const ValueKey<String>('export-tsformat-xdts-ink'));
      await tester.ensureVisible(ink);
      await tester.pump();
      expect(tester.booleanDotIn(ink).enabled, isFalse);
      expect(state.debugSpecs.cels.sheetInk, isTrue);
      // I-162-Q3 (유저 2026-11-05): 「회색일때 툴팁으로 이유 표시」 — the
      // timesheet's paper's reason, word for word.
      const why =
          'The XDTS Viewer counts 24 frames a second — 24 fps projects only';
      expect(
        find.ancestor(of: ink, matching: find.tooltipSaying(why)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('export-tsformat-xdts-sheet')),
          matching: find.tooltipSaying(why),
        ),
        findsOneWidget,
      );
      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), [
        '_TSCut_douga_ts.xdts',
        '_TSCut_genga_ts.xdts',
      ]);
    });

    testWidgets('a photo laid on the sheet rides its PNG, drawn from its '
        'file where it was laid (I-97)', (tester) async {
      final session = exportSession();
      addTearDown(session.dispose);
      final path = (await tester.runAsync(
        () => writeSolidPng(
          temp,
          'pool/photo.png',
          width: 4,
          height: 4,
          rgba: 0x00FFFFFF,
        ),
      ))!;
      // No handwriting: the photo alone, 4×4 of its own at four times —
      // the ink's first 16 pixels.
      session.renderCaches.timesheetInkStore.storeBakedSurface(
        timesheetInkPageKey(const CutId('cut'), 0),
        BitmapSurface(
          canvasSize: const CanvasSize(width: 16, height: 16),
          tileSize: defaultCelTileSize,
          tiles: const {},
        ).withPhotos([
          photoOf(
            1,
            path: path,
            center: CanvasPoint(x: 8, y: 8),
            size: const CanvasSize(width: 4, height: 4),
            scale: 4,
          ),
        ]),
      );
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await tester.runAsync(state.export);
      await tester.pump();

      final image = (await tester.runAsync(
        () => decodeImageFromList(
          File('${temp.path}/_TSCut.png').readAsBytesSync(),
        ),
      ))!;
      addTearDown(image.dispose);
      final data = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      // A pixel of the ink is a pixel of the paper, from the page's corner.
      final at = (8 * image.width + 8) * 4;
      expect(data.getUint8(at), lessThan(40), reason: 'cyan, from the file');
      expect((data.getUint8(at + 1), data.getUint8(at + 2)), (255, 255));
    });

    testWidgets('writes each cut\'s 原画 · 動画 xdts pair under the project '
        'scope',
        (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'xdts');
      await tester.pickExportProjectScope();
      await tester.runAsync(state.export);
      await tester.pump();

      // Each in its cut's folder, which the project scope holds (I-153).
      expect(filesWrittenUnder(temp), [
        'Cut B/_TSCut B_douga_ts.xdts',
        'Cut B/_TSCut B_genga_ts.xdts',
        'Cut/_TSCut_douga_ts.xdts',
        'Cut/_TSCut_genga_ts.xdts',
      ]);
      expect(statusText(tester), 'Exported 4 files.');
      final content = File(
        '${temp.path}/Cut/_TSCut_genga_ts.xdts',
      ).readAsStringSync();
      expect(content, contains('exchangeDigitalTimeSheet'));
    });
  });

  group('preview & transport', () {
    testWidgets('the image tab exports the frame the transport stands on',
        (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'image');
      expect(state.debugImageFrame, 0);
      expect(tester.exportTransport.range, isNull, reason: 'one frame is written');
      await tester.tap(
        find.byKey(const ValueKey<String>('export-transport-step-forward')),
      );
      await tester.pump();
      expect(state.debugImageFrame, 1);
      expect(tester.exportTransport.currentFrame, 1);
      expect(tester.exportPreviewName, 'Cut.png');

      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), ['Cut.png']);
    });

    testWidgets('the image tab opens on the frame under the playhead — the '
        'frame 「다른 이름으로 저장」 takes too (backlog-21-Q7)', (tester) async {
      final session = exportSession();
      session.editingFrameCursor.value = 1;
      final state = await pumpDialog(
        tester,
        session,
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'image');
      expect(state.debugImageFrame, 1);
    });

    testWidgets('project scope: in/out trims by whole-track positions',
        (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.pickExportProjectScope();
      await tester.typeExportRange(inFrame: '2', outFrame: '4');
      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), [
        'Project_0001.png',
        'Project_0002.png',
        'Project_0003.png',
      ]);
    });

    testWidgets('a press on the sequence\'s track moves the playhead — and '
        'the plate names the still that frame is', (tester) async {
      await pumpDialog(tester, exportSession());
      await pickExportStill(tester, ExportStillFormat.png);
      expect(tester.exportPreviewName, 'Cut_0001.png');
      final track = find.byKey(
        const ValueKey<String>('export-transport-track'),
      );
      final rect = tester.getRect(track);
      await tester.tapAt(Offset(rect.right - 2, rect.center.dy));
      await tester.pump();
      expect(tester.exportTransport.currentFrame, 1);
      expect(tester.exportPreviewName, 'Cut_0002.png');
      expect(tester.exportPreviewNameAbsent, isFalse);
    });

    testWidgets('a frame IN and OUT leave out is no file: the plate says '
        'which frame it is, in the ink of what is off — and the stills are '
        'numbered through the frames that are kept', (tester) async {
      await pumpDialog(tester, exportSession());
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.typeExportRange(inFrame: '2');

      expect(tester.exportTransport.currentFrame, 0);
      expect(tester.exportPreviewName, 'F1');
      expect(tester.exportPreviewNameAbsent, isTrue);

      await tester.seekExportPreview(1);
      expect(tester.exportPreviewName, 'Cut_0001.png');
      expect(tester.exportPreviewNameAbsent, isFalse);
    });

    testWidgets('an OUT typed past the axis lands on the axis end — the '
        'span the export runs', (tester) async {
      final state = await pumpDialog(tester, exportSession());
      await tester.typeExportRange(inFrame: '1', outFrame: '9');

      final range = tester.exportTransport.range!;
      expect((range.inFrame, range.outFrame), (0, 1));
      expect(
        state.debugTrim,
        untrimmedExport,
        reason: 'both ends at their ends of the axis: no trim at all',
      );
      expect(tester.exportTransport.frameCount, 2);
    });

    testWidgets('a video is one file: the plate names it whatever frame is '
        'stood on', (tester) async {
      await pumpDialog(tester, exportSession());
      expect(tester.exportPreviewName, 'Cut.mp4');
      await tester.seekExportPreview(1);
      expect(tester.exportPreviewName, 'Cut.mp4');
    });

    testWidgets('the timesheet stands in the Cels list — its row, a block a '
        'page — and the preview is one picture, named as its file', (
      tester,
    ) async {
      await pumpDialog(tester, exportSession());
      await switchTab(tester, 'timesheet');
      expect(
        tester.exportTransport.frameCount,
        1,
        reason: 'a cel is one picture — no player, no page turner, a '
            'still\'s band kept empty (H92-Q1): the list\'s band turns the '
            'pages',
      );
      expect(tester.celsBoardRowIds, ['document-timesheet']);
      expect(tester.celsBoardBlocksOf('document-timesheet'), [('Cut', true)]);
      expect(tester.exportPreviewName, '_TSCut.png');
    });

    /// 🚨THE FILE-BAR PREVIEW AND THE PREVIEW'S PLATE ARE ONE ANSWER.
    ///
    /// They used to work out 「what comes out」 separately, and the copies had
    /// drifted: the preview printed a hardcoded `CUT1.xdts` for every
    /// project, whatever the cut was called (감사 2026-09-09). Nothing
    /// measured it — the whole branch could be deleted and the suite stayed
    /// green. This pins the NAME, so a second implementation cannot come
    /// back and lie again.
    testWidgets('the XDTS name reads the cut, and the preview\'s plate says '
        'the same thing', (tester) async {
      await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'xdts');

      // The fixture's cut is named 'Cut', so the first file is its ACTION
      // block's, _TSCut_genga_ts.xdts — the same name the run actually
      // writes (I-162-Q6).
      expect(tester.exportFirstFileName, '_TSCut_genga_ts.xdts');
      expect(tester.exportPreviewName, '_TSCut_genga_ts.xdts');
    });

    testWidgets('the preview shows the rendered picture once it lands',
        (tester) async {
      await pumpDialog(tester, exportSession());
      await tester.settleExportPreview();
      final picture = tester.exportPreviewImage!;
      expect((picture.width, picture.height), (32, 18));
    });
  });

  group('codec lineup (EX4)', () {
    const codecButton = ValueKey<String>('export-format-codec');
    Finder codecRow(String codec) =>
        find.byKey(ValueKey<String>('export-format-codec-$codec'));

    /// Opens the codec list and picks [codec] from it.
    Future<void> pickCodec(WidgetTester tester, String codec) async {
      await tester.tap(find.byKey(codecButton));
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      await tester.tap(codecRow(codec));
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
    }

    String codecShown(WidgetTester tester) =>
        tester.widget<PanelFlyoutButton>(find.byKey(codecButton)).label;

    testWidgets('H.265 rides the ffmpeg fallback with libx265',
        (tester) async {
      final fake = FakeFfmpegProcess();
      late List<String> capturedArgs;
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
        videoExportService: VideoExportService(
          processStarter: (executable, arguments) async {
            capturedArgs = arguments;
            return fake;
          },
        ),
      );
      await pickCodec(tester, 'h265');
      await tester.runAsync(state.export);
      await tester.pump();
      expect(capturedArgs, contains('libx265'));
      expect(
        capturedArgs.last.replaceAll('\\', '/'),
        endsWith('/Cut.mp4'),
      );
    });

    testWidgets('MOV ProRes 4444 α: prores_ks profile 4, PCM, .mov name',
        (tester) async {
      final fake = FakeFfmpegProcess();
      late List<String> capturedArgs;
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
        videoExportService: VideoExportService(
          processStarter: (executable, arguments) async {
            capturedArgs = arguments;
            return fake;
          },
        ),
      );
      await pickExportContainer(tester, ExportVideoContainer.mov);
      await pickCodec(tester, 'prores4444');
      // 4444 exposes the channel choice; RGBA is the default already.
      expect(
        find.byKey(const ValueKey<String>('export-format-channels-rgba')),
        findsOneWidget,
        reason: '🗣️I-152-Q1 (유저 2026-11-04): 「채널 행을 보인다」',
      );
      await tester.runAsync(state.export);
      await tester.pump();
      expect(capturedArgs, containsAllInOrder(['-profile:v', '4']));
      expect(capturedArgs, contains('yuva444p10le'));
      // The fixture has no SE audio — no audio codec at all, and never
      // the AAC an H.26x run would carry (the PCM pairing is pinned in
      // video_export_codec_args_test).
      expect(capturedArgs, isNot(contains('aac')));
      expect(
        capturedArgs.last.replaceAll('\\', '/'),
        endsWith('/Cut.mov'),
      );
    });

    testWidgets('MOV ProRes 4444 asked RGB is written opaque', (tester) async {
      late List<String> capturedArgs;
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
        videoExportService: VideoExportService(
          processStarter: (executable, arguments) async {
            capturedArgs = arguments;
            return FakeFfmpegProcess();
          },
        ),
      );
      await pickExportContainer(tester, ExportVideoContainer.mov);
      await pickCodec(tester, 'prores4444');
      final rgb = find.byKey(
        const ValueKey<String>('export-format-channels-rgb'),
      );
      await tester.ensureVisible(rgb);
      await tester.tap(rgb);
      await tester.pumpAndSettle();
      await tester.runAsync(state.export);
      await tester.pump();
      expect(capturedArgs, contains('yuv444p10le'));
      expect(capturedArgs, isNot(contains('yuva444p10le')));
    });

    // 🗣️video-export-speed-Q1 (유저 2026-10-09): 「코덱을 팝오버로 보여서
    // 그중에 고르게하도록」 — ↩️MOV's six were pills cut to an ellipsis.
    testWidgets('🗣️the codec is picked from a list: the button says the one '
        'in force, whole, and the list holds the container\'s every codec', (
      tester,
    ) async {
      await pumpDialog(tester, exportSession());
      await pickExportContainer(tester, ExportVideoContainer.mov);
      expect(codecShown(tester), ExportVideoCodec.h264.label);

      await tester.tap(find.byKey(codecButton));
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      for (final codec in ExportVideoCodec.codecsFor(
        ExportVideoContainer.mov,
      )) {
        expect(
          find.descendant(
            of: codecRow(codec.jsonValue),
            matching: find.text(codec.label),
          ),
          findsOneWidget,
          reason: codec.jsonValue,
        );
      }
      expect(codecRow('h265'), findsNothing, reason: 'MP4 alone holds it');

      await tester.tap(codecRow('prores4444'));
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      expect(codecShown(tester), 'ProRes 4444');
    });

    testWidgets('a restrictive availability grays the pair with a reason',
        (tester) async {
      final restrictive = ExportFormatAvailability(
        encoderResolver: () => null,
        ffmpegCheck: () async => false,
      );
      addTearDown(restrictive.dispose);
      await pumpDialog(
        tester,
        exportSession(),
        formatAvailability: restrictive,
      );
      await tester.pump();
      await tester.tap(find.byKey(codecButton));
      await tester.pump();
      await tester.settleExportPreview();
      await tester.pumpAndSettle();
      expect(
        tester.widget<PopupMenuItem<PanelFlyoutItem>>(codecRow('h265')).enabled,
        isFalse,
        reason: 'a codec this machine cannot write stays in the list, off',
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              (widget.data == AppText.strings.exNeedsFfmpeg ||
                  widget.data == AppText.strings.exCheckingEncoders),
        ),
        findsWidgets,
        reason: 'and says why under its name',
      );
      // A press on a row that is off picks nothing — H.264 stays.
      await tester.tap(codecRow('h265'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(codecShown(tester), ExportVideoCodec.h264.label);
    });

    testWidgets('JPG sequence writes .jpg files through the native encoder',
        (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.jpg);
      await tester.runAsync(state.export);
      await tester.pump();
      expect(filesWrittenUnder(temp), ['Cut_0001.jpg', 'Cut_0002.jpg']);
      final bytes = File('${temp.path}/Cut_0001.jpg').readAsBytesSync();
      expect(bytes.sublist(0, 2), [0xFF, 0xD8]);
    });

    // 🗣️I-117 (유저 2026-10-21): 「새 출력형식으로서 BMP TGA TIFF WEBP」 —
    // formats the engine writes none of, written in Dart.
    testWidgets('BMP · TGA · TIFF · WEBP sequences write their own files, '
        'each the very pixels the PNG run writes', (tester) async {
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      Future<img.Image> written(String name, img.Decoder decoder) async {
        final bytes = await tester.runAsync(
          () => File('${temp.path}/$name').readAsBytes(),
        );
        return decoder.decode(bytes!)!;
      }

      await pickExportStill(tester, ExportStillFormat.png);
      await tester.runAsync(state.export);
      await tester.pump();
      final png = await written('Cut_0001.png', img.PngDecoder());
      for (final (format, decoder) in [
        (ExportStillFormat.bmp, img.BmpDecoder()),
        (ExportStillFormat.tga, img.TgaDecoder()),
        (ExportStillFormat.tiff, img.TiffDecoder()),
        (ExportStillFormat.webp, img.WebPDecoder()),
      ]) {
        await pickExportStill(tester, format);
        await tester.runAsync(state.export);
        await tester.pump();
        final extension = format.fileExtension;
        expect(
          filesWrittenUnder(temp),
          containsAll(['Cut_0001.$extension', 'Cut_0002.$extension']),
          reason: format.label,
        );
        final picture = await written('Cut_0001.$extension', decoder);
        expect(
          (picture.width, picture.height),
          (png.width, png.height),
          reason: format.label,
        );
        expect(
          picture.getBytes(order: img.ChannelOrder.rgba),
          png.getBytes(order: img.ChannelOrder.rgba),
          reason: format.label,
        );
      }
    });

    // 🗣️I-117 (유저 2026-10-21): 「시퀀스는 psd 지원안하도록?」 — and 「셀은
    // … 소재 하나당 해당 어태치레이어 구조 그대로」, which the Cels tab
    // writes; and the Image tab the cut's rows — I-117-Q2 (유저 2026-10-22:
    // 「층을 지키고 그 효과는 뺀다」). ↩️PSD stood off there until that answer.
    // ↩️JPG stood off here on a binary without the C engine's encoder until
    // the connection round (connection-round-checklist H): the engine's
    // ships with the app now.
    testWidgets('the Cels and the Image tab list every still with PSD on, '
        'and the Sequence tab every one but PSD', (tester) async {
      final machine = ExportFormatAvailability(
        encoderResolver: () => null,
        ffmpegCheck: () async => true,
      );
      addTearDown(machine.dispose);
      await pumpDialog(tester, exportSession(), formatAvailability: machine);

      /// The still list's rows, each as whether it takes a pick; the list
      /// shut again after.
      Future<Map<String, bool>> listed() async {
        await tester.tap(
          find.byKey(const ValueKey<String>('export-format-file')),
        );
        await tester.pump();
        await tester.pump();
        final rows = <String, bool>{};
        for (final format in ExportStillFormat.values) {
          final row = find.byKey(
            ValueKey<String>('export-format-still-${format.jsonValue}'),
          );
          if (row.evaluate().isNotEmpty) {
            rows[format.jsonValue] = tester
                .widget<PopupMenuItem<PanelFlyoutItem>>(row)
                .enabled;
          }
        }
        expect(
          find.text(AppText.strings.exNotInThisBuild),
          findsNWidgets(rows.values.where((on) => !on).length),
          reason: 'each row that is off says why under its name',
        );
        await tester.tapAt(const Offset(1, 1));
        await tester.pump();
        await tester.pump();
        return rows;
      }

      await pickExportStill(tester, ExportStillFormat.png);
      expect(await listed(), {
        'png': true,
        'jpg': true,
        'bmp': true,
        'tga': true,
        'tiff': true,
        'webp': true,
      });
      await switchTab(tester, 'image');
      expect(await listed(), {
        'png': true,
        'jpg': true,
        'psd': true,
        'bmp': true,
        'tga': true,
        'tiff': true,
        'webp': true,
      });
      await switchTab(tester, 'cels');
      expect(await listed(), {
        'png': true,
        'jpg': true,
        'psd': true,
        'bmp': true,
        'tga': true,
        'tiff': true,
        'webp': true,
      });
    });
  });

  group('presets', () {
    testWidgets('save current, drift away, apply snaps back', (tester) async {
      await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => temp.path,
      );
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preset-save-current')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const ValueKey<String>('export-preset-name-field')),
        '납품 PNG',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preset-name-save')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('납품 PNG'), findsOneWidget);

      // Drift back to video, then apply the preset — PNG returns.
      await pickExportContainer(tester, ExportVideoContainer.mp4);
      expect(find.textContaining('Cut_0001.png …'), findsNothing);
      await tester.tap(find.text('납품 PNG'));
      await tester.pump();
      expect(tester.exportPreviewName, 'Cut_0001.png');
    });

    testWidgets('presets persist through the injected store', (tester) async {
      final store = AppExportSettingsStore(
        filePath: '${temp.path.replaceAll('\\', '/')}/export_settings.json',
      );
      await pumpDialog(tester, exportSession(), settingsStore: store);
      await tester.pump();
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preset-save-current')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const ValueKey<String>('export-preset-name-field')),
        'p1',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preset-name-save')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final file = File(store.filePath);
      await settleAsync(
        tester,
        () => file.existsSync() && file.readAsStringSync().contains('p1'),
      );
      expect(file.readAsStringSync(), contains('p1'));
      final reloaded = await store.load();
      expect(reloaded?.presets.map((preset) => preset.name), ['p1']);

      // A cold dialog (fresh in-memory state) restores from the store.
      AppExport.settings.value = AppExportSettings();
      await pumpDialog(
        tester,
        exportSession(),
        settingsStore: store,
        dialogKey: const ValueKey<String>('cold-dialog'),
      );
      await tester.pump();
      expect(
        AppExport.settings.value.presets.map((preset) => preset.name),
        ['p1'],
        reason: 'the second dialog should adopt the store on open',
      );
      expect(find.text('p1'), findsOneWidget);
    });
  });

  group('the sheets export in the notation language (UI-R10 #7)', () {
    // What prints follows the NOTATION language — the timesheet's words from
    // the string tables since 2026-09-26, the conte's before them — and a
    // render handed the program's, or none, comes out the same both times.
    tearDown(() => AppText.settings.value = const AppLanguageSettings());

    for (final tab in ['timesheet', 'conte']) {
      testWidgets('$tab: the preview', (tester) async {
        await loadTheAppFaces();
        Future<List<int>> printedIn(AppLanguage notation) {
          AppText.settings.value = AppLanguageSettings(
            notationLanguage: notation,
          );
          return previewIn(tester, tab: tab, family: 'BIZ UDPGothic');
        }

        expect(
          await printedIn(AppLanguage.ja),
          isNot(await printedIn(AppLanguage.ko)),
        );
      });
    }
  });

  group('the documents export in the window\'s face '
      '(documents-in-which-face-Q1)', () {
    // 🗣️유저 2026-09-24 「둘다 앱글꼴로 통일」: the export window hands the
    // face it stands in to every sheet and envelope it renders — the files
    // and the preview. Rendered in two faces the pictures must differ: a
    // render handed no face comes out the same both times.
    Future<Map<String, List<int>>> filesExportedIn(
      WidgetTester tester, {
      required String tab,
      required String family,
    }) async {
      // A folder of its own each time, so the second export writes where
      // the first did not.
      final folder = Directory.systemTemp.createTempSync('qa-export-face');
      deleteAfterSessionEnds(folder);
      final state = await pumpDialog(
        tester,
        exportSession(),
        exportDirectoryPicker: () async => folder.path,
        face: TextStyle(fontFamily: family),
        dialogKey: ValueKey<String>('files-$tab-$family'),
      );
      await switchTab(tester, tab);
      await tester.runAsync(state.export);
      await tester.pump();
      return {
        for (final name in filesWrittenUnder(folder))
          name: File('${folder.path}/$name').readAsBytesSync(),
      };
    }

    for (final tab in ['timesheet', 'envelope']) {
      testWidgets('$tab: the files', (tester) async {
        await loadTheAppFaces();
        final biz = await filesExportedIn(
          tester,
          tab: tab,
          family: 'BIZ UDPGothic',
        );
        final nanum = await filesExportedIn(
          tester,
          tab: tab,
          family: 'Nanum Gothic',
        );
        expect(biz.keys, isNotEmpty, reason: 'the premise: files were written');
        expect(nanum.keys, biz.keys);
        for (final name in biz.keys) {
          expect(biz[name], isNot(nanum[name]), reason: name);
        }
      });

      testWidgets('$tab: the preview', (tester) async {
        await loadTheAppFaces();
        expect(
          await previewIn(tester, tab: tab, family: 'BIZ UDPGothic'),
          isNot(await previewIn(tester, tab: tab, family: 'Nanum Gothic')),
        );
      });
    }
  });
}

/// A 16px surface inked solid red — what a landed stroke leaves in a store.
BitmapSurface _redSurface() {
  const side = 16;
  const tile = defaultCelTileSize;
  // One tile at the engine's side, inked over the surface's 16 px alone.
  final pixels = Uint8List(tile * tile * 4);
  for (var y = 0; y < side; y += 1) {
    for (var x = 0; x < side; x += 1) {
      final i = (y * tile + x) * 4;
      pixels[i] = 0xFF;
      pixels[i + 3] = 0xFF;
    }
  }
  return BitmapSurface(
    canvasSize: const CanvasSize(width: side, height: side),
    tileSize: tile,
    tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: tile, pixels: pixels)},
  );
}
