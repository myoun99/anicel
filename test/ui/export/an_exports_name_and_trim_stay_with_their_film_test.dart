import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_preset.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/export_settings_modules.dart';
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/export_tab_pick.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/frames_kept.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// What an export says of its FILM — the name typed, the frames IN/OUT keep
/// — is this window's and each queued job's, and is never remembered with
/// how a film is written (its format, its digits).
///
/// 🐛Both were kept with it (2026-12-25): the next film's stills went out
/// under the last one's name (검증/서피스, card
/// a-typed-sequence-name-follows-into-the-next-project), and a film of 48
/// frames went out six frames long because one of 24 had been trimmed to
/// them (card a-trimmed-range-follows-into-the-next-export).
void main() {
  opensTheEnginesScreens();
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('anicel-export-of-a-film');
    AppExport.settings.value = AppExportSettings();
  });
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  Finder keyed(String value) => find.byKey(ValueKey<String>(value));
  String typedIn(WidgetTester tester, String key) =>
      tester.widget<TextField>(keyed(key)).controller!.text;
  (int, int) kept(WidgetTester tester) {
    final range = tester.exportTransport.range!;
    return (range.inFrame, range.outFrame);
  }

  /// The window over a film of one cut, [name], [length] frames long and
  /// [after] frames of nothing into its track.
  Future<ExportDialogState> open(
    WidgetTester tester,
    String name,
    int length, {
    int after = 0,
    VideoExportService movies = const VideoExportService(),
  }) async {
    final session = EditorSessionManager(
      initialProject: Project(
        id: ProjectId(name),
        name: name,
        cameraSize: const CanvasSize(width: 32, height: 18),
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              Cut(
                id: CutId(name),
                name: name,
                duration: length,
                leadingGapFrames: after,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  Layer(
                    id: const LayerId('a'),
                    name: 'A',
                    frames: [
                      for (var i = 0; i < length; i += 1)
                        Frame(id: FrameId('$name$i'), duration: 1),
                    ],
                  ),
                  createCameraLayer(cutId: CutId(name)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    await tester.binding.setSurfaceSize(const Size(2400, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            key: ValueKey<String>('window over $name'),
            session: session,
            exportDirectoryPicker: () async => temp.path,
            videoExportService: movies,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.settleExportPreview();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  Future<void> name(WidgetTester tester, String key, String text) async {
    await tester.ensureVisible(keyed(key));
    await tester.enterText(keyed(key), text);
    await tester.pump();
    await tester.settleExportPreview();
  }

  Future<void> press(WidgetTester tester, String key) async {
    await tester.ensureVisible(keyed(key));
    await tester.tap(keyed(key));
    await tester.pump();
    await tester.settleExportPreview();
  }

  Future<void> trim(WidgetTester tester, {String? from, String? to}) async {
    await tester.typeExportRange(inFrame: from, outFrame: to);
    await tester.settleExportPreview();
  }

  Future<void> writeStills(WidgetTester tester) async {
    await pickExportStill(tester, ExportStillFormat.png);
    await tester.settleExportPreview();
  }

  Future<void> showTab(WidgetTester tester, String tab) async {
    await switchTab(tester, tab);
    await tester.settleExportPreview();
  }

  testWidgets('🎯the next film opens whole and under its own name — with the '
      'digits and the format as they were left', (tester) async {
    await open(tester, 'one', 6);
    await writeStills(tester);
    await name(tester, 'export-naming-base-field', 'shot');
    await trim(tester, from: '2', to: '3');
    await press(tester, 'export-scope-cut');
    expect(tester.exportFirstFileName, 'shot_0001.png');
    expect(kept(tester), (1, 2));
    final written = jsonEncode(AppExport.settings.value.toJson());
    expect(written, isNot(contains('shot')));
    expect(written, isNot(contains('Frame')));

    final next = await open(tester, 'two', 9);
    expect(typedIn(tester, 'export-naming-base-field'), isEmpty);
    expect(tester.exportFirstFileName, 'two_0001.png');
    expect(kept(tester), (0, 8));
    await tester.runAsync(next.export);
    await tester.pump();
    expect(filesWrittenUnder(temp), [
      for (var i = 1; i <= 9; i += 1) 'two_000$i.png',
    ]);
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('a sequence has one name: typed for its film, it is its '
      'stills\' — and a preset pressed changes neither it nor what IN/OUT '
      'keep', (tester) async {
    AppExport.settings.value = AppExportSettings(
      presets: const [
        ExportPreset(
          id: ExportPresetId('no-sound'),
          name: 'No sound',
          spec: SequenceExportSpec(includeAudio: false),
        ),
      ],
    );
    final state = await open(tester, 'one', 6);
    await name(tester, 'export-file-name-field', 'teaser');
    await trim(tester, from: '2');
    await press(tester, 'export-preset-no-sound');
    expect(state.debugSpecs.sequence.includeAudio, isFalse);
    expect(tester.exportFirstFileName, 'teaser.mp4');
    expect(kept(tester), (1, 5));
    await writeStills(tester);
    expect(typedIn(tester, 'export-naming-base-field'), 'teaser');
    expect(tester.exportFirstFileName, 'teaser_0001.png');

    // Its Reset puts the name back too.
    final reset = find.descendant(
      of: find.ancestor(
        of: keyed('export-naming-base-field'),
        matching: find.byType(ExportAccordion),
      ),
      matching: find.text(AppText.strings.commonReset),
    );
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pump();
    expect(typedIn(tester, 'export-naming-base-field'), isEmpty);
    expect(tester.exportFirstFileName, 'one_0001.png');
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('a whole track\'s movie is as long as the track, the frames '
      'before a cut in it — trimmed, it is the frames that are kept', (
    tester,
  ) async {
    final movies = FramesKept();
    final state = await open(tester, 'one', 6, after: 3, movies: movies);
    await press(tester, 'export-scope-project');
    await tester.runAsync(state.export);
    await tester.pump();
    expect(movies.frames, hasLength(3 + 6));
    movies.frames.clear();
    await trim(tester, from: '2');
    await tester.runAsync(state.export);
    await tester.pump();
    expect(movies.frames, hasLength(6 - 1));
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('a queued job keeps the name and the trim it was queued with, '
      'and the window comes back to its own', (tester) async {
    final state = await open(tester, 'one', 6);
    await writeStills(tester);
    await name(tester, 'export-naming-base-field', 'head');
    await trim(tester, to: '2');
    await press(tester, 'export-queue-add-button');
    // The conte's pages are pictures under a typed name too.
    await showTab(tester, 'conte');
    await pickPaperFormat(tester, 'export-conteformat', 'png');
    await tester.settleExportPreview();
    await name(tester, 'export-file-name-field', 'board');
    await press(tester, 'export-queue-add-button');
    await name(tester, 'export-file-name-field', 'elsewhere');
    await showTab(tester, 'sequence');
    await name(tester, 'export-naming-base-field', 'tail');
    // IN crosses no OUT: the end is let go first.
    await trim(tester, to: '6');
    await trim(tester, from: '6');
    expect(state.debugTrim, (inFrame: 5, outFrame: null));

    await tester.runAsync(state.runQueue);
    await tester.pump();
    expect(filesWrittenUnder(temp), [
      for (final page in ['p1', 'p2', 'p3']) 'board_$page.png',
      'head_0001.png',
      'head_0002.png',
    ]);
    expect(state.debugTrim, (inFrame: 5, outFrame: null));
    expect(typedIn(tester, 'export-naming-base-field'), 'tail');
    await tester.untilTheExportPreviewLands();
  });
}
