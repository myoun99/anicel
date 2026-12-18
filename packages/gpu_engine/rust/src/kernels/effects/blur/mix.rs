//! A chain's mix (mix.wgsl) — no blur, but kept with them, as it reads and
//! stores a pixel as they do (held.wgsl).

use super::{Again, Dispatch, GROUP, Hands, TileRect, compile, run};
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
    /// 65535, handed on as `hands[1]` says: over the whole rectangle, or
    /// over the tiles `again` says alone, the rest as it holds them.
    /// Submits the work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (handed, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        put: &wgpu::Buffer,
        mix: u32,
        again: Option<Again<'_>>,
    ) -> Option<Lent> {
        if put.size() < hands[1].bytes(rect) {
            return fail(format!("what an op put holds less than {rect:?}"));
        }
        if let Some(again) = again.filter(|again| !again.tiles.lies_in(rect)) {
            return fail(format!("{:?} put again lie past {rect:?}", again.tiles));
        }
        let (tiles, under) = again.map_or((rect, None), |again| (again.tiles, again.under));
        // Its first pixel's place among the rectangle's.
        let from = [tiles.x0 - rect.x0, tiles.y0 - rect.y0].map(|tiles| tiles as u32 * TILE);
        let per_tile = TILE / GROUP;
        let dispatch = Dispatch {
            from: hands[0].held(rect),
            to: hands[1].held(rect),
            words: vec![mix, from[0], from[1], 0],
            groups: (tiles.columns * per_tile, tiles.rows * per_tile),
        };
        let room = room(engine);
        run(engine, &self.pipeline, (handed, rect, hands), (0, room), &[dispatch], (Some(put), under))
    }
}
