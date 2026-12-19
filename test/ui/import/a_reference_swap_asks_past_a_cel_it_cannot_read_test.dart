import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart'
    show MediaFitMode, normalizedMediaPath;
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/read_media_again.dart';
import 'package:anicel/src/ui/import/swap_reference_rows.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens;
import '../../helpers/a_cel_away_a_moment.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// ① (공통's reading 12-17): a press that points reference rows at a file —
/// a file let go on them or the popover's swap, the popover's 갱신 — landed
/// a row as soon as its file was drawn, and a row after it whose cel would
/// not read threw past the wait window: the rows before it swapped, said to
/// no one. 🗣️-Q3 a (유저 2026-12-17: 「다시 읽기 = 마저 한다 · 버튼
/// 둘(취소 · 다시 읽기)」): every row's cels are read before any row lands,
/// and one that would not read asks.
void main() {
  opensTheEnginesScreens();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-unread-swap');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  MediaReference? referenceOf(EditorSessionManager s, LayerId id) => s
      .requireActiveCut
      .layers
      .firstWhere((layer) => layer.id == id)
      .mediaReference;

  Future<String> written(String name, {int width = 100}) async =>
      normalizedMediaPath(
        await writeSolidPng(
          tempDir,
          name,
          width: width,
          height: 60,
          rgba: 0xFF0000FF,
        ),
      );

  /// Two 100×60 pictures, `paper.png` then `sheet.png`, placed 1:1 as
  /// references — and `next.png`, 50 across, to point them at.
  Future<({EditorSessionManager s, LayerId paper, LayerId sheet, String next})>
  placed(WidgetTester tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    final rows = <LayerId>[];
    late String next;
    await tester.runAsync(() async {
      for (final name in ['paper.png', 'sheet.png']) {
        final path = await written(name);
        expect(
          await s.importDoors.importImageFile(
            path: path,
            destination: ImportDestination.activeCutLayer,
            copyIntoProject: false,
            fit: MediaFitMode.none,
          ),
          isTrue,
        );
        rows.add(
          s.requireActiveCut.layers
              .firstWhere((l) => l.mediaReference?.assetPath == path)
              .id,
        );
      }
      next = await written('next.png', width: 50);
    });
    return (s: s, paper: rows.first, sheet: rows.last, next: next);
  }

  /// A context under an app, for a press that puts a window up.
  Future<BuildContext> hostedContext(WidgetTester tester) async {
    late BuildContext hosted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hosted = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return hosted;
  }

  Finder way(String key) => find.byKey(ValueKey<String>('unread-cel-$key'));

  /// Each press on the two rows: what it is pressed with, and what a row
  /// it took shows after.
  final presses = <(
    String,
    Future<void> Function(
      BuildContext context,
      EditorSessionManager s,
      ({LayerId paper, LayerId sheet, String next}) rows,
    ),
    bool Function(MediaReference? reference, String next),
  )>[
    (
      '참조 대상 바꾸기',
      (context, s, rows) =>
          swapReferenceRows(context, s, [rows.paper, rows.sheet], rows.next),
      (reference, next) => reference?.assetPath == next,
    ),
    (
      '갱신',
      (context, s, rows) async {
        // Both files are what `next.png` is now.
        for (final row in [rows.paper, rows.sheet]) {
          final path = s.layerById(row)!.mediaReference!.assetPath;
          await File(rows.next).copy(path);
        }
        await readMediaAgain(context, s, {
          for (final row in [rows.paper, rows.sheet])
            s.layerById(row)!.mediaReference!.assetPath,
        });
      },
      (reference, _) =>
          reference?.pictureSize == const CanvasSize(width: 50, height: 60),
    ),
  ];

  /// The press [press] on both rows, up to the window over the sheet's
  /// picture — nothing of the press landed while it asks.
  Future<Project> asked(
    WidgetTester tester,
    EditorSessionManager s,
    Future<void> Function() press,
  ) async {
    final before = s.repository.requireProject();
    await tester.runAsync(() async => unawaited(press()));
    expect(
      await settleAsync(
        tester,
        () => way('read-again').evaluate().isNotEmpty,
        step: const Duration(milliseconds: 20),
      ),
      isTrue,
      reason: 'the press asks of the picture',
    );
    expect(way('cancel'), findsOneWidget, reason: 'its two ways');
    expect(
      identical(s.repository.requireProject(), before),
      isTrue,
      reason: 'no row landed while it asks — the paper, before it, neither',
    );
    return before;
  }

  for (final (verb, press, took) in presses) {
    testWidgets('🚨$verb on two rows, the second\'s cel away: the press '
        'asks, no row lands — and read again once it is back, both land as '
        'one undo', (tester) async {
      final (:s, :paper, :sheet, :next) = await placed(tester);
      final context = await hostedContext(tester);
      final missing = aCelAwayAMoment(s, sheet);
      final undos = s.historyManager.undoCount;
      await asked(
        tester,
        s,
        () => press(context, s, (paper: paper, sheet: sheet, next: next)),
      );

      missing.back();
      await tester.tap(way('read-again'));
      expect(
        await settleAsync(
          tester,
          () =>
              way('read-again').evaluate().isEmpty &&
              took(referenceOf(s, paper), next) &&
              took(referenceOf(s, sheet), next),
          step: const Duration(milliseconds: 20),
        ),
        isTrue,
        reason: 'read, the press carried on to its end',
      );
      await settleAsync(
        tester,
        () => find.byType(Dialog).evaluate().isEmpty,
        step: const Duration(milliseconds: 20),
      );
      expect(s.historyManager.undoCount, undos + 1, reason: 'one undo');
    });

    testWidgets('$verb on two rows, the second\'s cel away, cancelled at the '
        'window: no row lands', (tester) async {
      final (:s, :paper, :sheet, :next) = await placed(tester);
      final context = await hostedContext(tester);
      final missing = aCelAwayAMoment(s, sheet);
      final before = await asked(
        tester,
        s,
        () => press(context, s, (paper: paper, sheet: sheet, next: next)),
      );

      await tester.tap(way('cancel'));
      expect(
        await settleAsync(
          tester,
          () => way('cancel').evaluate().isEmpty,
          step: const Duration(milliseconds: 20),
        ),
        isTrue,
      );
      missing.back();
      expect(identical(s.repository.requireProject(), before), isTrue);
    });
  }
}
