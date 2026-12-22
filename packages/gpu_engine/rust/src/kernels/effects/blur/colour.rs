//! A chain's colour matrix where a blur hands it a plane or it hands one
//! to a blur, and its colour changes wherever they stand (colour.wgsl) —
//! no blur, but kept with them, as it reads and stores a pixel as they do
//! (held.wgsl).

use super::{Dispatch, GROUP, Hands, TileRect, compile, run};
use crate::device::Engine;
use crate::kernels::composite::{Lent, TILE};
use crate::kernels::effects::{CHANGE_WGSL, CHANGE_WORDS, MATRIX_WGSL, MATRIX_WORDS};
use crate::kernels::shared::room;

/// What a pass makes of each pixel's colour.
#[derive(Clone, Copy)]
pub(crate) enum Colour<'a> {
    /// A colour matrix's words (`effects::matrix_words`).
    Matrix(&'a [u32; MATRIX_WORDS]),
    /// A colour change's (`effects::change_words`).
    Change(&'a [u32; CHANGE_WORDS]),
}

pub(crate) struct ColourPass {
    matrix: wgpu::ComputePipeline,
    change: wgpu::ComputePipeline,
}

impl ColourPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        let entry = |entry| compile(engine, &[MATRIX_WGSL, CHANGE_WGSL], include_str!("colour.wgsl"), entry);
        Self { matrix: entry("matrix_run"), change: entry("change_run") }
    }

    /// `colour` over what is handed in over `rect` (`hands[0]`), handed on
    /// as `hands[1]` says. Submits the work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        colour: Colour<'_>,
    ) -> Option<Lent> {
        let per_tile = TILE / GROUP;
        let (pipeline, mut words) = match colour {
            Colour::Matrix(words) => (&self.matrix, words.to_vec()),
            Colour::Change(words) => (&self.change, words.to_vec()),
        };
        words.resize(MATRIX_WORDS, 0);
        let dispatch = Dispatch {
            from: hands[0].held(rect),
            to: hands[1].held(rect),
            words,
            groups: (rect.columns * per_tile, rect.rows * per_tile),
        };
        let room = room(engine);
        run(engine, pipeline, (tiles, rect, hands), (0, room), &[dispatch], (&[], None))
    }
}
