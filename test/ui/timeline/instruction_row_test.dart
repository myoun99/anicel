import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show timelineRowPaperExtent;
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_handle.dart'
    show BlockEdgeGrip;
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart'
    show TimelineFrameCellsRow;
import 'package:anicel/src/ui/timeline/timeline_zoom_limits.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/block_word_finder.dart';
import '../../helpers/the_classic_rail.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_cell_probe.dart';
import '../../helpers/named_finders.dart';

const _cutId = CutId('inst-cut');
const _camLayerId = LayerId('inst-cam');
const _celLayerId = LayerId('inst-cel');

Project _project({Map<int, InstructionEvent>? instructions}) {
  return Project(
    id: const ProjectId('inst-project'),
    name: 'Instruction Project',
    createdAt: DateTime.utc(2026, 7, 8),
    tracks: [
      Track(
        id: const TrackId('inst-track'),
        name: 'Video',
        cuts: [
          Cut(
            id: _cutId,
            name: 'Instruction Cut',
            duration: 12,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: _celLayerId,
                name: 'A',
                frames: const [],
                timeline: const {},
              ),
              Layer(
                id: _camLayerId,
                name: 'CAM 1',
                kind: LayerKind.instruction,
                frames: const [],
                timeline: const {},
                instructions:
                    instructions ??
                    {
                      2: const InstructionEvent(
                        instructionId: 'pan',
                        length: 6,
                        valueA: 'A',
                        valueB: 'B',
                      ),
                    },
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// The tab as the app's window of 1600 × 900 laid it.
const _wide = Size(1003, 396);

/// The timeline tab alone ([pumpTimelineHost]), as the app's window of
/// 800 × 600 laid it unless [surface] says another.
Future<void> _open(
  WidgetTester tester,
  Project project, {
  void Function(ProjectRepository repository)? onRepositoryCreated,
  Size surface = const Size(640, 320),
}) async {
  final session = await pumpTimelineHost(tester, project, surface: surface);
  onRepositoryCreated?.call(session.repository);
}

/// The app, for the app's own undo button.
Future<void> _pumpApp(
  WidgetTester tester,
  Project project, {
  void Function(ProjectRepository repository)? onRepositoryCreated,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomePage(
        initialProject: project,
        onRepositoryCreated: onRepositoryCreated,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// No ensureVisible here: cell-level ensureVisible over-scrolls the custom
// frame viewport and virtualizes earlier cells out of the window. The
// instruction row sits at the top of the display order, always on screen.
Future<void> _doubleTapCell(
  WidgetTester tester,
  String layerId,
  int frameIndex,
) async {
  // The instruction row paints its cells (R28 #4) — the tap point comes
  // from the painter probe, not a cell widget.
  final target = timelineCellCenter(tester, layerId, frameIndex);
  await tester.tapAt(target);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(target);
  await tester.pumpAndSettle();
}

Layer _camLayer(ProjectRepository repository) {
  return repository
      .requireProject()
      .tracks
      .single
      .cuts
      .single
      .layers
      .firstWhere((layer) => layer.id == _camLayerId);
}

void main() {
  testWidgets('instruction row shows the [icon+name] chip, A/B values and '
      'span overlay', (tester) async {
    await _open(tester, _project());

    expect(
      find.byKey(const ValueKey<String>('timeline-instruction-inst-cam-2')),
      findsOneWidget,
    );
    expect(findBlockText('PAN'), findsOneWidget);
    expect(findBlockText('A'), findsOneWidget);
    expect(findBlockText('B'), findsOneWidget);
    // No X cells on instruction rows.
    final rowArea = find.named('timeline-frame-row-area-inst-cam');
    expect(
      find.descendant(of: rowArea, matching: find.text('X')),
      findsNothing,
    );
  });

  testWidgets('XSheet instruction column shows the same overlay', (
    tester,
  ) async {
    await _open(tester, _project());

    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-orientation-toggle-button')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('xsheet-instruction-inst-cam-2')),
      findsOneWidget,
    );
    // Vertical writing stacks the name per glyph — assert via semantics.
    expect(
      find.bySemanticsLabel('instruction PAN from A to B'),
      findsOneWidget,
    );
  });

  testWidgets('double-tap on an empty instruction cell adds a ONE-frame '
      'event in one undo (the grips own the length)', (tester) async {
    late ProjectRepository repository;
    await _pumpApp(
      tester,
      _project(instructions: const {}),
      onRepositoryCreated: (repo) => repository = repo,
    );
    await standTheClassicRail(tester);

    // Double-tap on the EMPTY cell creates an event that says nothing,
    // DIRECTLY — no dialog (UI-R25 #2, 조작 통일화; 「생성시 기본값 없음」,
    // I-72-block-without-instruction). ↩️It took the vocabulary's first
    // entry.
    await _doubleTapCell(tester, 'inst-cam', 4);
    expect(find.text('New instruction'), findsNothing);
    var event = _camLayer(repository).instructions[4]!;
    expect(event.length, 1, reason: 'new instances are one frame long');
    expect(event.instructionId, isNull);

    // The SECOND double-tap (covered now) opens the editor on 「(없음)」:
    // swap it to PAN with endpoint values — editing stays the dialog's job.
    await _doubleTapCell(tester, 'inst-cam', 4);
    expect(find.text('Edit instruction'), findsOneWidget);
    final picker = find.byKey(
      const ValueKey<String>('instruction-def-dropdown'),
    );
    expect(
      find.descendant(of: picker, matching: find.text('(None)')),
      findsOneWidget,
    );
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-option-pan')).last,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('instruction-value-a-field')),
      '0%',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('instruction-value-b-field')),
      '100%',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();

    event = _camLayer(repository).instructions[4]!;
    expect(event.instructionId, 'pan');
    expect(event.valueA, '0%');
    expect(event.valueB, '100%');
    expect(findBlockText('PAN'), findsWidgets);

    // Undo pops the edit, then the creation.
    await tester.tap(find.byKey(const ValueKey<String>('undo-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('undo-button')));
    await tester.pumpAndSettle();
    expect(_camLayer(repository).instructions, isEmpty);
  });

  testWidgets('free event text shows over the vocabulary name and edits '
      'through the dialog', (tester) async {
    late ProjectRepository repository;
    await _open(
      tester,
      _project(
        instructions: {
          2: const InstructionEvent(
            instructionId: 'pan',
            length: 6,
            text: 'メモリPAN',
          ),
        },
      ),
      onRepositoryCreated: (repo) => repository = repo,
    );
    await standTheClassicRail(tester);

    // The chip prints the free text, not 'PAN'.
    expect(findBlockText('メモリPAN'), findsOneWidget);
    expect(findBlockText('PAN'), findsNothing);

    await _doubleTapCell(tester, 'inst-cam', 2);
    await tester.enterText(
      find.byKey(const ValueKey<String>('instruction-text-field')),
      '早いPAN',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();

    expect(_camLayer(repository).instructions[2]!.text, '早いPAN');
    expect(findBlockText('早いPAN'), findsOneWidget);
  });

  // 🗣️I-225 (유저 2026-12-14): 「지시 정하면 해당하는 지시는 세기 항목
  // 생겨서 약/중/강 고를수있게」 · -Q2 (12-15): 「효과 계열(Blur · DF · FOG ·
  // S.I)」.
  testWidgets('🎯the window\'s strength stands on every term, live on the '
      'effects alone: picked on DF it lands on the block, none takes it '
      'off again, and a term that takes none hands none back', (tester) async {
    late ProjectRepository repository;
    await _open(
      tester,
      _project(
        instructions: {
          2: const InstructionEvent(
            instructionId: 'df',
            length: 6,
            strength: InstructionStrength.weak,
          ),
        },
      ),
      onRepositoryCreated: (repo) => repository = repo,
    );
    await standTheClassicRail(tester);
    PillItem pill(String key) => tester
        .widget<PillStrip>(find.byType(PillStrip))
        .items
        .singleWhere((item) => item.keyValue == 'instruction-strength-$key');
    Future<void> pick(String term) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('instruction-def-dropdown')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>('instruction-option-$term')));
      await tester.pumpAndSettle();
    }

    await _doubleTapCell(tester, 'inst-cam', 2);
    expect(pill('weak').selected, isTrue, reason: 'opens on its own');
    await tester.tap(find.text(AppText.strings.instructionStrengthStrong));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(
      _camLayer(repository).instructions[2]!.strength,
      InstructionStrength.strong,
    );

    await _doubleTapCell(tester, 'inst-cam', 2);
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-strength-none')),
    );
    await tester.pumpAndSettle();
    expect(pill('none').selected, isTrue, reason: 'none takes it off');
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(_camLayer(repository).instructions[2]!.strength, isNull);

    await _doubleTapCell(tester, 'inst-cam', 2);
    await pick('fix');
    expect(
      [for (final key in ['none', 'weak', 'medium', 'strong']) pill(key)]
          .map((item) => (item.onTap == null, item.selected)),
      everyElement((true, false)),
      reason: 'kept in its place, dark, none lit',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    final fixed = _camLayer(repository).instructions[2]!;
    expect((fixed.instructionId, fixed.strength), ('fix', null));
  });

  testWidgets('double-tap on an existing event edits it; Delete removes', (
    tester,
  ) async {
    late ProjectRepository repository;
    await _open(
      tester,
      _project(),
      onRepositoryCreated: (repo) => repository = repo,
    );
    await standTheClassicRail(tester);

    // Edit the B value on the covering cell (not the start).
    await _doubleTapCell(tester, 'inst-cam', 5);
    expect(find.text('Edit instruction'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('instruction-value-b-field')),
      'B2',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();

    final event = _camLayer(repository).instructions[2]!;
    expect(event.valueB, 'B2');
    expect(event.length, 6, reason: 'length stays grip-owned');

    // Delete via the same dialog.
    await _doubleTapCell(tester, 'inst-cam', 2);
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-delete-button')),
    );
    await tester.pumpAndSettle();
    expect(_camLayer(repository).instructions, isEmpty);
  });

  // 🗣️I-72-direction-link (유저 2026-10-08): 「시작이름,끝이름,지시 세개
  // 같으면 같은 링크로서 작동하도록」 — told what another block says, a block
  // asks before it links, as a rename onto a held name does.
  testWidgets('told what another block says, a block asks first — Cancel '
      'writes nothing, Link shows the one drawing', (tester) async {
    late ProjectRepository repository;
    await _open(
      tester,
      _project(
        instructions: {
          2: const InstructionEvent(
            instructionId: 'pan',
            length: 3,
            valueA: 'A',
            valueB: 'B',
          ),
          8: const InstructionEvent(instructionId: 'pan', length: 2),
        },
      ),
      onRepositoryCreated: (repo) => repository = repo,
    );
    await standTheClassicRail(tester);
    FrameId? celAt(int frame) => _camLayer(repository).timeline[frame]?.frameId;
    final own = celAt(8);

    Future<void> tellTheSecond() async {
      await _doubleTapCell(tester, 'inst-cam', 8);
      await tester.enterText(
        find.byKey(const ValueKey<String>('instruction-value-a-field')),
        'A',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('instruction-value-b-field')),
        'B',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('instance-edit-ok-button')),
      );
      await tester.pumpAndSettle();
    }

    await tellTheSecond();
    expect(
      find.byKey(const ValueKey<String>('frame-name-conflict-dialog')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('frame-name-conflict-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(celAt(8), own);
    expect(
      _camLayer(repository).instructions[8]?.valueA,
      isNull,
      reason: 'Cancel writes nothing',
    );

    await tellTheSecond();
    await tester.tap(
      find.byKey(const ValueKey<String>('frame-name-conflict-link-button')),
    );
    await tester.pumpAndSettle();
    expect(celAt(8), celAt(2));
    expect(_camLayer(repository).instructions[8]?.valueB, 'B');
  });

  // 🗣️I-72-block-without-instruction (유저 2026-10-05 · 10-08): 「지시
  // 기호 없는상태 존재하도록. (없음) 이런식?」 — 「없으면 아무 표시도 안함」.
  testWidgets('「(없음)」: a span set to no mark draws none and names no '
      'term — its start and end names stay', (tester) async {
    late ProjectRepository repository;
    await _open(
      tester,
      _project(),
      onRepositoryCreated: (repo) => repository = repo,
    );
    await standTheClassicRail(tester);
    Finder markOn(int start) => find.descendant(
      of: find.byKey(ValueKey<String>('timeline-instruction-inst-cam-$start')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter.runtimeType.toString() == '_InstructionMarkPainter',
      ),
    );
    expect(markOn(2), findsOneWidget, reason: 'premise: PAN draws its line');

    await _doubleTapCell(tester, 'inst-cam', 2);
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-def-dropdown')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-option-none')).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();

    final event = _camLayer(repository).instructions[2]!;
    expect(event.instructionId, isNull);
    expect((event.valueA, event.valueB, event.length), ('A', 'B', 6));
    expect(markOn(2), findsNothing);
    expect(findBlockText('PAN'), findsNothing);
    expect(findBlockText('A'), findsOneWidget);
    expect(findBlockText('B'), findsOneWidget);
  });

  // I-44: an instruction span's paper is a block's paper — it stops a seam
  // short of the row, and the edge triangles stand on it.
  testWidgets('I-44: the span\'s grips stand on the PAPER, a seam short of '
      'the row', (tester) async {
    await _open(tester, _project(), surface: _wide);

    final row = tester.getRect(
      find.named('timeline-row-cells-inst-cam'),
    );
    final paper = timelineRowPaperExtent(row.height);
    final start = tester.getRect(
      find.byKey(
        const ValueKey<String>('timeline-block-edge-grip-start-inst-cam-0'),
      ),
    );
    expect(start.bottom, row.top + paper);
    expect(start.height, paper / 2);
    expect(
      tester
          .getRect(
            find.byKey(
              const ValueKey<String>('timeline-block-edge-grip-end-inst-cam-0'),
            ),
          )
          .top,
      row.top,
    );
  });

  testWidgets('the span\'s grips listen to their ROW\'s live geometry — a '
      'zoom step moves their round end and their drag with the row, not a '
      'copy of it (the box is 100%\'s size, 유저 2026-09-26)', (tester) async {
    await _open(tester, _project(), surface: _wide);

    for (final edge in ['start', 'end']) {
      final key = find.byKey(
        ValueKey<String>('timeline-block-edge-grip-$edge-inst-cam-0'),
      );
      final grip = tester.widget<BlockEdgeGrip>(
        find.descendant(of: key, matching: find.byType(BlockEdgeGrip)),
      );
      final row = tester.widget<TimelineFrameCellsRow>(
        find.ancestor(of: key, matching: find.byType(TimelineFrameCellsRow)),
      );
      expect(identical(grip.geometry, row.geometry), isTrue, reason: edge);
    }
  });

  testWidgets('end grip resizes an instruction span with one undo', (
    tester,
  ) async {
    // A window the default arrangement fits in. The floating region opens
    // at 2/3 of the width now, so at the 800px test default the strip is
    // narrow enough that this block's end grip lands under the panel's own
    // right edge and the drag never reaches it. The test is about the grip,
    // not about how much of it a small window shows.
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late ProjectRepository repository;
    await _pumpApp(
      tester,
      _project(),
      onRepositoryCreated: (repo) => repository = repo,
    );

    final endGrip = find.byKey(
      const ValueKey<String>('timeline-block-edge-grip-end-inst-cam-0'),
    );
    expect(endGrip, findsOneWidget);

    // Lengthen by 2 frames (the 19.2px cells a cut opens at, F-403;
    // ↩️24px). R10: the pixels the drag spends winning the arena are
    // TRAVEL, not overhead, so the TOTAL is what counts — 19 and the rest
    // of two cells, exactly.
    const twoCells = 2 * TimelineZoomLimits.referencePixelsPerFrame;
    final gesture = await tester.startGesture(tester.getCenter(endGrip));
    await gesture.moveBy(const Offset(19, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(twoCells - 19, 0));
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_camLayer(repository).instructions[2]!.length, 8);

    await tester.tap(find.byKey(const ValueKey<String>('undo-button')));
    await tester.pumpAndSettle();
    expect(_camLayer(repository).instructions[2]!.length, 6);
  });

  testWidgets('the vocabulary editor adds a custom instruction', (
    tester,
  ) async {
    late ProjectRepository repository;
    await _open(
      tester,
      _project(instructions: const {}),
      onRepositoryCreated: (repo) => repository = repo,
    );

    // First double-tap CREATES the default event silently (UI-R25 #2);
    // the second (covered cell) opens the editor the vocabulary button
    // lives in.
    await _doubleTapCell(tester, 'inst-cam', 0);
    await _doubleTapCell(tester, 'inst-cam', 0);
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('instruction-edit-set-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-edit-set-button')),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-def-add-button')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('instruction-def-name-field')),
      'ブレ',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-icon-shake')),
    );
    // Chip tint: pick the red preset (colors are display-only sugar; the
    // default swatch clears back to the row text color). The dialog body
    // scrolls, so bring each section on screen first.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('instruction-color-ffe57373')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-color-ffe57373')),
    );
    // Mark: opt the custom term into the FI fade wedge.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('instruction-mark-fi')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('instruction-mark-fi')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-def-save-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-set-save-button')),
    );
    await tester.pumpAndSettle();

    final defs = repository.requireProject().cameraInstructions.defs;
    final custom = defs.firstWhere((def) => def.name == 'ブレ');
    expect(custom.iconKey, 'shake');
    expect(custom.colorValue, 0xFFE57373);
    expect(custom.markType, CameraInstructionMarkType.fi);
    expect(defs.length, CameraInstructionSet.standard.defs.length + 1);

    // Close the still-open event picker.
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-cancel-button')),
    );
    await tester.pumpAndSettle();
  });
}
