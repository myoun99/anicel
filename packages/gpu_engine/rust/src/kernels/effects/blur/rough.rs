//! An edge eaten into as far as clouds say (rough.wgsl) — fx Roughen
//! Edges —: what the app names it by, held to what its kernel's sums do.

use crate::kernels::effects::{CLOUDS_TABLE, CLOUDS_WORDS, clouds_words};

/// The words of one, put.wgsl's three left out: its own first, its clouds'
/// and the rest of its own; and those the app names one by, the clouds'
/// noises after them.
pub(crate) const ROUGH_WORDS: usize = 1 + CLOUDS_WORDS + 6;
pub(crate) const ROUGH_NAMED: usize = ROUGH_WORDS + CLOUDS_TABLE;

/// `words` as `rough.wgsl` runs them, and the noises of its clouds.
#[derive(Clone)]
pub(crate) struct Rough {
    pub(super) words: [u32; ROUGH_WORDS],
    pub(super) table: Box<[u32; CLOUDS_TABLE]>,
}

/// `named` as `rough.wgsl` may run it; `None` where its clouds are none
/// (`effects::clouds_words`), it eats deeper than any depth is, over none or
/// more than all there is, or lays a colour past any there is, or in a way
/// it has not.
pub(crate) fn rough_words(named: [u32; ROUGH_NAMED]) -> Option<Rough> {
    let (words, table) = named.split_first_chunk::<ROUGH_WORDS>()?;
    let [how, .., pixel, deep, over, red, green, blue] = *words;
    let sky: Vec<u32> = words[1..=CLOUDS_WORDS].iter().chain(table).copied().collect();
    let sky = clouds_words(sky.try_into().ok()?)?;
    let whole = how < 4
        && pixel.checked_add(deep).is_some_and(|deepest| deepest <= 0xffff)
        && (1..=0xffff).contains(&over)
        && [red, green, blue].iter().all(|&colour| colour <= 0xffff);
    whole.then(|| Rough { words: *words, table: sky.table })
}
