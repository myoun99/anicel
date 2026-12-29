import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/audio/conform_pcm_codec.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/sound_file_export.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/temp_dir.dart';

/// A sound handed over as a WAV ([handSoundToUser]) either is there, or is
/// said not to be. 관제 2026-12-27 (card a-carried-sounds-conform-is-read-
/// where-it-lay-before-a-save-packed-the-file): a sound that did not read
/// was swept from the place the person picked, and nothing said it.
void main() {
  late Directory folder;
  late String place;
  late MediaByteSource conform;
  late int windows;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('sound-handed-over');
    place = '${folder.path}${Platform.pathSeparator}line.wav';
    final made = File('${folder.path}/line.conform')
      ..writeAsBytesSync(
        encodeConform(
          samples: Float32List(4800)..fillRange(0, 4800, 0.5),
          channels: 1,
          sampleRate: 48000,
        ),
      );
    conform = MediaAppFileBytes(path: made.path, framed: false);
    windows = 0;
    FolderPicker.debugOperatingSystem = 'windows';
    FolderPicker.debugSaveDestinationPicker =
        ({required String suggestedName, String? initialDirectory}) async {
          windows += 1;
          expect(suggestedName, 'line.wav');
          return FolderGrant.granted(path: place, kind: GrantKind.file);
        };
  });

  tearDown(() {
    FolderPicker.debugOperatingSystem = null;
    FolderPicker.debugSaveDestinationPicker = null;
    deleteTempQuietly(folder);
  });

  Future<bool> handOver(
    WidgetTester tester,
    Future<MediaByteSource?> Function() conformNow,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (built) {
              context = built;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final handed = await handSoundToUser(
      context,
      name: 'line',
      conformNow: conformNow,
    );
    await tester.pumpAndSettle();
    return handed;
  }

  final notice = find.text(AppText.strings.commonNotice);

  testWidgets('one that came out is there, and nothing is said', (
    tester,
  ) async {
    expect(await handOver(tester, () async => conform), isTrue);

    expect(readWav16Header(File(place).readAsBytesSync())?.dataBytes, 9600);
    expect(notice, findsNothing);
  });

  testWidgets('one with no sound asks for no place', (tester) async {
    expect(await handOver(tester, () async => null), isFalse);

    expect(windows, 0);
    expect(notice, findsNothing, reason: 'its asker says it');
  });

  testWidgets('🚨one that went while its place was picked is said, and '
      'leaves no file', (tester) async {
    expect(
      await handOver(tester, () async => windows == 0 ? conform : null),
      isTrue,
    );

    expect(find.text(AppText.strings.mediaExportWavUnread), findsOneWidget);
    expect(File(place).existsSync(), isFalse);
  });

  testWidgets('🚨and so is one whose place took no file', (tester) async {
    place = '${folder.path}/nowhere/line.wav';

    expect(await handOver(tester, () async => conform), isTrue);

    expect(notice, findsOneWidget);
  });
}
