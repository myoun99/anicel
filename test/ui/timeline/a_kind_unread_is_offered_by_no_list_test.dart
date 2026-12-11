import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/timeline/timeline_legend_menus.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_row_of_a_kind_unread.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3 · Q4): a row of a kind this build has no word for stands where its
/// file put it, and nothing of this build's offers or prints its kind —
/// no kind list, no sheet switch; a preset naming such a kind is its
/// default's (the field law).
void main() {
  final hologram = aRowOfAKindUnread();

  test('no list of kinds offers it: the rail legend\'s, the solo actions\'',
      () {
    expect(timelineRailKinds, isNot(contains(LayerKind.unread)));
    expect(timelineRailKinds, containsAll(LayerKind.known));
    final ids = {for (final action in editorActionDefinitions) action.id};
    expect(ids, isNot(contains(railSoloKindActionId(LayerKind.unread))));
    expect(ids, contains(railSoloKindActionId(LayerKind.animation)));
  });

  test('it prints nothing, so its sheet switch slot stands empty', () {
    expect(layerCarriesTimesheetToggle(hologram), isFalse);
    expect(layerKindEligibleForTimesheetToggle(LayerKind.unread), isFalse);
    expect(layerKindEligibleForTimesheetToggle(LayerKind.animation), isTrue);
  });

  test('a preset naming a kind this build has no word for is the '
      'default\'s', () {
    expect(
      MediaPreset.fromJson({'kind': 'hologram'}).pictureKind,
      LayerKind.bornOfOnePicture,
    );
    expect(
      MediaPreset.fromJson({'kind': 'animation'}).pictureKind,
      LayerKind.animation,
    );
  });

  test('a row\'s face tells a row whose last unread cell an entry took '
      'from one still holding it — its warning goes', () {
    final drawn = Layer(
      id: const LayerId('a'),
      name: 'A',
      frames: [Frame(id: const FrameId('a1'), duration: 1)],
      timeline: {
        0: const TimelineExposure.drawing(FrameId('a1'), length: 1),
      },
    );
    final json = drawn.toJson();
    final cued = Layer.fromJson({
      ...json,
      'timeline': [
        ...json['timeline'] as List<dynamic>,
        {
          'index': 90,
          'exposure': {'type': 'cue'},
        },
      ],
    });
    final covered = cued.copyWith(
      timeline: {
        ...cued.timeline,
        90: TimelineExposure.drawing(drawn.frames.first.id, length: 1),
      },
    );

    expect(covered.unreadEntries, isEmpty, reason: '⛔fixture');
    expect(ControlsRowFace(cued) == ControlsRowFace(covered), isFalse);
    expect(ControlsRowFace(cued), ControlsRowFace(cued.copyWith()));
  });
}
