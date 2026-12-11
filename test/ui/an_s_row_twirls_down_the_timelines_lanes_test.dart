import '../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineLaneSelection;
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId, seNameTagSizeLaneId;
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart'
    show seSoundGroupLaneId;
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';

import '../helpers/app_icon_button_probe.dart';
import '../helpers/named_finders.dart';
import '../helpers/roll_rows_until_built.dart';

/// 🚨F-101 (유저 2026-09-12): 「스토리보드패널 se랑 타임라인패널 se랑 통일
/// 안되어있음. 뭐냐면 타임라인패널 se엔 네임태그등 fx 있는데 스토리보드패널엔
/// 네임태그가 없음. 이런거 다른거 확인해서 법 하나로 통일」.
///
/// The same SE row, twirled down on both panels of the real app: the rails
/// show one list, in one order, and what a header or a take carries answers
/// on the storyboard the way it does on the timeline.
const _trackId = TrackId('twin-track');
const _seId = LayerId('twin-se');

Layer _seRow({bool clipped = false, TransformTrack? transform}) => Layer(
  id: _seId,
  name: 'S1',
  kind: LayerKind.se,
  transformTrack: transform,
  frames: [
    Frame(id: const FrameId('twin-voice'), duration: 4),
  ],
  timeline: {
    0: const TimelineExposure.drawing(FrameId('twin-voice'), length: 4),
  },
  audioClips: [
    AudioClip(
      filePath: 'voice.wav',
      frameId: const FrameId('twin-voice'),
      clipped: clipped,
    ),
  ],
  effects: [
    LayerEffect(
      id: const EffectId('twin-fx'),
      kind: EffectKind.brightnessContrast,
      parameters: {'brightness': EffectParameter(value: 20)},
    ),
  ],
);

Project _project({bool clipped = false, TransformTrack? transform}) => Project(
  id: const ProjectId('twin-project'),
  name: 'Twin Lanes',
  createdAt: DateTime.utc(2026, 9, 16),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('twin-cut'),
          name: 'Cut',
          duration: 12,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('twin-cel'),
              name: 'A',
              frames: const [],
              timeline: const {},
            ),
          ],
        ),
      ],
      seLayers: [_seRow(clipped: clipped, transform: transform)],
    ),
  ],
);

Future<void> _openApp(WidgetTester tester, {TransformTrack? transform}) async {
  await tester.binding.setSurfaceSize(const Size(1600, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: HomePage(initialProject: _project(transform: transform)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String key) =>
    _pressFound(tester, find.byKey(ValueKey<String>(key)));

Future<void> _pressNamed(WidgetTester tester, String name) =>
    _pressFound(tester, find.named(name));

Future<void> _pressFound(WidgetTester tester, Finder found) async {
  final target = found.first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// The lane ids of [_seId]'s label rows under [prefix], top to bottom.
List<String> _laneIdsDownTheRail(WidgetTester tester, String prefix) {
  final rows = <({double top, String laneId})>[];
  for (final element in find
      .byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && key.value.startsWith(prefix);
      })
      .evaluate()) {
    final key = (element.widget.key! as ValueKey<String>).value;
    final box = element.renderObject! as RenderBox;
    rows.add((
      top: box.localToGlobal(Offset.zero).dy,
      laneId: key.substring(prefix.length),
    ));
  }
  rows.sort((a, b) => a.top.compareTo(b.top));
  return [for (final row in rows) row.laneId];
}

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  testWidgets('an SE row twirls down ONE list on both panels — the same '
      'lanes in the same order, the name tag and the effects included', (
    tester,
  ) async {
    await _openApp(tester);

    await _pressNamed(tester, 'timeline-lane-toggle-${_seId.value}');
    final timeline = _laneIdsDownTheRail(
      tester,
      'timeline-lane-label-${_seId.value}-',
    );

    // No press here: the S row's twirl is its SE row's own since F-360's
    // second half, so the timeline's opened it on this panel too.
    await _press(tester, 'timeline-mode-storyboard-button');
    final storyboard = _laneIdsDownTheRail(
      tester,
      'storyboard-lane-label-${_seId.value}-',
    );

    expect(
      timeline,
      containsAll(<String>['sound-group', 'name-tag-group']),
      reason: 'the timeline row carries every family this test compares',
    );
    expect(
      timeline,
      isNot(contains('transform-group')),
      reason: 'its transform is its name tag\'s pose, no group of its own '
          '(audio-fx-grows-like-the-pros-Q3 · Q4)',
    );
    expect(
      timeline.where((laneId) => laneId.startsWith('fx')),
      isNotEmpty,
      reason: 'and its effect',
    );
    expect(
      storyboard,
      timeline,
      reason: '「타임라인패널 se엔 네임태그등 fx 있는데 스토리보드패널엔 네임태그가 '
          '없음」 — one list, one order',
    );
  });

  testWidgets('the S row\'s name tag header switch is the name tag fx\'s — '
      'the row\'s transform switch, folded in — as the timeline\'s is',
      (tester) async {
    await _openApp(tester);
    final session = tester
        .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
        .session;
    bool transformOn() => session.repository
        .requireProject()
        .tracks
        .single
        .seLayers
        .single
        .transformEnabled;
    expect(transformOn(), isTrue);

    await _press(tester, 'timeline-mode-storyboard-button');
    await _pressNamed(tester, 'storyboard-lane-toggle-${_seId.value}');
    await _pressNamed(
      tester,
      'storyboard-lane-group-fx-${_seId.value}-name-tag-group',
    );

    expect(
      transformOn(),
      isFalse,
      reason: 'the header wears the timeline\'s switch, and it switches',
    );
  });

  testWidgets('the S row\'s 音声 header wears the same fx switch, and it '
      'switches the row\'s sound (Q6)', (tester) async {
    await _openApp(tester);
    final session = tester
        .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
        .session;
    bool soundOn() => session.repository
        .requireProject()
        .tracks
        .single
        .seLayers
        .single
        .seSound
        .enabled;
    expect(soundOn(), isTrue);

    await _press(tester, 'timeline-mode-storyboard-button');
    await _pressNamed(tester, 'storyboard-lane-toggle-${_seId.value}');
    await _pressNamed(
      tester,
      'storyboard-lane-group-fx-${_seId.value}-$seSoundGroupLaneId',
    );

    expect(soundOn(), isFalse);
  });

  testWidgets('the S row\'s name tag header picks what it reads its keys '
      'by, as the timeline\'s does (I-120-Q10)', (tester) async {
    await _openApp(tester);
    final session = tester
        .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
        .session;
    FxBasis basis() => session.repository
        .requireProject()
        .tracks
        .single
        .seLayers
        .single
        .transformBasis;
    expect(basis(), FxBasis.frame);

    await _press(tester, 'timeline-mode-storyboard-button');
    await _pressNamed(tester, 'storyboard-lane-toggle-${_seId.value}');
    final chip = 'storyboard-lane-group-basis-${_seId.value}-name-tag-group';
    await _pressNamed(tester, chip);
    await _press(tester, '$chip-option-block');

    expect(basis(), FxBasis.block);
  });

  // 🗣️F-583 (유저 2026-11-11): 「리셋버튼도 값 안바뀌었으면 동일하게 통일해서
  // 비활성화」 — asked over the span laid on it, on this panel as on the
  // timeline.
  testWidgets('the S row\'s Reset is asked again as a lane span is laid '
      'over its keys, as the timeline\'s is', (tester) async {
    await _openApp(
      tester,
      transform: TransformTrack().copyWith(
        rotation: PropertyTrack<double>().withKey(0, 0).withKey(10, 45),
      ),
    );
    final session = tester
        .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
        .session;
    await _press(tester, 'timeline-mode-storyboard-button');
    await _pressNamed(tester, 'storyboard-lane-toggle-${_seId.value}');
    VoidCallback? reset() => tester
        .widget<RailGlyphButton>(
          find.named(
            'storyboard-lane-group-reset-${_seId.value}-name-tag-group',
          ),
        )
        .onPressed;
    expect(reset(), isNull, reason: 'at rest at the playhead');

    session.laneRangeSelection.value = const TimelineLaneSelection(
      layerId: _seId,
      laneId: seNameTagGroupLaneId,
      startIndex: 8,
      endIndexExclusive: 12,
    );
    await tester.pumpAndSettle();
    expect(reset(), isNotNull, reason: 'the key it covers stands it at 45°');
  });

  // 🗣️`transform-fx-scale-x-y-Q1` (유저 2026-10-07): 「Scale 행에 사슬 버튼 —
  // 변형 도구의 「배율 연동」과 한 스위치」. One switch in the app: each
  // panel's row shows it, and each flips the one the tool's settings hold.
  testWidgets("the S row's Scale chain is ONE switch on both panels — the "
      "transform tool's own", (tester) async {
    await _openApp(tester);
    final tool = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .transformOptions!;
    Finder chain(String panel) => find.byKey(
      ValueKey<String>('$panel-lane-value-link-${_seId.value}-scale'),
    );
    // The Scale lane is inside the row's name tag, whose pose it is — under
    // the tag's own lanes, past the view: rolled to.
    Future<void> openTransform(String panel) async {
      final toggle = '$panel-lane-group-toggle-${_seId.value}-name-tag-group';
      final open = find.byKey(
        ValueKey<String>(
          '$panel-lane-label-${_seId.value}-$seNameTagSizeLaneId',
        ),
      );
      if (open.evaluate().isEmpty) {
        await _pressNamed(tester, toggle);
      }
      await rollRowsUntilBuilt(
        tester,
        chain(panel),
        inRowsOf: find.named(toggle),
      );
    }

    await _pressNamed(tester, 'timeline-lane-toggle-${_seId.value}');
    await openTransform('timeline');
    expect(tool.value.scaleLinked, isTrue, reason: "the tool's default");
    expect(tester.appIconButton(chain('timeline')).isSelected, isTrue);

    await _press(tester, 'timeline-lane-value-link-${_seId.value}-scale');
    expect(tool.value.scaleLinked, isFalse, reason: "the timeline's press");
    expect(tester.appIconButton(chain('timeline')).isSelected, isFalse);

    // The row and its name tag stand open as the timeline twirled
    // them — the twirls are the row's.
    await _press(tester, 'timeline-mode-storyboard-button');
    await openTransform('storyboard');
    expect(
      tester.appIconButton(chain('storyboard')).isSelected,
      isFalse,
      reason: 'the storyboard shows the switch the timeline flipped',
    );

    await _press(tester, 'storyboard-lane-value-link-${_seId.value}-scale');
    expect(tool.value.scaleLinked, isTrue, reason: "the storyboard's press");
    expect(tester.appIconButton(chain('storyboard')).isSelected, isTrue);
  });

  testWidgets('a clipped take wears its red corner on the S ROW with the '
      'row shut — where the timeline\'s SE row wears it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryboardPanel(
            project: _project(clipped: true),
            stoodCut: ValueNotifier<CutId?>(const CutId('twin-cut')),
            pixelsPerFrame: 12,
            projectFrameRate: ProjectFrameRate.fps24,
            seClipMarkerTooltip: 'clipped',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(
        ValueKey<String>(
          'storyboard-${_seId.value}-block-warning-${_seId.value}-b0',
        ),
      ),
      findsOneWidget,
      reason: 'the marker rode the twirled-down Audio lane, so a shut row '
          'hid it',
    );
  });

  test('a name tag reset — the pose it holds with it — with no cut open '
      'resets nothing and throws nothing — a gap has no canvas to centre '
      'the pose on, and the storyboard\'s S rows can press it there', () {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    session.cutVerbs.createCut();
    final track = session.repository.requireProject().tracks.first;
    session.repository.updateCutLeadingGap(
      cutId: track.cuts[1].id,
      leadingGapFrames: 4,
    );
    session.selectCut(track.cuts[0].id);
    session.selectGlobalFrame(track.cuts[0].duration + 1);
    expect(session.activeCutOrNull, isNull, reason: 'standing in the gap');

    final row = session.repository.requireProject().tracks.first.seLayers.first;
    expect(
      session.laneVerbs.resetLaneGroup(row.id, seNameTagGroupLaneId),
      isFalse,
    );
  });
}
