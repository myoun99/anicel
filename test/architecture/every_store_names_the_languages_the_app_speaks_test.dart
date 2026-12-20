import 'dart:io';

import 'package:anicel/src/models/app_language.dart';
import 'package:flutter_test/flutter_test.dart';

/// the-app-store-page-lists-only-english (관제 2026-12-19, the day 1.0.0 came
/// out): the App Store and the Mac App Store listed English alone, because
/// neither Apple runner said what the app speaks — while the Microsoft Store
/// listed all five, its manifest naming them.
///
/// Each store reads a list of its own out of the package, in names of its
/// own, and none of them reads Dart: what a language added to [AppLanguage]
/// would leave behind is read here. The names below are a `switch`, so the
/// added one does not compile until it has them.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  String apple(AppLanguage language) => switch (language) {
    AppLanguage.en => 'en',
    AppLanguage.ja => 'ja',
    AppLanguage.ko => 'ko',
    AppLanguage.fr => 'fr',
    AppLanguage.zhHans => 'zh-Hans',
    AppLanguage.zhHant => 'zh-Hant',
  };

  String microsoft(AppLanguage language) => switch (language) {
    AppLanguage.en => 'en-US',
    AppLanguage.ja => 'ja-JP',
    AppLanguage.ko => 'ko-KR',
    AppLanguage.fr => 'fr-FR',
    AppLanguage.zhHans => 'zh-CN',
    AppLanguage.zhHant => 'zh-TW',
  };

  final apples = AppLanguage.values.map(apple).toList();

  test('the Microsoft Store package', () {
    final named = RegExp('<Resource Language="([^"]+)"')
        .allMatches(read('windows/msix/AppxManifest.xml'))
        .map((m) => m[1]);
    expect(named, AppLanguage.values.map(microsoft));
  });

  for (final platform in ['ios', 'macos']) {
    group('the $platform runner', () {
      final plist = read('$platform/Runner/Info.plist');
      final project = read('$platform/Runner.xcodeproj/project.pbxproj');

      // What the OS asks the user in the app's name, in English.
      final asked = {
        for (final m in RegExp(
          r'<key>(NS\w+UsageDescription)</key>\s*<string>([^<]+)</string>',
        ).allMatches(plist))
          m[1]!: m[2]!,
      };

      test('names them', () {
        final list = RegExp(
          r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
          dotAll: true,
        ).firstMatch(plist);
        expect(list, isNotNull, reason: 'the store would say English alone');
        expect(
          RegExp('<string>([^<]+)</string>')
              .allMatches(list![1]!)
              .map((m) => m[1]),
          apples,
        );
      });

      // English is the Info.plist's own and has no file: one place says it.
      for (final name in apples.where((name) => name != 'en')) {
        test('asks for each permission in $name, in a file the app is '
            'built with', () {
          expect(asked, isNotEmpty);
          final said = {
            for (final m in RegExp(r'^"(\w+)" = "(.+)";$', multiLine: true)
                .allMatches(
                  read('$platform/Runner/$name.lproj/InfoPlist.strings'),
                ))
              m[1]!: m[2]!,
          };
          expect(said.keys.toSet(), asked.keys.toSet());
          for (final key in asked.keys) {
            expect(said[key], isNot(asked[key]), reason: key);
          }

          // A file Xcode is not told of is in no app: its reference, in the
          // one group the Resources phase copies.
          final file = RegExp(
            r'^\t\t(\w{24}) /\* \S+ \*/ = \{isa = PBXFileReference;.* path = '
            '"?${RegExp.escape('$name.lproj/InfoPlist.strings')}"?;',
            multiLine: true,
          ).firstMatch(project);
          expect(file, isNotNull, reason: 'not in the Xcode project');
          final words = RegExp(
            r'^\t\t(\w{24}) /\* InfoPlist\.strings \*/ = \{\n'
            r'\t\t\tisa = PBXVariantGroup;\n\t\t\tchildren = \((.*?)\);',
            multiLine: true,
            dotAll: true,
          ).firstMatch(project)!;
          expect(words[2], contains(file![1]));
          final built = RegExp(
            r'^\t\t(\w{24}) /\* .* \*/ = \{isa = PBXBuildFile; fileRef = '
            '${words[1]} ',
            multiLine: true,
          ).firstMatch(project)!;
          final copied = RegExp(
            r'isa = PBXResourcesBuildPhase;.*?files = \((.*?)\);',
            dotAll: true,
          ).allMatches(project).map((m) => m[1]!);
          expect(copied.where((files) => files.contains(built[1]!)), isNotEmpty);
        });
      }

      test('tells Xcode of them', () {
        final regions = RegExp(
          r'knownRegions = \((.*?)\);',
          dotAll: true,
        ).firstMatch(project)![1]!;
        final known = RegExp(r'[^\s,"]+')
            .allMatches(regions)
            .map((m) => m[0]!)
            .where((region) => region != 'Base');
        expect(known.toSet(), apples.toSet());
      });
    });
  }
}
