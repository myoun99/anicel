import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_cel_naming.dart';
import 'package:anicel/src/models/export_overrides.dart' show ExportCelRef;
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
import 'package:anicel/src/ui/export/export_cels_board.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show railSelectedRowColor;
import 'package:anicel/src/ui/widgets/ellipsis_text.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/export_cels_alone.dart';
import '../../helpers/export_cels_board_probe.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️I-153 (유저 2026-11-04): 「순서는 중첩구조 그대로. 프로젝트-컷-레이어-그림
/// 이렇게」 · 「레이어폴더 공간에서 폴더 바꾸면서 다른 레이어 보는구조로」 —
/// and I-153-Q1 「고를 때 생긴다」: a folder column stands only while the
/// rule makes its folder.
void main() {
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  const first = CutId('c1');
  const second = CutId('c2');

  /// Layer [id], drawing [cels] cels named 1 on.
  Layer drawing(String id, {int cels = 1}) => Layer(
    id: LayerId(id),
    name: id.toUpperCase(),
    frames: [
      for (var cel = 1; cel <= cels; cel++)
        Frame(id: FrameId('$id-f$cel'), duration: 1, name: '$cel'),
    ],
    mark: const LayerMark(process: LayerProcess.key),
    isVisible: true,
    onTimesheet: true,
  );

  Cut cutOf(CutId id, String name, List<String> layers, {int cels = 1}) => Cut(
    id: id,
    name: name,
    duration: 2,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [
      for (final layer in layers) drawing(layer, cels: cels),
      createCameraLayer(cutId: id),
    ],
  );

  /// [cuts] on one track, every cel inked.
  EditorSessionManager filmOf(List<Cut> cuts) => inkEveryCel(
    EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: const CanvasSize(width: 32, height: 18),
        createdAt: DateTime.utc(2026),
        tracks: [Track(id: const TrackId('track'), name: 'Track', cuts: cuts)],
      ),
    ),
  );

  /// Two cuts that share no layer: 001 draws A and B, 002 draws D and E.
  EditorSessionManager twoCuts() => filmOf([
    cutOf(first, '001', ['a', 'b']),
    cutOf(second, '002', ['d', 'e']),
  ]);

  Future<void> pumpCels(
    WidgetTester tester,
    EditorSessionManager session, {
    ExportScopeKind scope = ExportScopeKind.cut,
    ExportCelNaming naming = const ExportCelNaming(),
    LayerMark label = CelsExportSpec.defaultLabel,
  }) async {
    AppExport.settings.value = AppExportSettings(
      lastSpecs: ExportTabSpecs(
        cels: CelsExportSpec(
          kinds: celKindsAlone,
          scope: scope,
          naming: naming,
          label: label,
        ),
      ),
    );
    // Room for the window's least in the TEST font, whose words run wide,
    // with both folder columns beside the list.
    await tester.binding.setSurfaceSize(const Size(1700, 660));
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

  Finder column(String key) =>
      find.byKey(ValueKey<String>('export-cels-folders-$key'));

  Finder cutFolder(CutId cut) =>
      find.byKey(ValueKey<String>('export-cels-folder-cut-${cut.value}'));

  /// The name a folder of the list is made under.
  String folderName(WidgetTester tester, Finder folder) => tester
      .widget<EllipsisText>(
        find.descendant(of: folder, matching: find.byType(EllipsisText)),
      )
      .data!;

  /// The folders the board is handed, a line a column: its title, then each
  /// folder's name — in brackets where the list stands in it.
  List<String> columnsOf(WidgetTester tester) => [
    for (final column in tester.celsBoard.folderColumns)
      '${column.title}: ${[
        for (final folder in column.folders)
          if (folder.stood) '[${folder.name}]' else folder.name,
      ].join(', ')}',
  ];

  String railName(WidgetTester tester, String row) => tester
      .widget<EllipsisText>(
        find.byKey(ValueKey<String>('export-cels-name-$row')),
      )
      .data!;

  testWidgets('no folder made, no folder column: the band picks the cut', (
    tester,
  ) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(tester, session);

    expect(column('project'), findsNothing);
    expect(column('cut'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('export-cels-cut-picker')),
      findsOneWidget,
    );
    expect(railName(tester, 'b'), 'B');
  });

  testWidgets('🎯the project folder is a column of its one folder, under the '
      'name it is made with', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(
      tester,
      session,
      naming: const ExportCelNaming(
        projectFolder: true,
        projectFolderName: ExportNameAffix(prefix: 'csm_', suffix: '_14'),
      ),
    );

    expect(columnsOf(tester), [
      '${AppText.strings.exProject}: [csm_Project_14]',
    ]);
    expect(
      folderName(
        tester,
        find.byKey(const ValueKey<String>('export-cels-folder-project')),
      ),
      'csm_Project_14',
    );
    expect(
      find.byKey(const ValueKey<String>('export-cels-cut-picker')),
      findsOneWidget,
      reason: 'no cut folder: the band still picks the cut',
    );
  });

  testWidgets('🎯under the project scope the cut folder is held, and its '
      'column lists a folder a cut — pressed, the list stands in it and the '
      'band has no picker of its own', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(
      tester,
      session,
      scope: ExportScopeKind.project,
      naming: const ExportCelNaming(
        cutFolderName: ExportNameAffix(prefix: 'csm_14_', suffix: '_lo'),
      ),
    );

    expect(columnsOf(tester), [
      '${AppText.strings.exCut} 2: [csm_14_001_lo], csm_14_002_lo',
    ]);
    expect(
      find.byKey(const ValueKey<String>('export-cels-cut-picker')),
      findsNothing,
      reason: 'the column picks the cut — two pickers would be one choice '
          'asked twice',
    );
    expect(tester.celsBoardRowIds, const ['b', 'a']);

    await tester.pressInCelsBoard(cutFolder(second));

    expect(tester.celsBoardRowIds, const ['e', 'd']);
    expect(columnsOf(tester), [
      '${AppText.strings.exCut} 2: csm_14_001_lo, [csm_14_002_lo]',
    ]);
    expect(tester.exportPreviewLine, 'csm_14_002_lo/E1.png · 1 / 1');

    await tester.pressInCelsBoard(cutFolder(first));

    expect(tester.celsBoardRowIds, const ['b', 'a']);
    expect(tester.exportPreviewLine, 'csm_14_001_lo/B1.png · 1 / 1');
  });

  testWidgets('the folder the list stands in is washed as the rail washes '
      'the row stood on — by its colour alone', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);
    final scheme = Theme.of(tester.element(cutFolder(first))).colorScheme;
    Color? washOf(CutId cut) => [
      for (final container in tester.widgetList<Container>(
        find.ancestor(of: cutFolder(cut), matching: find.byType(Container)),
      ))
        if (container.decoration case BoxDecoration(:final color?)) color,
    ].first;

    expect(washOf(first), railSelectedRowColor(scheme));
    expect(washOf(second), scheme.surface);

    await tester.pressInCelsBoard(cutFolder(second));

    expect(washOf(first), scheme.surface);
    expect(washOf(second), railSelectedRowColor(scheme));
  });

  testWidgets('a cut the rule writes nothing of is still the folder the list '
      'stands in, as the band\'s button still names it', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(
      tester,
      session,
      naming: const ExportCelNaming(cutFolder: true),
      label: const LayerMark(process: LayerProcess.layout),
    );

    expect(columnsOf(tester), ['${AppText.strings.exCut} 1: [001]']);
  });

  testWidgets('a press that is not a pointer\'s — a screen reader\'s tap — '
      'stands the list in a cut folder too', (tester) async {
    final semantics = tester.ensureSemantics();
    final session = twoCuts();
    addTearDown(session.dispose);
    await pumpCels(tester, session, scope: ExportScopeKind.project);
    await tester.ensureVisible(cutFolder(second));
    await tester.pump();

    tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
      tester.getSemantics(cutFolder(second)).id,
      SemanticsAction.tap,
    );
    await tester.pump();

    expect(tester.celsBoardRowIds, const ['e', 'd']);
    semantics.dispose();
  });

  testWidgets('the folder the list stands in is not pressed again', (
    tester,
  ) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(tester, session, scope: ExportScopeKind.project);

    final folders = tester.celsBoard.folderColumns.single.folders;
    expect([for (final folder in folders) folder.onPressed != null], [
      false,
      true,
    ]);
  });

  testWidgets('the columns stand left to right as the folders nest: the '
      'project, then the cut', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(
      tester,
      session,
      naming: const ExportCelNaming(projectFolder: true, cutFolder: true),
    );

    expect(
      tester.getTopLeft(column('project')).dx,
      lessThan(tester.getTopLeft(column('cut')).dx),
    );
    expect(
      tester.getTopLeft(column('cut')).dx,
      lessThan(
        tester
            .getTopLeft(find.byKey(const ValueKey<String>('export-cels-name-b')))
            .dx,
      ),
      reason: 'the rail — the layers — comes after the cut',
    );
    expect(columnsOf(tester), [
      '${AppText.strings.exProject}: [Project]',
      '${AppText.strings.exCut} 1: [001]',
    ]);
  });

  testWidgets('🎯a layer folder: the rail lists the folders, and the files of '
      'the one stood in run down beside it, each a line under the name it is '
      'written as', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);

    await pumpCels(
      tester,
      session,
      naming: const ExportCelNaming(layerFolder: true),
    );

    expect(railName(tester, 'b'), 'B/');
    expect(railName(tester, 'a'), 'A/');
    expect(
      find.byKey(const ValueKey<String>('export-cels-file-b-b-f1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('export-cels-file-a-a-f1')),
      findsNothing,
      reason: 'A is not the folder stood in',
    );
    expect(
      tester
          .widget<EllipsisText>(
            find.byKey(const ValueKey<String>('export-cels-file-name-b-b-f1')),
          )
          .data,
      'B1.png',
    );
    expect(
      find.byKey(const ValueKey<String>('export-cels-board-horizontal-thumb')),
      findsNothing,
      reason: 'nothing runs across to scroll',
    );

    await tester.pressInCelsBoard(
      find.byKey(const ValueKey<String>('export-cels-stand-a')),
    );

    expect(
      find.byKey(const ValueKey<String>('export-cels-file-a-a-f1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('export-cels-file-b-b-f1')),
      findsNothing,
    );
  });

  testWidgets('a file line\'s switch is the block\'s (F-688): pressed, the '
      'drawing is turned off', (tester) async {
    final session = twoCuts();
    addTearDown(session.dispose);
    await pumpCels(
      tester,
      session,
      naming: const ExportCelNaming(layerFolder: true),
    );

    Color? nameInk() => tester
        .widget<EllipsisText>(
          find.byKey(const ValueKey<String>('export-cels-file-name-b-b-f1')),
        )
        .style
        ?.color;
    expect(nameInk(), AppColors.text);

    await tester.pressInCelsBoard(tester.celsBoardOutput('b', 'b-f1'));

    expect(tester.celsBoardBlockOf('b', 'b-f1').sheet.written, isFalse);
    expect(
      nameInk(),
      AppColors.text.withValues(alpha: AppColors.offAlpha),
      reason: 'a file not written reads dim, as its block does',
    );
    expect(
      session.repository
          .requireProject()
          .exportOverrides
          .deltaFor(first)
          ?.skippedCels,
      {(row: const LayerId('b'), cel: const FrameId('b-f1'))},
    );
  });

  testWidgets('🗣️F-688 down a list of files: a drag down the switches turns '
      'every file it crosses, and one down the blocks shows each it comes '
      'to, turning none', (tester) async {
    // 유저 2026-12-10: 「윗줄의 출력 전환버튼은누르고 드래그로 … 일괄로
    // 비출력전환」 · 「룰러 드래그하듯이 드래그하면 여러블럭 이동」 — the
    // same two drags where a folder's files run down its list.
    final session = filmOf([
      cutOf(first, '001', ['a'], cels: 2),
    ]);
    addTearDown(session.dispose);
    await pumpCels(
      tester,
      session,
      naming: const ExportCelNaming(layerFolder: true),
    );
    Set<ExportCelRef> skipped() =>
        session.repository
            .requireProject()
            .exportOverrides
            .deltaFor(first)
            ?.skippedCels ??
        const {};
    const a1 = (row: LayerId('a'), cel: FrameId('a-f1'));
    const a2 = (row: LayerId('a'), cel: FrameId('a-f2'));

    // Each file's switch stands beside its line, the line's hairline under
    // both — the second as the first.
    final line = tester.getRect(
      find.byKey(const ValueKey<String>('export-cels-file-a-a-f2')),
    );
    final output = tester.getRect(tester.celsBoardOutput('a', 'a-f2'));
    expect(output.top, line.top);
    expect(output.height, line.height - 1);
    expect(output.right, line.left);

    // Pressed just inside its top, a line is its own file — a line's height
    // a file, as the list lays them.
    await tester.tapAt(line.topLeft + const Offset(4, 2));
    await tester.pump();
    expect(tester.celsBoardBlockOf('a', 'a-f2').shown, isTrue);

    await tester.dragInCelsBoard(
      tester.celsBoardOutput('a', 'a-f1'),
      tester.celsBoardOutput('a', 'a-f2'),
    );
    expect(skipped(), {a1, a2});

    await tester.dragInCelsBoard(
      tester.celsBoardOutput('a', 'a-f2'),
      tester.celsBoardOutput('a', 'a-f1'),
    );
    expect(skipped(), isEmpty);

    final shownOnTheWay = <bool>[];
    await tester.dragInCelsBoard(
      tester.celsBoardBlock('a', 'a-f1'),
      tester.celsBoardBlock('a', 'a-f2'),
      onStep: () =>
          shownOnTheWay.add(tester.celsBoardBlockOf('a', 'a-f1').shown),
    );
    expect(shownOnTheWay.first, isTrue, reason: 'the press shows its block');
    expect(tester.celsBoardBlockOf('a', 'a-f2').shown, isTrue);
    expect(tester.exportPreviewLine, endsWith('A2.png · 2 / 2'));
    expect(skipped(), isEmpty);
  });

  group('🗣️F-552 (유저 2026-11-04: 「레이어폴더 만들때 레이어영역에도 스크롤바 '
      '항상 있도록 … 확실하게 다른 공간」)', () {
    Finder keyed(String key) => find.byKey(ValueKey<String>(key));
    final layerFolders = keyed('export-cels-layer-folders');
    final lane = keyed('export-cels-layer-folders-lane');

    /// One cut of twelve layers — more than the list shows at once.
    EditorSessionManager twelveLayers() => filmOf([
      cutOf(first, '001', [for (var i = 0; i < 12; i++) 'l$i']),
    ]);

    testWidgets('the layer folders stand as a folder column does: their own '
        'lane at their right, standing while nothing overflows, and the line '
        'the column closes with', (tester) async {
      final session = twoCuts();
      addTearDown(session.dispose);
      await pumpCels(
        tester,
        session,
        naming: const ExportCelNaming(projectFolder: true, layerFolder: true),
      );

      // The lane stands, and its thumb waits for something to scroll
      // (F-692, 유저 2026-12-10 「필요해지면 보이도록 … 공간은 지금처럼 항상
      // 차지」 — whether this window keeps F-552's always-there thumb is
      // F-692-Q1). ↩️The thumb stood here while nothing overflowed.
      expect(tester.getRect(lane).width, greaterThan(0));
      expect(keyed('export-cels-layer-folders-thumb'), findsNothing);
      final rail = tester.getRect(keyed('export-cels-row-b'));
      final space = tester.getRect(layerFolders);
      expect(tester.getRect(lane).left, rail.right);
      expect(tester.getRect(lane).right, space.right - 1, reason: 'its line');
      expect(
        tester.getRect(keyed('export-cels-board-vertical-lane')).left,
        space.right,
        reason: 'the files\' lane is the space beyond the line',
      );
      BoxDecoration? decorationOf(Finder found) =>
          tester.widget<Container>(found).decoration as BoxDecoration?;
      expect(
        decorationOf(layerFolders),
        decorationOf(column('project')),
        reason: 'the same line as a folder column',
      );
    });

    testWidgets('the layer folders scroll by their lane, and the files of the '
        'one stood in stay where they are', (tester) async {
      final session = twelveLayers();
      addTearDown(session.dispose);
      await pumpCels(
        tester,
        session,
        naming: const ExportCelNaming(layerFolder: true),
      );
      // The bar looks again a frame after the list is laid out.
      await tester.pump();
      final file = keyed('export-cels-file-l11-l11-f1');
      final before = tester.getRect(file);

      await tester.tapAt(tester.getRect(lane).bottomCenter.translate(0, -2));
      await tester.pump();

      final folders = tester.widget<ListView>(
        find.descendant(of: layerFolders, matching: find.byType(ListView)),
      );
      expect(folders.controller!.offset, greaterThan(0));
      expect(tester.getRect(file), before);
      expect(
        tester
            .widget<SingleChildScrollView>(keyed('export-cels-board-rows'))
            .controller!
            .offset,
        0,
      );
    });

    testWidgets('no layer folder: the rail and the blocks scroll together, by '
        'the one lane left of the rail', (tester) async {
      final session = twoCuts();
      addTearDown(session.dispose);
      await pumpCels(tester, session);

      expect(layerFolders, findsNothing);
      expect(lane, findsNothing);
      expect(
        tester.getRect(keyed('export-cels-board-vertical-lane')).right,
        tester.getRect(keyed('export-cels-row-b')).left,
      );
    });
  });

  test('each folder column widens the board by its own width', () {
    expect(
      ExportCelsBoard.minimumWidthFor(100, folderColumns: 2) -
          ExportCelsBoard.minimumWidthFor(100),
      2 * ExportCelsBoard.folderColumnWidth,
    );
  });
}
