// THE MACHINE'S MEASUREMENT WINDOW. While it is open, nothing new starts
// on this machine: no `flutter test` in its line (test_queue.dart,
// [Turn.take]), no cargo in a shared target (tool/cargo_turn.sh) and no
// land's gates (tool/lane.sh, room_first). Whatever already runs runs to
// its end. It closes when it is closed, or by itself at the deadline it
// was opened with.
//
//   bash tool/run.sh test_queue --window <minutes> <who…>   open it
//   … --window <minutes> <who…> --but-the-gate               a land's gate
//                                       goes on through it, and its cargo
//   bash tool/run.sh test_queue --window close <who…>       close it
//   bash tool/run.sh test_queue --window close              close any
//   bash tool/run.sh test_queue --window                    is it open?
//
// 🔒ONE WINDOW, ITS OPENER'S (card
// a-second-measurement-window-overwrites-the-first, 보드/인프라 · 관제
// 2026-11-19). Opening wrote the file whatever was there, so a second
// session measuring took the first's window over — its deadline and name —
// both measurements ran at once, and whichever closed first closed the
// other's window too, the line and the lands starting again in the middle
// of a measurement. That is the window's own law, 「nothing new starts」,
// kept against another measurement: a name opens it only when no other
// name's window is open (its own it extends), and closes only its own. A
// close with no name closes whatever is open — the way 관제 clears a
// window its opener left.
//
// 🗣️WHY (card a-quiet-window-drains-in-minutes, 관제 2026-11-17 on 유저
// 「정한것들 좋고 그런 효율적으로 하는방식 좋아. 할수있는거 최대한하자」): a
// window was a message to each session, 「새 실행 금지」, and then a wait for
// every lane's run to end whole — an affected run, a land's gates, a crate
// gate. The brush's window that day took 84 minutes to fall quiet (17:58
// to 19:22) for a measurement of a few minutes, and held the landing chain
// all the while. But a run's tests already pass through the line, and the
// line decides again at every batch: standing there, a window falls quiet
// within one batch.
//
// ⏰A DEADLINE, ALWAYS (a measuring chain has one — 11-02): a window its
// opener forgets would stop the machine for good. Past its deadline it is
// closed, whether or not its file is still there.
//
// ⚠️WHAT IT CANNOT STOP, to be written down with the measurement rather
// than waited for: what runs outside the line — what the user starts (the
// IDE's `flutter run`, Android Studio), a session's build — and the
// engine's build hook (cargo_turn.sh --hold), which builds inside a
// `flutter` command already under way: a batch that runs has to be able
// to end.
//
// 🔨BUILT BEFORE IT OPENS (card a-measurement-window-holds-its-own-openers-
// cargo, 관제 2026-11-26 on 보드/인프라's reading): the window holds its
// opener's runs too — its `flutter test` in the line, its crate's cargo,
// its land's gates. The brush's window that day (02:35–02:47) lost its
// first ten minutes to its own measuring build, held by cargo_turn. Letting
// the opener's runs through was weighed and refused: a run would have to
// name itself the opener, a new state no run has, and that one name would
// answer both 「who opened it」 and 「who goes by」 — anyone who gave it
// would go by. So what a measurement needs is built before the window
// opens, and measured with what was built, outside the line; the window
// says so as it opens ([kBuildBeforeTheWindow]).
//
// ⚠️TWO READERS, NOT THREE: tool/measure_window.sh reads the same file for
// the shell, and says the same words.
import 'dart:io';

/// The window's file in the machine's line folder (`queueFolder`): its
/// deadline in whole seconds since the epoch, a tab, and who opened it — and
/// after another tab [kButTheGate], where a land goes on through it.
const kWindowFile = 'window';

/// A window that holds the line and every cargo but a land's.
///
/// 관제 2027-01-02: twice that day a measurement needed the machine quieter
/// for some minutes, and every lane waited for the land a window would have
/// stopped. It is for one that bears a gate beside it.
const kButTheGate = 'but-the-gate';

/// What the window tells its opener as it opens (🔨BUILT BEFORE IT OPENS).
const kBuildBeforeTheWindow =
    'test_queue: its opener\'s runs wait too — build what the measurement '
    'needs (a crate\'s cargo, a test build) before opening, and measure '
    'with what was built, outside the line';

/// An open window: who opened it, and when it closes by itself.
typedef MeasureWindow = ({String who, DateTime until});

/// The window open on the line at [line] at [now], or null when there is
/// none — no file, one that cannot be read, or one past its deadline.
MeasureWindow? openWindow(Directory line, {DateTime? now}) {
  final String text;
  try {
    text = File('${line.path}/$kWindowFile').readAsStringSync();
  } on FileSystemException {
    return null;
  }
  final tab = text.indexOf('\t');
  final seconds = tab < 0 ? null : int.tryParse(text.substring(0, tab));
  if (seconds == null) return null;
  final until = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  if (!(now ?? DateTime.now()).isBefore(until)) return null;
  return (who: text.substring(tab + 1).split('\t').first.trim(), until: until);
}

/// What a run that waits for [window] says — the shell's words as well
/// (tool/measure_window.sh, `window_is_open` · `window_words`).
String waitingFor(MeasureWindow window) =>
    '기다리는 중 — 측정 창(${window.who} · ${_clock(window.until)}까지)';

/// [who] as a window names its opener: each run of white space one space.
String _named(String who) => who.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Opens the window on [line] for [lasting] from [now], as [who]'s — or,
/// when another name's window is open there, leaves that one as it is
/// (🔒ONE WINDOW, ITS OPENER'S). [window] is the window open after the
/// call; [opened] says whether it is [who]'s.
({MeasureWindow window, bool opened}) openTheWindow(
  Directory line, {
  required String who,
  required Duration lasting,
  bool butTheGate = false,
  DateTime? now,
}) {
  final named = _named(who);
  final held = openWindow(line, now: now);
  if (held != null && held.who != named) return (window: held, opened: false);
  final seconds =
      (now ?? DateTime.now()).add(lasting).millisecondsSinceEpoch ~/ 1000;
  line.createSync(recursive: true);
  // Written whole and then put in place: a reader never reads half of it.
  File('${line.path}/$kWindowFile.$pid.part')
    ..writeAsStringSync(
      '$seconds\t$named${butTheGate ? '\t$kButTheGate' : ''}\n',
    )
    ..renameSync('${line.path}/$kWindowFile');
  final window = (
    who: named,
    until: DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
  );
  return (window: window, opened: true);
}

/// Closes the window on [line], open or not — or, given [who], only
/// [who]'s: another name's open window is left as it is and returned
/// (🔒ONE WINDOW, ITS OPENER'S). Null when none is open after the call.
MeasureWindow? closeTheWindow(Directory line, {String? who}) {
  final held = openWindow(line);
  if (who != null && held != null && held.who != _named(who)) return held;
  try {
    File('${line.path}/$kWindowFile').deleteSync();
  } on FileSystemException {
    // No window was open.
  }
  return null;
}

/// `test_queue --window …` ([args] after the flag) on the line at [line]:
/// its exit code. [describe] says what runs in the line as the window
/// opens, for its opener to watch fall quiet.
int windowCommand(
  Directory? line,
  List<String> args, {
  required List<String> Function(Directory line) describe,
  void Function(String) say = print,
}) {
  if (line == null) {
    say('(this machine names no folder for the line)');
    return 2;
  }
  if (args.isEmpty) {
    final open = openWindow(line);
    say(open == null
        ? 'test_queue: no measurement window is open'
        : windowIsOpen(open));
    return 0;
  }
  final butTheGate = args.contains('--$kButTheGate');
  final who = args
      .skip(1)
      .where((word) => word != '--$kButTheGate')
      .join(' ')
      .trim();
  if (args.first == 'close') {
    final left = closeTheWindow(line, who: who.isEmpty ? null : who);
    if (left != null) {
      say('test_queue: not closed — the window open is ${_whose(left)}');
      return 1;
    }
    say('test_queue: the measurement window is closed');
    return 0;
  }
  final minutes = int.tryParse(args.first);
  if (minutes == null || minutes <= 0 || who.isEmpty) {
    say('usage: bash tool/run.sh test_queue --window <minutes> <who…> '
        '[--$kButTheGate] | '
        '--window close [<who…>] | --window');
    return 2;
  }
  final (:window, :opened) = openTheWindow(
    line,
    who: who,
    lasting: Duration(minutes: minutes),
    butTheGate: butTheGate,
  );
  if (!opened) {
    say('test_queue: not opened — the window open is ${_whose(window)}; '
        'open yours once it closes');
    return 1;
  }
  say('test_queue: the measurement window is open till '
      '${_clock(window.until)} (${window.who}) — what runs runs to its end, '
      'and nothing new starts${butTheGate ? ' but a land and its gate' : ''}.');
  say(kBuildBeforeTheWindow);
  say('In the line now:');
  describe(line).forEach(say);
  return 0;
}

String _whose(MeasureWindow window) =>
    "${window.who}'s, till ${_clock(window.until)}";

/// What `--list` and `--window` say of [window], open.
String windowIsOpen(MeasureWindow window) =>
    'test_queue: the measurement window is open — ${window.who}, till '
    '${_clock(window.until)}; nothing new starts';

String _clock(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:'
    '${at.minute.toString().padLeft(2, '0')}';
