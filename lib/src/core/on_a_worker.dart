import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'turns.dart';
import 'worker_count.dart';

/// The turns every worker of the app takes, whoever starts it — the screen
/// has a seat because they leave it one ([workerSeats]).
final Turns _seats = Turns(workerSeats);

/// [job] run on a worker isolate ([onAnIsolateOfItsOwn]) — or, while
/// [debugWorkersRunHere], on this one: the same job either way, answered
/// through a future either way, so the ORDER a caller sees is the same.
Future<T> onAWorker<T>(FutureOr<T> Function() job) =>
    debugWorkersRunHere ? Future<T>.sync(job) : onAnIsolateOfItsOwn(job);

/// [job] on an isolate of its own once there is a seat for it — the one
/// place a job is given one. A test's too, [debugWorkersRunHere] or not:
/// for a job whose own isolate is part of what it does.
///
/// ⛔A job that waits for THIS isolate asks it through [onAWorkerAsking], or
/// is answered through [whileAWorkerWaits]: one that sat on while an answer
/// was made that takes a worker itself would keep the seat it waits for.
Future<T> onAnIsolateOfItsOwn<T>(
  FutureOr<T> Function() job, {
  String? debugName,
}) => _seats.run(() => Isolate.run(job, debugName: debugName));

/// [answer], made on this isolate for a worker that waits for it: the
/// worker has nothing to run till it hears, so its seat is another's
/// meanwhile, and it has one again before this answers.
Future<T> whileAWorkerWaits<T>(Future<T> Function() answer) =>
    _seats.lend(answer);

/// [job] on a worker ([onAWorker]), handed a `report` that tells
/// [onProgress] — on THIS isolate — how far it is, as 0–1.
///
/// 🗣️F-494 (유저 2026-10-28: 「하고있는 과정을 투명하게 … 퍼센테이지에
/// 반영하면서」): a worker's job hands back one value at its end and nothing
/// before, so a long one stood behind the wait window at 0% — a trimmed
/// movie's piece re-encoding (61 s of a 3.4GB file's two minutes), a
/// carried file's copy (56 s for that file whole). The closure crosses with
/// a [SendPort] in it, which is sendable, and the job reports into it.
///
/// A message that lands after the answer is not heard — the port closes
/// with the answer, and the bar's next word is the caller's.
///
/// ⚠️The save's `_reportingProgress` talks the same way, with a second
/// kind of message beside the fraction, and its `_SaveProgress` holds the
/// bar back as [_whenTheBarMoves] does; two, so not yet one (3의 규칙).
Future<T> onAWorkerReporting<T>(
  void Function(double fraction)? onProgress,
  FutureOr<T> Function(void Function(double fraction) report) job,
) async {
  if (onProgress == null) {
    return onAWorker(() => job(_heardByNobody));
  }
  if (debugWorkersRunHere) {
    return Future<T>.sync(() => job(_whenTheBarMoves(onProgress)));
  }
  final heard = ReceivePort();
  heard.listen((message) {
    if (message is double) {
      onProgress(message);
    }
  });
  try {
    return await onAnIsolateOfItsOwn(_reportingInto(heard.sendPort, job));
  } finally {
    heard.close();
  }
}

/// [job] reporting into [told] — the closure that crosses, made HERE and
/// not in [onAWorkerReporting].
///
/// 🚨★★★**A CLOSURE CARRIES ITS WHOLE SCOPE, NOT ONLY WHAT IT NAMES.** The
/// variables a scope's closures capture live in one context, so a closure
/// made beside the listener carries the listener's `onProgress` too — and
/// the import window's holds the window's state, futures and all, which no
/// isolate message carries. 🐞F-494's own regression (10-30, the release's
/// import window): every file 「파일 품기」 placed failed as 「열 수
/// 없습니다 — 손상됐거나 암호로 잠겨 있습니다」 — the send refused, and the
/// window reads any throw as that. A test corpus runs the job here
/// ([debugWorkersRunHere]) and a test's listener held a list, so nothing
/// saw it. The save met the same wall once (`AnicelFileService`'s
/// `reportsProgress`).
FutureOr<T> Function() _reportingInto<T>(
  SendPort told,
  FutureOr<T> Function(void Function(double fraction) report) job,
) =>
    () => job(_whenTheBarMoves(told.send));

/// [job] on a worker ([onAWorker]), handed an `ask` that puts a question to
/// [answer] on THIS isolate and waits for what it says: what a job needs of
/// something only this isolate has, a piece at a time.
///
/// ⚠️What [answer] throws is thrown here as it was thrown, the job stopped
/// by it — a worker's error would lose its type at the wall, and with it
/// what the caller tells it apart by. So [answer] answers something: null
/// is how a refusal crosses.
///
/// An [answer] may take turns of this isolate's to make — the app's frames
/// go on between them — and the job's ask waits for all of it (card
/// clip-vector-import-draws-with-the-c-brush: a vector layer's stroke, its
/// piles spread over turns).
Future<T> onAWorkerAsking<Q, A extends Object, T>(
  FutureOr<A> Function(Q question) answer,
  FutureOr<T> Function(Future<A> Function(Q question) ask) job,
) async {
  if (debugWorkersRunHere) {
    return Future<T>.sync(() => job((question) async => answer(question)));
  }
  final asked = ReceivePort();
  (Object, StackTrace)? refused;
  asked.listen((message) async {
    final (question, reply) = message as (Q, SendPort);
    try {
      reply.send(switch (answer(question)) {
        final Future<A> later => await whileAWorkerWaits(() => later),
        final now => now,
      });
    } on Object catch (error, stack) {
      refused = (error, stack);
      reply.send(null);
    }
  });
  try {
    return await onAnIsolateOfItsOwn(
      _askingInto<Q, A, T>(asked.sendPort, job),
    );
  } on Object {
    if (refused case (final error, final stack)) {
      Error.throwWithStackTrace(error, stack);
    }
    rethrow;
  } finally {
    asked.close();
  }
}

/// [job] asking into [asked] — the closure that crosses, made HERE for the
/// reason [_reportingInto] is.
FutureOr<T> Function() _askingInto<Q, A extends Object, T>(
  SendPort asked,
  FutureOr<T> Function(Future<A> Function(Q question) ask) job,
) =>
    () => job((question) async {
      final heard = ReceivePort();
      asked.send((question, heard.sendPort));
      final answer = await heard.first;
      if (answer == null) {
        throw StateError('this isolate would not answer the worker');
      }
      return answer as A;
    });

void _heardByNobody(double fraction) {}

/// [report], told only when the bar moves by half a percent or reaches its
/// end: a 3.4GB copy at 512KB blocks reports thirteen thousand times, to
/// move the label by less than a digit each.
///
/// ⚠️The end is told ONCE: a job's last block lands on it and the job then
/// says it again (`writeMediaBlob`), and an end heard twice is what an end
/// announced early looks like from outside.
void Function(double fraction) _whenTheBarMoves(
  void Function(double fraction) report,
) {
  var told = -1.0;
  return (fraction) {
    if (told >= 1 || (fraction - told < 0.005 && fraction < 1)) {
      return;
    }
    told = fraction;
    report(fraction);
  };
}

/// Test seam: run every [onAWorker] job HERE instead of on a worker.
///
/// 🚨★★★**A `testWidgets` CLOCK NEVER LETS A REAL ISOLATE FINISH.** The
/// widget binding runs the body in a fake-async zone, so awaiting
/// [Isolate.run] is a hang, not a wait — every voice-take and import widget
/// test stopped at 「did not complete」 the moment staging moved off the UI
/// isolate. `tester.runAsync` is the other answer and it does not fit: those
/// tests pump between the await and the assertion.
///
/// ⚠️`flutter_test_config.dart` turns it ON for the whole suite, so each
/// worker's road needs a test that turns it back OFF — without one, nothing
/// would ever run the road production takes.
///
/// ↩️ONE SWITCH (2026-10-15): staged media and a trimmed piece's cut each
/// had their own, of the same shape for the same reason, and a cel thawed
/// ahead for playback would have been the third.
@visibleForTesting
bool debugWorkersRunHere = false;
