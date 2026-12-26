//! A frame decompressed a stretch at a time: the bytes
//! [`crate::decompress`] answers whole, block for block by the same code,
//! into a buffer of the caller's that need not hold them all.
//!
//! 🚨WHAT MUST BE HELD IS THE WINDOW, NOT WHAT THE FRAME HOLDS. A cel poured
//! past its paper is hundreds of megabytes, nearly all of it tiles of one
//! colour, which their readers keep no byte of: decompressed whole first, a
//! cel of 1,225 MB asked for all of them to be opened (the Surface, 저장 and
//! 검증 2026-12-26, card `opening-one-big-picture-asks-for-twice-its-size`).
//!
//! ⛔The buffer is the caller's, so that what it keeps of a stretch can stay
//! where it came to lie. ↩️It was this one's own first, each tile copied out
//! of it: 🔬a cel of 135 inked tiles took 8.6 ms so where it takes 2.8 whole
//! (the Surface, 2026-12-26).

use crate::Corrupt;
use crate::frame::{BLOCK_SIZE_MAX, Decoded, Frame};
use crate::frame_header::UNKNOWN;

/// The furthest a frame read so may reach back: twice what
/// [`crate::compress`] writes at the most, so one that says it reaches back
/// over all it holds does not have its reader hold all of it.
const WINDOW_MAX: usize = 8 << 20;

/// One frame being decompressed.
pub struct Unpress {
    src: Vec<u8>,
    /// Where in `src` the next block lies.
    at: usize,
    frame: Frame,
    /// How far back a block may reach.
    window: usize,
    /// How much of what the frame holds is decoded, and how much is still
    /// to come.
    done: usize,
    to_come: usize,
    /// The last block was decoded.
    ended: bool,
}

impl Unpress {
    /// The frame `src` is — or None where it does not begin as one, or as
    /// one this reads: of a stated size, reaching back no further than
    /// [`WINDOW_MAX`], and with no checksum, which is over all it holds at
    /// once. Every frame [`crate::compress`] writes is one.
    pub(crate) fn new(src: &[u8]) -> Option<Self> {
        let (frame, header, at) = Frame::begin(src).ok()?;
        if header.content_size == UNKNOWN || header.checksum {
            return None;
        }
        let to_come = usize::try_from(header.content_size).ok()?;
        let window = usize::try_from(header.window_size).ok()?.min(to_come);
        if window > WINDOW_MAX {
            return None;
        }
        Some(Unpress { src: src.to_vec(), at, frame, window, done: 0, to_come, ended: false })
    }

    /// How much of what the frame holds is still to be decompressed.
    pub(crate) fn left(&self) -> usize {
        self.to_come
    }

    /// The room a buffer has that `count` bytes not read yet are had in, one
    /// after another ([`Self::fill`]).
    pub(crate) fn room_for(&self, count: usize) -> usize {
        (self.done + self.to_come).min((self.window + BLOCK_SIZE_MAX).saturating_add(count))
    }

    /// Decompresses on into `out`, whose bytes as far as `have` are as the
    /// last call left them, those before `read` read: what is read and no
    /// block may reach makes room, and `out` is filled till it has none for
    /// a block or the frame ends. `read` and `have` are where the same are
    /// now.
    pub(crate) fn fill(&mut self, out: &mut [u8], read: &mut usize, have: &mut usize) -> Result<(), Corrupt> {
        if *read > *have || *have > out.len() || *have < self.window.min(self.done) {
            return Err(Corrupt);
        }
        let gone = (*read).min(have.saturating_sub(self.window));
        out.copy_within(gone..*have, 0);
        *read -= gone;
        *have -= gone;
        while !self.ended && out.len() - *have >= self.to_come.min(BLOCK_SIZE_MAX) {
            // No further than the frame says it holds: a block that would
            // run past it is refused as one past its destination is.
            let end = out.len().min(*have + self.to_come);
            let Decoded { written, taken, last } = self.frame.next(&mut out[..end], *have, &self.src[self.at..])?;
            self.at += taken;
            *have += written;
            self.done += written;
            self.to_come -= written;
            self.ended = last;
            if last && self.to_come > 0 {
                return Err(Corrupt);
            }
        }
        Ok(())
    }

    /// Whether all the frame holds was decompressed, and the frame is all
    /// of `src`.
    pub(crate) fn whole(&self) -> bool {
        self.ended && self.at == self.src.len()
    }
}

#[cfg(test)]
mod tests;
