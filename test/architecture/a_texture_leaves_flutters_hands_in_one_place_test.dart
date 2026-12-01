import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A SURFACE FLUTTER WAS HANDED IS FREED ONCE FLUTTER READS IT NO MORE
/// (`outOfFluttersHands`), and that is ONE place: what takes a texture out
/// of Flutter's hands is what frees its surfaces after — a screen freed,
/// one half made and refused, a probe's.
///
/// ↩️Each wrote it out — texture unregistered, the frame's end waited
/// for, the surfaces freed —, and the frame's end says nothing of
/// Flutter's raster: a surface put up in a frame the raster had not come
/// to yet was closed under it (card a-conte-scrub-over-a-cut-ol-reset-the-
/// gpu-driver-on-the-main-pc, 2026-12-01). ↩️A fourth copy came and went
/// that day — the canvas's picture kept while its tab is away let its
/// other two surfaces go that way (card a-dark-grey-frame-shows-for-a-
/// moment-on-coming-back-to-a-tab; taken out on the user's Q3 there) —,
/// found by this scan's count and by nothing else: the app's screens
/// register with the platform, which no `flutter test` reaches.
void main() {
  test('a texture is taken out of Flutter\'s hands in one place: what '
      'frees its surfaces once Flutter reads them no more', () {
    final takers = [
      for (final file
          in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') &&
            file.readAsStringSync().contains('.unregister()'))
          file.path.replaceAll(r'\', '/'),
    ];
    expect(
      takers,
      ['lib/src/native/out_of_flutters_hands.dart'],
      reason:
          'a texture unregistered elsewhere frees its surfaces by a rule '
          'of its own — hand both to outOfFluttersHands',
    );
  });
}
