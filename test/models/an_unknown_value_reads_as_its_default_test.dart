import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️Card files-open-across-versions-from-the-public-release ⓒ2 (유저
/// 12-09: a newer Anicel's file opens in an older one, what it does not
/// know left out): ONE law for what a reader meets and has no word for —
/// a field's unknown value reads as that field's default, the value none
/// written gives; an element of an unknown kind is left out of its list.
/// What is known and written wrong is still refused.
void main() {
  double number(Object? value) => (value! as num).toDouble();

  group('🎯a field\'s unknown value reads as that field\'s default', () {
    test('the pasteboard\'s size', () {
      final json = createDefaultProject().toJson()
        ..['pasteboardSize'] = 'tenfold';

      expect(Project.fromJson(json).pasteboardSize, PasteboardSize.three);
    });

    test('a key\'s sides and its path', () {
      final track = PropertyTrack.fromJson<double>([
        {
          'index': 3,
          'value': 1,
          'in': 'bounce',
          'out': {'kind': 'spring'},
          'path': {'spiral': 2},
        },
      ], number);

      final key = track.keyAt(3)!;
      expect(key.incoming, KeySide.linear);
      expect(key.outgoing, KeySide.linear);
      expect(key.path, KeyPath.straight);
    });

    test('a run edge\'s mode reads as none', () {
      final mark = TimelineRunEdgeMark.fromJson(const {'mode': 'bounce'});

      expect(mark.mode, isNull);
    });
  });

  group('what is known and written wrong is refused still', () {
    test('an in side that holds', () {
      expect(
        () => PropertyTrack.fromJson<double>([
          {'index': 3, 'value': 1, 'in': 'hold'},
        ], number),
        throwsFormatException,
      );
    });

    test('a joined path with a handle behind it', () {
      expect(
        () => KeyPath.fromJson(const {
          'joined': {'degrees': 10, 'ahead': 1, 'behind': -1},
        }),
        throwsFormatException,
      );
    });
  });

  group('🎯an element of an unknown kind is left out of its list', () {
    Map<String, dynamic> withEntries(List<Map<String, dynamic>> extra) {
      final json = Layer(
        id: const LayerId('l'),
        name: 'L',
        frames: const [],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('a'), length: 2),
        },
      ).toJson();
      final timeline = json['timeline'];
      json['timeline'] = timeline is List
          ? [...timeline, ...extra]
          : {
              ...(timeline as Map<String, dynamic>),
              for (final entry in extra)
                '${entry['index']}': entry['exposure'],
            };
      return json;
    }

    test('a timeline entry of a kind this build has no word for', () {
      final layer = Layer.fromJson(
        withEntries([
          {
            'index': 4,
            'exposure': {'type': 'sound', 'length': 2},
          },
        ]),
      );

      expect(layer.timeline.keys, [0]);
    });

    test('the ghost of an edge this build has no word for', () {
      final layer = Layer.fromJson(
        withEntries([
          {
            'index': 4,
            'exposure': {
              'type': 'drawing',
              'frameId': const FrameId('a').toJson(),
              'length': 1,
              'ghostOf': {'side': 'middle', 'mode': 'hold'},
            },
          },
        ]),
      );

      expect(layer.timeline.keys, [0]);
    });
  });
}
