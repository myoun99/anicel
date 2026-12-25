import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/export_cels_alone.dart';
import '../../helpers/export_cels_board_probe.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/the_tree_goes_first.dart';

/// F-177 (유저 2026-09-22): 「범위를 프로젝트로 설정시 미리보기 셀 출력
/// 리스트가 모든 컷 합쳐서 레이어들 보여주는데, 그게아니라 컷 리스트가 있고,
/// 팝오버로 컷 선택하면 밑에 셀 리스트? 보여주게하도록」 — and the shape
/// chosen on the board (cel-export-project-list): a button at the head of
/// the list, the list showing the picked cut alone.
///
/// ↩️Under the project scope the cut's folder is held (I-153), and its
/// column beside the list picks the cut — the band's button is left out
/// there, one control for one choice (I-153 시안 1, 「컷 열이 컷 고르기를
/// 겸합니다」).
void main() {
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  const first = CutId('c1');
  const second = CutId('c2');

  Layer drawing(String id, {bool drawn = true}) => Layer(
    id: LayerId(id),
    name: id.toUpperCase(),
    frames: [
      if (drawn) Frame(id: FrameId('$id-f1'), duration: 1, name: '1'),
    ],
    mark: const LayerMark(process: LayerProcess.key),
    isVisible: true,
    onTimesheet: true,
  );

  Cut cutOf(CutId id, String name, List<String> layers) => Cut(
    id: id,
    name: name,
    duration: 2,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [
      for (final layer in layers) drawing(layer, drawn: layer != 'bare'),
      createCameraLayer(cutId: id),
    ],
  );

  /// Two cuts that share no layer: 001 draws A and B, 002 draws D and E —
  /// or [seconds]. The hand did [overrides] to them.
  EditorSessionManager twoCuts({
    List<String> seconds = const ['d', 'e'],
    ExportProjectOverrides? overrides,
  }) => inkEveryCel(EditorSessionManager(
    initialProject: Project(
      exportOverrides: overrides,
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: const CanvasSize(width: 32, height: 18),
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            cutOf(first, '001', ['a', 'b']),
            cutOf(second, '002', seconds),
          ],
        ),
      ],
    ),
  ));

  Future<void> pumpCels(
    WidgetTester tester,
    EditorSessionManager session, {
    required ExportScopeKind scope,
  }) async {
    AppExport.settings.value = exportSettingsWritingCelsAlone(scope: scope);
    // Room for the window's least in the TEST font, whose words run wide:
    // the Cels list's rules stand as wide as their words (F-486).
    await tester.binding.setSurfaceSize(const Size(1400, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-cels')));
    await tester.pump();
  }

  /// The list's rows in the order they are DRAWN.
  List<String> listedIds(WidgetTester tester) => tester.celsBoardRowIds;

  PanelFlyoutButton picker(WidgetTester tester) =>
      tester.widget<PanelFlyoutButton>(
        find.byKey(const ValueKey<String>('export-cels-cut-picker')),
      );

  String transportLine(WidgetTester tester) => tester.exportPreviewLine;

  /// [row]'s own line in the attach column, switched — stood on first: the
  /// column is the stack of the row stood on.
  Future<void> switchStackLine(WidgetTester tester, String row) async {
    await tester.pressInCelsBoard(
      find.byKey(ValueKey<String>('export-cels-stand-$row')),
    );
    await tester.pressCelsStackSwitch(row);
  }

  /// The cut folder the list stands in, under the project scope.
  String stoodCut(WidgetTester tester) => tester
      .celsBoard
      .folderColumns
      .single
      .folders
      .where((folder) => folder.stood)
      .single
      .name;

  /// Picks [cut] in the project scope's cut column.
  Future<void> pick(WidgetTester tester, CutId cut) => tester.pressInCelsBoard(
    find.byKey(ValueKey<String>('export-cels-folder-cut-${cut.value}')),
  );

  testWidgets('🎯under the project scope the list shows ONE cut, and the '
      'cut column beside it picks which', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(tester, session, scope: ExportScopeKind.project);

    expect(
      listedIds(tester),
      const ['b', 'a'],
      reason: 'it listed every cut\'s rows in one list before F-177',
    );
    expect(stoodCut(tester), '001');
    expect(
      find.byKey(const ValueKey<String>('export-cels-cut-picker')),
      findsNothing,
    );

    await pick(tester, second);

    expect(listedIds(tester), const ['e', 'd']);
    expect(stoodCut(tester), '002');
    expect(
      transportLine(tester),
      '002/E1.png · 1 / 1',
      reason: 'the preview goes to the picked cut\'s top row, in its folder '
          '— the project scope holds it (I-153)',
    );

    await pick(tester, first);

    expect(listedIds(tester), const ['b', 'a']);
    expect(transportLine(tester), '001/B1.png · 1 / 1');
  });

  testWidgets('🚨what the hand does in the picked cut is written to THAT '
      'cut — a drawing turned off, a row\'s files, and a line of the attach '
      'column', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);

    await pick(tester, second);
    await tester.pressInCelsBoard(tester.celsBoardOutput('e', 'e-f1'));
    expect(tester.celsBoardBlockOf('e', 'e-f1').sheet.written, isFalse);
    await tester.pressInCelsBoard(tester.celsBoardSwitch('d'));
    expect(tester.celsBoardSwitchState('d'), BooleanMix.off);
    await switchStackLine(tester, 'd');

    final overrides = session.repository.requireProject().exportOverrides;
    expect(overrides.deltaFor(second)?.skippedCels, {
      (row: const LayerId('e'), cel: const FrameId('e-f1')),
    });
    expect(overrides.deltaFor(second)?.offRows, {const LayerId('d')});
    expect(overrides.deltaFor(second)?.layerOverrides, {
      const LayerId('d'): false,
    });
    expect(
      overrides.deltaFor(first),
      isNull,
      reason: 'it went into the anchor cut\'s delta, which 002 never reads',
    );
  });

  testWidgets('🚨「커스텀」 and the filters answer for the PICKED cut: its '
      'rows leaving the rule turn the label, and a filter press puts ITS '
      'rows back — the other cut\'s stay as the hand left them', (
    tester,
  ) async {
    final session = twoCuts();
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);
    String label() => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('export-cels-label-picker')),
            matching: find.anyText(),
          ),
        )
        .data!;
    Map<LayerId, bool> byHand(CutId cut) =>
        session.repository
            .requireProject()
            .exportOverrides
            .deltaFor(cut)
            ?.layerOverrides ??
        const {};
    final custom = AppText.strings.exSelCustom;

    // A row of the anchor cut answers by hand.
    await switchStackLine(tester, 'a');
    expect(label(), custom);

    await pick(tester, second);
    expect(label(), isNot(custom), reason: '002 is on its rules');
    await switchStackLine(tester, 'd');
    expect(label(), custom);

    await tester.pressInCelsBoard(
      find.byKey(const ValueKey<String>('export-cels-select-sheet')),
    );
    expect(byHand(second), isEmpty, reason: 'the filter put 002 back');
    expect(label(), isNot(custom));
    expect(
      byHand(first),
      {const LayerId('a'): false},
      reason: 'the press was made in 002',
    );

    await pick(tester, first);
    expect(label(), custom);
  });

  testWidgets('the picked cut\'s DOCUMENTS are its own: each cut\'s list '
      'closes with its own timesheet, and no other cut\'s', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);
    await tester.pressInCelsBoard(
      find.byKey(const ValueKey<String>('export-cels-kind-timesheet')),
    );

    expect(listedIds(tester), const ['b', 'a', 'document-timesheet']);
    expect(tester.celsBoardBlocksOf('document-timesheet'), [('001', true)]);

    await pick(tester, second);

    expect(listedIds(tester), const ['e', 'd', 'document-timesheet']);
    expect(tester.celsBoardBlocksOf('document-timesheet'), [('002', true)]);
  });

  testWidgets('🗣️a cut whose every row is off is a cut to pick, its drawings '
      'there and off (F-751, 유저 2026-12-25: 「행이 off인상태로 셀출력탭 켜면, '
      '블록들이 비어있어서 … 등장해있게」)', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);
    await pick(tester, second);

    await switchStackLine(tester, 'd');
    await switchStackLine(tester, 'e');

    expect(stoodCut(tester), '002', reason: 'the list stays where it stood');
    expect(listedIds(tester), const ['e', 'd']);
    for (final row in ['e', 'd']) {
      expect(tester.celsBoardSwitchState(row), BooleanMix.off);
      expect(tester.celsBoardBlocksOf(row), [('1', false)]);
    }

    await pick(tester, first);
    await pick(tester, second);
    expect(stoodCut(tester), '002');
    await tester.pressInCelsBoard(tester.celsBoardSwitch('d'));
    expect(tester.celsBoardBlocksOf('d'), [('1', true)]);
    expect(tester.celsBoardBlocksOf('e'), [('1', false)]);
  });

  testWidgets('a cut with nothing drawn at all is no cut to pick', (
    tester,
  ) async {
    final session = twoCuts(seconds: const ['bare']);
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);
    expect(
      [
        for (final folder in tester.celsBoard.folderColumns.single.folders)
          folder.name,
      ],
      ['001'],
    );
  });

  testWidgets('a row with nothing drawn, switched on, is on for what is '
      'drawn on it later', (tester) async {
    const bare = LayerId('bare');
    final session = twoCuts(
      seconds: const ['bare', 'e'],
      overrides: ExportProjectOverrides(
        celsCutDeltas: {
          second: ExportCelsCutDelta(offRows: {bare}),
        },
      ),
    );
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);
    await pick(tester, second);
    expect(tester.celsBoardBlocksOf('bare'), isEmpty, reason: 'the premise');

    await tester.pressInCelsBoard(tester.celsBoardSwitch('bare'));

    expect(
      session.repository.requireProject().exportOverrides.deltaFor(second),
      isNull,
      reason: 'its row is off no longer, and the rules say the rest',
    );
  });

  testWidgets('under the cut scope the button is there, shut, naming the '
      'cut', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(tester, session, scope: ExportScopeKind.cut);

    expect(listedIds(tester), const ['b', 'a']);
    expect(picker(tester).label, '001');
    expect(
      picker(tester).enabled,
      isFalse,
      reason: 'one cut has nothing to pick — and a button that appeared with '
          'the scope would pop into existence',
    );
  });
}
