//! How an effect lays what it made of a picture with that picture: a law of
//! the two pixels that lie at one place, by words of its own alone. No blur,
//! but kept with them, as a mix is (mix.rs): it reads and stores a pixel as
//! they do (held.wgsl).
//!
//! A law more is its kernel's file, a variant of [`Lays`], how the app names
//! it ([`Lays::named`]) and its file among the [`KERNELS`].

use super::compile;
use super::mix::{Laying, PUT_WGSL, laid_against};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::effects::{
    APART_WORDS, GLOW_WORDS, MATTE_WORDS, TAKEN_WORDS, apart_words, glow_words, matte_words, taken_words,
};

/// A law by which what an op put is laid with what an op before it was
/// handed.
#[derive(Clone, Copy, Debug)]
pub(crate) enum Lays {
    /// fx Glow's light — the bright part, blurred — and its picture
    /// (`effects::glow_words`). Or fx Drop Shadow's shadow, its picture over
    /// it.
    Glow([u32; GLOW_WORDS]),
    /// The picture as opaque as what was put lies between two levels
    /// (`effects::matte_words`): fx Simple Choker's, by itself blurred, and
    /// a feathered wipe's.
    Matte([u32; MATTE_WORDS]),
    /// The picture carried on away from what was put, itself blurred
    /// (`effects::apart_words`): fx Unsharp Mask.
    Apart([u32; APART_WORDS]),
    /// Some of its colours those of what was put
    /// (`effects::taken_words`): fx Channel Blur.
    Taken([u32; TAKEN_WORDS]),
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
            _ => return fail(format!("no law {law} that lays")),
        };
        read.or_else(|| fail(format!("{name} of {} words, or with one past what it holds", words.len())))
    }

    /// Its place among the [`KERNELS`], and its words as its file has them,
    /// put.wgsl's three left out.
    fn runs(&self) -> (usize, &[u32]) {
        match self {
            Self::Glow(words) => (0, words),
            Self::Matte(words) => (1, words),
            Self::Apart(words) => (2, words),
            Self::Taken(words) => (3, words),
        }
    }
}

/// `words` as `law` has them, once `held` finds each no more than it holds —
/// none where they are not as many as it takes.
fn read<const GIVEN: usize>(
    words: &[u32],
    held: fn([u32; GIVEN]) -> Option<[u32; GIVEN]>,
    law: fn([u32; GIVEN]) -> Lays,
) -> Option<Lays> {
    <[u32; GIVEN]>::try_from(words).ok().and_then(held).map(law)
}

/// Every law's file and where it is entered.
const KERNELS: [(&str, &str); 4] = [
    (include_str!("glow.wgsl"), "glow_run"),
    (include_str!("matte.wgsl"), "matte_run"),
    (include_str!("apart.wgsl"), "apart_run"),
    (include_str!("taken.wgsl"), "taken_run"),
];

pub(crate) struct LaysPass(Vec<wgpu::ComputePipeline>);

impl LaysPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self(engine.side_by_side(KERNELS.map(|(file, entry)| move || compile(engine, &[PUT_WGSL], file, entry))))
    }

    /// What `laying` has put, laid with what it has handed by the law
    /// `lays`. Submits the work; the caller waits.
    pub(crate) fn run(&self, engine: &Engine, laying: Laying<'_>, lays: &Lays) -> Option<Lent> {
        let (kernel, words) = lays.runs();
        laid_against(engine, &self.0[kernel], laying, (words[0], &words[1..]), None, None)
    }
}
