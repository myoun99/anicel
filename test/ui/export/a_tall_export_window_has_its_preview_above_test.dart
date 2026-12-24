import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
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
import 'package:anicel/src/ui/export/export_cels_board.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/export_paper_panel.dart';
import 'package:anicel/src/ui/export/export_preview_panel.dart';
import 'package:anicel/src/ui/export/export_settings_modules.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:anicel/src/ui/widgets/dock_edge_splitter.dart';
import 'package:anicel/src/ui/widgets/overflow_scrollers.dart';
import 'package:anicel/src/ui/widgets/preview_beside_or_above.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/paper_editing_kit.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️the-import-windows-list-is-narrow-on-an-upright-phone-Q2 (유저
/// 2026-12-24): 「미리보기를 위에, 설정을 아래에」 — the export window in a
/// window taller than it is wide, as the import window stands there.
void main() {
  opensTheEnginesScreens();
  setUpAll(loadTheAppFaces);
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    AppText.settings.value = const AppLanguageSettings();
  });

  /// An upright phone 360 wide, at the size a phone starts the app at and at
  /// 100% — and one whose settings have less than their width.
  const phone = Size(643, 1428);
  const phoneAt100 = Size(450, 1000);
  const phoneAt125 = Size(360, 800);

  Finder keyed(String value) => find.byKey(ValueKey<String>(value));
  final preview = find.byType(ExportPreviewPanel);
  final list = find.byType(ExportCelsBoard);
  final settings = find.byType(ExportAccordion);
  final grip = find.byType(DockEdgeSplitter);

  EditorSessionManager film() => EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: const CanvasSize(width: 32, height: 18),
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            Cut(
              id: const CutId('cut'),
              name: '12',
              duration: 4,
              canvasSize: const CanvasSize(width: 8, height: 8),
              layers: [
                Layer(
                  id: const LayerId('a'),
                  name: 'A',
                  frames: [Frame(id: const FrameId('a1'), duration: 4)],
                ),
                createCameraLayer(cutId: const CutId('cut')),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  /// Draws the window, its preview's picture landed.
  Future<void> drawn(WidgetTester tester) async {
    await tester.pump();
    if (preview.evaluate().isNotEmpty) {
      await tester.settleExportPreview();
    }
  }

  Future<void> showTab(WidgetTester tester, String tab) async {
    await tester.tap(keyed('export-tab-$tab'));
    await drawn(tester);
  }

  void turnTo(WidgetTester tester, Size screen) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
  }

  Future<void> open(
    WidgetTester tester,
    Size screen, {
    String tab = 'sequence',
    bool papers = false,
  }) async {
    turnTo(tester, screen);
    addTearDown(tester.view.reset);
    final session = film();
    addTearDown(session.dispose);
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ExportDialog(
            session: session,
            formatAvailability: ExportFormatAvailability.permissive(),
            paperEditing: papers ? paperEditingKit(session) : null,
          ),
        ),
      ),
    );
    await drawn(tester);
    await showTab(tester, tab);
  }

  /// The window's inside, its title and its footer apart.
  Rect insideOf(WidgetTester tester) =>
      tester.getRect(find.byType(PreviewBesideOrAbove));

  /// How far the scroller of its own that [part] stands in goes sideways.
  double sidewaysOf(WidgetTester tester, Finder part) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find
                  .ancestor(of: part, matching: find.byType(OverflowScrollers))
                  .first,
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position
      .maxScrollExtent;

  for (final (screen, drawers) in [(phone, 152 + 22), (phoneAt100, 2 * 22)]) {
    testWidgets('🎯$screen: the preview is above, as wide as the window, and '
        'the settings under it have what the drawers leave', (tester) async {
      await open(tester, screen);
      expect(tester.takeException(), isNull);
      final inside = insideOf(tester);
      final picture = tester.getRect(preview);
      final edge = tester.getRect(grip);
      expect(picture.left, inside.left + 8);
      expect(picture.right, inside.right - 8);
      expect(edge.top, picture.bottom + 8);
      final first = tester.getRect(settings.first);
      expect(first.top, edge.bottom + 8);
      expect(first.width, inside.width - drawers - 2 - 16);
      expect(sidewaysOf(tester, settings.first), 0);
    });
  }

  testWidgets('🎯on the Cels tab the list is between them, scrolled sideways '
      'by itself: the settings under it are as wide as on any tab', (
    tester,
  ) async {
    await open(tester, phoneAt100);
    final width = tester.getSize(settings.first).width;
    await showTab(tester, 'cels');
    expect(tester.takeException(), isNull);
    final box = tester.getRect(
      find.ancestor(of: list, matching: find.byType(OverflowScrollers)).first,
    );
    expect(box.top, tester.getRect(grip).bottom + 8);
    expect(box.width, width);
    expect(sidewaysOf(tester, list), tester.getSize(list).width - width);
    expect(sidewaysOf(tester, list), greaterThan(0));
    final first = tester.getRect(settings.first);
    expect(first.top, box.bottom + exportModuleGap);
    expect(first.width, width);
    expect(find.descendant(of: settings, matching: list), findsNothing);
    expect(list, findsOneWidget);
  });

  testWidgets('🗣️I-153-Q3: a window narrower than the settings and the '
      'drawers is scrolled sideways whole, the preview with them — nothing '
      'is cut in any language', (tester) async {
    for (final language in AppLanguage.values) {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      await open(tester, phoneAt125);
      expect(tester.takeException(), isNull, reason: '$language');
      expect(tester.getRect(preview).right, insideOf(tester).right - 8);
      expect(tester.getSize(settings.first).width, greaterThanOrEqualTo(256));
      expect(sidewaysOf(tester, settings.first), greaterThan(0));
      expect(sidewaysOf(tester, preview), sidewaysOf(tester, settings.first));
      await showTab(tester, 'cels');
      expect(tester.takeException(), isNull, reason: '$language');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the edge between them goes with the hand', (tester) async {
    await open(tester, phone);
    final before = tester.getRect(preview);
    await tester.drag(grip, const Offset(0, 60), warnIfMissed: false);
    await drawn(tester);
    expect(tester.getRect(preview).height, greaterThan(before.height + 30));
  });

  testWidgets('a cut\'s paper is laid whole in it, with its tools', (
    tester,
  ) async {
    for (final screen in [phone, phoneAt100, phoneAt125]) {
      await open(tester, screen, tab: 'cels', papers: true);
      expect(find.byType(ExportPaperPanel), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$screen');
    }
  });

  testWidgets('🚨a keyboard that comes up turns nothing, and leaves the name '
      'being typed in sight', (tester) async {
    await open(tester, phoneAt100);
    final name = keyed('export-file-name-field');
    await tester.tap(name);
    tester.view.viewInsets = const FakeViewPadding(bottom: 420);
    // The window makes room for it over a tenth of a second.
    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drawn(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(grip).bottom, lessThan(tester.getRect(name).top));
    expect(tester.getRect(name).bottom, lessThan(1000 - 420));
    expect(name.hitTestable(), findsOneWidget);
  });

  testWidgets('a device turned while a name is typed keeps the preview, the '
      'list and the field as they were', (tester) async {
    await open(tester, phone, tab: 'cels');
    final board = tester.state(list);
    await showTab(tester, 'sequence');
    final panel = tester.exportPreview;
    await tester.enterText(keyed('export-file-name-field'), 'film');
    final field = tester.state<EditableTextState>(
      find.descendant(
        of: keyed('export-file-name-field'),
        matching: find.byType(EditableText),
      ),
    );
    turnTo(tester, Size(phone.height, phone.width));
    await drawn(tester);
    expect(tester.takeException(), isNull);
    // Side by side again: the preview left of the settings.
    expect(grip, findsNothing);
    expect(
      tester.getRect(preview).right,
      lessThan(tester.getRect(settings.first).left),
    );
    expect(tester.exportPreview, same(panel));
    expect(field.mounted, isTrue);
    expect(field.widget.focusNode.hasFocus, isTrue);
    expect(board.mounted, isFalse, reason: 'another tab took it down');

    await showTab(tester, 'cels');
    final beside = tester.state(list);
    turnTo(tester, phone);
    await drawn(tester);
    expect(tester.takeException(), isNull);
    expect(tester.state(list), same(beside));
  });
}
