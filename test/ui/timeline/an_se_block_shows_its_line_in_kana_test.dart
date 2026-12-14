import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/project_settings_menu.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_se_row_visual.dart'
    show SeSpanVisual;
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️I-223 (유저 2026-12-14): 「se블록, 지금 타임라인이나 콘티패널쪽에선
/// 읽기가 아니고 대사 원본이 뜨는데, 어딘가 설정에서 대사를 표시할지 읽기를
/// 표시할지 정하게하고싶음」 · 「기본값은 읽기표시」; -Q3 「읽기 표시전환은
/// 프로젝트설정에.」 — the block shows its line as the timesheet writes it,
/// the draft or what a hand made of it, on the timeline and the conte panel
/// alike, and as written once the project's setting says so.
void main() {
  const drafted = '今日は良い天気';
  const draft = 'きょうはよいてんき';
  const handRead = '一人で';
  const hand = 'ひとりで';

  Project film() => Project(
    id: const ProjectId('se-in-kana'),
    name: 'SE in kana',
    createdAt: DateTime.utc(2026, 12, 14),
    tracks: [
      Track(
        id: const TrackId('kana-track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut-1'),
            name: '1',
            duration: 24,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(id: const LayerId('cel'), name: 'A', frames: const []),
            ],
          ),
        ],
        seLayers: [
          Layer(
            id: const LayerId('se-row'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [
              Frame(id: const FrameId('f-draft'), duration: 8, name: drafted),
              Frame(
                id: const FrameId('f-hand'),
                duration: 8,
                name: handRead,
                seReading: (kana: hand, line: handRead),
              ),
            ],
            timeline: {
              0: const TimelineExposure.drawing(FrameId('f-draft'), length: 8),
              10: const TimelineExposure.drawing(FrameId('f-hand'), length: 8),
            },
          ),
        ],
      ),
    ],
  );

  Future<EditorSessionManager> pumpFilm(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(initialProject: film()),
      ),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  Future<void> show(
    WidgetTester tester,
    EditorSessionManager session, {
    required bool read,
  }) async {
    session.projectSettings.setSeLinesRead(read);
    await tester.pumpAndSettle();
  }

  List<String> linesOn(WidgetTester tester, String panel) => [
    for (final start in [0, 10])
      tester
          .widget<SeSpanVisual>(
            find.descendant(
              of: find.byKey(ValueKey<String>('$panel-se-label-se-row-$start')),
              matching: find.byType(SeSpanVisual),
            ),
          )
          .dialogue,
  ];

  testWidgets('🚨the timeline shows each line in kana by default — the '
      'draft, or what a hand made of it — and as written once the project '
      'says so, and in kana again', (tester) async {
    expect(Project.fromJson(film().toJson()).seLinesRead, isTrue);
    final session = await pumpFilm(tester);

    expect(linesOn(tester, 'timeline'), [draft, hand]);

    await show(tester, session, read: false);
    expect(linesOn(tester, 'timeline'), [drafted, handRead]);

    await show(tester, session, read: true);
    expect(linesOn(tester, 'timeline'), [draft, hand]);
  });

  testWidgets('🚨the conte panel\'s strip shows them so too — its kept '
      'pieces let go when the setting turns', (tester) async {
    final session = await pumpFilm(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );

    expect(linesOn(tester, 'storyboard'), [draft, hand]);

    await show(tester, session, read: false);
    expect(linesOn(tester, 'storyboard'), [drafted, handRead]);

    await show(tester, session, read: true);
    expect(linesOn(tester, 'storyboard'), [draft, hand]);
  });

  testWidgets('🚨the project settings hold one switch for it, on while the '
      'lines are read; a press turns it, as one undo step', (tester) async {
    final session = EditorSessionManager(initialProject: film());
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                key: const ValueKey<String>('project-settings-button'),
                onPressed: () => showPanelFlyout(
                  context,
                  entries: ProjectSettingsMenu(session).entries(context),
                ),
                child: const Text('Project settings'),
              ),
            ),
          ),
        ),
      ),
    );
    Future<Finder> openRow() async {
      await tester.tap(
        find.byKey(const ValueKey<String>('project-settings-button')),
      );
      await tester.pumpAndSettle();
      return find.byKey(
        const ValueKey<String>('project-settings-se-lines-read'),
      );
    }

    var row = await openRow();
    expect(tester.booleanDotIn(row).value, isTrue);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(session.repository.requireProject().seLinesRead, isFalse);

    row = await openRow();
    expect(tester.booleanDotIn(row).value, isFalse);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    session.undo();
    expect(session.repository.requireProject().seLinesRead, isTrue);
  });

  test('the setting is kept with the project, and a file without it reads '
      'the lines', () {
    final off = film().copyWith(seLinesRead: false);
    expect(Project.fromJson(off.toJson()).seLinesRead, isFalse);
    expect(off, isNot(film()), reason: 'a project equals by it too');
    expect(
      film().toJson().keys,
      isNot(contains('seLinesAsWritten')),
      reason: 'a file written before I-223 is the default',
    );
  });
}
