import 'dart:io';

import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/photo_picker.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// 🗣️I-189 (유저 2026-12-03 · -Q1~Q4 2026-12-04): a phone's photo library
/// and camera hand their photos to the one door. What the plugin hands over
/// is a copy in its own cache, so each photo comes in as an OPENED COPY —
/// the law a Drive document's copy keeps: in this run's room, under its own
/// name, in a folder of its own, gone once let go.
void main() {
  late Directory cache;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('anicel-photo-cache');
  });
  tearDown(() => deleteTempQuietly(cache));

  String spelled(String path) => path.replaceAll(r'\', '/');
  String nameOf(String path) => spelled(path).split('/').last;
  String folderOf(String path) => spelled(File(path).parent.path);

  /// A photo the plugin left in its cache at [below], holding [bytes].
  String photo(String below, List<int> bytes) {
    final file = File('${spelled(cache.path)}/$below')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    return spelled(file.path);
  }

  List<String> pathsOf(List<FolderGrant> grants) => [
    for (final grant in grants) spelled(grant.path!),
  ];

  group('where it opens', () {
    test('the two mobiles alone — a desktop\'s photos are files '
        '(-Q2 · -Q4)', () {
      expect(PhotoPicker.opensOn('android'), isTrue);
      expect(PhotoPicker.opensOn('ios'), isTrue);
      for (final os in ['windows', 'macos', 'linux']) {
        expect(PhotoPicker.opensOn(os), isFalse, reason: os);
      }
    });

    test('asked of the machine it runs on', () {
      FolderPicker.debugOperatingSystem = 'ios';
      expect(PhotoPicker.opensHere, isTrue);
      FolderPicker.debugOperatingSystem = 'windows';
      expect(PhotoPicker.opensHere, isFalse);
    });
  });

  group('a pick', () {
    test('🚨each photo is MOVED into an opened copy of its own, under the '
        'name it came with', () async {
      final a = photo('a/IMG_0001.jpg', [1, 2, 3]);
      final b = photo('b/IMG_0001.jpg', [4, 5]);
      final asked = <PhotoSource>[];
      PhotoPicker.debugWindow = (source) async {
        asked.add(source);
        return [a, b];
      };

      final pick = await PhotoPicker.pick(PhotoSource.library);

      expect(asked, [PhotoSource.library]);
      expect(pick.refused, isNull);
      final copies = pathsOf(pick.photos);
      expect(copies.map(nameOf), ['IMG_0001.jpg', 'IMG_0001.jpg']);
      expect(copies.every(SessionScratch.isOpenedCopy), isTrue);
      expect(
        copies.map(folderOf).toSet(),
        hasLength(2),
        reason: 'two of one name, each beside no other',
      );
      expect(File(copies.first).readAsBytesSync(), [1, 2, 3]);
      expect(File(copies.last).readAsBytesSync(), [4, 5]);
      expect(
        [File(a).existsSync(), File(b).existsSync()],
        [false, false],
        reason: 'moved — the plugin\'s cache keeps no second copy',
      );
      expect([for (final grant in pick.photos) grant.kind], [
        GrantKind.file,
        GrantKind.file,
      ]);
    });

    test('the camera is asked as the camera', () async {
      final shot = photo('shot.jpg', [9]);
      final asked = <PhotoSource>[];
      PhotoPicker.debugWindow = (source) async {
        asked.add(source);
        return [shot];
      };

      final pick = await PhotoPicker.pick(PhotoSource.camera);

      expect(asked, [PhotoSource.camera]);
      expect(pathsOf(pick.photos).map(nameOf), ['shot.jpg']);
    });

    test('a window backed out of hands nothing and refuses nothing', () async {
      PhotoPicker.debugWindow = (_) async => const [];

      final pick = await PhotoPicker.pick(PhotoSource.library);

      expect(pick.photos, isEmpty);
      expect(pick.refused, isNull);
    });

    test('a window the device refused says why, with nothing handed', () async {
      for (final (code, refused) in [
        ('camera_access_denied', PhotoRefusal.cameraOff),
        ('no_available_camera', PhotoRefusal.noCamera),
        ('multiple_request', PhotoRefusal.unavailable),
      ]) {
        PhotoPicker.debugWindow = (_) async =>
            throw PlatformException(code: code);

        final pick = await PhotoPicker.pick(PhotoSource.camera);

        expect(pick.refused, refused, reason: code);
        expect(pick.photos, isEmpty, reason: code);
      }
    });
  });

  group('what Android hands back of a window it closed the app behind', () {
    test('is asked on Android alone', () async {
      var asked = 0;
      PhotoPicker.debugLost = () async {
        asked += 1;
        return [photo('lost.jpg', [7])];
      };
      for (final os in ['ios', 'windows', 'macos', 'linux']) {
        FolderPicker.debugOperatingSystem = os;
        expect(await PhotoPicker.lostPhotos(), isEmpty, reason: os);
      }
      expect(asked, 0);
    });

    test('comes in as the window\'s photos do', () async {
      final lost = photo('lost.jpg', [7]);
      FolderPicker.debugOperatingSystem = 'android';
      PhotoPicker.debugLost = () async => [lost];

      final copies = pathsOf(await PhotoPicker.lostPhotos());

      expect(copies.map(nameOf), ['lost.jpg']);
      expect(SessionScratch.isOpenedCopy(copies.single), isTrue);
      expect(File(lost).existsSync(), isFalse);
    });

    test('is nothing where the asking failed', () async {
      FolderPicker.debugOperatingSystem = 'android';
      PhotoPicker.debugLost = () async =>
          throw PlatformException(code: 'no_activity');

      expect(await PhotoPicker.lostPhotos(), isEmpty);
    });
  });

  // 🚨iOS ends an app that opens the camera or the photo library without a
  // reason given for each in its Info.plist — on the device, and nowhere
  // this desk can see it (`flutter analyze` and a widget test pass).
  test('iOS is given a reason for the camera and the photo library', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final key in [
      'NSCameraUsageDescription',
      'NSPhotoLibraryUsageDescription',
    ]) {
      expect(
        RegExp('<key>$key</key>\\s*<string>[^<]+</string>').hasMatch(plist),
        isTrue,
        reason: key,
      );
    }
  });

  group('an opened copy', () {
    test('🚨is made in a folder no other copy shares — however fast they '
        'come', () {
      final copies = [
        for (var copy = 0; copy < 64; copy += 1)
          SessionScratch.freshOpenedCopy('IMG_0001.jpg'),
      ];

      expect(copies.map(folderOf).toSet(), hasLength(copies.length));
      expect(copies.every(SessionScratch.isOpenedCopy), isTrue);
      for (final copy in copies) {
        SessionScratch.letOpenedCopyGo(copy);
      }
    });

    test('is a file one folder down the run\'s opened room — nothing above '
        'or below it, nothing elsewhere', () {
      final copy = SessionScratch.freshOpenedCopy('A1.png');
      final opened = spelled(SessionScratch.openedFolder());

      expect(SessionScratch.isOpenedCopy(copy), isTrue);
      expect(
        SessionScratch.isOpenedCopy(copy.replaceAll('/', r'\')),
        isTrue,
        reason: 'spelled either way',
      );
      expect(SessionScratch.isOpenedCopy('$opened/A1.png'), isFalse);
      expect(
        SessionScratch.isOpenedCopy('${folderOf(copy)}/x/A1.png'),
        isFalse,
      );
      expect(
        SessionScratch.isOpenedCopy('${spelled(cache.path)}/A1.png'),
        isFalse,
      );
      SessionScratch.letOpenedCopyGo(copy);
    });

    test('let go takes its folder; a file that is not one is left alone', () {
      final copy = SessionScratch.freshOpenedCopy('A1.png');
      File(copy).writeAsBytesSync([1]);
      final persons = photo('A1.png', [2]);

      SessionScratch.letOpenedCopyGo(copy);
      SessionScratch.letOpenedCopyGo(persons);

      expect(Directory(folderOf(copy)).existsSync(), isFalse);
      expect(File(persons).readAsBytesSync(), [2]);
    });
  });
}
