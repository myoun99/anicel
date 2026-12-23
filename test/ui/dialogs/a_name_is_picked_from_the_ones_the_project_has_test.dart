import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/cut_command_group.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/media/media_preset_flow.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/instance_editor_commands.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/text_finders.dart';

/// 🗣️I-236 (유저 2026-12-22): 「se편집창등 이름 적는곳, 옆에 줄? 삼각형
/// 아래향하는거? 아무튼 버튼 만들어서 프로젝트에 썼던 이름들 눌러서 간편하게
/// 쓸수있도록」 — by each window's own door, for a name the project says over
/// and over: a speaker's, and one of the staff's.
void main() {
  const conte = LayerMark(process: LayerProcess.conte);
  const roughKey = LayerMark(process: LayerProcess.roughKey);
  final door = MediaAsset(path: 'C:/snd/door.wav', name: 'door');

  /// A project where A子 has two blocks and B子 one, and 田中 a cut: its last
  /// block has no name, and no more has the pool's sound.
  Project named() {
    final project = createDefaultProject();
    final track = project.tracks.single;
    final [first, ...others] = track.seLayers;
    final cut = track.cuts.single;
    final spoken = ['B子', 'A子', 'A子', null];
    return project.copyWith(
      mediaAssets: [door],
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              metadata: cut.metadata.withStaffName(
                const LayerMark(process: LayerProcess.inbetween),
                '田中',
              ),
            ),
          ],
          seLayers: [
            first.copyWith(
              frames: [
                for (final (at, name) in spoken.indexed)
                  Frame(id: FrameId('f$at'), duration: 1, seName: name),
              ],
              timeline: {
                for (final at in [0, 1, 2, 3])
                  at: TimelineExposure.drawing(FrameId('f$at'), length: 1),
              },
            ),
            ...others,
          ],
        ),
      ],
    );
  }

  /// The same with no name in it anywhere.
  Project unnamed() {
    final project = named();
    final track = project.tracks.single;
    return project.copyWith(
      tracks: [
        track.copyWith(
          cuts: createDefaultProject().tracks.single.cuts,
          seLayers: [
            for (final row in track.seLayers)
              row.copyWith(
                frames: [
                  for (final frame in row.frames) frame.copyWith(seName: null),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(keyed(key));
    await tester.pumpAndSettle();
    await tester.tap(keyed(key));
    await tester.pumpAndSettle();
  }

  String typed(WidgetTester tester, String field) =>
      tester.widget<TextField>(keyed(field)).controller!.text;

  VoidCallback? press(WidgetTester tester, String field) =>
      tester.widget<AppIconButtonFace>(keyed('$field-used')).onPressed;

  /// The names the ▾ of [field] lists, as they are listed.
  List<String> listed(WidgetTester tester, String field) {
    final rows = find.byWidgetPredicate(
      (widget) => switch (widget.key) {
        ValueKey<String>(:final value) => value.startsWith('$field-used-'),
        _ => false,
      },
    );
    return [
      for (final row in rows.evaluate())
        (row.widget.key! as ValueKey<String>).value.substring(
          '$field-used-'.length,
        ),
    ];
  }

  Future<EditorSessionManager> over(
    WidgetTester tester,
    Project project,
    Future<void> Function(BuildContext context, EditorSessionManager session)
    open,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = EditorSessionManager(initialProject: project);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => open(context, session),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return session;
  }

  Future<EditorSessionManager> theSeWindow(
    WidgetTester tester,
    Project project,
  ) => over(
    tester,
    project,
    (context, session) => editSeEntryInstance(
      context,
      session,
      layerId: session.activeTrack.seLayers.first.id,
      globalFrame: 3,
    ),
  );

  String? speakerOfTheLast(EditorSessionManager session) =>
      session.activeTrack.seLayers.first.frames.last.seName;

  testWidgets('🎯the SE window: the speakers are listed, the one of the most '
      'blocks first, and the one pressed is the name', (tester) async {
    final session = await theSeWindow(tester, named());
    await tap(tester, 'se-name-field-used');
    expect(listed(tester, 'se-name-field'), ['A子', 'B子']);
    await tap(tester, 'se-name-field-used-B子');
    expect(typed(tester, 'se-name-field'), 'B子');
    expect(listed(tester, 'se-name-field'), isEmpty, reason: 'it is shut');
    expect(speakerOfTheLast(session), isNull, reason: 'not before OK');
    await tap(tester, 'instance-edit-ok-button');
    expect(speakerOfTheLast(session), 'B子');
  });

  testWidgets('the name in the field is the one lit in the list', (
    tester,
  ) async {
    await theSeWindow(tester, named());
    await tester.enterText(keyed('se-name-field'), 'B子');
    await tap(tester, 'se-name-field-used');
    Color? inkOf(String name) => tester
        .widget<Text>(
          find.descendant(
            of: keyed('se-name-field-used-$name'),
            matching: find.anyText(),
          ),
        )
        .style
        ?.color;
    expect(inkOf('B子'), AppColors.accent);
    expect(inkOf('A子'), isNot(AppColors.accent));
  });

  testWidgets('a name is typed as it was, over one picked as well', (
    tester,
  ) async {
    final session = await theSeWindow(tester, named());
    await tap(tester, 'se-name-field-used');
    await tap(tester, 'se-name-field-used-B子');
    final caret = tester
        .widget<TextField>(keyed('se-name-field'))
        .controller!
        .selection;
    expect(caret, const TextSelection.collapsed(offset: 2));
    await tester.enterText(keyed('se-name-field'), 'C男');
    await tap(tester, 'instance-edit-ok-button');
    expect(speakerOfTheLast(session), 'C男');
  });

  testWidgets('🎯with no name to pick the ▾ stands where it does with some, '
      'and is off', (tester) async {
    await theSeWindow(tester, named());
    expect(press(tester, 'se-name-field'), isNotNull);
    final place = tester.getRect(keyed('se-name-field-used'));
    final field = tester.getRect(keyed('se-name-field'));
    await tester.pumpWidget(const SizedBox.shrink());

    await theSeWindow(tester, unnamed());
    expect(press(tester, 'se-name-field'), isNull);
    expect(tester.getRect(keyed('se-name-field-used')), place);
    expect(tester.getRect(keyed('se-name-field')), field);
  });

  testWidgets('🎯a sound\'s preset: the same speakers, and no ▾ by a '
      'picture\'s name', (tester) async {
    final session = await over(
      tester,
      named(),
      (context, session) => editMediaPreset(context, session, door),
    );
    await tap(tester, 'media-preset-name-used');
    expect(listed(tester, 'media-preset-name'), ['A子', 'B子']);
    await tap(tester, 'media-preset-name-used-A子');
    await tap(tester, 'instance-edit-ok-button');
    expect(session.mediaPool.mediaAssets.single.preset.seName, 'A子');

    await tester.pumpWidget(const SizedBox.shrink());
    await over(
      tester,
      named(),
      (context, session) => editMediaPreset(
        context,
        session,
        MediaAsset(
          path: 'C:/pic/cloud.png',
          name: 'cloud',
          kind: MediaAssetKind.image,
        ),
      ),
    );
    expect(keyed('media-preset-name'), findsOneWidget);
    expect(keyed('media-preset-name-used'), findsNothing);
  });

  testWidgets('🎯a cut\'s staff: a name of another stage is there to pick', (
    tester,
  ) async {
    final session = EditorSessionManager(initialProject: named());
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Center(child: CutCommandGroup(session: session))),
      ),
    );
    await tap(tester, 'cut-menu-button');
    await tap(tester, 'cut-staff-button');
    final field = 'cut-staff-staff-${roughKey.keySlug}';
    await tap(tester, '$field-used');
    expect(listed(tester, field), ['田中']);
    await tap(tester, '$field-used-田中');
    await tap(tester, 'cut-staff-save-button');
    expect(
      session.requireActiveCut.metadata.staffNameFor(roughKey),
      '田中',
    );
  });

  testWidgets('🎯the work\'s staff: a cut\'s is there to pick', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: named())),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'top-strip-settings-button');
    await tap(tester, 'menu-work-settings');
    for (final fold in ['work-settings-staff', 'work-settings-process-conte']) {
      await tester.tap(
        find
            .descendant(of: keyed(fold), matching: find.byType(InkWell))
            .first,
      );
      await tester.pumpAndSettle();
    }
    final field = 'work-settings-staff-${conte.keySlug}';
    await tap(tester, '$field-used');
    expect(listed(tester, field), ['田中']);
    await tap(tester, '$field-used-田中');
    expect(typed(tester, field), '田中');
  });
}
