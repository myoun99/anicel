import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../core/once_a_microtask.dart';
import '../../native/app_kernels_ahead.dart';
import '../media/viewer_page_loading.dart';

/// A place frames are shown in ([FramePictureView]) that marks their waits
/// for the engine — its tools still to be opened, kernels a picture is laid
/// with still to be compiled — with ONE mark ([FrameWaitMark]), however
/// many views stand in it: the frame and its ghosts, the cuts of a track
/// stack.
///
/// 🗣️gpu-canonical-store-Q12 (유저 2026-11-10): 「캔버스 자리에 준비 중 표시를
/// 둔다」 — for the seconds, once a launch, in which a compile off the
/// frames' thread leaves the canvas with nothing of its frame to show, or
/// on the picture it showed.
///
/// ⛔Not for a frame that waits for its plugins (I-132-Q34 a): the answer
/// is of the engine's getting ready, and such a frame waits at every step
/// drawn on it.
class FrameWaitPlace extends StatefulWidget {
  const FrameWaitPlace({super.key, required this.child});

  final Widget child;

  /// The place [context]'s frame is shown in — null where it is shown in
  /// none that marks its waits.
  static FramesWaiting? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Place>()?.waiting;

  @override
  State<FrameWaitPlace> createState() => _FrameWaitPlaceState();
}

class _FrameWaitPlaceState extends State<FrameWaitPlace> {
  final FramesWaiting _waiting = FramesWaiting._();

  @override
  void dispose() {
    _waiting._dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Place(waiting: _waiting, child: widget.child);
}

class _Place extends InheritedWidget {
  const _Place({required this.waiting, required super.child});

  final FramesWaiting waiting;

  @override
  bool updateShouldNotify(_Place oldWidget) =>
      !identical(oldWidget.waiting, waiting);
}

/// The mark of the place it stands in ([FrameWaitPlace]), at its own
/// middle, while a frame shown in that place waits — nothing where it
/// stands in none.
///
/// The app's mark for a page that is not there yet ([ViewerPageLoading],
/// F-315), with no words, and mounted only while a frame waits: nothing of
/// it turns once the frames are shown (🗣️관제 2026-11-10 23:05: 「준비가
/// 끝나면 표시가 프레임을 돌리지 않는다」).
///
/// ⛔Not while the app gets its engine ready ([appEngineGetsReady]): the
/// app stands behind its ONE wait window for that
/// (`HomePage._waitForTheEngineBehindTheWindow`, 🗣️유저 2026-11-11:
/// 「캔버스든 타임라인이든 구분안두고 … 공용창 띄워서」 ·
/// gpu-canonical-store-Q16 「창 한가운데 하나」), and a place whose frames
/// wait meanwhile — they do, their tools still to be opened — would turn
/// a mark of its own under it.
class FrameWaitMark extends StatelessWidget {
  const FrameWaitMark({super.key});

  /// Test seam: whether a place stands its mark. A widget test's clock is
  /// pumped and opens no engine, so a canvas it stands would wait — and its
  /// mark turn — for as long as the test settles
  /// (`flutter_test_config.dart`).
  @visibleForTesting
  static bool debugStands = true;

  @override
  Widget build(BuildContext context) {
    final place = FrameWaitPlace.of(context);
    if (place == null) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: Listenable.merge([place._any, appEngineGetsReady]),
      builder: (context, _) =>
          place._any.value && debugStands && !appEngineGetsReady.value
          ? const ViewerPageLoading()
          : const SizedBox.shrink(),
    );
  }
}

/// A frame a place shows that the graphics device refused, its device
/// standing: [why], and what asks for it [again].
typedef RefusedFrame = ({GpuRefused why, void Function() again});

/// The views of one place whose frame waits for the engine, or that it
/// refused ([FrameWaitPlace]).
class FramesWaiting {
  FramesWaiting._();

  final Set<Object> _views = Set.identity();
  final ValueNotifier<bool> _any = ValueNotifier(false);
  bool _gone = false;

  /// The frames shown in this place that the graphics device refused — what
  /// the canvas's warning says (`RefusedFramePill`).
  ValueListenable<List<RefusedFrame>> get refused => _refused;
  final Map<Object, RefusedFrame> _refusedOf = Map.identity();
  final ValueNotifier<List<RefusedFrame>> _refused = ValueNotifier(const []);

  /// [view] says whether its frame [waits].
  ///
  /// 🚨HEARD AFTER THE FRAME BEING BUILT OR PAINTED: a view says it from
  /// its paint, where it meets the wait, and as it is taken down — neither
  /// a moment the mark can be built in.
  void says(Object view, {required bool waits}) {
    final moved = waits ? _views.add(view) : _views.remove(view);
    if (moved) {
      _word.ask();
    }
  }

  /// [view] says the frame it stands on, where the device [refused] it —
  /// null where it did not. Heard as [says] is.
  void saysRefused(Object view, RefusedFrame? refused) {
    if (identical(_refusedOf[view]?.why, refused?.why)) {
      return;
    }
    if (refused == null) {
      _refusedOf.remove(view);
    } else {
      _refusedOf[view] = refused;
    }
    _refusedWord.ask();
  }

  late final _refusedWord = OnceAMicrotask(() {
    if (!_gone) {
      _refused.value = [..._refusedOf.values];
    }
  });

  late final _word = OnceAMicrotask(() {
    if (!_gone) {
      _any.value = _views.isNotEmpty;
    }
  });

  void _dispose() {
    _gone = true;
    _any.dispose();
    _refused.dispose();
  }
}
