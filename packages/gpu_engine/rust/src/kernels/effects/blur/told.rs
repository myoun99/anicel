//! A chain's laws that the picture of another row of the cut tells: what a
//! pixel is by the row's pixel that lies there — where it is read from, how
//! much of it is left, how it is lit, or how far it is blurred. All but the
//! last are no blur, but kept with them as a colour is (colour.rs), whose
//! pass runs these too; the last is passes of its own (compound.rs).
//!
//! A law more is its kernel's file, a variant of [`Told`], how the app names
//! it ([`Told::named`]) and what of its file it runs ([`KERNELS`]).

use super::colour::{Makes, ROUND_WGSL, kernel, put_by};
use super::compound::{self, COMPOUND_WORDS, CompoundPass};
use super::{Hands, TileRect};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::effects::{CHANNEL_WGSL, HEXCONE_WGSL, LIGHT_WORDS, LINEAR_WGSL, Lit};
use crate::kernels::shared::{LUMA_WGSL, WIDE_WGSL, words_buffer};

/// The words of each law: the paper's left, top, right and bottom, and its
/// own.
const DISPLACED_WORDS: usize = 9;
const MATTED_WORDS: usize = 11;
const TEXTURED_WORDS: usize = 7;
/// Those the app names a texture by: its own, then its light's.
const TEXTURED_NAMED: usize = TEXTURED_WORDS + LIGHT_WORDS;
/// How many numbers a pixel has a name for (channel.wgsl).
const CHANNELS: u32 = 10;
/// What one pixel of the most it moves a pixel is in a displacement's words:
/// 2^32 of a 65535th.
const A_PIXEL: u32 = 65537;

/// What a row's picture tells a pass to make of each pixel.
#[derive(Clone)]
pub(crate) enum Told {
    /// Each pixel read from as far off as two numbers of the row's say
    /// (displaced.wgsl): fx Displacement Map.
    Displaced([u32; DISPLACED_WORDS]),
    /// As opaque as a number of the row's lies between two levels
    /// (matted.wgsl): fx Set Matte and Gradient Wipe.
    Matted([u32; MATTED_WORDS]),
    /// Lit as a surface as high as the row is bright (textured.wgsl): fx
    /// Texturize.
    Textured(Lit<TEXTURED_WORDS>),
    /// Blurred as far as the row is bright (compound.wgsl): fx Compound Blur.
    Blurred([u32; COMPOUND_WORDS]),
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
            2 => ("a texture", read(words, textured)),
            3 => ("a compound blur", read(words, |words| compound::may_run(&words).then_some(Self::Blurred(words)))),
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
            // The row's, all round a pixel.
            Self::Textured(_) => [put[0] - 1, put[1] - 1, put[2] + 1, put[3] + 1],
            Self::Blurred(words) => compound::reads(words, put),
        }
    }

    /// The tiles whose bytes its passes hold between them over `rect`.
    pub(crate) fn holds(&self, rect: TileRect) -> u64 {
        match self {
            Self::Blurred(words) => compound::holds(words, rect),
            Self::Displaced(_) | Self::Matted(_) | Self::Textured(_) => 0,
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
    let [.., source, premultiplied, inverts, low, way, cuts, eased] = words;
    let levels = (low as i32).unsigned_abs() <= 1 << 17 && (1..=65535).contains(&way);
    let either = [premultiplied, inverts, cuts, eased].iter().all(|&word| word <= 1);
    (source < CHANNELS && levels && either).then_some(Told::Matted(words))
}

/// `named` as textured.wgsl may run it: none where the light comes from
/// further off than one, black to white is more than six pixels high, or its
/// light is no curve.
fn textured(named: [u32; TEXTURED_NAMED]) -> Option<Told> {
    const HIGHEST: u32 = ((6u64 << 38) / 65535) as u32 + 1;
    let lit: Lit<TEXTURED_WORDS> = Lit::of(&named)?;
    let [.., x, y, steep] = lit.words;
    let near = [x, y].iter().all(|&way| (way as i32).unsigned_abs() <= 1 << 14);
    (near && steep <= HIGHEST).then_some(Told::Textured(lit))
}

/// The kernel of every law that is one pass, as [`ToldPass::run`] numbers
/// them, all that read the row ([`ROW_TOLD_BY`]) past what they name.
const KERNELS: [(&[&str], Makes); 3] = [
    (&[ROW_ALONE, WIDE_WGSL, ROUND_WGSL, include_str!("displaced.wgsl")], Makes::Laid("displaced_at(at)")),
    (&[ROW_ALONE, include_str!("matted.wgsl")], Makes::Laid("matted_at(at)")),
    (&[ROW_PAST_A_TABLE, WIDE_WGSL, LINEAR_WGSL, include_str!("textured.wgsl")], Makes::Laid("textured_at(at)")),
];

/// What they read the row by.
pub(super) const ROW_TOLD_BY: [&str; 4] = [LUMA_WGSL, HEXCONE_WGSL, CHANNEL_WGSL, include_str!("told.wgsl")];
/// Where the row lies: as a table does, where a law has none, and past it.
const ROW_ALONE: &str = "fn told_word(at: u32) -> u32 { return table_word(at); }";
const ROW_PAST_A_TABLE: &str = "
@group(0) @binding(5) var<storage, read> told_row: array<u32>;
fn told_word(at: u32) -> u32 { return told_row[at]; }";

pub(crate) struct ToldPass {
    laws: Vec<wgpu::ComputePipeline>,
    compound: CompoundPass,
}

impl ToldPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        let laws = KERNELS.map(|(sources, makes)| move || kernel(engine, &[&ROW_TOLD_BY, sources].concat(), &makes));
        Self { laws: engine.side_by_side(laws), compound: CompoundPass::new(engine) }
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
        let (kernel, words, table): (_, &[u32], _) = match told {
            Told::Displaced(words) => (0, words, None),
            Told::Matted(words) => (1, words, None),
            Told::Textured(of) => (2, &of.words, Some(&of.table[..])),
            Told::Blurred(words) => return self.compound.run(engine, (tiles, rect, hands), words, row),
        };
        let table = table.map(|table| words_buffer(engine, "a law's table", table, wgpu::BufferUsages::STORAGE));
        let more: Vec<_> = table.iter().chain([row]).collect();
        put_by(engine, &self.laws[kernel], (tiles, rect, hands), (words, &more), super::LAW_READS)
    }
}
