import 'dart:convert';

import 'package:anicel/src/core/read_each_once.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/source_brackets.dart' show codeOnly;
import '../helpers/dart_sources.dart';

/// Card a-cut-holds-four-thousand-objects-on-the-dart-heap (2026-11-30):
/// a file names one drawing many times over, and each name read was an id
/// of its own — 243,113 `FrameId`s for 73,910 drawings in a file of 400
/// cuts. Read as one read ([OneRead]) each id is held once.
void main() {
  // A row as a file holds it: a drawing, the block that shows it, and the
  // base drawing it follows.
  Map<String, dynamic> written() {
    const drawing = FrameId('a-drawing');
    final row = Layer(
      id: const LayerId('a-row'),
      name: 'A',
      frames: [Frame(id: drawing, duration: 1)],
      timeline: {0: const TimelineExposure.drawing(drawing, length: 1)},
      attachedToLayerId: const LayerId('its-base'),
      baseFrameLinks: {const FrameId('the-base-drawing'): drawing},
    );
    return jsonDecode(jsonEncode(row.toJson())) as Map<String, dynamic>;
  }

  test('🎯a row read in a read names its drawing by one id — the '
      'drawing\'s, its block\'s and its base link\'s the same object', () {
    final apart = Layer.fromJson(written());
    expect(
      identical(apart.timeline[0]!.frameId, apart.frames.single.id),
      isFalse,
      reason: '⛔premise: read outside a read, each name is its own id',
    );

    final row = OneRead().reading(() => Layer.fromJson(written()));

    final drawing = row.frames.single.id;
    expect(identical(row.timeline[0]!.frameId, drawing), isTrue);
    expect(identical(row.baseFrameLinks.values.single, drawing), isTrue);
    expect(row, apart, reason: 'the same row either way');
  });

  test('a row that is not moved and folds nothing holds the one empty '
      'track and the one empty set', () {
    final row = Layer.fromJson(written());

    expect(identical(row.transformTrack, TransformTrack.empty()), isTrue);
    expect(row.foldedAttaches, isEmpty);
    expect(
      identical(row.foldedAttaches, Layer.fromJson(written()).foldedAttaches),
      isTrue,
    );
  });

  test('every id a file writes is read through the read under way', () {
    final apart = <String>[];
    final seen = <String>[];
    for (final file in dartFilesUnder('lib/src/models')) {
      // The code alone: a comment's example is not a reader.
      final source = codeOnly(file.readAsStringSync());
      // A drawing's id is an extension type (12-03): a number, or a
      // spelling its reader holds once — `FrameId.read`, which the type
      // spells out beside it.
      final ids = RegExp(
        r'final class (\w+) extends StringId'
        r'|extension type const (\w+)\._\(Object value\)',
      ).allMatches(source);
      for (final id in ids) {
        final name = id.group(1) ?? id.group(2)!;
        seen.add(name);
        final reader = RegExp(
          'factory $name\\.fromJson\\(Map<String, dynamic> json\\) =>\\s*'
          '([^;]*);',
        ).firstMatch(source);
        final once = RegExp('^theOne\\(|^$name\\.read\\(');
        final spelledOnce = 'final String spelling => $name(theOne(spelling))';
        final readsOnce =
            !source.contains('factory $name.read(') ||
            source.contains(spelledOnce);
        if (reader != null &&
            !(once.hasMatch(reader.group(1)!) && readsOnce)) {
          apart.add(name);
        }
      }
    }

    expect(seen, containsAll(['FrameId', 'LayerId', 'CutId', 'EffectId']));
    expect(apart, isEmpty, reason: 'ids read as objects of their own');
  });
}
