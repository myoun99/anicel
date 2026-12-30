import 'dart:convert';
import 'dart:math';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart'
    show anicelCelEntryName, anicelCelKeyOfEntryName;
import 'package:flutter_test/flutter_test.dart';

/// A cel's entry name is spelled in one pass and read back in one
/// (`anicelCelEntryName`, `anicelCelKeyOfEntryName` — 저장 2026-12-03, for
/// the 189,682 names a 1500-cut file's every save and open goes through).
///
/// 🚨The spelling is the file format: an append SHADOWS a cel's old entry
/// by its name, and an open reads a cel's key off it. So the names here are
/// the ones every saved file already holds — written out, not worked out.
void main() {
  BrushFrameKey keyOf(List<String> ids) => BrushFrameKey(
    projectId: ProjectId(ids[0]),
    trackId: TrackId(ids[1]),
    cutId: CutId(ids[2]),
    layerId: LayerId(ids[3]),
    pictureId: PictureId.first(FrameId(ids[4])),
  );

  test('🎯a name is the one saved files hold — every length the spelling '
      'can end on, a letter only base64url has, and text that is not '
      'ASCII', () {
    final held = {
      // Bytes a whole number of threes: no letter short.
      'cels/cAB0AGMAbABm.celz': ['p', 't', 'c', 'l', 'f'],
      'cels/cHJvamVjdC0xAHRyYWNrLTEAY3V0LTEAbGF5ZXItMQBmcmFtZS0x.celz': [
        'project-1',
        'track-1',
        'cut-1',
        'layer-1',
        'frame-1',
      ],
      // One byte over: two letters for it, no padding.
      'cels/cHJvamVjdC0xAHRyYWNrLTEAY3V0LTEAbGF5ZXItMQBmcmFtZS0xMg.celz': [
        'project-1',
        'track-1',
        'cut-1',
        'layer-1',
        'frame-12',
      ],
      // Two over: three letters.
      'cels/cHJvamVjdC0xAHRyYWNrLTEAY3V0LTEAbGF5ZXItMQBmcmFtZS0xMjM.celz': [
        'project-1',
        'track-1',
        'cut-1',
        'layer-1',
        'frame-123',
      ],
      'cels/7ZSE66Gc7KCd7Yq4IPCfjqwAYS9iK2M9ZADsu7cgMQByb3c_AA.celz': [
        '프로젝트 🎬',
        'a/b+c=d',
        '컷 1',
        'row?',
        '',
      ],
    };
    for (final MapEntry(key: name, value: ids) in held.entries) {
      expect(anicelCelEntryName(keyOf(ids)), name);
      expect(anicelCelKeyOfEntryName(name), keyOf(ids));
    }
  });

  test('every key reads back as itself — of any length, in any script, '
      'one after another through the same buffers', () {
    final random = Random(1203);
    const pieces = ['a', 'Z', '9', '-', '_', '/', '+', '=', '한', 'é', '🎬'];
    String id(int length) => [
      for (var i = 0; i < length; i += 1)
        pieces[random.nextInt(pieces.length)],
    ].join();
    final keys = [
      for (var i = 0; i < 2000; i += 1)
        keyOf([for (var part = 0; part < 5; part += 1) id(random.nextInt(48))]),
      // Longer than the buffers start: they grow, and keep what they held.
      keyOf(['p' * 900, 't', '컷' * 400, 'l', 'f' * 700]),
      keyOf(['', '', '', '', '']),
    ];
    for (final key in keys) {
      expect(anicelCelKeyOfEntryName(anicelCelEntryName(key)), key);
    }
  });

  test('a name that spells no key is refused as not a cel entry name', () {
    String spelled(List<int> bytes) =>
        'cels/${base64Url.encode(bytes).replaceAll('=', '')}.celz';
    for (final name in [
      'cels/cAB0AGMAbABm+.celz', // a letter base64url has not
      'cels/cAB0AGMAbAB=.celz', // padding
      'cels/cAB0AGMAbA한m.celz', // not ASCII
      'cels/cAB0AGMAbABmc.celz', // one letter over a four
      'cels/.celz', // nothing
      '.celz', // shorter than its own folder
      spelled(utf8.encode('p\u0000t\u0000c\u0000l')), // four parts
      spelled(utf8.encode('p\u0000t\u0000c\u0000l\u0000f\u0000x')), // six
      spelled([0xFF, 0, 0x74, 0, 0x63, 0, 0x6C, 0, 0x66]), // not UTF-8
    ]) {
      expect(
        () => anicelCelKeyOfEntryName(name),
        throwsFormatException,
        reason: name,
      );
    }
  });
}
