import 'dart:math' as math;

/// How many of the app's workers may run at once, whatever they are at
/// (`onAWorker`).
///
/// 🚨★★★**THE DART VM SEATS EIGHT OF AN APP'S ISOLATES AT ONCE, AND THE
/// SCREEN'S IS ONE OF THEM.** An isolate with something to run waits until
/// a seat is free (`IsolateGroup::IncreaseMutatorCount`: a quarter of the
/// new space in 512 KB pieces, 16 MB under Flutter) — the screen's too, for
/// it gets up after every message and frame, and sits down again for the
/// next. Where workers sit in all eight, the screen stands until one of
/// them is DONE, on however many cores.
///
/// 🔬Surface Pro 11 (8 cores), a profile build, 2026-12-29, isolates that
/// spin for 300 ms beside the app: 3–6 of them, it stood 0 ms · 7, 32 · 8, 9
/// and 12, 300. And in the app, card opening-a-clip-stalls-the-ui-at-its-
/// two-ends: three quarters of what the screen stood while a .clip opened
/// was this wait — seven workers decoding, and the parks of what had landed
/// beside them, each pool within its own count.
///
/// So one count for all of them: the eight less the screen's, and less one
/// for the isolates that sit by themselves — a movie's decoder, a GIF's
/// writer, PDFium's, and a worker still going as the next begins. 🔬That
/// .clip opened twice at each count — what the screen stood past a frame in
/// all, and how long it took: none, 4.2 and 3.8 s in 17.7 and 16.8 · seven,
/// 1.4 and 1.3 in 19.6 and 17.8 · six, 1.7 and 0.7 in 21.8 and 18.6 · five,
/// 0.9 and 0.5 in 22.5 and 19.2.
///
/// ⛔Not a count of cores: on two cores it is as many, for a worker that
/// waits — a file window open, a folder of a machine that does not answer —
/// sits all the while, and with one seat nothing else would be read.
const int workerSeats = 6;

/// How many workers a machine with [cores] processors may run at once for
/// one kind of work: at least one, at most [ceiling] — nor more than there
/// are seats for ([workerSeats]): one past them would wait with what it is
/// to work on in its hands.
///
/// ⛔`cores - 1`, never `cores`: the UI isolate is one of the things
/// competing for them, and it is the one the user is looking at. A two-core
/// tablet runs ONE worker beside it.
///
/// ⚠️The ceiling is each use's own, measured where it is passed — where the
/// wall clock stops falling for that work. The formula is the one law: the
/// brush roster's rasters and both import pools spelled it each on their
/// own, and the cel thaw would have been the fourth.
int workersFor(int cores, {required int ceiling}) =>
    math.max(1, math.min(cores - 1, math.min(ceiling, workerSeats)));
