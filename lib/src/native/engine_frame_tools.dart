import 'package:gpu_engine/gpu_engine.dart';

import 'app_gpu_engine.dart';
import 'engine_letters.dart';

/// What a frame is laid on the engine with: the executor, and the letters
/// its cel numbers are set in.
///
/// 🚨AN OBJECT, BECAUSE WHETHER THESE ARE THE TOOLS OPEN NOW IS ASKED BY
/// IDENTITY (`LiveCelScreen` keeps the screen it made on them). ↩️They were
/// a record, and a record has no identity to ask: compiled ahead of time
/// `identical` said no to the very tools, so the live cel's screen was made
/// anew and its cel laid whole at every paint (H108's measure found the
/// shape, 2026-11-30; the JIT the tests run in said yes).
final class EngineFrameTools {
  const EngineFrameTools({required this.composite, required this.letters});
  final GpuComposite composite;
  final EngineLetters letters;
}

/// The app's, opened the first time anything asks, off the engine
/// [openAppGpuEngine] opens: a store of frames' pictures is made before the
/// engine is open, and what it is asked for waits for this. Opened again
/// on the next engine, once the app lets this one go — and opened there
/// where it let it go while these opened on it
/// ([KeptOnTheAppsEngine.once]).
Future<EngineFrameTools> get appEngineFrameTools => _open.once(_opened);

Future<EngineFrameTools> _opened() async {
  await openAppGpuEngine();
  final composite = await appGpuCompositeKernels.warm();
  return EngineFrameTools(
    composite: composite,
    letters: await EngineLetters.open(composite),
  );
}

/// [appEngineFrameTools] where they are open already: a store made after
/// that has no turn to wait before its first paint.
EngineFrameTools? get appEngineFrameToolsOpen => _open.orNull;
final _open = KeptOnTheAppsEngine<EngineFrameTools>();
