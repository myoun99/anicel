//! The export's conversions before the readback (gpu-export-path ①, 저장):
//! a frame as the screen shows it, turned on the GPU into the bytes its
//! writer takes, so fewer cross to the CPU — the readback was the largest
//! single cost (960×540: 27 ms against the encoder's 5.5).
//!
//! - `nv12` — a movie's frame for its encoder (①a).
//! - `over_ground` — a still's frame over its format's background, for the
//!   writers that keep no alpha (①b).
//! - `clear` — a GIF's clear pixels, a bit each; its colours are
//!   `over_ground`'s with the alpha cut (①c).
//! - `opaque` — whether a frame is opaque, so its PDF picture goes without
//!   alpha (①d).
//! - `lay` — a picture laid over a frame the export makes (①⑵).
//! - `png` — a PNG's rows under their filters, from the frame's RGBA or
//!   from `over_ground`'s RGB (①e).
//! - `shot` — a frame the export makes of what a surface shows, over its
//!   ground (①⑵).
//! - `stack` — a frame the export makes of its ground and pictures over it,
//!   so a film's frame is made on the engine and read back once (①⑵).
//! - `straight` — a frame straight, for the writers that keep its alpha
//!   (①⑶).
//!
//! Each kernel reads its picture through three reads — straight,
//! premultiplied, its alpha — that `frame_shown.wgsl` gives on a frame as
//! the screen shows it ([`Shown`]), and runs over it a band of rows at a
//! time ([`convert`]).
//!
//! ↩️Till 2026-11-17 a pass read a run's output tiles too (`frame.wgsl`,
//! now the plug-ins'), each conversion a call for either: no call of the
//! app's reached the tiles' after 4f10d408f, and they went (card
//! the-export-s-tile-entries-have-no-caller).

pub(crate) mod abi;
mod clear;
mod lay;
mod nv12;
mod opaque;
mod over_ground;
mod png;
mod shot;
mod stack;
mod straight;
#[cfg(test)]
mod png_cost;
#[cfg(test)]
mod tests;
#[cfg(test)]
mod shown_tests;
#[cfg(test)]
mod lay_tests;
#[cfg(test)]
mod shot_tests;
#[cfg(test)]
mod stack_tests;

pub(crate) use clear::Clear;
pub(crate) use lay::{Cover, Lay};
pub(crate) use nv12::{Nv12, Nv12Shape};
pub(crate) use opaque::Opaque;
pub(crate) use over_ground::OverGround;
pub(crate) use png::PngFilter;
pub(crate) use shot::Shot;
pub(crate) use stack::Stack;
pub(crate) use straight::Straight;

use std::cell::LazyCell;
use std::ops::Range;
use std::sync::OnceLock;

use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE};
use crate::kernels::shared::{
    Encoded, PREMULTIPLY_WGSL, TILE_WGSL, bands, buffer_holds, encode, fits, flat, kept_or_made, pipeline_with,
    plane, room, whole, words_bound, words_buffer,
};

/// The three reads on a frame as the screen shows it.
const FRAME_SHOWN_WGSL: &str = include_str!("frame_shown.wgsl");

/// A frame as the screen shows it, for the export's passes
/// (gpu-export-path ①⑴): its pixels in rows with nothing between —
/// premultiplied RGBA, red the low byte —, so the file a frame makes is
/// the picture the canvas shows and only what a writer takes crosses to
/// the CPU.
///
/// ↩️It was a surface's texels copied too, as the surface lay — BGRA on the
/// app's platforms, a copy's rows 256 bytes apart — till the export made
/// its frame of a shot in the pass that reads the surface (`shot.rs`,
/// 2026-12-30), and every pass had a pipeline for either.
pub struct Shown {
    /// One of the engine's spares, the frame's till it is let go of
    /// (`Engine::exported`) — or its own, where the app handed its pixels.
    rows: Lent,
    width: u32,
    height: u32,
    /// Whether the export made it, to be read back as it lies
    /// ([`Shown::laid_rows`]).
    made: bool,
}

impl Shown {
    /// The words of the frame that `pixels` of `picture` — counted row
    /// after row across it — lie on: its rows between. None for none.
    fn words(&self, picture: Picture, pixels: Range<u64>) -> Range<u64> {
        if pixels.is_empty() {
            return 0..0;
        }
        let width = u64::from(picture.width);
        let word = |at: u64| at / width * u64::from(self.width) + at % width;
        word(pixels.start)..word(pixels.end - 1) + 1
    }

    /// None, with why, unless the frame holds `picture`.
    fn holds(&self, picture: Picture) -> Option<()> {
        if picture.width > self.width || picture.height > self.height {
            return fail(format!(
                "a {}x{} picture is not in a {}x{} frame",
                picture.width, picture.height, self.width, self.height
            ));
        }
        Some(())
    }

    /// None, with why, unless the frame is `picture` and no more.
    fn is_all_of(&self, picture: Picture) -> Option<()> {
        if (self.width, self.height) != (picture.width, picture.height) {
            return fail(format!(
                "a {}x{} picture is not a {}x{} frame's",
                self.width, self.height, picture.width, picture.height
            ));
        }
        Some(())
    }
}

/// The pipeline of a pass that reads a frame: compiled ahead for the frames
/// the app hands it ([`Self::warm`]), and where one is first asked till
/// then.
struct FramePass {
    own: &'static [&'static str],
    entry: &'static str,
    made: OnceLock<wgpu::ComputePipeline>,
}

impl FramePass {
    const fn new(own: &'static [&'static str], entry: &'static str) -> Self {
        Self { own, entry, made: OnceLock::new() }
    }

    /// Compiles it, so no frame the app hands it waits for that.
    fn warm(&self, engine: &Engine) {
        self.pipeline(engine);
    }

    fn pipeline(&self, engine: &Engine) -> &wgpu::ComputePipeline {
        kept_or_made(&self.made, || {
            let sources = [&[TILE_WGSL, PREMULTIPLY_WGSL, FRAME_SHOWN_WGSL], self.own].concat();
            pipeline_with(engine, &sources, self.entry, &[])
        })
    }
}

/// A picture in the frame, from its top-left pixel.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Picture {
    pub(crate) width: u32,
    pub(crate) height: u32,
}

impl Picture {
    /// The frame's tiles a row and its rows of tiles.
    fn tiles(&self) -> (u32, u32) {
        (self.width.div_ceil(TILE), self.height.div_ceil(TILE))
    }

    fn pixels(&self) -> u64 {
        u64::from(self.width) * u64::from(self.height)
    }

    /// The words the rows of a band lie on, in a frame of it: a word a
    /// pixel, row after row with nothing between.
    fn rows_words(&self) -> impl Fn(&Range<u32>) -> Range<u64> + use<> {
        let width = u64::from(self.width);
        move |band| u64::from(band.start) * width..u64::from(band.end) * width
    }

    fn check(&self) -> Option<()> {
        let Self { width, height } = *self;
        if width == 0 || height == 0 {
            return fail(format!("a picture is not empty, not {width}x{height}"));
        }
        Some(())
    }
}

/// A plane of `bytes` for a pass to put in, bound a band at a time
/// ([`convert`]) — one of the engine's spares (`Engine::exported`): no
/// fewer bytes than asked, holding what its last holder left. None, with
/// why, where the device makes no buffer of it.
///
/// 🚨SO A PASS PUTS EVERY WORD OF THE BYTES IT ASKED, the filling past a
/// picture's last pixel and between its rows among them: one it left would
/// be the last frame's.
fn out_plane(engine: &Engine, bytes: u64) -> Option<Lent> {
    buffer_holds(engine, bytes)?;
    Some(engine.exported.of_a_frame(engine, bytes))
}

/// How a pass's invocations run: their rows, the rows a workgroup takes,
/// and its workgroups across.
struct Dispatch {
    rows: Range<u32>,
    unit: u32,
    across: u32,
}

/// A plane a pass reads or puts: its buffer, and the words of it the rows
/// of a band lie on.
struct Plane<'a> {
    rows: &'a wgpu::Buffer,
    words: &'a dyn Fn(&Range<u32>) -> Range<u64>,
}

/// Runs `pipeline` over its rows and submits the work, its caller waiting
/// for none of it. Binding 0 is its params, and each of `planes` lies at
/// the binding it names — one there is none of, which the pass does not
/// read, is bound a word of nothing — beside `more`, bound whole. The rows
/// run in bands ([`bands`]), each binding of the planes only the words its
/// rows lie on, no more than `room` bytes of any, and handed `params` of
/// its rows and of the word each plane's binding begins on. None, with why,
/// where one workgroup's rows do not fit a binding, or a band's workgroups
/// a dispatch.
///
/// 🚨A PASS BINDS THE ROWS IT READS AND PUTS, NOT ITS PLANES WHOLE (board
/// conversions-bind-a-frame-past-the-device-limit, the-engine-binds-a-
/// plane-past-the-device-limit, 2026-11-17): a frame of the user's canvas,
/// 7751×4396, is 136 MB — past the 128 MiB a binding holds on lavapipe, the
/// least a Vulkan device may hold.
///
/// ↩️The conversions, the lay and the shot each ran their bands
/// (2026-12-30).
#[track_caller]
fn over_bands<const N: usize>(
    engine: &Engine,
    pipeline: &wgpu::ComputePipeline,
    (Dispatch { rows, unit, across }, room): (Dispatch, u64),
    planes: [(u32, Option<Plane>); N],
    more: &[wgpu::BindGroupEntry],
    params: impl Fn(&Range<u32>, [u64; N]) -> Vec<u32>,
) -> Option<()> {
    let step = u64::from(engine.device().limits().min_storage_buffer_offset_alignment);
    let bands = bands(rows, unit, (room, step), |band| {
        planes.iter().filter_map(|(_, plane)| Some((plane.as_ref()?.words)(&band))).collect()
    })?;
    let groups = |band: &Range<u32>| (across, (band.end - band.start).div_ceil(unit));
    fits(engine, &[], bands.iter().map(groups))?;
    // No band reads or puts nothing (mutant V21, 11-17): rows past a
    // picture's pixels add no word to a plane, so `bands` keeps them in the
    // band before them, and the first band begins on the picture's first.
    let nothing = LazyCell::new(|| plane(engine, "export nothing", 4));
    let mut uniforms = Vec::new();
    let mut bound = Vec::new();
    for band in &bands {
        let given = planes.each_ref().map(|(_, plane)| {
            plane.as_ref().map_or_else(
                || (nothing.as_entire_binding(), 0),
                |plane| words_bound(plane.rows, (plane.words)(band), step),
            )
        });
        let words = params(band, given.each_ref().map(|&(_, base)| base));
        uniforms.push(words_buffer(engine, "export params", &words, wgpu::BufferUsages::UNIFORM));
        bound.push(given);
    }
    let passes: Vec<Encoded> = uniforms
        .iter()
        .zip(bound)
        .zip(&bands)
        .map(|((uniform, given), band)| {
            let mut entries = whole(&[(0, uniform)]);
            entries.extend(more.iter().cloned());
            let at = planes.iter().map(|&(binding, _)| binding);
            entries.extend(at.zip(given).map(|(binding, (resource, _))| wgpu::BindGroupEntry { binding, resource }));
            Encoded { pipeline, bound: entries, groups: flat(groups(band)) }
        })
        .collect();
    encode(engine, &passes);
    Some(())
}

/// Runs a conversion's `pipeline` ([`over_bands`]): 1 is the plane it reads
/// — a frame, or bytes that lie packed — and 2 the plane it puts, each band
/// binding of the two the words `words` names for its rows and handed
/// `params` of its first row and the words its two bindings begin on.
fn convert(
    engine: &Engine,
    pipeline: &wgpu::ComputePipeline,
    (read, out): (&wgpu::Buffer, &wgpu::Buffer),
    dispatch: Dispatch,
    words: impl Fn(Range<u32>) -> [Range<u64>; 2],
    params: impl Fn(u32, [u64; 2]) -> Vec<u32>,
) -> Option<()> {
    let of = |at: usize| {
        let words = &words;
        move |band: &Range<u32>| words(band.clone())[at].clone()
    };
    let planes = [
        (1, Some(Plane { rows: read, words: &of(0) })),
        (2, Some(Plane { rows: out, words: &of(1) })),
    ];
    over_bands(engine, pipeline, (dispatch, room(engine)), planes, &[], |band, bases| params(band.start, bases))
}
