//! fx Glow's light laid with the picture it comes of (glow.wgsl) — no blur,
//! but kept with them, as it reads and stores a pixel as they do
//! (held.wgsl).

use super::compile;
use super::mix::{Laying, PUT_WGSL, laid_against};
use crate::device::Engine;
use crate::kernels::composite::Lent;
use crate::kernels::effects::GLOW_WORDS;

pub(crate) struct GlowPass {
    pipeline: wgpu::ComputePipeline,
}

impl GlowPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self { pipeline: compile(engine, &[PUT_WGSL], include_str!("glow.wgsl"), "glow_run") }
    }

    /// The light `laying` has put, laid as `glow` says (`glow_words`) with
    /// the picture it has handed. Submits the work; the caller waits.
    pub(crate) fn run(&self, engine: &Engine, laying: Laying<'_>, glow: &[u32; GLOW_WORDS]) -> Option<Lent> {
        laid_against(engine, &self.pipeline, laying, (glow[0], &glow[1..]), None, None)
    }
}
