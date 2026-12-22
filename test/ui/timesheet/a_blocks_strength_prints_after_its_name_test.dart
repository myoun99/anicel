import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_instruction_row_visual.dart';
import 'package:anicel/src/ui/timesheet/cut_sheet_document.dart';

/// 🗣️I-225-Q3 (유저 2026-12-15): 「이름 뒤 괄호, 시트 표기 언어로」 — a
/// direction block whose effect was given a strength writes it after its
/// name: 「DF(強)」 where the sheets are written in Japanese, 「DF(강)」 in
/// Korean, and 「DF」 as before with none — on the block and the sheet alike,
/// in the NOTATION language whatever the program speaks. An XDTS writes the
/// level as the Toei's timesheet names it (`digital_sheet_terms.dart`).
void main() {
  const directionRow = LayerId('dir');

  Layer directions(InstructionStrength? strength) => Layer(
    id: directionRow,
    name: 'DIR',
    kind: LayerKind.instruction,
    frames: const [],
    timeline: const {},
    instructions: {
      0: InstructionEvent(instructionId: 'df', length: 6, strength: strength),
    },
  );

  EditorSessionManager session(
    InstructionStrength? strength, {
    AppLanguage notation = AppLanguage.ja,
  }) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'T',
            cuts: [
              Cut(
                id: const CutId('301'),
                name: '301',
                duration: 24,
                canvasSize: const CanvasSize(width: 64, height: 36),
                layers: [directions(strength)],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    s.selectCut(const CutId('301'));
    s.setLanguageSettings(
      s.languageSettings.value.copyWith(
        programLanguage: AppLanguage.en,
        notationLanguage: notation,
      ),
    );
    return s;
  }

  String? startLabel(List<TimesheetCell> cells) => cells
      .firstWhere((cell) => cell.kind == TimesheetCellKind.instructionStart)
      .label;

  /// What the sheet's column for the direction row writes where the block
  /// starts — at rest, and while a drag reshapes the row (the column
  /// re-derives its cells from the row in flight).
  ({String? atRest, String? inFlight}) sheetWrites(EditorSessionManager s) {
    final cut = s.activeTrack.cuts.single;
    final column = cutSheetDocument(s, cut: cut, cutStartFrame: 0).columns
        .firstWhere((column) => column.layerId == directionRow);
    final row = cut.layers.firstWhere((layer) => layer.id == directionRow);
    return (
      atRest: startLabel(column.cells),
      inFlight: startLabel(column.previewCellsBuilder!(row)),
    );
  }

  /// What the XDTS's camerawork track writes on the block's first frame.
  String xdtsWrites(EditorSessionManager s) {
    final xdts = cutXdtsContent(
      s,
      cut: s.activeTrack.cuts.single,
      half: XdtsSheetHalf.genga,
      cutStartFrame: 0,
    );
    final json =
        jsonDecode(xdts.substring(xdts.indexOf('\n') + 1))
            as Map<String, dynamic>;
    final table =
        (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
    final field = (table['fields'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .firstWhere((field) => field['fieldId'] == xdtsFieldCamerawork);
    final track =
        (field['tracks'] as List<dynamic>).single as Map<String, dynamic>;
    final first = (track['frames'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .firstWhere((entry) => entry['frame'] == 0);
    return (((first['data'] as List<dynamic>).single
                    as Map<String, dynamic>)['values']
                as List<dynamic>)
            .single
        as String;
  }

  test('🎯the sheet writes 「DF(強)」 in a Japanese notation and '
      '「DF(강)」 in a Korean one, though the program speaks English — the '
      'XDTS the Toei\'s word for it in either', () {
    final ja = session(InstructionStrength.strong);
    expect(sheetWrites(ja), (atRest: 'DF(強)', inFlight: 'DF(強)'));
    expect(xdtsWrites(ja), 'DF3');

    final ko = session(InstructionStrength.weak, notation: AppLanguage.ko);
    expect(sheetWrites(ko), (atRest: 'DF(약)', inFlight: 'DF(약)'));
    expect(xdtsWrites(ko), 'DF1');
  });

  test('a block with no strength writes its name alone, as it did', () {
    final s = session(null);
    expect(sheetWrites(s), (atRest: 'DF', inFlight: 'DF'));
    expect(xdtsWrites(s), 'DF');
  });

  testWidgets('🎯the block on the timeline says what its sheet writes', (
    tester,
  ) async {
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.en,
      notationLanguage: AppLanguage.ja,
    );
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 96,
            height: 24,
            child: TimelineFixedFrameSpanLayer(
              geometry: const TimelineFrameGeometry(
                frameCellExtent: 12,
                frameStartIndex: 0,
                frameEndIndexExclusive: 8,
              ),
              crossAxisExtent: 24,
              axis: Axis.horizontal,
              children: timelineRowInstructionOverlays(
                layer: directions(InstructionStrength.medium),
                frameStartIndex: 0,
                frameEndIndexExclusive: 8,
                axis: Axis.horizontal,
                defById: CameraInstructionSet.standard.defById,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.bySemanticsLabel('instruction DF(中)'), findsOneWidget);
    semantics.dispose();
  });
}
