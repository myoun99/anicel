//! A frame the export makes of its ground and the pictures over it
//! (gpu-export-path ①⑵): a film's frame — its floor, a stage's apron, the
//! cut's picture, a track's veils — or the ground alone, for more to be
//! laid over (`lay.rs`). `stack.wgsl` has the pass, `laid_over.wgsl` the
//! law.

use std::sync::OnceLock;

use super::{Dispatch, Lay, Picture, Plane, Shown, over_bands};
use crate::device::Engine;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::shared::{
    ISQRT_WGSL, PREMULTIPLY_WGSL, TILE_WGSL, buffer_holds, kept_or_made, pipeline_with, room,
};

/// The most pictures the pass lays: a film's frame is a stage's apron, its
/// picture and its veils. With the frame they are four bindings, what the
/// least of devices gives a pass.
const A_PASS: usize = 3;

/// The pass that makes a frame of its ground and what lies over it.
pub(crate) struct Stack {
    pipeline: OnceLock<wgpu::ComputePipeline>,
}

impl Stack {
    pub(crate) const fn new() -> Self {
        Self { pipeline: OnceLock::new() }
    }

    /// Compiles the pass, so no frame waits for it.
    pub(super) fn warm(&self, engine: &Engine) {
        self.pipeline(engine);
    }

    fn pipeline(&self, engine: &Engine) -> &wgpu::ComputePipeline {
        kept_or_made(&self.pipeline, || {
            let sources = [
                TILE_WGSL,
                PREMULTIPLY_WGSL,
                ISQRT_WGSL,
                BLEND_WGSL,
                include_str!("laid_over.wgsl"),
                include_str!("stack.wgsl"),
            ];
            pipeline_with(engine, &sources, "stack_pass", &[])
        })
    }

    /// A frame of `picture`: `ground` — straight, red the low byte; an alpha
    /// of 0 leaves it clear — and `laid` over it, bottom up, each at its
    /// strength of 65535, and the work submitted. What is past the pictures
    /// a pass lays goes over it by `lay`. None, with why, unless each is
    /// the frame's size.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        lay: &Lay,
        picture: Picture,
        ground: u32,
        laid: &[(&Shown, u16)],
    ) -> Option<Shown> {
        let (first, rest) = laid.split_at(laid.len().min(A_PASS));
        let frame = self.made_by(engine, picture, ground, first, room(engine))?;
        for &(over, strength) in rest {
            over.is_all_of(picture)?;
            lay.run(engine, &frame, (over, (0, 0)), strength, None, None)?;
        }
        Some(frame)
    }

    /// [`Self::run`] of no more than a pass lays, each pass binding no more
    /// than `room` bytes of a plane — a test's fewer than the device's, to
    /// see a frame made a band of rows at a time.
    pub(super) fn made_by(
        &self,
        engine: &Engine,
        picture: Picture,
        ground: u32,
        laid: &[(&Shown, u16)],
        room: u64,
    ) -> Option<Shown> {
        picture.check()?;
        for (over, _) in laid {
            over.is_all_of(picture)?;
        }
        let bytes = picture.pixels() * 4;
        buffer_holds(engine, bytes)?;
        let Picture { width, height } = picture;
        // Every word of it is put here, over what its last holder left.
        let frame = Shown::made(engine.exported.of_a_frame(engine, bytes), picture);
        let words = picture.rows_words();
        let plane = |at: usize| laid.get(at).map(|(over, _)| Plane { rows: over.rows.buffer(), words: &words });
        let strength = |at: usize| laid.get(at).map_or(0, |&(_, strength)| u32::from(strength));
        over_bands(
            engine,
            self.pipeline(engine),
            (Dispatch { rows: 0..height, unit: 1, across: width.div_ceil(64) }, room),
            [
                (1, plane(0)),
                (2, plane(1)),
                (3, plane(2)),
                (4, Some(Plane { rows: frame.rows.buffer(), words: &words })),
            ],
            &[],
            |band, bases| {
                let [lowest, middle, highest, frame] = bases.map(|base| base as u32);
                let laid = laid.len() as u32;
                vec![
                    width,
                    band.start,
                    ground,
                    laid,
                    strength(0),
                    strength(1),
                    strength(2),
                    frame,
                    lowest,
                    middle,
                    highest,
                    0,
                ]
            },
        )?;
        Some(frame)
    }
}
