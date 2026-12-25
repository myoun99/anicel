//! A chain's mix (mix.wgsl) — no blur, but kept with them, as it reads and
//! stores a pixel as they do (held.wgsl) —, and how any pass lays what an op
//! of a chain put against what it, or an op before it, was handed
//! ([`laid_against`]).

use super::{Again, Dispatch, GROUP, Hands, LAW_READS, Spends, TileRect, compile, run};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE};
use crate::kernels::shared::room;

/// What a pass that lays reads the op before it by: its own words' place
/// in the uniform and the picture they lay (put.wgsl).
const PUT_WGSL: &str = include_str!("put.wgsl");

#[derive(Clone)]
pub(crate) struct MixPass {
    pipeline: wgpu::ComputePipeline,
    by: wgpu::ComputePipeline,
}

impl MixPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        let entry = |entry| compile(engine, &[PUT_WGSL], include_str!("mix.wgsl"), entry);
        Self { pipeline: entry("mix_run"), by: entry("mix_run_by") }
    }

    /// What `laying` has put against what it has handed, at `mix` of 65535
    /// — at each pixel as much of it as the picture `by` covers it, tiles
    /// over the rectangle, where one is named —: over the whole of it, or
    /// over the tiles `again` says alone, the rest as it holds them
    /// ([`laid_against`]).
    pub(crate) fn run(
        &self,
        engine: &Engine,
        laying: Laying<'_>,
        (mix, by): (u32, Option<&wgpu::Buffer>),
        again: Option<Again<'_>>,
    ) -> Option<Lent> {
        if by.is_some_and(|by| by.size() < Hands::Tiles.bytes(laying.rect)) {
            return fail(format!("the picture a mix goes by holds less than {:?}", laying.rect));
        }
        let pipeline = if by.is_some() { &self.by } else { &self.pipeline };
        laid_against(engine, pipeline, laying, (mix, &[]), by, again)
    }
}

/// A pass that lays what an op put with what was handed by words of its own
/// alone: fx Glow's light (glow.wgsl), which a shadow is laid by too, and
/// a picture under a matte (matte.wgsl).
pub(crate) struct WordsPass {
    pipeline: wgpu::ComputePipeline,
}

impl WordsPass {
    pub(crate) fn glow(engine: &Engine) -> Self {
        Self { pipeline: compile(engine, &[PUT_WGSL], include_str!("glow.wgsl"), "glow_run") }
    }

    pub(crate) fn matte(engine: &Engine) -> Self {
        Self { pipeline: compile(engine, &[PUT_WGSL], include_str!("matte.wgsl"), "matte_run") }
    }

    /// What `laying` has put, laid with what it has handed as `words` say —
    /// the shader's own, one at least. Submits the work; the caller waits.
    pub(crate) fn run(&self, engine: &Engine, laying: Laying<'_>, words: &[u32]) -> Option<Lent> {
        laid_against(engine, &self.pipeline, laying, (words[0], &words[1..]), None, None)
    }
}

/// What a pass lays, over `rect`: what an op `put` against what was
/// `handed`, each as it lies, and how what comes of them is handed on
/// (`to`).
///
/// 🗣️I-226-Q1 (유저 2026-12-16) 「fx 사이 16bit 이상」: what was put is read
/// as the op that put it holds it, whatever the pass hands on. ↩️It was
/// put as the pass hands it on, so at a chain's end — where that is tiles —
/// a blur was rounded to a byte before its mix laid it, and a lens blur
/// laid there otherwise than the same one run apart (till 2026-12-23).
#[derive(Clone, Copy)]
pub(crate) struct Laying<'a> {
    pub(crate) handed: (&'a wgpu::Buffer, Hands),
    pub(crate) put: (&'a wgpu::Buffer, Hands),
    pub(crate) rect: TileRect,
    pub(crate) to: Hands,
}

/// The two laid by `pipeline`, whose own words are `first` and `rest` —
/// put.wgsl has where they lie —, `by` bound beside what was put where a
/// picture is named: over the whole rectangle, or over the tiles `again`
/// says alone, the rest as it holds them. Submits the work; the caller
/// waits.
fn laid_against(
    engine: &Engine,
    pipeline: &wgpu::ComputePipeline,
    Laying { handed: (handed, taken), put: (put, put_as), rect, to }: Laying<'_>,
    (first, rest): (u32, &[u32]),
    by: Option<&wgpu::Buffer>,
    again: Option<Again<'_>>,
) -> Option<Lent> {
    if put.size() < put_as.bytes(rect) {
        return fail(format!("what an op put holds less than {rect:?}"));
    }
    if let Some(again) = again.filter(|again| !again.tiles.lies_in(rect)) {
        return fail(format!("{:?} put again lie past {rect:?}", again.tiles));
    }
    let (tiles, under) = again.map_or((rect, None), |again| (again.tiles, again.under));
    // Its first pixel's place among the rectangle's.
    let from = [tiles.x0 - rect.x0, tiles.y0 - rect.y0].map(|tiles| tiles as u32 * TILE);
    let mut words = vec![first, from[0], from[1], u32::from(put_as == Hands::Tiles)];
    words.extend(rest);
    words.resize(words.len().next_multiple_of(4), 0);
    let per_tile = TILE / GROUP;
    let dispatch = Dispatch {
        from: taken.held(rect),
        to: to.held(rect),
        words,
        groups: (tiles.columns * per_tile, tiles.rows * per_tile),
        spends: Spends::square(LAW_READS),
    };
    let more: Vec<&wgpu::Buffer> = [put].into_iter().chain(by).collect();
    let room = room(engine);
    run(engine, pipeline, (handed, rect, [taken, to]), (0, room), &[dispatch], (&more, under))
}
