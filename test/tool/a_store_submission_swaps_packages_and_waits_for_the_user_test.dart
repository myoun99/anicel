import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/ms_store_submission.dart';

/// Card the-round-submits-to-the-stores-itself (🗣️유저 12-14 Q7 = submit):
/// the Microsoft Store submission the round makes from the one Partner
/// Center clones — the packages swapped, each listing's notes in its own
/// language, and 「지금 게시」 left to the user (tool/ms_store_submission.dart).
/// The HTTP around it (tool/ms_store_submit.sh) waits on the Entra ID app
/// the user links; its words are pinned here.
void main() {
  Map<String, Object?> cloned() => {
    'id': '1152921504621243680',
    'targetPublishMode': 'Immediate',
    'applicationPackages': [
      {
        'fileName': 'Anicel-windows-1.0.0-1111.msix',
        'fileStatus': 'Uploaded',
        'id': '1152921504620138797',
      },
    ],
    'listings': {
      'en-us': {
        'baseListing': {
          'description': 'kept',
          'releaseNotes': 'old',
        },
      },
      'zh-hans-cn': {
        'baseListing': {'releaseNotes': 'old'},
      },
      'de-de': {
        'baseListing': {'releaseNotes': 'kept'},
      },
    },
  };

  test('the packages before go and the round\'s come in, by file name', () {
    final next = nextSubmission(
      cloned(),
      packages: [
        'Anicel-windows-1.0.1-1120.msix',
        'Anicel-windows-arm64-1.0.1-1120.msix',
      ],
      notes: const {},
    );
    expect(next['applicationPackages'], [
      {
        'fileName': 'Anicel-windows-1.0.0-1111.msix',
        'fileStatus': 'PendingDelete',
        'id': '1152921504620138797',
      },
      for (final name in [
        'Anicel-windows-1.0.1-1120.msix',
        'Anicel-windows-arm64-1.0.1-1120.msix',
      ])
        {
          'fileName': name,
          'fileStatus': 'PendingUpload',
          'minimumDirectXVersion': 'None',
          'minimumSystemRam': 'None',
        },
    ]);
  });

  test("each listing's what's new is the notes of its language; a listing "
      'of no language of the app, and every other field, stays', () {
    final next = nextSubmission(
      cloned(),
      packages: const [],
      notes: const {'en': 'New\n• Folders', 'zhHans': '新功能'},
    );
    final listings = next['listings']! as Map;
    Map base(String code) => (listings[code] as Map)['baseListing'] as Map;
    expect(base('en-us'), {
      'description': 'kept',
      'releaseNotes': 'New\n• Folders',
    });
    expect(base('zh-hans-cn')['releaseNotes'], '新功能');
    expect(base('de-de')['releaseNotes'], 'kept');
    expect(next['id'], '1152921504621243680');
  });

  test('🗣️published by hand: certified, it waits for the user', () {
    final next = nextSubmission(cloned(), packages: const [], notes: const {});
    expect(next['targetPublishMode'], 'Manual');
  });

  test('the submission made from the clone leaves the clone as it was', () {
    final before = cloned();
    nextSubmission(before, packages: const ['a.msix'], notes: const {'en': 'x'});
    expect(before, cloned());
  });

  test('the HTTP side stops on a pending submission, deletes what it made '
      'when anything fails, and never publishes', () {
    final script = File('tool/ms_store_submit.sh')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    expect(script, contains('pendingApplicationSubmission.id'));
    expect(script, contains('is already pending in Partner Center'));
    expect(script, contains(r'gone() { store DELETE "$API/submissions/$id"'));
    expect(script, contains(r'"$API/submissions/$id/commit"'));
    expect(script, isNot(contains('/publish')));
    expect(
      script,
      contains(r'dart "$HERE/ms_store_submission.dart"'),
      reason: 'the changes are this file\'s, tested here',
    );
  });
}
