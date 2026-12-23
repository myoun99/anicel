import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/ms_store_submission.dart';
import '../helpers/project_scratch_folder.dart';

/// Card the-round-submits-to-the-stores-itself (🗣️유저 12-14 Q7 = submit):
/// the Microsoft Store submission the round makes from the one Partner
/// Center clones — the packages swapped, each listing's notes in its own
/// language, and published once certified (🗣️유저 12-20, card a-store-
/// releases-an-update-once-its-review-passes; tool/ms_store_submission.dart).
/// The HTTP around it (tool/ms_store_submit.sh) is asked of the Store alone;
/// its words are pinned here.
void main() {
  Map<String, Object?> cloned() => {
    'id': '1152921504621243680',
    'targetPublishMode': 'Manual',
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
      'zh-hant-tw': {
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
      notes: const {
        'en': 'New\n• Folders',
        'zhHans': '新功能',
        'zhHant': '新增功能',
      },
    );
    final listings = next['listings']! as Map;
    Map base(String code) => (listings[code] as Map)['baseListing'] as Map;
    expect(base('en-us'), {
      'description': 'kept',
      'releaseNotes': 'New\n• Folders',
    });
    expect(base('zh-hans-cn')['releaseNotes'], '新功能');
    expect(base('zh-hant-tw')['releaseNotes'], '新增功能');
    expect(base('de-de')['releaseNotes'], 'kept');
    expect(next['id'], '1152921504621243680');
  });

  test('🗣️certified, it is published — though the one before it waited for '
      'a hand', () {
    final next = nextSubmission(cloned(), packages: const [], notes: const {});
    expect(next['targetPublishMode'], 'Immediate');
  });

  test('🗣️what the round writes for its PUT is the changed submission, '
      'not the clone — published once certified, its notes, its packages', () {
    final at = Directory.systemTemp.createTempSync('ms-store');
    deleteAfterSessionEnds(at);
    File('${at.path}/cloned.json').writeAsStringSync(jsonEncode(cloned()));
    Directory('${at.path}/notes').createSync();
    File('${at.path}/notes/en.txt').writeAsStringSync('New\n• Folders');
    writeNextSubmission(
      '${at.path}/cloned.json',
      '${at.path}/next.json',
      '${at.path}/notes',
      ['${at.path}/out/Anicel-windows-1.0.1-1120.msix'],
    );
    final next =
        jsonDecode(File('${at.path}/next.json').readAsStringSync()) as Map;
    expect(next['targetPublishMode'], 'Immediate');
    final listings = next['listings'] as Map;
    expect(
      ((listings['en-us'] as Map)['baseListing'] as Map)['releaseNotes'],
      'New\n• Folders',
    );
    expect(
      [
        for (final p in next['applicationPackages'] as List)
          (p as Map)['fileName'],
      ],
      ['Anicel-windows-1.0.0-1111.msix', 'Anicel-windows-1.0.1-1120.msix'],
    );
  });

  test('the submission made from the clone leaves the clone as it was', () {
    final before = cloned();
    nextSubmission(before, packages: const ['a.msix'], notes: const {'en': 'x'});
    expect(before, cloned());
  });

  test('the HTTP side stops on a pending submission, deletes what it made '
      'when anything fails, and commits nothing it only checked', () {
    final script = File('tool/ms_store_submit.sh')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    expect(script, contains('pendingApplicationSubmission.id'));
    expect(script, contains('is already pending in Partner Center'));
    expect(script, contains(r'gone() { store DELETE "$API/submissions/$id"'));
    expect(script, contains(r'"$API/submissions/$id/commit"'));
    final check = RegExp(
      r'^if \[ "\$mode" = check \]; then\n  gone\n.*?\n  exit 0\nfi$',
      multiLine: true,
      dotAll: true,
    ).firstMatch(script);
    expect(
      check?.end,
      allOf(isNotNull, lessThan(script.indexOf('/commit"'))),
      reason: 'a commit is a release now: what only checks ends before it',
    );
    expect(
      script,
      contains(
        r'dart "$HERE/ms_store_submission.dart" '
        r'"$TMP/cloned.json" "$TMP/next.json"',
      ),
      reason: 'the changes are this file\'s, tested here',
    );
    expect(
      script,
      contains(r'code=$(store PUT "$API/submissions/$id" "$TMP/next.json")'),
      reason: "the clone keeps the last publish's mode — it is not what goes "
          'back (검증/메인PC 12-16)',
    );
  });

  test('a POST that carries nothing says its length: the Store answers 411 '
      'to one that does not (2026-12-23, 1.0.1)', () {
    final script = File('tool/ms_store_submit.sh')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    expect(
      script,
      contains(
        '  elif [ "\$1" = POST ]; then\n'
        "    body=(-H 'Content-Length: 0')\n"
        '  fi\n',
      ),
    );
    final sent = RegExp(r'^ {2}curl .*"\$\{body\[@\]\}"', multiLine: true);
    expect(
      sent.allMatches(script),
      hasLength(1),
      reason: 'every method goes through the one that says it',
    );
  });
}
