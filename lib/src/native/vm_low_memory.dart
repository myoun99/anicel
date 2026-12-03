import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Tells the Dart VM that memory is low, so that it collects now: what a
/// closed project's cels' tiles wait for, each let go of only once the
/// collector finds nothing reaches it (`EngineTileLedger`'s finalizer).
///
/// 🗣️F-627-Q4 (유저 2026-12-03 15:18): 「닫을 때 Dart 에 「메모리가
/// 모자란다」고 알려 수거를 부른다」 — of three: walking the tabs left open
/// by hand for the tiles none of them reaches, or waiting for the collector
/// as before. 🔬The Galaxy Tab (검증/메인PC 12-03, 1106): five minutes
/// after a heavy tab closed, 224 MB of its cels' folded pages stood, no
/// collection having come — closing allocates nothing to start one, and the
/// collector knows nothing of what a tile holds on the GPU.
///
/// ⚖️NOT ONE CODE ON EVERY PLATFORM — the user's pick, its cost on the card:
/// the public call is Android's alone (`DartExecutor.notifyLowMemoryWarning`
/// → `Shell::NotifyLowMemoryWarning` → `Dart_NotifyLowMemory`, the engine's
/// own source). Windows' engine exports no such call (flutter_windows.dll,
/// its 129 exports read), nor do the Mac's and Linux's embeddings; iOS has
/// one only in the engine's internal header (`FlutterEngine_Internal.h`),
/// and it tells the app memory is short besides, as the OS's warning does.
/// Those wait for the collector as before. ⚠️Under Impeller the engine's
/// raster side of the call frees nothing (it cleans a Skia context, and
/// there is none) — what it does is the VM's.
abstract final class VmLowMemory {
  /// The runner's channel and its one method, spelled again in
  /// `MainActivity.kt`; `the_vm_is_told_low_memory_one_way_test.dart`
  /// reads both.
  static const channel = MethodChannel('anicel/vm_low_memory');
  static const tellMethod = 'tell';

  /// How many times [tell] was asked — a probe.
  @visibleForTesting
  static int debugTold = 0;

  /// Tells the VM where a runner can ([VmLowMemory]), and nothing where
  /// none can.
  static Future<void> tell() async {
    debugTold += 1;
    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await channel.invokeMethod<void>(tellMethod);
    } on Object {
      // A runner that has not the method: the collector comes as before.
    }
  }
}
