/// THE LOWEST APPLE OS THE ENGINE IS BUILT FOR, IN THE ONE VARIABLE ITS TWO
/// HALVES READ (card release-2026-12-12, 관제 12-12: 1109's TestFlight
/// stood twice at the engine's link) — the C that cc compiles into it
/// (libwebp, native/image_encode/build.rs) and the library rustc links.
///
/// Unset, each took its own: cc the SDK's newest (iOS 26.5 on the runner),
/// rustc its target's lowest (aarch64-apple-ios: 10.0) — and the stack
/// probe libwebp's encoder calls, `___chkstk_darwin`, which iOS has from 13,
/// was no symbol of a link for 10 (「Undefined symbols for architecture
/// arm64」). macOS took the same two and linked only because its lowest
/// already has the probe; one law for both.
///
/// 🚨THE LOWEST THE APP SAYS, NOT ONLY WHAT THE BUILD ASKS FOR (card
/// the-mac-app-says-macos-12-and-three-of-its-libraries-say-13, 2026-12-29):
/// Flutter hands every hook macOS 13 (flutter_tools `targetMacOSVersion`,
/// a number written there and read from no app), and the app says 12. An
/// engine built for 13 opened on no macOS 12.6: a question of whether the
/// OS has a thing is compiled to 「yes」 for all that came by the lowest
/// it is built for (objc2 `available!`), so wgpu asked that Mac for
/// Metal 3.0. Built for 12.0 it opened, and drew. So it is the lower of the
/// build's own [asked] — the hook input's deployment version — and what the
/// app's Xcode [project] says, which is the one place the app says it
/// (macos/Runner/Info.plist takes it from there).
///
/// ⛔Plain Dart, as the hook's other helpers are: the app's tests read it
/// without the hook's packages.
MapEntry<String, String> appleDeploymentTarget({
  required bool iOS,
  required String asked,
  required String project,
}) {
  final name = iOS ? 'IPHONEOS_DEPLOYMENT_TARGET' : 'MACOSX_DEPLOYMENT_TARGET';
  final said = [
    for (final match in RegExp('$name = ([0-9.]+);').allMatches(project))
      match[1]!,
  ];
  // ⛔Never what Flutter hands alone: that is the engine that opened nowhere
  // the app said it would, and nothing told of it.
  if (said.isEmpty) throw StateError("the app's Xcode project says no $name");
  return MapEntry(name, [...said, asked].reduce(_lower));
}

/// The app's Xcode project for iOS or macOS, under the checkout.
String appleProject({required bool iOS}) =>
    '${iOS ? 'ios' : 'macos'}/Runner.xcodeproj/project.pbxproj';

String _lower(String a, String b) {
  final (one, other) = (_numbers(a), _numbers(b));
  for (var i = 0; i < 3; i++) {
    if (one[i] != other[i]) return one[i] < other[i] ? a : b;
  }
  return a;
}

/// Major, minor and patch, 0 where [version] says none.
List<int> _numbers(String version) => [
  ...version.split('.').map(int.parse),
  0,
  0,
];
