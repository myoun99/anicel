import 'dart:io';

import 'package:anicel/src/services/persistence/app_support_path.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q7 「스토어 판 이름의 큰 · 작은 판(블렌더 방식)」 — `anicel/<major>.<minor>/
/// Settings`, a new room only when the version name is raised, the version
/// name one line held to `pubspec.yaml`, and the first launch copying the
/// room before it).
///
/// ⛔Every case runs against an injected root: the container is not
/// redirected under `FLUTTER_TEST`, and these would copy the developer's
/// own settings.
void main() {
  test('🎯the settings version is the store version name\'s major and '
      'minor', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .singleWhere((line) => line.startsWith('version:'));
    final name = RegExp(r'^version:\s*(\d+)\.(\d+)\.').firstMatch(line)!;

    expect(appSettingsVersion, '${name.group(1)}.${name.group(2)}');
    expect(settingsRoom, '$appSettingsVersion/Settings');
    expect(
      appSettingsFilePath('window.json'),
      endsWith('/anicel/$appSettingsVersion/Settings/window.json'),
    );
  });

  group('🎯a version\'s first launch copies the room before it', () {
    late Directory container;

    setUp(() {
      container = Directory.systemTemp.createTempSync('qa_settings_version');
    });

    tearDown(() => deleteTempQuietly(container));

    String root() => container.path.replaceAll(r'\', '/');
    File at(String name) => File('${root()}/$name');
    File mine(String name) => at('$settingsRoom/$name');
    bool copy() => copyThePreviousVersionsSettings(containerRoot: root());
    void lay(String name, String text) => at(name)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    test('the room before versions, folders and all — and it stays', () {
      lay('Settings/window.json', 'W');
      lay('Settings/brush_tips/tip.png', 'T');

      expect(copy(), isTrue);

      expect(mine('window.json').readAsStringSync(), 'W');
      expect(mine('brush_tips/tip.png').readAsStringSync(), 'T');
      expect(at('Settings/window.json').readAsStringSync(), 'W');
      expect(at('Settings/brush_tips/tip.png').existsSync(), isTrue);
      expect(
        Directory('${root()}/$settingsRoom.copying').existsSync(),
        isFalse,
      );
      expect(settingsRoomIsEmpty(containerRoot: root()), isFalse);
    });

    // 🗣️유저 12-11 (release-readiness-Q1 「1.0.0」): the public release's
    // first launch on a machine that ran the builds before it.
    test('this version starts from the 0.1 room the builds before the '
        'public release kept — and it stays', () {
      lay('Settings/window.json', 'before versions');
      lay('0.1/Settings/window.json', '0.1');
      lay('0.1/Settings/brush_tips/tip.png', 'T');

      expect(copy(), isTrue);

      expect(mine('window.json').readAsStringSync(), '0.1');
      expect(mine('brush_tips/tip.png').readAsStringSync(), 'T');
      expect(at('0.1/Settings/window.json').readAsStringSync(), '0.1');
      expect(settingsRoomIsEmpty(containerRoot: root()), isFalse);
    });

    test('the highest version below it, over the room before versions — '
        'and none above it', () {
      lay('Settings/window.json', 'before versions');
      lay('1.9/Settings/window.json', '1.9');
      lay('2.1/Settings/window.json', '2.1');
      lay('2.0/Settings/window.json', '2.0');
      lay('2.2/notes.txt', 'a version with no room');
      lay('2.4/Settings/window.json', 'above');
      lay('3.0/Settings/window.json', 'above');
      lay('10.0/Settings/window.json', 'above');

      expect(
        copyThePreviousVersionsSettings(containerRoot: root(), version: '2.3'),
        isTrue,
      );

      expect(at('2.3/Settings/window.json').readAsStringSync(), '2.1');
    });

    test('versions are numbers: 9.0 is below 10.0', () {
      lay('Settings/window.json', 'before versions');
      lay('9.0/Settings/window.json', '9.0');

      expect(
        copyThePreviousVersionsSettings(containerRoot: root(), version: '10.0'),
        isTrue,
      );

      expect(at('10.0/Settings/window.json').readAsStringSync(), '9.0');
    });

    test('⛔a version above this one is never read', () {
      final major = int.parse(appSettingsVersion.split('.').first);
      lay('${major + 1}.0/Settings/window.json', 'above');

      expect(copy(), isFalse);
      expect(mine('window.json').existsSync(), isFalse);
      expect(settingsRoomIsEmpty(containerRoot: root()), isTrue);
    });

    test('⛔a version that has its room copies nothing over it', () {
      lay('Settings/window.json', 'before');
      lay('$settingsRoom/window.json', 'mine');

      expect(copy(), isFalse);
      expect(mine('window.json').readAsStringSync(), 'mine');
      expect(
        Directory('${root()}/$settingsRoom.copying').existsSync(),
        isFalse,
      );
    });

    test('a machine that never ran the app has nothing to copy', () {
      expect(copy(), isFalse);
      expect(settingsRoomIsEmpty(containerRoot: root()), isTrue);
    });

    test('a copy a failure stopped is copied over and laid by the next '
        'launch', () {
      lay('Settings/window.json', 'W');
      lay('Settings/ui_scale.json', 'S');
      lay('$settingsRoom.copying/window.json', 'half');

      expect(copy(), isTrue);

      expect(mine('window.json').readAsStringSync(), 'W');
      expect(mine('ui_scale.json').readAsStringSync(), 'S');
    });
  });
}
