//! How an effect lays what it made of a picture with that picture: a law of
//! the two pixels that lie at one place — and of what was put, those beside
//! it too, where it says so ([`Lays::reads`]) —, by words of its own alone.
//! No blur, but kept with them, as a mix is (mix.rs): it reads and stores a
//! pixel as they do (held.wgsl).
//!
//! A law more is its kernel's file, a variant of [`Lays`], how the app names
//! it ([`Lays::named`]) and its file among the [`KERNELS`].

use super::compile;
use super::mix::{Laying, PUT_WGSL, laid_against};
use super::rough::{Rough, rough_words};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::effects::{
    APART_WORDS, BEVEL_WORDS, CLOUDS_WGSL, DRAWN_WGSL, GLOW_WORDS, InLab, LINEAR_WGSL, MATTE_WORDS, OKLAB_WGSL,
    PERLIN_WGSL, RELIEF_WORDS, TAKEN_WORDS, TONED_WGSL, apart_words, bevel_words, glow_words, matte_words, relief_words,
    taken_words,
};
use crate::kernels::shared::{WIDE_WGSL, words_buffer};

/// A law by which what an op put is laid with what an op before it was
/// handed.
#[derive(Clone)]
pub(crate) enum Lays {
    /// fx Glow's light — the bright part, blurred — and its picture
    /// (`effects::glow_words`).
    Glow(InLab<GLOW_WORDS>),
    /// The picture as opaque as what was put, or by so much of it
    /// (`effects::matte_words`): fx Simple Choker's, itself grown or shrunk,
    /// and a feathered wipe's.
    Matte([u32; MATTE_WORDS]),
    /// The picture carried on away from what was put, itself blurred
    /// (`effects::apart_words`): fx Unsharp Mask.
    Apart([u32; APART_WORDS]),
    /// Some of its colours those of what was put
    /// (`effects::taken_words`): fx Channel Blur.
    Taken([u32; TAKEN_WORDS]),
    /// The picture over what was put, by no words: fx Drop Shadow's shadow.
    Over([u32; 0]),
    /// The picture lit by how what was put, itself blurred, rises
    /// (`effects::bevel_words`): fx Bevel Alpha.
    Bevel([u32; BEVEL_WORDS]),
    /// The picture, or a middle grey as opaque, lit as a surface as high as
    /// what was put, itself softened, says (`effects::relief_words`): fx
    /// Emboss and Color Emboss.
    Relief([u32; RELIEF_WORDS]),
    /// The picture eaten into from its edges, by how deep what was put has
    /// each pixel lie (`rough::rough_words`): fx Roughen Edges.
    Rough(Rough),
}

impl Lays {
    /// The law the C ABI numbers `law` — `GpuLaysLaw`'s order in
    /// `gpu_engine.dart` —, by the `words` the app hands for it: none, the
    /// last error, where it is no law's number, or they are more or fewer
    /// than its own, or one is past what its sums hold.
    pub(crate) fn named(law: u32, words: &[u32]) -> Option<Self> {
        let (name, read) = match law {
            0 => ("a glow", read(words, glow_words, Self::Glow)),
            1 => ("a matte", read(words, matte_words, Self::Matte)),
            2 => ("a carrying on", read(words, apart_words, Self::Apart)),
            3 => ("a taking of colours", read(words, taken_words, Self::Taken)),
            4 => ("a picture over it", read(words, Some, Self::Over)),
            5 => ("a bevel", read(words, bevel_words, Self::Bevel)),
            6 => ("a relief", read(words, relief_words, Self::Relief)),
            7 => ("a rough edge", read(words, rough_words, Self::Rough)),
            _ => return fail(format!("no law {law} that lays")),
        };
        read.or_else(|| fail(format!("{name} of {} words, or with one past what it holds", words.len())))
    }

    /// The pixels of what was put that it reads to put `puts`: those, or the
    /// ones beside them too.
    pub(crate) fn reads(&self, puts: [i32; 4]) -> [i32; 4] {
        match self {
            Self::Bevel(_) | Self::Relief(_) => [puts[0] - 1, puts[1] - 1, puts[2] + 1, puts[3] + 1],
            Self::Glow(_)
            | Self::Matte(_)
            | Self::Apart(_)
            | Self::Taken(_)
            | Self::Over(_)
            | Self::Rough(_) => puts,
        }
    }

    /// Its place among the [`KERNELS`], its words as its file has them,
    /// put.wgsl's three left out, and its table.
    fn runs(&self) -> (usize, &[u32], Option<&[u32]>) {
        match self {
            Self::Glow(of) => (0, &of.words, Some(&of.table[..])),
            Self::Matte(words) => (1, words, None),
            Self::Apart(words) => (2, words, None),
            Self::Taken(words) => (3, words, None),
            Self::Over(words) => (4, words, None),
            Self::Bevel(words) => (5, words, None),
            Self::Relief(words) => (6, words, None),
            Self::Rough(of) => (7, &of.words, Some(&of.table[..])),
        }
    }
}

/// `words` as `law` has them, once `held` finds each no more than it holds —
/// none where they are not as many as it takes.
fn read<const GIVEN: usize, Held>(
    words: &[u32],
    held: fn([u32; GIVEN]) -> Option<Held>,
    law: fn(Held) -> Lays,
) -> Option<Lays> {
    <[u32; GIVEN]>::try_from(words).ok().and_then(held).map(law)
}

/// Every law's file, where it is entered and what it takes beside put.wgsl.
const KERNELS: [(&str, &str, &[&str]); 8] = [
    (include_str!("glow.wgsl"), "glow_run", &[LINEAR_WGSL, OKLAB_WGSL]),
    (include_str!("matte.wgsl"), "matte_run", &[]),
    (include_str!("apart.wgsl"), "apart_run", &[]),
    (include_str!("taken.wgsl"), "taken_run", &[]),
    (include_str!("over.wgsl"), "over_run", &[]),
    (include_str!("bevel.wgsl"), "bevel_run", &[]),
    (include_str!("relief.wgsl"), "relief_run", &[]),
    (include_str!("rough.wgsl"), "rough_run", &[WIDE_WGSL, DRAWN_WGSL, PERLIN_WGSL, TONED_WGSL, CLOUDS_WGSL]),
];

pub(crate) struct LaysPass(Vec<wgpu::ComputePipeline>);

impl LaysPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        let kernel = |(file, entry, sources): (_, _, &'static [&'static str])| {
            let sources = [&[PUT_WGSL], sources].concat();
            move || compile(engine, &sources, file, entry)
        };
        Self(engine.side_by_side(KERNELS.map(kernel)))
    }

    /// What `laying` has put, laid with what it has handed by the law
    /// `lays`. Submits the work; the caller waits.
    pub(crate) fn run(&self, engine: &Engine, laying: Laying<'_>, lays: &Lays) -> Option<Lent> {
        let (kernel, words, table) = lays.runs();
        let (first, rest) = words.split_first().unwrap_or((&0, &[]));
        let table = table.map(|table| words_buffer(engine, "a law's table", table, wgpu::BufferUsages::STORAGE));
        laid_against(engine, &self.0[kernel], laying, (*first, rest), table.as_ref(), None)
    }
}
