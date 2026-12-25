//! A chain's laws that the picture of another row of the cut tells: what a
//! pixel is by a number of the row's pixel that lies there — where it is
//! read from, or how much of it is left. No blur, but kept with them as a
//! colour is (colour.rs), whose pass runs these too.
//!
//! A law more is its kernel's file, a variant of [`Told`], how the app names
//! it ([`Told::named`]) and what of its file it runs ([`KERNELS`]).

use super::colour::{Makes, ROUND_WGSL, kernel, put_by};
use super::{Hands, TileRect};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::effects::{CHANNEL_WGSL, HEXCONE_WGSL};
use crate::kernels::shared::{LUMA_WGSL, WIDE_WGSL};

/// The words of each law: the paper's left, top, right and bottom, and its
/// own.
const DISPLACED_WORDS: usize = 9;
const MATTED_WORDS: usize = 10;
/// How many numbers a pixel has a name for (channel.wgsl).
const CHANNELS: u32 = 10;
/// What one pixel of the most it moves a pixel is in a displacement's words:
/// 2^32 of a 65535th.
const A_PIXEL: u32 = 65537;

/// What a row's picture tells a pass to make of each pixel.
#[derive(Clone, Copy, Debug)]
pub(crate) enum Told {
    /// Each pixel read from as far off as two numbers of the row's say
    /// (displaced.wgsl): fx Displacement Map.
    Displaced([u32; DISPLACED_WORDS]),
    /// As opaque as a number of the row's lies between two levels
    /// (matted.wgsl): fx Set Matte and Gradient Wipe.
    Matted([u32; MATTED_WORDS]),
}

impl Told {
    /// The law the C ABI numbers `law` — `GpuToldLaw`'s order in
    /// `gpu_engine.dart` —, by the `words` the app hands for it: none, the
    /// last error, where it is no law's number, or they are more or fewer
    /// than its own, or one is past what its sums hold.
    pub(crate) fn named(law: u32, words: &[u32]) -> Option<Self> {
        let (name, told) = match law {
            0 => ("a displacement", read(words, displaced)),
            1 => ("a row's matte", read(words, matted)),
            _ => return fail(format!("no law {law} a row tells")),
        };
        told.or_else(|| fail(format!("{name} of {} words, or with one past what it holds", words.len())))
    }

    /// The pixels of what it is handed that it reads to put `put`.
    pub(crate) fn reads(&self, put: [i32; 4]) -> [i32; 4] {
        match self {
            // From anywhere on the paper, what is off it too.
            Self::Displaced([left, top, right, bottom, .., 1]) => {
                [*left, *top, *right, *bottom].map(|side| side as i32)
            }
            // And the next pixel, which it reads between.
            Self::Displaced([_, _, _, _, _, across, _, down, _]) => {
                let [x, y] = [*across, *down].map(|most| ((most as i32).unsigned_abs() / A_PIXEL) as i32 + 2);
                [put[0] - x, put[1] - y, put[2] + x, put[3] + y]
            }
            Self::Matted(_) => put,
        }
    }

    /// Its place among the [`KERNELS`], and its words.
    fn runs(&self) -> (usize, &[u32]) {
        match self {
            Self::Displaced(words) => (0, words),
            Self::Matted(words) => (1, words),
        }
    }
}

/// The law `by` makes of `words`: none where they are not as many as its own,
/// or their paper is none.
fn read<const WORDS: usize>(words: &[u32], by: fn([u32; WORDS]) -> Option<Told>) -> Option<Told> {
    let words = <[u32; WORDS]>::try_from(words).ok()?;
    let [left, top, right, bottom] = [0, 1, 2, 3].map(|side| words[side] as i32);
    if left < right && top < bottom { by(words) } else { None }
}

/// `words` as displaced.wgsl may run them: none where it goes by no number
/// there is.
fn displaced(words: [u32; DISPLACED_WORDS]) -> Option<Told> {
    let [.., x, _, y, _, past] = words;
    (x < CHANNELS && y < CHANNELS && past <= 1).then_some(Told::Displaced(words))
}

/// `words` as matted.wgsl may run them: none where it goes by no number there
/// is, or its levels are one, or lie further apart than all there is.
fn matted(words: [u32; MATTED_WORDS]) -> Option<Told> {
    let [.., source, premultiplied, inverts, low, way, cuts] = words;
    let levels = (low as i32).unsigned_abs() <= 1 << 17 && (1..=65535).contains(&way);
    let either = [premultiplied, inverts, cuts].iter().all(|&word| word <= 1);
    (source < CHANNELS && levels && either).then_some(Told::Matted(words))
}

/// Every law's kernel, as [`Told::runs`] numbers them.
const KERNELS: [(&[&str], Makes); 2] = [
    (
        &[LUMA_WGSL, HEXCONE_WGSL, CHANNEL_WGSL, WIDE_WGSL, ROUND_WGSL, TOLD_WGSL, include_str!("displaced.wgsl")],
        Makes::Laid("displaced_at(at)"),
    ),
    (
        &[LUMA_WGSL, HEXCONE_WGSL, CHANNEL_WGSL, TOLD_WGSL, include_str!("matted.wgsl")],
        Makes::Laid("matted_at(at)"),
    ),
];

/// What they read the row by.
const TOLD_WGSL: &str = include_str!("told.wgsl");

pub(crate) struct ToldPass(Vec<wgpu::ComputePipeline>);

impl ToldPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self(engine.side_by_side(KERNELS.map(|(sources, makes)| move || kernel(engine, sources, &makes))))
    }

    /// `told` over what is handed in over `rect` (`hands[0]`), by the tiles
    /// of `row` over the same, handed on as `hands[1]` says. Submits the
    /// work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        told: &Told,
        row: &wgpu::Buffer,
    ) -> Option<Lent> {
        if row.size() < Hands::Tiles.bytes(rect) {
            return fail(format!("the row that tells it holds less than {rect:?}"));
        }
        let (kernel, words) = told.runs();
        put_by(engine, &self.0[kernel], (tiles, rect, hands), (words, Some(row)), super::LAW_READS)
    }
}
