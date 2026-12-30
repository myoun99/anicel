import 'dart:async' show unawaited;
import 'dart:collection' show Queue;
import 'dart:ui'
    as ui
    show AppExitResponse, PointerData, PointerDataPacket;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show BinaryMessenger;
import 'package:flutter/widgets.dart';

import '../models/app_input_settings.dart';
import '../native/mac_quit_question.dart';
import '../services/input/pen_path.dart';
import '../services/wait_window.dart' show StepUnderWay;
import 'debug/input_inspector.dart';
import 'debug/measurement_mode.dart';
import 'debug/pointer_clock.dart';
import 'debug/ui_frame_parts.dart';
import 'hands_frames_keep_the_beat.dart';
import 'input/held_hover_by_the_frame.dart';
import 'input/ignored_fingers.dart';
import 'input/merged_notches.dart';
import 'input/pen_echoes.dart';
import 'look_only_frames.dart';
import 'lost_screen_frames.dart';
import 'platform_semantics_gate.dart';
import 'present_pacing.dart';
import 'raster_watch.dart';
import 'ui_scale.dart';
import 'ui_scaled_outbound.dart';
import 'session/cache_budgets.dart';

/// The channel the Windows runner says its window hears again on, once a
/// modal window let it go (`windows/runner/flutter_window.cpp`, F-427):
/// every pen held in range then leaves.
const String windowHearsAgainChannel = 'anicel/window_hears_again';

/// The binding that puts [AppUiScale] into the root device matrix.
///
/// ## Why the binding and not a `Transform` at the top of the tree
///
/// `RenderView` installs a PURE SCALE with no translation, which is the one
/// fact the whole quantization round rests on: the root child's origin is
/// exactly on the device grid, so an app-chosen offset that is an integral
/// count of device pixels keeps every descendant on it. A `Transform.scale`
/// wrapped around the app would compose a SECOND scale below that origin —
/// correct arithmetically, but it puts a layer over the entire app and it
/// moves the grid the audit sweeps against out from under the root. Scaling
/// the root matrix itself keeps the invariant literally true.
///
/// ⚠️`MediaQuery` does NOT follow this. It is built by the `View` widget
/// from the raw `FlutterView`, which the override never touches, so a
/// matching correction is mounted in the widget tree by
/// [EffectiveDevicePixelRatioScope]. The two must ship together; either one
/// alone leaves the app measuring against a box it is not laid out in.
/// The override itself, as a mixin, so a test binding can install the
/// PRODUCTION code path rather than a copy of it.
///
/// `flutter_test` supplies its own binding, and its own
/// `createViewConfigurationFor` — so without this the one claim this file
/// exists to make ("a scale change reaches the root device matrix") could
/// only be checked by reading the code.
mixin UiScaleViewConfiguration on RendererBinding {
  /// 🚨Reads the scale LIVE rather than caching it. The binding is asked
  /// for a configuration on `addRenderView` and on every metrics change,
  /// both of which can happen before or after a scale change, in either
  /// order.
  @override
  ViewConfiguration createViewConfigurationFor(RenderView renderView) {
    final view = renderView.flutterView;
    return scaledViewConfiguration(
      physicalConstraints: BoxConstraints.fromViewConstraints(
        view.physicalConstraints,
      ),
      rawDevicePixelRatio: view.devicePixelRatio,
      uiScale: AppUiScale.drawn,
    );
  }

  /// 🚨🚨**THE THIRD HALF.** The scale has to reach the POINTER as well as
  /// the matrix and the MediaQuery, and this is the piece that is easiest
  /// to miss because nothing complains.
  ///
  /// `GestureBinding` converts incoming pointer data to logical pixels by
  /// dividing by `FlutterView.devicePixelRatio` — the RAW ratio, which
  /// [createViewConfigurationFor] does not touch. Everything below the root
  /// is laid out in `raw × uiScale` instead, so at any stop but 100% the
  /// hit-test space and the layout space differ by exactly the scale: at
  /// 125% on a 1.0 monitor a click lands 25% down and right of the pixel
  /// the user aimed at, and the right fifth of the window cannot be hit at
  /// all. Hover, drag deltas, touch slop and every stylus sample are off by
  /// the same factor.
  ///
  /// ⛔It is fixed HERE, at the packet, and not by overriding
  /// `handlePointerEvent` and dividing `position`/`delta`. `copyWith`
  /// carries neither `scrollDelta` nor the pan/zoom fields, so a wheel step
  /// and a trackpad pan would keep the raw-ratio value — and every
  /// `globalToLocal(event.position)` in the app would still be reading a
  /// coordinate from the wrong space. Handing the converter the effective
  /// ratio corrects every field at once, including ones added later.
  ///
  /// ⚠️`WidgetTester` feeds `handlePointerEvent` already-logical positions
  /// and never runs `PointerEventConverter`, so a normal widget test cannot
  /// see any of this. `ui_scale_binding_test.dart` drives a real packet.
  @override
  void initInstances() {
    super.initInstances();
    // `GestureBinding.initInstances` installed its own handler on the way
    // up; take it over now that it is there.
    platformDispatcher.onPointerDataPacket = _handleScaledPointerDataPacket;
    defaultBinaryMessenger.setMessageHandler(windowHearsAgainChannel, (
      _,
    ) async {
      _letUnheardPensGo();
      return null;
    });
    // ⛔The subscription lives HERE and not in `AnicelBinding`, so the
    // test binding cannot wear a copy of it. It used to, and that made the
    // wire untestable: deleting the production `addListener` left every
    // test green because the test binding had its own.
    AppUiScale.stop.addListener(handleUiScaleChanged);
  }

  /// Mirrors `GestureBinding`'s own queue, whose field is private. Without
  /// it, events that arrive while the binding is locked (a reassemble)
  /// would be dispatched into a half-rebuilt tree instead of waiting.
  final Queue<PointerEvent> _pendingScaledPointerEvents = Queue<PointerEvent>();

  double? _effectiveRatioOfView(int viewId) {
    final raw = platformDispatcher.view(id: viewId)?.devicePixelRatio;
    if (raw == null) {
      return null;
    }
    final scale = AppUiScale.drawn;
    return raw * (scale.isFinite && scale > 0 ? scale : 1.0);
  }

  /// The pen's echo stays out HERE, where the platform's events come in
  /// (F-400, [PenEchoes]) — on Windows, the OS that sends it. Ahead of
  /// every listener in the tree, so the inspector counts what it keeps out
  /// ([InputInspector.echoes]): a mouse row that stopped coming must be
  /// told from one the app dropped.
  final PenEchoes _penEchoes = PenEchoes();

  /// The fingers, while the user has them ignored (I-124,
  /// [AppInputSettings.touchIgnored]) — on every platform, at the same door.
  final IgnoredFingers _ignoredFingers = IgnoredFingers();

  /// 🚨F-427 — the window hears again ([windowHearsAgainChannel]): every
  /// pen in range left while it could not hear, and leaves now, as a pen's
  /// own leave does.
  void _letUnheardPensGo() {
    _pendingScaledPointerEvents.addAll(
      _penEchoes.leavesUnheard().where(_letIn),
    );
    if (!locked) {
      _flushScaledPointerEvents();
    }
  }

  bool _letIn(PointerEvent event) {
    if (!_ignoredFingers.admit(
      event,
      ignoring: AppInput.settings.value.touchIgnored,
    )) {
      return false;
    }
    if (defaultTargetPlatform != TargetPlatform.windows ||
        _penEchoes.admit(event)) {
      return true;
    }
    InputInspector.echoes += 1;
    return false;
  }

  /// What comes in with [event]: the leaves of the pens it shows gone
  /// (🚨F-520, [PenEchoes.leavesShownBy]), then the event, each past [_letIn].
  Iterable<PointerEvent> _comesInWith(PointerEvent event) => [
    ..._penEchoes.leavesShownBy(event),
    event,
  ].where(_letIn);

  /// The events [datum] makes, each paired with the points the OS saw of
  /// its message (H56, [PenPath]) — every datum, ahead of every gate — and
  /// a wheel message Windows made of several notches one event a notch
  /// ([MergedNotches]).
  Iterable<PointerEvent> _madeOf(ui.PointerData datum) {
    final events = PointerEventConverter.expand([datum], _effectiveRatioOfView)
        .expand((event) => MergedNotches.apart(event, datum))
        .toList();
    final ratio = _effectiveRatioOfView(datum.viewId);
    if (ratio != null) {
      for (final event in events) {
        PenPath.arrived(event, datum, ratio);
      }
    }
    return events;
  }

  void _handleScaledPointerDataPacket(ui.PointerDataPacket packet) {
    // 🔬What it waited to be dealt with, told whatever the window says
    // ([PointerClock.longestWaits]).
    if (packet.data.firstOrNull case final first?) {
      PointerClock.cameIn(first.timeStamp.inMicroseconds);
    }
    // 🔬Timed while the frame statistics are up, and not otherwise
    // ([PointerClock]).
    final dealtWith = MeasurementMode.debugWindow.value
        ? (Stopwatch()..start())
        : null;
    try {
      _pendingScaledPointerEvents.addAll(
        packet.data.expand(_madeOf).expand(_comesInWith),
      );
      _takeTheStepUnderWayFirst();
      if (!locked) {
        _flushScaledPointerEvents();
      }
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'anicel ui scale',
          context: ErrorDescription('while handling a pointer data packet'),
        ),
      );
    }
    if (dealtWith != null) {
      PointerClock.handled(
        points: packet.data.length,
        micros: dealtWith.elapsedMicroseconds,
      );
    }
  }

  /// 🗣️a-single-cel-confirm-still-waits-for-the-gpu-in-its-step-Q1 (유저
  /// 2026-12-09: 「상자는 착지가 다 될 때까지 그대로, 그다음 한 번에 닫힘」 —
  /// what comes in between finishes the step first, and is taken after it):
  /// a press that comes as a step on one block works out what it lands as
  /// ([StepUnderWay]) takes that step first, where it stands, and goes on —
  /// with everything that came after it — once the frame that shows the
  /// step is drawn: to what the step left on screen. A press on the box's
  /// handle as 확정 lands is the canvas's once the box is gone, as it was
  /// while the step stood the UI thread still.
  ///
  /// HELD AS A REASSEMBLE HOLDS THEM ([lockEvents]): no event goes into a
  /// tree half built again. A hover is no press: it goes as it came, and
  /// the step goes on being worked out under it.
  void _takeTheStepUnderWayFirst() {
    if (!StepUnderWay.instance.isUnderWay ||
        !_pendingScaledPointerEvents.any(_presses)) {
      return;
    }
    StepUnderWay.instance.settle();
    unawaited(lockEvents(() => endOfFrame));
  }

  static bool _presses(PointerEvent event) =>
      event is PointerDownEvent ||
      event is PointerSignalEvent ||
      event is PointerPanZoomStartEvent;

  @override
  void unlocked() {
    super.unlocked();
    _flushScaledPointerEvents();
  }

  void _flushScaledPointerEvents() {
    while (_pendingScaledPointerEvents.isNotEmpty) {
      handlePointerEvent(_pendingScaledPointerEvents.removeFirst());
    }
  }

  /// A scale change IS a metrics change: the same handler that answers a
  /// window resize re-derives every render view's configuration and forces
  /// a frame. `RenderView.configuration=` then replaces the root layer,
  /// because the matrix differs, and marks the tree for layout.
  void handleUiScaleChanged() => handleMetricsChanged();
}

class AnicelBinding extends WidgetsFlutterBinding
    with
        RasterWatchFrames,
        UiScaleViewConfiguration,
        HeldHoverByTheFrame,
        LookOnlyFrames,
        HandsFramesKeepTheBeat,
        PresentPacing,
        PlatformSemanticsGate,
        LostScreenFrames,
        UiFrameTimed {
  /// Initializes the binding (creating it on the first call, as
  /// `WidgetsFlutterBinding.ensureInitialized` does) and starts following
  /// the UI scale.
  ///
  /// 🚨Must be called before ANY platform channel — the pen sidecars reach
  /// for one — for the same reason `WidgetsFlutterBinding.ensureInitialized`
  /// must: a `MethodChannel` needs the binding's messenger to exist. iPad
  /// and iPhone stopped at a white screen the one time that ordering was
  /// wrong.
  static AnicelBinding ensureInitialized() {
    if (_instance == null) {
      AnicelBinding();
    }
    return _instance!;
  }

  static AnicelBinding? _instance;

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;
    // 🚨★★★THE FRAMEWORK'S IMAGE CACHE GETS A CEILING THAT MATCHES WHAT
    // THIS APP ACTUALLY ASKS OF IT — which is nothing.
    //
    // Flutter allows it 100 MiB and 1000 entries. Those defaults are for
    // an app whose pictures ARE `ImageProvider`s. This one decodes its own
    // pixels and hands `ui.Image`s to `RawImage`: `lib/` contains no
    // `Image.asset`, no `AssetImage`, no `MemoryImage`, no
    // `precacheImage` — nothing that reaches this cache at all (grepped
    // 2026-09-10).
    //
    // ⛔SO THIS SAVES NOTHING TODAY, and the comment says so rather than
    // claiming a win: the cache is empty, and the memory readout now has
    // a row that shows it. What the ceiling buys is that an
    // `Image.asset` added in a list one day cannot quietly take a tenth
    // of a gigabyte before anyone notices — the allowance matches the use
    // instead of the framework's guess about a different kind of app.
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = CacheBudgetLine.frameworkImageCacheBytes
      ..maximumSize = 50;
    // H30: a shortcut must not rebuild every button — see the method.
    applyFocusHighlightPolicy(focusManager);
  }

  /// Every quit the platform asks about is answered here, whatever is on
  /// screen to ask it — and where nothing is.
  @override
  Future<ui.AppExitResponse> handleRequestAppExit() =>
      MacQuitQuestion.answering(super.handleRequestAppExit);

  /// The places the app tells the platform, in the units it reads them in
  /// ([UiScaledOutbound]) — the scale's fourth half.
  @override
  BinaryMessenger createBinaryMessenger() =>
      UiScaledOutbound(super.createBinaryMessenger());

  /// 🚨★★★**THE FOCUS HIGHLIGHT MODE STAYS PUT — THE INPUT DEVICE DOES NOT
  /// FLIP IT.** H30 (유저 실기 2026-09-10): 「그리다가 언두하고 빠르게 다음
  /// 스트로크 그리면 렉이 심하거든? 0.1초정도 끊긴다」.
  ///
  /// Under the framework's automatic strategy a key press switches
  /// [FocusManager.highlightMode] to traditional and the next stylus or
  /// touch pointer switches it back — and every `InkResponse` and
  /// `FocusableActionDetector` listens. The editor screen held 156
  /// InkResponses; on the pen-down after Ctrl+Z each one rebuilt, and that
  /// frame painted 1892 render objects instead of 974, +43ms in the debug
  /// benchmark (`test/ui/undo_then_next_stroke_benchmark_test.dart`). A bare
  /// Shift press cost the same with no undo at all: a drawing app alternates
  /// shortcuts and the pen all day, so this was the next stroke of EVERY
  /// shortcut — and holding one while the pen moved was worse: each key
  /// repeat and the move after it flipped the mode again (11 flips in one
  /// four-repeat stroke, counted by the pin with this policy removed).
  ///
  /// ⚠️Lighter buttons do not retire this: `a57e2566` took the ink out of
  /// the app's icon buttons, and without the policy the flip still rebuilt
  /// 62 InkResponses and cost +30ms (2026-09-11).
  ///
  /// ⚠️**TRADITIONAL, not touch** — a focus highlight then follows FOCUS,
  /// not the last device. Nothing in this app takes focus from a pointer
  /// (InkWells, buttons and sliders never request it on a tap; the one
  /// `requestFocus` in `lib/` is the shortcut dialog's key recorder, grepped
  /// 2026-09-10), so a pen or touch user sees what they always saw, and a
  /// keyboard user who tabs through the chrome keeps the highlight that
  /// touch would hide for good.
  ///
  /// Static and handed the manager because `flutter_test` replaces the
  /// [FocusManager] after every test: a test applies THIS policy to its own
  /// manager rather than restating it.
  static void applyFocusHighlightPolicy(FocusManager focusManager) {
    focusManager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  }
}
