import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart'
    show importIntoLabel;
import 'package:anicel/src/ui/session/cut_placement.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️H107 (유저 2026-11-30): 「새 컷 규칙의 일부를 그대로 … 그 일부가
/// 현재컷 다음에 생기는것 이라던가」; -Q2 「새 컷 버튼의 자리 규칙 전부(길이만
/// 임포트 것)」. A file imported as a new cut lands where Create Cut's new cut
/// would ([CutPlacement.landingOfANewCut]) — and is as long as the import
/// makes it. ↩️It was appended at the track's end from every entrance but a
/// storyboard drop.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-import-new-cut');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  const canvasSize = CanvasSize(width: 8, height: 8);
  const trackId = TrackId('track');

  Cut cut(String id, {int leadingGap = 0}) => Cut(
    id: CutId(id),
    name: id,
    duration: 4,
    leadingGapFrames: leadingGap,
    canvasSize: canvasSize,
    layers: [
      Layer(
        id: LayerId('$id-layer'),
        name: 'A',
        frames: [
          Frame(id: FrameId('$id-frame'), duration: 1, strokes: const []),
        ],
        timeline: {
          0: TimelineExposure.drawing(FrameId('$id-frame'), length: 2),
        },
      ),
    ],
  );

  /// Axis: a [0,4) · b [4,8) · gap [8, 8+[gap]) · c — the active cut a.
  EditorSessionManager session({int gap = 3}) => EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'P',
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: trackId,
          name: 'T',
          cuts: [
            cut('a'),
            cut('b'),
            cut('c', leadingGap: gap),
          ],
        ),
      ],
    ),
  );

  List<Cut> cutsOf(EditorSessionManager s) =>
      s.repository.requireProject().tracks.single.cuts;

  int startOf(EditorSessionManager s, CutId id) =>
      s.trackFrameAxis().entryFor(id)!.startFrame;

  void sweep(EditorSessionManager s, int start, int end) =>
      s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
        trackId: trackId,
        anchorRow: const TrackRowAddress(trackId),
        startFrame: start,
        endFrameExclusive: end,
      );

  Future<bool> importAsANewCut(WidgetTester tester, EditorSessionManager s) =>
      tester
          .runAsync(
            () async => s.importDoors.importImageFile(
              path: await writeSolidPng(tempDir, 'still.png', rgba: 0xAAAAAAAA),
              destination: ImportDestination.newCut,
              copyIntoProject: false,
            ),
          )
          .then((landed) => landed!);

  /// The one cut the import made.
  Cut imported(EditorSessionManager s) => cutsOf(
    s,
  ).singleWhere((cut) => !{'a', 'b', 'c'}.contains(cut.id.value));

  testWidgets('🎯standing in a cut, it lands RIGHT AFTER that cut — not at '
      'the track\'s end', (tester) async {
    final s = session();
    addTearDown(s.dispose);
    expect(s.activeCutOrNull!.id, const CutId('a'), reason: 'premise');

    expect(await importAsANewCut(tester, s), isTrue);

    expect(
      [for (final cut in cutsOf(s)) cut.id.value],
      ['a', imported(s).id.value, 'b', 'c'],
    );
    expect(imported(s).name, 'still', reason: 'its name the file\'s (-Q1)');
  });

  testWidgets('parked in a gap, it starts where the playhead stands — as long '
      'as the import makes it, the cut behind pushed', (tester) async {
    final s = session(gap: 6);
    addTearDown(s.dispose);
    s.selectGlobalFrame(10);
    expect(s.activeCutOrNull, isNull, reason: 'premise: parked in the gap');
    final lengthItMakes = s.repository.requireProject().fps;
    expect(
      lengthItMakes,
      greaterThan(14 - 10),
      reason: 'premise: longer than the room — Create Cut would shrink',
    );

    expect(await importAsANewCut(tester, s), isTrue);

    expect(startOf(s, imported(s).id), 10);
    expect(imported(s).duration, lengthItMakes, reason: '길이만 임포트 것');
    expect(startOf(s, const CutId('c')), 10 + lengthItMakes);
  });

  testWidgets('a range swept over empty track starts it at the range — as '
      'long as the import makes it, not as the range', (tester) async {
    final s = session(gap: 40);
    addTearDown(s.dispose);
    sweep(s, 12, 15);

    expect(await importAsANewCut(tester, s), isTrue);

    expect(startOf(s, imported(s).id), 12);
    expect(
      imported(s).duration,
      s.repository.requireProject().fps,
      reason: '길이만 임포트 것',
    );
  });

  testWidgets('a range over cuts is no place for a new cut, as Create Cut is '
      'off there: the import is turned away before it reads', (tester) async {
    final s = session();
    addTearDown(s.dispose);
    sweep(s, 2, 6);
    expect(s.cutPlacement.canCreateCut, isFalse, reason: 'premise');

    expect(s.importLanding.newCutLanding(null), isNull);
    expect(await importAsANewCut(tester, s), isFalse);
    expect(cutsOf(s), hasLength(3));
  });

  testWidgets('…and the import window cannot be answered 「새 컷으로」 there',
      (tester) async {
    final s = session();
    addTearDown(s.dispose);
    final path = await tester.runAsync(
      () => writeSolidPng(tempDir, 'still.png', rgba: 0xAAAAAAAA),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: s, initialPaths: [path!]),
        ),
      ),
    );
    await tester.pump();
    final into = find.byKey(ValueKey<String>('import-cell-into-$path'));
    // A cell's word is an EllipsisText, which `find.byType(Text)` passes by.
    String said() => tester
        .widgetList<Text>(
          find.descendant(
            of: into,
            matching: find.byWidgetPredicate((widget) => widget is Text),
          ),
        )
        .map((text) => text.data)
        .join();
    final before = said();
    expect(before, isNotEmpty, reason: 'premise: the cell says its answer');
    expect(
      before,
      isNot(importIntoLabel(ImportDestination.newCut)),
      reason: 'premise: a press of 「새 컷으로」 would change it',
    );

    sweep(s, 2, 6);
    await tester.ensureVisible(into);
    await settleLoadedPages(tester);
    await tester.tap(into);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('import-option-into-newCut')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(said(), before, reason: 'the option is dead: pressing it is nothing');
  });
}
