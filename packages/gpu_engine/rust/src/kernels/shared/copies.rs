//! Copies of one buffer's bytes to another's, those that go on where the
//! one before them ended encoded as one. `one_copy_in_runs.rs` keeps it the
//! one place a kernel copies a buffer's bytes tile after tile.

/// A copy of `bytes` bytes: off `from`'s buffer at its offset, into
/// `into`'s at its.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Copied<B> {
    pub(crate) from: (B, u64),
    pub(crate) into: (B, u64),
    pub(crate) bytes: u64,
}

impl<B: PartialEq> Copied<B> {
    /// Whether `next` goes on where this one ends, off the same buffer and
    /// into the same: the two are one copy of the bytes of both.
    fn goes_on_as(&self, next: &Self) -> bool {
        self.from.0 == next.from.0
            && self.into.0 == next.into.0
            && self.from.1 + self.bytes == next.from.1
            && self.into.1 + self.bytes == next.into.1
    }
}

/// `copies` in their order, each that goes on where the one before it
/// ended one with it: the same bytes to the same places, in fewer copies.
/// One that goes back, or leaves a gap on either side, begins the next.
pub(crate) fn in_runs<B: PartialEq>(copies: impl IntoIterator<Item = Copied<B>>) -> Vec<Copied<B>> {
    let mut runs: Vec<Copied<B>> = Vec::new();
    for next in copies {
        match runs.last_mut() {
            Some(run) if run.goes_on_as(&next) => run.bytes += next.bytes,
            Some(_) | None => runs.push(next),
        }
    }
    runs
}

/// Encodes `copies` on `encoder`, in runs ([`in_runs`]).
///
/// 🚨WHY IN RUNS (card a-transform-drag-over-folder-rows-draws-a-frame-in-a-
/// third-of-a-second ③, 2026-12-02): a tile was a call of its own, and a
/// call is wgpu's checks and its books of both buffers whatever it copies.
/// 🔬S5_BA cut 352, three rows under a box dragged 20 steps (메인 PC 테스트
/// VM): a step's landing put 165 to 229 tiles, a call each, and puts
/// them in 16 to 31 copies — the tiles made lie side by side but for those
/// that took no slot, and their places are handed out side by side
/// (`Pool::fresh_on_a_page`). Every copy the run asked of the five sites
/// — its opening, its reads and its folds, whose tiles' words lie apart,
/// among them —: 49,820, in 23,301.
pub(crate) fn copied<'a>(encoder: &mut wgpu::CommandEncoder, copies: impl IntoIterator<Item = Copied<&'a wgpu::Buffer>>) {
    for run in in_runs(copies) {
        encoder.copy_buffer_to_buffer(run.from.0, run.from.1, run.into.0, run.into.1, run.bytes);
    }
}

#[cfg(test)]
mod tests {
    use super::{Copied, in_runs};

    /// A copy of 8 bytes off buffer `from.0` into buffer `into.0`.
    fn eight(from: (u8, u64), into: (u8, u64)) -> Copied<u8> {
        Copied { from, into, bytes: 8 }
    }

    #[test]
    fn copies_that_go_on_on_both_sides_are_one() {
        let runs = in_runs([eight((0, 16), (1, 40)), eight((0, 24), (1, 48)), eight((0, 32), (1, 56))]);
        assert_eq!(runs, [Copied { from: (0, 16), into: (1, 40), bytes: 24 }]);
    }

    #[test]
    fn a_gap_where_it_is_read_or_where_it_is_written_begins_the_next() {
        // Read on from the last, written past a gap: tiles with one that
        // took no slot between them lie so in what was made.
        let written_past = [eight((0, 0), (1, 0)), eight((0, 8), (1, 16))];
        assert_eq!(in_runs(written_past), written_past);
        // Written on from the last, read past a gap: a tile not inked
        // between two that are.
        let read_past = [eight((0, 0), (1, 0)), eight((0, 16), (1, 8))];
        assert_eq!(in_runs(read_past), read_past);
    }

    #[test]
    fn a_copy_that_goes_back_begins_the_next() {
        // The places of slots let go are handed out the last first.
        let back = [eight((0, 0), (1, 16)), eight((0, 8), (1, 8))];
        assert_eq!(in_runs(back), back);
        let read_back = [eight((0, 8), (1, 0)), eight((0, 0), (1, 8))];
        assert_eq!(in_runs(read_back), read_back);
    }

    #[test]
    fn another_buffer_on_either_side_begins_the_next() {
        // Where it would go on by its offsets alone.
        let off_another = [eight((0, 0), (1, 0)), eight((2, 8), (1, 8))];
        assert_eq!(in_runs(off_another), off_another);
        let into_another = [eight((0, 0), (1, 0)), eight((0, 8), (2, 8))];
        assert_eq!(in_runs(into_another), into_another);
    }

    #[test]
    fn a_run_goes_on_by_what_it_holds_so_far_and_the_next_begins_whole() {
        // Copies of sizes of their own: the third goes on where the first
        // two end, the fourth where nothing does, the fifth on from it.
        let copies = [
            Copied { from: (0, 0), into: (1, 100), bytes: 4 },
            Copied { from: (0, 4), into: (1, 104), bytes: 12 },
            Copied { from: (0, 16), into: (1, 116), bytes: 8 },
            Copied { from: (0, 40), into: (1, 0), bytes: 8 },
            Copied { from: (0, 48), into: (1, 8), bytes: 4 },
        ];
        let runs = [
            Copied { from: (0, 0), into: (1, 100), bytes: 24 },
            Copied { from: (0, 40), into: (1, 0), bytes: 12 },
        ];
        assert_eq!(in_runs(copies), runs);
        assert_eq!(in_runs(std::iter::empty::<Copied<u8>>()), []);
    }
}
