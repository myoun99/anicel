//! A chain's colour matrix where a blur hands it a plane or it hands one
//! to a blur (colour.wgsl) — no blur, but kept with them, as it reads and
//! stores a pixel as they do (held.wgsl).

use super::{Dispatch, GROUP, Hands, TileRect, compile, run};
use crate::device::Engine;
use crate::kernels::composite::{Lent, TILE};
use crate::kernels::effects::{MATRIX_WGSL, MATRIX_WORDS};
use crate::kernels::shared::room;

pub(crate) struct ColourPass {
    pipeline: wgpu::ComputePipeline,
}

impl ColourPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        let own = include_str!("colour.wgsl");
        Self {
            pipeline: compile(engine, &[MATRIX_WGSL], own, "colour_run"),
        }
    }

    /// `matrix` (`effects::matrix_words`) over what is handed in over
    /// `rect` (`hands[0]`), handed on as `hands[1]` says. Submits the
    /// work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        matrix: &[u32; MATRIX_WORDS],
    ) -> Option<Lent> {
        let per_tile = TILE / GROUP;
        let dispatch = Dispatch {
            from: hands[0].held(rect),
            to: hands[1].held(rect),
            words: matrix.to_vec(),
            groups: (rect.columns * per_tile, rect.rows * per_tile),
        };
        let room = room(engine);
        run(engine, &self.pipeline, (tiles, rect, hands), (0, room), &[dispatch], (None, None))
    }
}
