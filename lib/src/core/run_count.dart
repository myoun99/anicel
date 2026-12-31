/// The run's one count: what makes an id minted in this run one no other
/// holds — for every project open in it (I-7), and for what an undo hands
/// back (card `undone-paste-reuses-ids`, 2026-09-26).
///
/// Here, beneath the models, because a drawing's id IS a number of it
/// (`FrameId`, 12-03) and a model reading one from a file has to move the
/// count past it ([countedPast]) — a reader the services' mint
/// (`run_id_mint.dart`) sits above.
///
/// ⛔COUNTED ON THE RUN'S ISOLATE ONLY. A worker's statics are its own and
/// its count starts again from nothing, so a drawing minted there would
/// wear a number the project already holds. Every mint is on it today
/// (12-03: a .clip's, a .psd's and a .tvpp's import plan after their reads
/// came back); a read on a worker hands its highest back ([countedSoFar])
/// for the run's isolate to count past.
library;

/// The next number of the run.
int countInRun() => _counted += 1;

/// [count], read from a file: the run counts past it from here on, so no
/// id minted after it can be it. Answers [count].
int countedPast(int count) {
  if (count > _counted) {
    _counted = count;
  }
  return count;
}

/// The highest number this isolate has counted or read — what a read on a
/// worker hands back for the run's isolate to count past.
int countedSoFar() => _counted;

int _counted = 0;

/// The next number of the run among those WITHIN [whole], told apart inside
/// it and no further: a cel's layers' (`CelLayer.number`), each cel's from 1
/// on.
///
/// 🚨GIVEN ONCE, AS AN ID IS ([countInRun]). A layer undone, taken out, or
/// gone from its cel with a link leaves its number to nobody while the
/// session keeps what it held for the undo. ↩️Three things knew the numbers
/// — the cel, by a count it lost as its layers were another's; the hands'
/// own memory, of this session's alone; and the store, of drawn ones alone
/// — and a new layer was laid over the picture, or the blank, of one an
/// undo then brought back (상담 2026-12-31, card
/// a-picture-written-over-is-kept-for-the-undo).
int countInRunWithin(Object whole) =>
    _countedWithin[whole] = (_countedWithin[whole] ?? 0) + 1;

/// [count] is one of [whole]'s: the run counts past it within that one
/// ([countInRunWithin]).
void countedPastWithin(Object whole, int count) {
  if (count > (_countedWithin[whole] ?? 0)) {
    _countedWithin[whole] = count;
  }
}

/// The highest number of each whole this isolate has counted or read within
/// — a worker's to hand back, as [countedSoFar] is.
Map<Object, int> countedSoFarWithin() => _countedWithin;

final Map<Object, int> _countedWithin = {};
