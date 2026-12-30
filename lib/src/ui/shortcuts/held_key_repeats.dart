import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState;

import '../../native/os_key_repeat.dart';
import '../../services/flutter_test_run.dart';
import '../../services/input/key_in_the_hand.dart';
import '../../services/input/modifier_keys.dart';
import '../input/heard_hand.dart';

/// 🚨A KEY HELD REPEATS BY THE APP'S OWN CLOCK, ON EVERY DEVICE — what a
/// shortcut held down does again and again until it is let go
/// (`EditorShortcutManager`).
///
/// 🔬WHY NOT THE OS'S REPEATS (card a-held-flip-key-steps-once-on-the-ipad,
/// H100 「플립 단축키 꾹 눌러도 플립 계속 진행안되고 한번이동하고 끝」,
/// 2026-11-27): an iPad's engine sends a key's press and its release and
/// nothing between (`FlutterEmbedderKeyResponder.mm` — a second press of a
/// key held is dropped), while Windows', macOS', Linux' and Android's send
/// the OS's repeats. Read from those, a key held walked on four and stepped
/// once on the fifth. So the OS's repeats of a key this holds are taken as
/// said and answered by nothing, and these are the repeats on every device
/// alike (절대명령 2).
///
/// 🗣️a-held-flip-key-steps-once-on-the-ipad-Q1 = app-os-pace (유저
/// 2026-11-27, 「반복은 2번으로. 그게 근본적인 좋은 구조로 보여서.」): at the
/// pace the OS's keyboard settings set ([OsKeyRepeat]), read as each key is
/// held; where the OS says none — an iPad's, which no app may read —
/// [unsaid].
///
/// 🚨ONE AFTER ANOTHER, WHATEVER ONE COSTS. 🗣️유저 2026-12-30 (card
/// a-key-let-go-under-load-repeats-for-ever): 「활성레이어솔로가 계속
/// 껏다켜지는게 멈추지않는 버그 … 아무런 조작이안되」, and 「애초에
/// 근본적으로 꾹 눌러도 문제 없는 구조로」. ↩️Every one that came due was
/// asked for as it came, and a periodic timer makes up for each it missed:
/// a step of 180 ms had five more waiting by its end, each frame ran them
/// all and took the longer for it, and nothing else had a turn. Now the next
/// is asked for once the one before is over, the hand heard in between
/// ([onceTheHandIsHeard]); of those that came due meanwhile one is said and
/// the rest are let go of. So a step that takes long repeats less often, and
/// letting go always stops it.
final class HeldKeyRepeats {
  HeldKeyRepeats._();

  /// The pace where the OS says none: Windows' own defaults, half a second
  /// before the first repeat and thirty a second from then on.
  static const KeyRepeatPace unsaid = (
    repeats: true,
    delay: Duration(milliseconds: 500),
    interval: Duration(microseconds: 33333),
  );

  /// Stands in for what the OS says of its pace, in a test — where the OS
  /// is the machine's that runs it, and says nothing ([unsaid]) unless set.
  @visibleForTesting
  static Future<KeyRepeatPace?> Function()? debugOsPace;

  static Future<KeyRepeatPace?> _osPace() =>
      debugOsPace?.call() ??
      (underFlutterTest ? Future.value() : OsKeyRepeat.read());

  static _Held? _held;

  /// Whether [event] is one of these repeats, not the OS's.
  static bool isOurs(KeyEvent event) =>
      event is KeyRepeatEvent && identical(event, _held?.repeat);

  /// Whether [event] is the OS's repeat of the key held here — said by these
  /// already.
  static bool isTheOsRepeatOfTheKeyHeld(KeyEvent event) =>
      event is KeyRepeatEvent &&
      !isOurs(event) &&
      event.physicalKey == _held?.down.physicalKey;

  /// [down] pressed a shortcut: it is held from now, and [act] is handed
  /// its repeats until it is let go — or until one of them presses nothing
  /// ([act] answers false). A key pressed after it is held in its place, as
  /// a keyboard repeats the last key pressed.
  ///
  /// Null for a key that is pressed once however long it is held
  /// (`EditorActionDefinition.switches`): the OS's repeats of it are taken
  /// as said all the same.
  ///
  /// ⚠️The delay is counted from the OS's answer: a channel's few
  /// milliseconds on Android and the Mac.
  static void hold(KeyDownEvent down, bool Function(KeyRepeatEvent)? act) {
    letGo();
    final held = _Held(down, act);
    _held = held;
    if (act == null) {
      return;
    }
    unawaited(
      _osPace().then((said) {
        final pace = said ?? unsaid;
        if (!identical(_held, held)) {
          return;
        }
        if (!pace.repeats) {
          letGo();
          return;
        }
        held.begin(
          Timer(pace.delay, () {
            held.timer = Timer.periodic(pace.interval, (_) => _comesDue(held));
            _comesDue(held);
          }),
        );
      }),
    );
  }

  /// [event] — any key's — reached the shortcuts: a key pressed is held in
  /// the place of the one held ([hold] says whether it is), and the one
  /// held let go stops repeating.
  ///
  /// 🚨A KEY-DOWN THE ENGINE MADE UP ([KeyEvent.synthesized]) IS ITS RECORD
  /// PUT IN STEP, NOT A KEY PRESSED. 🗣️F-661 (유저 2026-12-07, 「컨트롤z
  /// 꾹눌러서 여러 언두 가능한데, 어떤때는 안되서 한번한번씩 눌러야함」):
  /// Windows' engine lets go of Ctrl at a pen's move ([ModifierKeys]) and
  /// puts it back before the next key it sends — the OS's repeat of the key
  /// held (`SynchronizeCriticalPressedStates`). ↩️Heard as a press, that
  /// held Ctrl in Z's place: a Ctrl+Z held under a pen undid once.
  static void heard(KeyEvent event) {
    final held = _held?.down.physicalKey;
    if ((event is KeyDownEvent && !event.synthesized) ||
        (event is KeyUpEvent && event.physicalKey == held)) {
      letGo();
    }
  }

  /// No key is held any more.
  static void letGo() {
    _held?.end();
    _held = null;
  }

  static void _comesDue(_Held held) {
    if (held.asked) {
      held.oneMoreIsDue = true;
      return;
    }
    held.asked = true;
    // Once the hand is heard: a key let go while the app stood still, in an
    // undo of half a second say, is held no more.
    onceTheHandIsHeard(() {
      held.asked = false;
      _repeat(held);
      if (held.oneMoreIsDue && identical(_held, held)) {
        held.oneMoreIsDue = false;
        _comesDue(held);
      }
    });
  }

  static void _repeat(_Held held) {
    final act = held.act;
    if (!identical(_held, held) || act == null) {
      return;
    }
    // A release the shortcuts never heard — taken by a gate, or lost on its
    // way — still lets it go.
    if (!held.inTheHand.isDown) {
      letGo();
      return;
    }
    final key = held.down.physicalKey;
    final repeat = KeyRepeatEvent(
      physicalKey: key,
      logicalKey: ModifierKeys.keyboard.lookUpLayout(key) ??
          held.down.logicalKey,
      character: held.down.character,
      timeStamp: held.down.timeStamp + held.since.elapsed,
      deviceType: held.down.deviceType,
    );
    held.repeat = repeat;
    if (!act(repeat) && identical(_held, held)) {
      letGo();
    }
  }
}

final class _Held {
  _Held(this.down, this.act) : inTheHand = KeyInTheHand(down.physicalKey);

  final KeyDownEvent down;
  final bool Function(KeyRepeatEvent)? act;
  final KeyInTheHand inTheHand;
  final Stopwatch since = Stopwatch()..start();
  Timer? timer;
  KeyRepeatEvent? repeat;

  /// Whether a repeat is asked for and not over yet, and whether another
  /// came due meanwhile.
  bool asked = false;
  bool oneMoreIsDue = false;

  /// The window left, the key is held no more: its release goes to the
  /// window come to. ⛔Not asked at the next repeat — a window put away draws
  /// no frame, so that one comes only once the window is back, and would
  /// find it here (유저 2026-12-30: Win+D and back, and it went on).
  AppLifecycleListener? _window;

  void begin(Timer first) {
    timer = first;
    _window = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) {
          HeldKeyRepeats.letGo();
        }
      },
    );
  }

  void end() {
    timer?.cancel();
    _window?.dispose();
  }
}
