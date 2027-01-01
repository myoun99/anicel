import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/effect_layouts.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show extentAlong, partAlong;
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show layerRailGuideWidth;
import 'package:anicel/src/ui/timeline/number_lane.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart'
    show TimelineLaneControlsRow;
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;
import 'package:anicel/src/ui/widgets/ellipsis_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️F-774 (유저 2027-01-01): 「위치를 흔들기로 하면 빠르기나 세기같은 키가
/// 생기는데, 위치의 파생된 키라는 느낌이 하나도안나거든? 그래서 빠르기
/// 이름앞에 폴더안에 들어간 레이어처럼 세로선을 넣자 … 흐림맵이라는 접는
/// 항목이 있는데, 이런것도 펼치면 … 폴더처럼 다 세로선 넣도록」.
void main() {
  const folder = EffectId('f');
  const loose = EffectId('loose');
  const held = EffectId('held');
  String lane(EffectId effect, String id) => effectLaneId(effect, id);
  String part(EffectId effect, String id) => lane(effect, '@$id');

  LayerEffect parted(EffectId id, {EffectId? inside}) =>
      LayerEffect(id: id, kind: EffectKind.exposure, folderId: inside);

  final film = Project(
    id: const ProjectId('p'),
    name: 'p',
    createdAt: DateTime.utc(2027),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 't',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: 'cut',
            duration: 24,
            canvasSize: const CanvasSize(width: 200, height: 100),
            layers: [
              Layer(
                id: const LayerId('a'),
                name: 'A',
                frames: const [],
                effects: [
                  LayerEffect.defaults(
                    id: loose,
                    kind: EffectKind.cameraLensBlur,
                  ),
                  LayerEffect(id: folder, kind: EffectKind.folder),
                  parted(held, inside: folder),
                ],
                transformTrack: TransformTrack.empty().copyWith(
                  rotation: PropertyTrack<double>(
                    keys: const {0: PropertyKey(0)},
                    expression: ValueExpression('wiggle(8, 24)'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  /// Every row under the layer, in what it was opened out of: how many.
  final depths = {
    transformGroupHeaderLane.laneId: 0,
    'position': 1,
    'rotation': 1,
    numberLaneId('rotation', 0): 2,
    numberLaneId('rotation', 1): 2,
    expressionLaneId('rotation'): 2,
    'opacity': 1,
    effectGroupLaneId(loose): 0,
    lane(loose, 'blurRadius'): 1,
    part(loose, 'blurMap'): 1,
    // A menu, with no key buttons of its own.
    lane(loose, 'blurMapLayer'): 2,
    lane(loose, 'blurMapChannel'): 2,
    effectGroupLaneId(folder): 0,
    effectGroupLaneId(held): 1,
    part(held, 'exposureMaster'): 2,
    lane(held, 'masterOffset'): 3,
  };

  group('🎯a value right under a header that is in its name goes by the rest '
      'of it (F-774)', () {
    void speak(AppLanguage language) =>
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
    tearDown(() => AppText.settings.value = const AppLanguageSettings());

    List<PropertyLaneRow> rowsOf(EffectKind kind) => effectPropertyLanes(
      [LayerEffect.defaults(id: loose, kind: kind)],
      isExpanded: (_) => true,
    );

    /// The rows under the part [id], as they read.
    List<String> under(EffectKind kind, String id) {
      final part = effectLayoutOf(kind).parts.firstWhere((at) => at.id == id);
      return [
        for (final row in rowsOf(kind))
          if (part.holds.any((value) => row.laneId == lane(loose, value)))
            row.shortLabel ?? row.label,
      ];
    }

    test('in Korean, as it was drawn to the user', () {
      speak(AppLanguage.ko);
      expect(under(EffectKind.cameraLensBlur, 'blurMap'), [
        '레이어',
        '채널',
        '초점 거리',
        '반전',
      ]);
      expect(under(EffectKind.cameraLensBlur, 'highlight'), [
        '증폭',
        '문턱',
        '채도',
        '색 유지',
      ]);
      expect(under(EffectKind.cameraLensBlur, 'irisProperties').first, '모양');
    });

    test('in every language: no row says its header over, and each that is '
        'called less keeps its whole name beside it', () {
      for (final language in AppLanguage.values) {
        speak(language);
        for (final kind in EffectKind.values.where(
          (kind) => effectLayoutOf(kind).parts.isNotEmpty,
        )) {
          final rows = {for (final row in rowsOf(kind)) row.laneId: row};
          for (final part in effectLayoutOf(kind).parts) {
            expect(
              part.holds,
              containsAll(part.called.keys),
              reason: '${kind.name}.${part.id}',
            );
            for (final value in part.holds) {
              final row = rows[lane(loose, value)];
              if (row == null) {
                continue;
              }
              final why =
                  '${language.name} ${kind.name}.$value: ${row.shortLabel}';
              expect(row.shortLabel != null, part.called.containsKey(value));
              if (row.shortLabel case final short?) {
                expect(short.length, lessThan(row.label.length), reason: why);
              } else {
                expect(
                  row.label.toLowerCase(),
                  isNot(contains(part.labelFor(language).toLowerCase())),
                  reason: why,
                );
              }
              expect(
                row.label,
                kind.parameters
                    .firstWhere((spec) => spec.id == value)
                    .labelFor(language),
                reason: why,
              );
            }
          }
        }
      }
    });
  });

  for (final orientation in TimelineOrientation.values) {
    testWidgets('${orientation.name}: 🎯a name stands in a line for each row '
        'its own was opened out of, the lines in one place from row to row '
        'and from its top to its bottom, and no button moves for them', (
      tester,
    ) async {
      await pumpTimelineHost(
        tester,
        film,
        surface: const Size(1400, 1400),
        orientation: orientation,
      );
      final prefix = orientation == TimelineOrientation.vertical
          ? 'xsheet'
          : 'timeline';
      Future<void> open(String name) async {
        final at = find.named(name);
        await tester.ensureVisible(at);
        await tester.pumpAndSettle();
        await tester.tap(at);
        await tester.pumpAndSettle();
      }

      await open('$prefix-lane-toggle-a');
      for (final header in [
        effectGroupLaneId(loose),
        part(loose, 'blurMap'),
        effectGroupLaneId(folder),
        effectGroupLaneId(held),
        part(held, 'exposureMaster'),
        transformGroupHeaderLane.laneId,
      ]) {
        await open('$prefix-lane-group-toggle-a-$header');
      }
      await open('lane-motion-letter-a-rotation');
      await tester.tap(find.byKey(const ValueKey<String>('lane-motion-text')));
      await tester.pumpAndSettle();

      // A short name says the whole of itself to a hover, where there is one.
      if (orientation == TimelineOrientation.horizontal) {
        final name = tester.widget<EllipsisText>(
          find.descendant(
            of: find.byKey(
              ValueKey<String>(
                'timeline-lane-label-a-${lane(loose, 'blurMapLayer')}',
              ),
            ),
            matching: find.byWidgetPredicate(
              (widget) => widget is EllipsisText && widget.data == 'Layer',
            ),
          ),
        );
        expect(name.whole, 'Blur Map Layer');
      }

      final axis = orientation.axis;
      Rect rectOf(Finder found) => tester.getRect(found);
      Finder labelOf(String laneId) =>
          find.byKey(ValueKey<String>('$prefix-lane-label-a-$laneId'));

      /// The lines of [laneId]'s row, from its own beginning.
      List<Rect> linesOf(String laneId) {
        final label = labelOf(laneId);
        final ink = Theme.of(tester.element(label)).colorScheme.outline;
        final box = rectOf(label);
        return [
          for (final element in find
              .descendant(
                of: label,
                matching: find.byWidgetPredicate(
                  (widget) => widget is ColoredBox && widget.color == ink,
                ),
              )
              .evaluate())
            if (rectOf(find.byWidget(element.widget)) case final line
                when extentAlong(axis, line.size) == 1)
              line.shift(-box.topLeft),
        ];
      }

      double? first;
      for (final MapEntry(key: laneId, value: depth) in depths.entries) {
        final row = tester.widget<TimelineLaneControlsRow>(
          find
              .ancestor(
                of: labelOf(laneId),
                matching: find.byType(TimelineLaneControlsRow),
              )
              .first,
        );
        expect(row.lane.depth, depth, reason: laneId);
        final lines = linesOf(laneId);
        expect(lines, hasLength(depth), reason: laneId);
        final across = switch (axis) {
          Axis.horizontal => tester.getSize(labelOf(laneId)).height,
          Axis.vertical => tester.getSize(labelOf(laneId)).width,
        };
        for (final (level, line) in lines.indexed) {
          first ??= partAlong(axis, line.topLeft);
          expect(
            partAlong(axis, line.topLeft),
            moreOrLessEquals(first + level * layerRailGuideWidth),
            reason: '$laneId, line $level',
          );
          final reach = axis == Axis.horizontal ? line.height : line.width;
          expect(reach, greaterThanOrEqualTo(across - 1.01), reason: laneId);
        }
      }

      // The buttons keep one place, whatever the depth.
      double from(Finder found, String laneId) => partAlong(
        axis,
        rectOf(found).topLeft - rectOf(labelOf(laneId)).topLeft,
      );
      expect({
        for (final header in [
          effectGroupLaneId(loose),
          part(loose, 'blurMap'),
          part(held, 'exposureMaster'),
        ])
          from(find.named('$prefix-lane-group-toggle-a-$header'), header)
              .roundToDouble(),
      }, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  test('⛔a row says its own depth, and none of its layer\'s', () {
    final rows = effectPropertyLanes(
      [parted(loose)],
      isExpanded: (_) => true,
      rowHasBlocks: true,
    );
    expect(
      {for (final row in rows) row.depth},
      {0, 1, 2},
    );
    expect(
      const PropertyLaneRow(laneId: 'x', label: 'x', keyMarks: {}).depth,
      1,
    );
  });
}
