//! A frame of an input that comes a piece at a time — the bytes
//! [`super::compress`] writes of it held whole, block for block by the same
//! code.
//!
//! 🚨WHAT IS HELD IS THE WINDOW, NOT THE INPUT. A cel poured past its paper
//! is hundreds of megabytes, and a save held it four times over to press it:
//! 1.84 GB more for a cel of 564 MB (Surface Pro 11, release, 검증 2026-12-26,
//! card `saving-one-big-picture-asks-for-three-to-four-times-its-size`) — on
//! the road memory pressure takes too, a cooling's.

use super::{BLOCK_HEADER, Frame};

/// The room a block is written into: its own size twice and a page. One that
/// codes to its size or more is stored whatever room it had, so past this
/// the room changes nothing of the frame — [`super::compress`]'s blocks have
/// all that is left of its destination.
const fn block_room(block_size: usize) -> usize {
    BLOCK_HEADER + 2 * block_size + 4096
}

/// One frame being written ([`Press::push`]).
pub struct Press {
    frame: Frame,
    /// The end of the input so far: what the blocks to come may reach
    /// ([`Frame::let_go`]), and what no whole block is of yet. Never past
    /// `most` bytes.
    kept: Vec<u8>,
    most: usize,
    /// How much of the input is still to come.
    to_come: usize,
    /// The frame, as far as it is written and not taken ([`Press::take`]).
    written: Vec<u8>,
    room: Vec<u8>,
}

impl Press {
    /// The frame of an input of `size` bytes, or None where there is none
    /// ([`Frame::new`]) or no memory for it.
    pub(crate) fn new(size: usize) -> Option<Self> {
        let frame = Frame::new(size)?;
        // The window twice, so that what is kept of it is moved to the front
        // once a window's worth of input, and not once a block.
        let most = size.min((2 << frame.window_log) + frame.block_size);
        let mut kept = Vec::new();
        kept.try_reserve_exact(most).ok()?;
        let mut room = vec![0; block_room(frame.block_size)];
        let header = frame.header(&mut room)?;
        let written = room[..header].to_vec();
        Some(Press { frame, kept, most, to_come: size, written, room })
    }

    /// The next bytes of the input: how many of the frame are written and
    /// not taken yet, or None, nothing read, when the input has not so many
    /// left.
    pub(crate) fn push(&mut self, mut bytes: &[u8]) -> Option<usize> {
        self.to_come = self.to_come.checked_sub(bytes.len())?;
        while !bytes.is_empty() {
            if self.kept.len() == self.most {
                self.kept.drain(..self.frame.let_go());
            }
            let (now, later) = bytes.split_at(bytes.len().min(self.most - self.kept.len()));
            self.kept.extend_from_slice(now);
            self.write()?;
            bytes = later;
        }
        Some(self.written.len())
    }

    /// Every block that has come whole, written.
    fn write(&mut self) -> Option<()> {
        while let Some(range) = self.frame.next().filter(|range| range.end <= self.kept.len()) {
            let size = self.frame.block(&mut self.room, &self.kept, range)?;
            self.written.extend_from_slice(&self.room[..size]);
        }
        Some(())
    }

    /// The frame, as far as it is written and not taken.
    pub(crate) fn written(&self) -> &[u8] {
        &self.written
    }

    /// Says that is taken.
    pub(crate) fn take(&mut self) {
        self.written.clear();
    }

    /// How much of the input is held, or could be without asking for more.
    #[cfg(test)]
    pub(crate) fn held(&self) -> usize {
        self.kept.capacity()
    }

    /// Whether every byte of the input has come, and with it the whole frame.
    pub(crate) fn whole(&self) -> bool {
        self.frame.next().is_none()
    }
}
