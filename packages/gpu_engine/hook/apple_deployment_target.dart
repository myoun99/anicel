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
/// The version is the build's own ask — the hook input's deployment
/// version, hook/build.dart's `_lowestAppleOs` — so the engine is built
/// for the OS the app is built for, and its C and its Rust for one.
///
/// ⛔Plain Dart, as the hook's other helpers are: the app's tests read it
/// without the hook's packages.
MapEntry<String, String> appleDeploymentTarget({
  required bool iOS,
  required int major,
  required int minor,
  required int patch,
}) => MapEntry(
  iOS ? 'IPHONEOS_DEPLOYMENT_TARGET' : 'MACOSX_DEPLOYMENT_TARGET',
  [major, minor, if (patch != 0) patch].join('.'),
);
