//! A chain's mix (mix.wgsl) — no blur, but kept with them, as it reads and
//! stores a pixel as they do (held.wgsl).

use super::{Dispatch, GROUP, Hands, TileRect, compile, run};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE};
use crate::kernels::shared::room;

#[derive(Clone)]
pub(crate) struct MixPass {
    pipeline: wgpu::ComputePipeline,
}

impl MixPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self {
            pipeline: compile(engine, &[], include_str!("mix.wgsl"), "mix_run"),
        }
    }

    /// `put` — what an op put over `rect`, laid out as `hands[1]` says —
    /// laid against what was `handed` over it (`hands[0]`) at `mix` of
    /// 65535, handed on as `hands[1]` says. Submits the work; the caller
    /// waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (handed, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        put: &wgpu::Buffer,
        mix: u32,
    ) -> Option<Lent> {
        if put.size() < hands[1].bytes(rect) {
            return fail(format!("what an op put holds less than {rect:?}"));
        }
        let per_tile = TILE / GROUP;
        let dispatch = Dispatch {
            from: hands[0].held(rect),
            to: hands[1].held(rect),
            words: vec![mix, 0, 0, 0],
            groups: (rect.columns * per_tile, rect.rows * per_tile),
        };
        let room = room(engine);
        run(engine, &self.pipeline, (handed, rect, hands), (0, room), &[dispatch], Some(put))
    }
}
