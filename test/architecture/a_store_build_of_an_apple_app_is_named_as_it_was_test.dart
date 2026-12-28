import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A BUILD PUT ON A DEVICE BY A CABLE IS AN APP OF ITS OWN (관제
/// 2026-12-28, card a-mac-comes-home-and-the-ipad-is-wired-to-it): a debug
/// or profile build is `com.myoun.anicel.qa`, 「Anicel QA」, and stands beside
/// the store's app — the user's iPad keeps theirs, and the work in it.
/// And what a store is sent, the Release configuration, is named as it was.
void main() {
  const store = 'com.myoun.anicel';
  const beside = 'com.myoun.anicel.qa';

  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r', '');

  /// The build settings of the app's own target, by configuration: of the
  /// project's lists of configurations, the one of the target `Runner`.
  Map<String, String> settingsOf(String project) {
    final list = RegExp(
      r'Build configuration list for PBXNativeTarget "Runner" \*/ = \{'
      r'.*?buildConfigurations = \((.*?)\);',
      dotAll: true,
    ).firstMatch(project)![1]!;
    return {
      for (final m in RegExp(r'([0-9A-F]{24}) /\* (\w+) \*/').allMatches(list))
        m[2]!: RegExp(
          '${m[1]} /\\* ${m[2]} \\*/ = \\{\n(.*?)\n\t\t\\};',
          dotAll: true,
        ).firstMatch(project)![1]!,
    };
  }

  String? setting(String settings, String name) =>
      RegExp('^\\s*$name = (.*);\$', multiLine: true).firstMatch(settings)?[1];

  for (final platform in ['ios', 'macos']) {
    group('the $platform app', () {
      final project = read('$platform/Runner.xcodeproj/project.pbxproj');
      final plist = read('$platform/Runner/Info.plist');
      final settings = settingsOf(project);
      // What a configuration that names no id of its own is given.
      final given = platform == 'macos'
          ? RegExp(
              r'^PRODUCT_BUNDLE_IDENTIFIER = (\S+)$',
              multiLine: true,
            ).firstMatch(read('macos/Runner/Configs/AppInfo.xcconfig'))![1]
          : null;

      String? idOf(String configuration) =>
          setting(settings[configuration]!, 'PRODUCT_BUNDLE_IDENTIFIER') ??
          given;

      test('has these three configurations', () {
        expect(settings.keys.toSet(), {'Debug', 'Profile', 'Release'});
      });

      test('is the store\'s in a release, with nothing after its name', () {
        expect(idOf('Release'), store);
        // Nowhere a release reads: its own settings, the project's, or a
        // file of settings either is based on.
        expect(
          RegExp('ANICEL_NAME_TAIL').allMatches(project).length,
          2,
          reason: 'the tail is the debug and the profile build\'s alone',
        );
        for (final file in Directory(platform)
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.xcconfig'))) {
          expect(
            file.readAsStringSync(),
            isNot(contains('ANICEL_NAME_TAIL')),
            reason: file.path,
          );
        }
      });

      for (final configuration in ['Debug', 'Profile']) {
        test('is one of its own in a ${configuration.toLowerCase()} build', () {
          expect(idOf(configuration), beside);
          expect(
            setting(settings[configuration]!, 'ANICEL_NAME_TAIL'),
            '" QA"',
          );
        });
      }

      test('shows the name its configuration gives it', () {
        final name = platform == 'ios' ? 'Anicel' : r'$(PRODUCT_NAME)';
        final keys = platform == 'ios'
            ? ['CFBundleDisplayName', 'CFBundleName']
            : ['CFBundleName'];
        for (final key in keys) {
          expect(
            plist,
            contains(
              '<key>$key</key>\n\t<string>$name\$(ANICEL_NAME_TAIL)</string>',
            ),
          );
        }
        expect(
          plist,
          contains(
            '<key>CFBundleIdentifier</key>\n'
            '\t<string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>',
          ),
        );
      });
    });
  }

  test('a store is sent the app by the name it knows', () {
    expect(
      read('ios/fastlane/Fastfile'),
      contains('APP_IDENTIFIER = "$store".freeze'),
    );
    expect(read('ios/fastlane/Appfile'), contains('app_identifier("$store")'));
  });
}
