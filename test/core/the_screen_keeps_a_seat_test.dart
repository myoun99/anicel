import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/core/worker_count.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/poll_until.dart';
import '../helpers/workers_that_sit.dart';

/// 🚨Card opening-a-clip-stalls-the-ui-at-its-two-ends (저장 2026-12-29):
/// the Dart VM lets eight of an app's isolates run at once, and one that
/// comes back to run waits for a seat — the screen's among them. Every pool
/// of workers kept its own count, and together they took all eight: the
/// screen stood till one of them was done.
///
/// ⛔Nothing here is timed: a worker sits till it is let go.
///
/// ⚠️THE COUNT IS PINNED HERE, AND NOT WHAT IT IS FOR: the engine a test
/// runs on seats more than the app's (eight sat here and this isolate went
/// on), so what a count past the seats costs was measured in the app
/// ([workerSeats] has it).
void main() {
  setUp(() => debugWorkersRunHere = false);
  tearDown(() => debugWorkersRunHere = true);

  test('🚨workers asked for at once, by whichever door, sit in the seats '
      'there are, and this isolate goes on beside them', () async {
    const asked = 4 * workerSeats;
    final workers = WorkersThatSit(asked);
    addTearDown(workers.free);

    final let = [
      for (var i = 0; i < asked; i += 4) ...[
        onAWorker(workers.job(i)),
        onAnIsolateOfItsOwn(workers.job(i + 1)),
        onAWorkerReporting((_) {}, _reporting(workers.job(i + 2))),
        onAWorkerAsking<int, int, bool>(
          (question) => question,
          _asking(workers.job(i + 3)),
        ),
      ],
    ];
    expect(await pollUntil(() => workers.sat >= workerSeats), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(workers.sat, workerSeats, reason: 'the rest wait their turn');
    workers.letGo();
    expect(
      await Future.wait(let),
      everyElement(isTrue),
      reason: 'let go from here, not by their own patience',
    );
    expect(workers.sat, asked);
  });

  test('🚨a worker that waits for this isolate leaves its seat meanwhile: '
      'as many as there are seats, each answered by another worker',
      () async {
    final answered = Future.wait([
      for (var i = 0; i < workerSeats; i += 1)
        onAWorkerAsking<int, int, int>(
          (question) => onAWorker(_doubled(question)),
          _twice(i),
        ),
    ]);

    expect(
      await patiently(answered),
      [for (var i = 0; i < workerSeats; i += 1) 4 * i],
    );
  });

  test('a worker that throws leaves its seat', () async {
    for (var i = 0; i < 2 * workerSeats; i += 1) {
      await expectLater(
        onAnIsolateOfItsOwn(() => throw StateError('no')),
        throwsStateError,
      );
    }
    expect(await patiently(onAnIsolateOfItsOwn(() => 7)), 7);
  });
}

// ⚠️Made out here: each crosses to its worker with what it names alone.

bool Function(void Function(double)) _reporting(bool Function() job) =>
    (report) => job();

Future<bool> Function(Future<int> Function(int)) _asking(
  bool Function() job,
) =>
    (ask) async => await ask(1) == 1 && job();

int Function() _doubled(int of) => () => 2 * of;

Future<int> Function(Future<int> Function(int)) _twice(int of) =>
    (ask) async => ask(await ask(of));
