//! The effects a row's chain runs (gpu-canonical-store ⑥, by the integer
//! spec gpu-int-spec-canvas 1b (3/4) (4/4)), with no CPU copy of a formula
//! (`kernels/mod.rs`): a WGSL library the executor's passes prepend where a
//! pixel's effect reads that pixel alone, a pass of its own where it reads
//! its neighbours.
//!
//! So far:
//! - the colour key (`key.wgsl`): the walk C's `qa_key_rgba` made, until
//!   ABI 77, over a row's pixels, from the tables the app makes from its one
//!   definition (`CelColorKey`);
//! - the colour matrix (`matrix.wgsl`): fx Brightness & Contrast and
//!   Hue/Saturation and an onion skin's tint, the one 4×5 matrix the app
//!   folds them into, which Flutter's `ColorFilter.matrix` runs now;
//! - the colour change (`change.wgsl`): fx Change Color, Change to Color,
//!   Leave Color and Color Balance (HLS), a colour changed where it is
//!   chosen;
//! - the turn in HLS (`hls.wgsl`): what fx Invert turns over there;
//! - the cut to steps (`steps.wgsl`): fx Threshold and Posterize, and the
//!   shift (`shift.wgsl`): fx Shift Channels, a channel taken from another;
//! - the grey (`greys.wgsl`): fx Black & White, a colour's grey by what
//!   colour it is, and the vibrance (`vibrance.wgsl`): fx Vibrance, both in
//!   OKLab (`oklab.wgsl`), as the colour change is;
//! - the glass (`glass.wgsl`): fx Photo Filter, of a colour's light
//!   (`linear.wgsl`);
//! - the tables (`tables.wgsl`): fx Levels, each channel through one of its
//!   own;
//! - the gradient (`gradient.wgsl`): fx Gradient Ramp, a colour by where a
//!   pixel lies;
//! - the grain (`noise.wgsl`): fx Noise, each channel thrown by a number of
//!   the pixel's own;
//! - the bright part (`bright.wgsl`): the light of a picture that fx Glow
//!   blurs, and the glow (`blur/glow.wgsl`): that laid with it;
//! - the cast (`blur/cast.wgsl`): the shadow fx Drop Shadow blurs, and what
//!   lays the picture over it (`blur/over.wgsl`);
//! - what lies apart from a picture blurred (`blur/apart.wgsl`): fx Unsharp
//!   Mask; and colours of it taken (`blur/taken.wgsl`): fx Channel Blur;
//! - the disc (`blur/disc.wgsl`): what fx Simple Choker and Matte Choker
//!   grow or shrink a picture by, and the matte (`blur/matte.wgsl`): the
//!   picture as opaque as that, and a feathered wipe's under what it leaves,
//!   blurred;
//! - the wipe (`wipe.wgsl`): fx Linear Wipe, Radial Wipe, Venetian Blinds and
//!   Iris Wipe, how much of a pixel is left by where it lies;
//! - the beam (`beam.wgsl`): fx Beam and Ellipse, a soft line of two colours
//!   by how far from it a pixel lies, and the solid (`solid.wgsl`): fx Solid
//!   Composite, a colour under the picture;
//! - the cells (`cells.wgsl`): fx Cell Pattern, by how far off the points of
//!   a lattice lie;
//! - the lines (`streaks.wgsl`): fx Speed Lines, round a middle or along one
//!   way;
//! - the halftone (`screened.wgsl`): fx Halftone, dots as large as it is dark;
//! - the clouds (`clouds.wgsl`): fx Fractal Noise, one noise over another
//!   (`perlin.wgsl`), and the stir (`blur/stirred.wgsl`): fx Turbulent
//!   Displace, a pixel read from where such a noise pushes it;
//! - the inks (`selective.wgsl`): fx Selective Color, moved by which groups
//!   of colours one belongs to;
//! - the band (`blur/band.wgsl`): fx Luma Key, what stays of a picture by how
//!   bright it is;
//! - the sharpening and the edges (`blur/sharpen.wgsl`, `blur/edges.wgsl`):
//!   fx Sharpen, and Find Edges over the picture as OKLab has it
//!   (`in_lab.wgsl`), a pixel by the ones round it;
//! - the bevel (`blur/bevel.wgsl`): fx Bevel Alpha, a picture lit by how it
//!   rises, blurred, and the rim (`rim.wgsl`): fx Bevel Edges, the paper's
//!   own; and the relief (`blur/relief.wgsl`): fx Emboss and Color Emboss, a
//!   picture lit as a surface as high as it is opaque and bright
//!   (`blur/height.wgsl`);
//! - the move (`blur/moved.wgsl`): fx Twirl, Spherize and Bulge, a pixel
//!   read from another place round a centre;
//! - the Gaussian (`blur::gaussian`): fx Gaussian Blur, the Gaussian itself
//!   a way a pass, as Flutter's `ImageFilter.blur` runs it now;
//! - the blur along a way (`blur::line`): fx Directional and Radial Blur's
//!   taps, the app's `directional_blur.frag`;
//! - the lens blur (`blur::lens`): fx Camera Lens Blur's iris gathered over
//!   its row sums and its light, the app's `iris_gather.frag`.

pub(crate) mod blur;
#[cfg(test)]
pub(crate) mod change_tests;
#[cfg(test)]
pub(crate) mod greys_tests;
#[cfg(test)]
pub(crate) mod hls_tests;
#[cfg(test)]
pub(crate) mod light_tests;
#[cfg(test)]
pub(crate) mod matrix_tests;
#[cfg(test)]
pub(crate) mod selective_tests;
#[cfg(test)]
pub(crate) mod shift_tests;
#[cfg(test)]
pub(crate) mod steps_tests;
#[cfg(test)]
pub(crate) mod tables_tests;
#[cfg(test)]
pub(crate) mod tests;
#[cfg(test)]
pub(crate) mod vibrance_tests;

use crate::kernels::blend::mode;
use crate::kernels::shared::{le_words, q};

/// The colour key walk; its host defines `key_word` (the file's head has
/// the run's layout).
pub(crate) const KEY_WGSL: &str = include_str!("key.wgsl");

/// The most keys one run names — a bit each in a word.
pub(crate) const KEYS_PER_RUN: usize = 32;

/// One run of colour keys as the app's tables give it: for each channel's
/// byte, which keys are within their tolerance of it (bit k, key k); which
/// keys give back instead of erasing; and each key's 256-byte alpha map.
pub(crate) struct KeyRun<'a> {
    pub red: &'a [u32; 256],
    pub green: &'a [u32; 256],
    pub blue: &'a [u32; 256],
    pub restores: u32,
    pub maps: &'a [u8],
}

impl KeyRun<'_> {
    /// The run as `key.wgsl` reads it: the three channel tables, the
    /// restores word, then each map four bytes a word, low byte first.
    pub(crate) fn words(&self) -> Vec<u32> {
        assert!(
            self.maps.len() % 256 == 0 && self.maps.len() / 256 <= KEYS_PER_RUN,
            "a run's maps are 256 bytes a key, {KEYS_PER_RUN} keys at most"
        );
        let mut words = Vec::with_capacity(769 + self.maps.len() / 4);
        words.extend_from_slice(self.red);
        words.extend_from_slice(self.green);
        words.extend_from_slice(self.blue);
        words.push(self.restores);
        words.extend(le_words(self.maps));
        words
    }
}

/// The colour matrix over one straight pixel; its host defines
/// `matrix_word` (the file's head has a matrix's words).
pub(crate) const MATRIX_WGSL: &str = include_str!("matrix.wgsl");

/// The words of one colour matrix.
pub(crate) const MATRIX_WORDS: usize = 20;

/// `matrix` — `ColorFilter.matrix`'s twenty: four rows of four multipliers
/// and a translation in 0…255 units — as `matrix.wgsl` reads it, each
/// q(·, 16) as an i32's bits; `None` where one is not a number below 2^15
/// in magnitude. One effect's matrix stays far inside — Contrast's widest
/// multiplier is 2, Brightness & Contrast's translation under 640 — but a
/// chain folds into one, so fifteen Contrasts at +100 would reach it.
pub(crate) fn matrix_words(matrix: &[f64; MATRIX_WORDS]) -> Option<[u32; MATRIX_WORDS]> {
    let mut words = [0; MATRIX_WORDS];
    for (word, &value) in words.iter_mut().zip(matrix) {
        *word = q(value, 16, 2f64.powi(31))? as i32 as u32;
    }
    Some(words)
}

/// HLS, the double hexcone, and what takes a share of a number: what the
/// laws in HLS and in OKLab need before them.
pub(crate) const HEXCONE_WGSL: &str = include_str!("hexcone.wgsl");

/// OKLab and the way back, over one straight colour; its host defines
/// `table_word` (the file's head has the table's words). Needs
/// [`LINEAR_WGSL`].
pub(crate) const OKLAB_WGSL: &str = include_str!("oklab.wgsl");

/// White's lightness in OKLab, as oklab.wgsl has it.
const OKLAB_ONE: u32 = 1 << 18;

/// The words of OKLab's table: a light's, then the cubes'.
pub(crate) const OKLAB_WORDS: usize = 2 * LIGHT_WORDS;

/// A colour changed where it is chosen, over one straight pixel; its host
/// defines `law_word` (the file's head has a change's words). Needs
/// [`OKLAB_WGSL`].
pub(crate) const CHANGE_WGSL: &str = include_str!("change.wgsl");

/// The words of one colour change, and those the app names one by: its own,
/// then OKLab's.
pub(crate) const CHANGE_WORDS: usize = 18;
pub(crate) const CHANGE_NAMED: usize = CHANGE_WORDS + OKLAB_WORDS;

/// `named` as `change.wgsl` may run it; `None` where one is past what its
/// sums hold: a colour named that is none, or one taken farther than twice
/// as strong and as far again as any lies.
pub(crate) fn change_words(named: [u32; CHANGE_NAMED]) -> Option<InLab<CHANGE_WORDS>> {
    const ONE: u32 = 1 << 16;
    let change: InLab<CHANGE_WORDS> = InLab::of(&named)?;
    let words = &change.words;
    let within = |at: std::ops::Range<usize>, most: u32| {
        words[at].iter().all(|&word| (word as i32).unsigned_abs() <= most)
    };
    let whole = words[0] < 1 << 4
        && within(1..5, ONE)
        && within(5..10, ONE)
        && within(10..12, 2 * ONE)
        && within(12..14, OKLAB_ONE)
        && within(14..16, 2 * ONE)
        && within(16..17, ONE)
        && within(17..18, OKLAB_ONE);
    whole.then_some(change)
}

/// Whether `curve` is one a value comes back by: more at each place than at
/// the one before, and no more than all the light there is.
fn is_a_light(curve: &[u32]) -> bool {
    curve.windows(2).all(|pair| pair[0] < pair[1]) && curve[LIGHT_WORDS - 1] <= 1 << 24
}

/// Every colour turned over in HLS, over one straight pixel; its host
/// defines `law_word` (the file's head has a turn's words).
pub(crate) const HLS_WGSL: &str = include_str!("hls.wgsl");

/// The words of one turn in HLS.
pub(crate) const HLS_WORDS: usize = 2;

/// `words` as `hls.wgsl` may run them; `None` where it turns over what is
/// none of its three, or more than the whole of it is laid.
pub(crate) fn hls_words(words: [u32; HLS_WORDS]) -> Option<[u32; HLS_WORDS]> {
    let [over, laid] = words;
    (over < 8 && laid <= 1 << 16).then_some(words)
}

/// One straight pixel's inks moved by which groups of colours it belongs to;
/// its host defines `law_word` and `table_word` (the file's head has the
/// words and the table). Needs [`OKLAB_WGSL`] and [`SIXTHS_WGSL`].
pub(crate) const SELECTIVE_WGSL: &str = include_str!("selective.wgsl");

/// The words of one such move and those of its table — OKLab's, then four
/// pairs for each sixth of the way round and three for each of three greys —,
/// and those the app names one by.
pub(crate) const SELECTIVE_WORDS: usize = 1;
pub(crate) const SELECTIVE_TABLE: usize = OKLAB_WORDS + 6 * 8 + 3 * 3;
pub(crate) const SELECTIVE_NAMED: usize = SELECTIVE_WORDS + SELECTIVE_TABLE;

pub(crate) type Selective = Tabled<SELECTIVE_WORDS, SELECTIVE_TABLE>;

/// `named` as `selective.wgsl` may run it; `None` where an ink goes neither
/// by what there is of it nor by the whole, a colour's move is 32 times how
/// strong it is or more, a grey's more than twice the whole, or its table is
/// not OKLab's kind ([`InLab`]).
pub(crate) fn selective_words(named: [u32; SELECTIVE_NAMED]) -> Option<Selective> {
    let moves = Selective::split(&named)?;
    let (oklab, by) = moves.table.split_at(OKLAB_WORDS);
    let (round, greys) = by.split_at(6 * 8);
    let within = |by: &[u32], most: u32| by.iter().all(|&by| (by as i32).unsigned_abs() <= most);
    let whole = moves.words[0] < 2
        && oklab.chunks_exact(LIGHT_WORDS).all(is_a_light)
        && within(round, 1 << 19)
        && within(greys, 2 << 13);
    whole.then_some(moves)
}

/// One straight pixel cut to steps; its host defines `law_word` (the file's
/// head has the words).
pub(crate) const STEPS_WGSL: &str = include_str!("steps.wgsl");

/// The words of one cut to steps.
pub(crate) const STEPS_WORDS: usize = 2;

/// `words` as `steps.wgsl` may run them; `None` where it goes by neither, a
/// brightness is none, or there is one step or none, or more than a byte
/// tells apart.
pub(crate) fn steps_words(words: [u32; STEPS_WORDS]) -> Option<[u32; STEPS_WORDS]> {
    match words {
        [0, 0..=65535] | [1, 2..=255] => Some(words),
        _ => None,
    }
}

/// One number of a straight pixel, by its place in After Effects' menus.
/// Needs [`HEXCONE_WGSL`] and shared/luma.wgsl.
pub(crate) const CHANNEL_WGSL: &str = include_str!("channel.wgsl");

/// One straight pixel's channels taken from others; its host defines
/// `law_word` (the file's head has its first four words). Needs
/// [`CHANNEL_WGSL`].
pub(crate) const SHIFT_WGSL: &str = include_str!("shift.wgsl");

/// The words of one shift: where the four are taken from, then the paper's
/// left, top, right and bottom, an i32's bits each — inside which alone a
/// clear pixel shows, as [`Tables`]' does.
pub(crate) const SHIFT_WORDS: usize = 8;

/// `words` as `shift.wgsl` may run them; `None` where a channel is taken
/// from what is none of its ten.
pub(crate) fn shift_words(words: [u32; SHIFT_WORDS]) -> Option<[u32; SHIFT_WORDS]> {
    words[..4].iter().all(|&source| source < 10).then_some(words)
}

/// Which two of the six hues a colour lies between, by where it lies in
/// OKLab.
pub(crate) const SIXTHS_WGSL: &str = include_str!("sixths.wgsl");

/// One straight pixel made a grey by what colour it is; its host defines
/// `law_word` (the file's head has the words). Needs [`OKLAB_WGSL`] and
/// [`SIXTHS_WGSL`].
pub(crate) const GREYS_WGSL: &str = include_str!("greys.wgsl");

/// The words of one grey, and those the app names one by: its own, then
/// OKLab's.
pub(crate) const GREYS_WORDS: usize = 14;
pub(crate) const GREYS_NAMED: usize = GREYS_WORDS + OKLAB_WORDS;

/// `named` as `greys.wgsl` may run it; `None` where a colour is made lighter
/// by 32 times how strong it is or more, or what it is laid in is stronger
/// than it is light.
pub(crate) fn greys_words(named: [u32; GREYS_NAMED]) -> Option<InLab<GREYS_WORDS>> {
    let greys: InLab<GREYS_WORDS> = InLab::of(&named)?;
    let [lighter @ .., red, yellow] = greys.words;
    let within = |way: u32, most: u32| (way as i32).unsigned_abs() <= most;
    let whole = lighter.iter().all(|&by| within(by, 1 << 19)) && [red, yellow].iter().all(|&by| within(by, 1 << 16));
    whole.then_some(greys)
}

/// A channel's value as light and back; its host defines `table_word` (the
/// file's head has the table's words): what the laws that work in light
/// need before them.
pub(crate) const LINEAR_WGSL: &str = include_str!("linear.wgsl");

/// The words of a light's table.
pub(crate) const LIGHT_WORDS: usize = 257;

/// What a law that goes by a table of its own is told: its `words`, and the
/// table.
#[derive(Clone)]
pub(crate) struct Tabled<const WORDS: usize, const TABLE: usize> {
    pub words: [u32; WORDS],
    pub table: Box<[u32; TABLE]>,
}

impl<const WORDS: usize, const TABLE: usize> Tabled<WORDS, TABLE> {
    /// The words `named` says, then the table's.
    fn split(named: &[u32]) -> Option<Self> {
        let (words, table) = named.split_at_checked(WORDS)?;
        Some(Self { words: words.try_into().ok()?, table: Box::new(table.try_into().ok()?) })
    }
}

/// One whose table is OKLab's.
pub(crate) type InLab<const WORDS: usize> = Tabled<WORDS, OKLAB_WORDS>;

impl<const WORDS: usize> InLab<WORDS> {
    /// The words `named` says, then OKLab's; `None` where its light, or its
    /// cubes, are not more at each place than at the one before, or past one.
    fn of(named: &[u32]) -> Option<Self> {
        Self::split(named).filter(|of| of.table.chunks_exact(LIGHT_WORDS).all(is_a_light))
    }
}

/// One whose table is the curve that is its light.
pub(crate) type Lit<const WORDS: usize> = Tabled<WORDS, LIGHT_WORDS>;

impl<const WORDS: usize> Lit<WORDS> {
    /// The words `named` says, then the light's; `None` where the light is
    /// not more at each place than at the one before, or past one.
    pub(crate) fn of(named: &[u32]) -> Option<Self> {
        Self::split(named).filter(|lit| is_a_light(&lit.table[..]))
    }
}

/// One straight pixel through a coloured glass; its host defines `law_word`
/// (the file's head has the words). Needs [`LINEAR_WGSL`].
pub(crate) const GLASS_WGSL: &str = include_str!("glass.wgsl");

/// The words of one glass, and those the app names one by: its own, then
/// its light's.
pub(crate) const GLASS_WORDS: usize = 4;
pub(crate) const GLASS_NAMED: usize = GLASS_WORDS + LIGHT_WORDS;

/// `named` as `glass.wgsl` may run it; `None` where more than all of a light
/// goes through, or whether it keeps a colour's brightness is no yes or no.
pub(crate) fn glass_words(named: [u32; GLASS_NAMED]) -> Option<Lit<GLASS_WORDS>> {
    let glass: Lit<GLASS_WORDS> = Lit::of(&named)?;
    let [shares @ .., keeps] = glass.words;
    (shares.iter().all(|&share| share <= 1 << 16) && keeps < 2).then_some(glass)
}

/// One straight pixel made stronger where it is weak; its host defines
/// `law_word` (the file's head has the words). Needs [`HEXCONE_WGSL`] and
/// [`OKLAB_WGSL`].
pub(crate) const VIBRANCE_WGSL: &str = include_str!("vibrance.wgsl");

/// The words of one vibrance, and those the app names one by: its own, then
/// OKLab's.
pub(crate) const VIBRANCE_WORDS: usize = 2;
pub(crate) const VIBRANCE_NAMED: usize = VIBRANCE_WORDS + OKLAB_WORDS;

/// `named` as `vibrance.wgsl` may run it; `None` where it goes farther than
/// the whole of a way.
pub(crate) fn vibrance_words(named: [u32; VIBRANCE_NAMED]) -> Option<InLab<VIBRANCE_WORDS>> {
    let vibrance: InLab<VIBRANCE_WORDS> = InLab::of(&named)?;
    let within = vibrance.words.iter().all(|&way| (way as i32).unsigned_abs() <= 1 << 16);
    within.then_some(vibrance)
}

/// Each channel of one straight pixel through a table of its own; its host
/// defines `table_word` (the file's head has the tables' words).
pub(crate) const TABLES_WGSL: &str = include_str!("tables.wgsl");

/// The words of the four tables. Any word is two entries they may hold.
pub(crate) const TABLES_WORDS: usize = 512;

/// The four tables, and the `paper`: a clear pixel shows as they make it
/// inside it alone — After Effects' layer ends there, and the app's row,
/// which holds what is drawn past it, is not to end in an edge of its own.
/// A colour is counted in `whole` bytes, or is as far between two of them
/// as it lies.
#[derive(Clone)]
pub(crate) struct Tables {
    pub words: Box<[u32; TABLES_WORDS]>,
    pub paper: [i32; 4],
    pub whole: bool,
}

/// The words the app names them by: the tables', then the paper's left,
/// top, right and bottom, an i32's bits each, and whether a colour is
/// counted in whole bytes.
pub(crate) const TABLES_NAMED: usize = TABLES_WORDS + 5;

impl Tables {
    /// The tables `named` says: any words are some; `None` where the last
    /// of them is neither yes nor no.
    pub(crate) fn of(named: [u32; TABLES_NAMED]) -> Option<Self> {
        let (words, told) = named.split_at(TABLES_WORDS);
        let [left, top, right, bottom, whole] = <[u32; 5]>::try_from(told).ok()?;
        let paper = [left, top, right, bottom].map(|side| side as i32);
        (whole < 2).then_some(Self { words: Box::new(words.try_into().ok()?), paper, whole: whole == 1 })
    }

    /// What the kernel is told beside the four: the paper's, then whether a
    /// colour is counted in whole bytes.
    pub(crate) fn told(&self) -> [u32; 5] {
        let [left, top, right, bottom] = self.paper.map(|side| side as u32);
        [left, top, right, bottom, u32::from(self.whole)]
    }
}

/// A colour that goes from one to another across the picture, over one
/// straight pixel by where it lies; its host defines `law_word` (the
/// file's head has a gradient's words).
pub(crate) const GRADIENT_WGSL: &str = include_str!("gradient.wgsl");

/// The words of one gradient as `gradient.wgsl` runs it.
pub(crate) const GRADIENT_WORDS: usize = 13;

/// The words the app names one by: where it starts and where it ends,
/// across and down, 256 to the pixel, an i32's bits each; the two colours,
/// R|G<<8|B<<16; whether it goes round its start; how much of it lies over
/// the picture's own colours, of 65535; how far a pixel is thrown along it
/// to read its colour, 256 to the pixel; and how far a colour is, of 65535.
pub(crate) const GRADIENT_NAMED: usize = 10;

/// `named` as `gradient.wgsl` runs it, how long its way is worked out;
/// `None` where a colour, a shape or a share is none, an end lies 2^20
/// pixels away or farther, or a pixel is thrown as far — past what the sums
/// there hold.
pub(crate) fn gradient_words(named: [u32; GRADIENT_NAMED]) -> Option<[u32; GRADIENT_WORDS]> {
    let [from_x, from_y, to_x, to_y, starts, ends, round, share, thrown, wide] = named;
    let near = |place: u32| (place as i32).unsigned_abs() < 1 << 28;
    let whole = [from_x, from_y, to_x, to_y].into_iter().all(near)
        && starts < 1 << 24
        && ends < 1 << 24
        && round < 2
        && share <= 65535
        && thrown < 1 << 28
        && wide <= 65535;
    if !whole {
        return None;
    }
    let way = |from: u32, to: u32| to as i32 - from as i32;
    let (across, down) = (way(from_x, to_x), way(from_y, to_y));
    let squared = [across, down].map(|way| u64::from(way.unsigned_abs()).pow(2)).iter().sum::<u64>();
    let long = squared.isqrt();
    let (length, times) = if round == 1 { (long, 1) } else { (squared, long as u32) };
    let [ends_x, ends_y, low, high] = [across as u32, down as u32, length as u32, (length >> 32) as u32];
    Some([from_x, from_y, ends_x, ends_y, starts, ends, round, share, thrown, wide, times, low, high])
}

/// What a pixel is thrown by, from where it lies: the grain's and the
/// gradient's.
pub(crate) const DRAWN_WGSL: &str = include_str!("drawn.wgsl");

/// Grain over one straight pixel by where it lies; its host defines
/// `law_word` (the file's head has a grain's words). Needs [`DRAWN_WGSL`].
pub(crate) const NOISE_WGSL: &str = include_str!("noise.wgsl");

/// The words of one grain.
pub(crate) const NOISE_WORDS: usize = 3;

/// `words` as `noise.wgsl` may run them; `None` where it throws farther
/// than there is way to go, or does what it has no word for. Any frame is
/// one.
pub(crate) fn noise_words(words: [u32; NOISE_WORDS]) -> Option<[u32; NOISE_WORDS]> {
    let [_, far, does] = words;
    (far <= 65535 && does < 2).then_some(words)
}

/// A straight pixel's colour as OKLab has it (the file's head has how it is
/// put). Needs [`OKLAB_WGSL`].
pub(crate) const IN_LAB_WGSL: &str = include_str!("in_lab.wgsl");

/// `named`, OKLab's words alone, as `in_lab.wgsl` runs them.
pub(crate) fn in_lab_words(named: [u32; OKLAB_WORDS]) -> Option<InLab<0>> {
    InLab::of(&named)
}

/// How bright one straight pixel is past a threshold; its host defines
/// `law_word` (the file's head has its words).
pub(crate) const BRIGHT_WGSL: &str = include_str!("bright.wgsl");

/// The words of one threshold, and those the app names one by: its own, then
/// its light's.
pub(crate) const BRIGHT_WORDS: usize = 3;
pub(crate) const BRIGHT_NAMED: usize = BRIGHT_WORDS + LIGHT_WORDS;

/// `named` as `bright.wgsl` may run it; `None` where whether it is asked of
/// the alpha is no yes or no, or a word is past the 16-bit scale.
pub(crate) fn bright_words(named: [u32; BRIGHT_NAMED]) -> Option<Lit<BRIGHT_WORDS>> {
    let bright: Lit<BRIGHT_WORDS> = Lit::of(&named)?;
    let [by_alpha, none, way] = bright.words;
    (by_alpha < 2 && none <= 65535 && (1..=65535).contains(&way)).then_some(bright)
}

/// The words of one cast (blur/cast.wgsl's head has them).
pub(crate) const CAST_WORDS: usize = 5;

/// `words` as cast.wgsl may run them; `None` where the colour or the share
/// is none, it falls 65536 pixels away or farther, or a pixel stains more
/// than twice the light that goes through it.
pub(crate) fn cast_words(words: [u32; CAST_WORDS]) -> Option<[u32; CAST_WORDS]> {
    let [colour, share, right, down, stain] = words;
    let near = |way: u32| (way as i32).unsigned_abs() < 1 << 26;
    (colour < 1 << 24 && share <= 65535 && near(right) && near(down) && stain <= 2 << 12).then_some(words)
}

/// The words of one sharpening (blur/sharpen.wgsl): how many times what a
/// pixel is apart from the four beside it, of 4096.
pub(crate) const SHARPEN_WORDS: usize = 1;

/// `words` as sharpen.wgsl may run them; `None` where it is past 64 times,
/// what its products hold.
pub(crate) fn sharpen_words(words: [u32; SHARPEN_WORDS]) -> Option<[u32; SHARPEN_WORDS]> {
    (words[0] <= 64 << 12).then_some(words)
}

/// The words of one edge finder (blur/edges.wgsl's head has them).
pub(crate) const EDGES_WORDS: usize = 6;

/// `words` as edges.wgsl may run them; `None` where its lines are neither
/// light nor dark, or past 64 times as dark as a side is unlike the other.
/// Any paper is one.
pub(crate) fn edges_words(words: [u32; EDGES_WORDS]) -> Option<[u32; EDGES_WORDS]> {
    let [_, _, _, _, light, times] = words;
    (light < 2 && times <= 64).then_some(words)
}

/// The words of one height (blur/height.wgsl's head has them): any paper.
pub(crate) const HEIGHT_WORDS: usize = 4;

/// The words of one relief (blur/relief.wgsl's `Relief`, put.wgsl's three
/// left out).
pub(crate) const RELIEF_WORDS: usize = 8;

/// `words` as relief.wgsl may run them; `None` where a surface is steep by no
/// rise at all, or by one no word of its sums holds, the light comes from
/// farther than its way is long, or whose colour it lights is neither. Any
/// paper is one.
pub(crate) fn relief_words(words: [u32; RELIEF_WORDS]) -> Option<[u32; RELIEF_WORDS]> {
    let [steep, across, down, own, ..] = words;
    let near = |by: u32| u64::from((by as i32).unsigned_abs()).pow(2);
    let long = near(across) + near(down) + (1 << 22);
    ((1..1 << 31).contains(&steep) && long <= RELIEF_LONG && own < 2).then_some(words)
}

/// The light's way is 4096 long, and what rounding its parts adds.
const RELIEF_LONG: u64 = (1 << 24) + (1 << 14);

/// The words of one bevel (blur/bevel.wgsl's `Bevel`, put.wgsl's three left
/// out).
pub(crate) const BEVEL_WORDS: usize = 6;

/// `words` as bevel.wgsl may run them; `None` where it lights by more than
/// 128 times what the picture rises, from farther than 4096 either way, or by
/// more than all of a colour.
pub(crate) fn bevel_words(words: [u32; BEVEL_WORDS]) -> Option<[u32; BEVEL_WORDS]> {
    let [times, across, down, lights @ ..] = words;
    let near = |by: u32| (by as i32).unsigned_abs() <= 1 << 12;
    (times <= 1 << 15 && near(across) && near(down) && lights.iter().all(|&light| light <= 1 << 16)).then_some(words)
}

/// The paper's rim lit, over one straight pixel by where it lies; its host
/// defines `law_word` (the file's head has the words).
pub(crate) const RIM_WGSL: &str = include_str!("rim.wgsl");

/// The words of one rim.
pub(crate) const RIM_WORDS: usize = 11;

/// `words` as `rim.wgsl` may run them; `None` where the paper lies 2^20
/// pixels away or farther, or it goes as far in, or a light is past the
/// scale.
pub(crate) fn rim_words(words: [u32; RIM_WORDS]) -> Option<[u32; RIM_WORDS]> {
    let far = words.map(|word| (word as i32).unsigned_abs());
    let whole = far[..4].iter().all(|&side| side < 1 << 20)
        && words[4] < 1 << 30
        && far[5..].iter().all(|&light| light <= 65535);
    whole.then_some(words)
}

/// Each pixel read from another place, by how far out from a centre or along
/// a line it lies; its host defines `law_word` and `table_word` (the file's
/// head has the words and the table). Needs shared/wide.wgsl and
/// blur/round.wgsl and [`KEPT_WGSL`].
pub(crate) const MOVED_WGSL: &str = include_str!("blur/moved.wgsl");

/// How much of a pixel its picture covers; its host defines `law_word` (the
/// file's head has the words). Needs blur/held.wgsl.
pub(crate) const COVERED_WGSL: &str = include_str!("blur/covered.wgsl");

/// How deep within its picture a pixel lies; its host defines `law_word`
/// (the file's head has the words). Needs shared/isqrt.wgsl and
/// blur/held.wgsl.
pub(crate) const DEPTH_WGSL: &str = include_str!("blur/depth.wgsl");

/// The words of one step of a depth, and its last two kinds.
pub(crate) const DEPTH_WORDS: usize = 4;
pub(crate) const DEPTH_STRETCH: u32 = 2;
pub(crate) const DEPTH_ACROSS: u32 = 3;

/// `words` as `depth.wgsl` may run them; `None` where a pixel of depth is
/// none or more than all there is, it looks at nothing or 2^10 pixels off,
/// or does what it does not — or along a row, by stretches with no middle.
pub(crate) fn depth_words(words: [u32; DEPTH_WORDS]) -> Option<[u32; DEPTH_WORDS]> {
    let [pixel, count, step, what] = words;
    let far = if what == DEPTH_ACROSS { count.checked_add(step / 2) } else { count.checked_mul(step) };
    let holds = (1..=0xffff).contains(&pixel) && count > 0 && step > 0 && far.is_some_and(|far| far < 1 << 10);
    (holds && what <= DEPTH_ACROSS && (what != DEPTH_ACROSS || step % 2 == 1)).then_some(words)
}

/// How much of its move a pixel keeps where the paper holds it; its host
/// defines `law_word` (the file's head has the words). Needs
/// shared/wide.wgsl and blur/round.wgsl.
pub(crate) const KEPT_WGSL: &str = include_str!("blur/kept.wgsl");

/// kept.wgsl's bits, its four sides one.
const KEPT_SIDES: u32 = 240;
const KEPT_MIDDLE: u32 = 256;

/// Whether kept.wgsl may let go of a pixel by `sides` and its six `words`: by
/// the paper's sides, its middle or neither, each less than 2^20 pixels away
/// and whole again some way from there.
pub(crate) fn lets_go_holds(sides: u32, words: &[u32]) -> bool {
    let [at @ .., across, down] = words else { return false };
    let both = sides & KEPT_SIDES != 0 && sides & KEPT_MIDDLE != 0;
    sides & !(KEPT_SIDES | KEPT_MIDDLE) == 0
        && !both
        && (sides == 0
            || at.iter().all(|&at| (at as i32).unsigned_abs() < 1 << 30)
                && [across, down].iter().all(|&&each| each as i32 > 0))
}

/// The words of one move and those of its table, and those the app names one
/// by: its own, then its table's.
pub(crate) const MOVED_WORDS: usize = 18;
pub(crate) const MOVED_TABLE: usize = 2 * (2048 + 1);
pub(crate) const MOVED_NAMED: usize = MOVED_WORDS + MOVED_TABLE;

pub(crate) type Moved = Tabled<MOVED_WORDS, MOVED_TABLE>;

/// `named` as `moved.wgsl` may run it; `None` where no pixel moves or its
/// tenth word is no way to go, or past what the sums there hold: a pixel that
/// moves 2^20 pixels or more from the picture's own corner, or, out from a
/// centre, 2^16 from that; one read from eight times its own way, 2^15 pixels
/// from itself, or — as its words say — 2^20 from there or past those that
/// move.
pub(crate) fn moved_words(named: [u32; MOVED_NAMED]) -> Option<Moved> {
    // moved.wgsl's bits, and kept.wgsl's over them.
    const LINE: u32 = 1;
    const PIXELS: u32 = 2;
    const OUTWARD: u32 = 4;
    const NOTHING: u32 = 8;
    const GOES: u32 = 15;
    let moved = Moved::split(&named)?;
    let words = moved.words.map(|word| word as i32);
    let how = moved.words[10];
    let says = how & (PIXELS | OUTWARD);
    let a_way = says != PIXELS | OUTWARD && (how & LINE == 0 || says == PIXELS && how & NOTHING == 0);
    let begins = |at: i32| at.unsigned_abs() < 1 << 30;
    let near = |way: usize| {
        let (centre, steps, first, end) = (words[way], words[2 + way], words[4 + way], words[6 + way]);
        let far = [first, end - 1].map(|at| (i64::from(at) * 1024 - i64::from(centre)).abs());
        let held = steps > 0 && far[0].max(far[1]) < 1 << 26;
        first > -(1 << 20) && end < 1 << 20 && end > first && begins(centre) && (held || how & LINE != 0)
    };
    let most: u32 = if says == 0 { 8 << 24 } else { 1 << 29 };
    let whole = a_way
        && near(0)
        && near(1)
        && words[8..10].iter().all(|far| (0..1 << 20).contains(far))
        && lets_go_holds(how & !GOES, &moved.words[12..])
        && moved.table.iter().all(|&said| (said as i32).unsigned_abs() < most);
    whole.then_some(moved)
}

impl Moved {
    /// What it reads to put `put`: that — and, where any of it moves, what
    /// lies as far from those as one is read from itself, of all that the
    /// pixels that move are read from.
    pub(crate) fn reads(&self, put: [i32; 4]) -> [i32; 4] {
        let [_, _, _, _, left, top, right, bottom, past, away, ..] = self.words.map(|word| word as i32);
        let [first, above] = [put[0].max(left), put[1].max(top)];
        let [end, below] = [put[2].min(right), put[3].min(bottom)];
        if first >= end || above >= below {
            return put;
        }
        [
            put[0].min((first - away).max(left - past)),
            put[1].min((above - away).max(top - past)),
            put[2].max((end + away).min(right + past)),
            put[3].max((below + away).min(bottom + past)),
        ]
    }
}

/// The word of one matte (blur/matte.wgsl's `Matte`, put.wgsl's three left
/// out): whether it cuts the picture's own alpha.
pub(crate) const MATTE_WORDS: usize = 1;

/// `words` as matte.wgsl may run them; `None` where it neither cuts an alpha
/// nor stands for it.
pub(crate) fn matte_words(words: [u32; MATTE_WORDS]) -> Option<[u32; MATTE_WORDS]> {
    (words[0] < 2).then_some(words)
}

/// The words of one carrying on (blur/apart.wgsl's `Apart`, put.wgsl's
/// three left out): how many times what is apart, whole and in 65535ths, and
/// the threshold, on the 16-bit scale.
pub(crate) const APART_WORDS: usize = 3;

/// `words` as apart.wgsl may run them; `None` where a channel so many times
/// over is past its sums, or a word past its scale.
pub(crate) fn apart_words(words: [u32; APART_WORDS]) -> Option<[u32; APART_WORDS]> {
    let [times, part, least] = words;
    (times < 1 << 8 && part <= 65535 && least <= 65535).then_some(words)
}

/// The words of one taking of colours (blur/taken.wgsl's `Taken`, put.wgsl's
/// three left out): which, a bit each, and the rectangle past which nothing
/// is left, [left, top, right, bottom).
pub(crate) const TAKEN_WORDS: usize = 5;

/// `words` as taken.wgsl may run them; `None` where they name no colour, or
/// one there is none of.
pub(crate) fn taken_words(words: [u32; TAKEN_WORDS]) -> Option<[u32; TAKEN_WORDS]> {
    (1..8).contains(&words[0]).then_some(words)
}

/// The words of one band of light (blur/band.wgsl's head has them): the
/// paper's four, whether what stays is put alone, the band's two ends, and
/// whether what lies out of it stays.
pub(crate) const BAND_WORDS: usize = 8;

/// `words` as `band.wgsl` may run them; `None` where it is told neither to
/// put a picture nor a matte, or neither to keep the band nor the rest.
pub(crate) fn band_words(words: [u32; BAND_WORDS]) -> Option<[u32; BAND_WORDS]> {
    (words[4] < 2 && words[7] < 2).then_some(words)
}

/// One straight pixel lifted off its background; its host defines
/// `law_word` (the file's head has the words).
pub(crate) const UNMULT_WGSL: &str = include_str!("unmult.wgsl");

/// The words of one such lift.
pub(crate) const UNMULT_WORDS: usize = 4;

/// `words` as `unmult.wgsl` may run them; `None` where the background is
/// neither, a level is past the scale, its softness is past four — what the
/// sum there holds —, or whether the colour is lifted is no yes or no.
pub(crate) fn unmult_words(words: [u32; UNMULT_WORDS]) -> Option<[u32; UNMULT_WORDS]> {
    let [white, level, softness, lifted] = words;
    (white < 2 && level <= 65535 && softness <= 4 << 12 && lifted < 2).then_some(words)
}

/// How much of a pixel a shape takes by how far from its middle it lies, its
/// edge softened, off a table; its host defines `table_word`. Needs
/// shared/wide.wgsl.
pub(crate) const SOFT_WGSL: &str = include_str!("soft.wgsl");

/// The words of one shape's table.
pub(crate) const SOFT_WORDS: usize = 65;

/// Whether `soft_taken` may read a shape's `taken`, from so far out on —
/// `begins` —, a pixel `each` of its steps: no more of a pixel than all, and
/// a pixel no more than all its steps, nor none.
pub(crate) fn is_a_shape(taken: &[u32], begins: u32, each: u32) -> bool {
    (begins as i32).unsigned_abs() < 1 << 26
        && (1..=(SOFT_WORDS as u32 - 1) << 24).contains(&each)
        && taken.iter().all(|&part| part <= 65535)
}

/// One straight pixel with a pattern over it, by where it lies; its host
/// defines `law_word` and `table_word` (the file's head has the words and
/// the tables). Needs shared/wide.wgsl and [`SOFT_WGSL`].
pub(crate) const PATTERN_WGSL: &str = include_str!("pattern.wgsl");

/// One colour laid over one straight pixel by how much of that a shape takes,
/// as it is put; its host defines `law_word` and `on_the_paper` (the file's
/// head has the words). Needs blend/blend.wgsl.
pub(crate) const INKED_WGSL: &str = include_str!("inked.wgsl");

/// Whether `inked.wgsl` may lay its colour as `words` tell it: by a blend it
/// has, no more of it than all, on a paper.
fn inks(words: &[u32]) -> bool {
    lays_by(words[1]) && words[2] < 1 << 24 && words[3] <= 65535 && is_a_paper(&words[4..8])
}

/// The words of one pattern and those of its two tables, and those the app
/// names one by.
pub(crate) const PATTERN_WORDS: usize = 17;
const PATTERN_TABLE: usize = 2 * SOFT_WORDS;
pub(crate) const PATTERN_NAMED: usize = PATTERN_WORDS + PATTERN_TABLE;

/// A pattern, as `pattern.wgsl` runs it.
pub(crate) type Pattern = Tabled<PATTERN_WORDS, PATTERN_TABLE>;

/// Whether the engine lays an effect by `operation`: blend.wgsl's modes over
/// what lies beneath, or it alone ([`ALONE`]).
fn lays_by(operation: u32) -> bool {
    is_a_blend(operation) || operation == ALONE
}

/// An effect's own picture by itself, what it was handed gone (`GLOW_ALONE`,
/// `INKED_ALONE`, `BEAM_ALONE`).
const ALONE: u32 = 32;

fn is_a_blend(mode: u32) -> bool {
    (mode::ADD..=mode::NORMAL).contains(&mode)
}

/// Whether that is a paper's left, top, right and bottom, none of them 65536
/// pixels away.
fn is_a_paper(sides: &[u32]) -> bool {
    let [left, top, right, bottom] = [0, 1, 2, 3].map(|side| sides[side] as i32);
    let some = |[from, end]: [i32; 2]| from > -(1 << 16) && end < 1 << 16 && from < end;
    some([left, right]) && some([top, bottom])
}

/// Whether that is a place less than 65536 pixels away, 1024 to one.
fn is_near(place: u32) -> bool {
    (place as i32).unsigned_abs() < 1 << 26
}

/// `named` as `pattern.wgsl` may run it; `None` where what is laid is none
/// of its three, or by no blend, its paper holds no pixel, or it is past what
/// the sums there hold: anything 65536 pixels away or farther, bars less
/// than a pixel apart, or a disc whose pixels count for none or for more
/// than all.
pub(crate) fn pattern_words(named: [u32; PATTERN_NAMED]) -> Option<Pattern> {
    const DISC: u32 = 2;
    let pattern = Pattern::split(&named)?;
    let words = &pattern.words;
    let what = words[0];
    let whole = what <= DISC
        && inks(words)
        && words[8..12].iter().all(|&at| is_near(at))
        && words[10..12].iter().all(|&each| if what == DISC { (1..=1 << 16).contains(&each) } else { each >= 1024 })
        && (0..2).all(|at| is_a_shape(&pattern.table[at * SOFT_WORDS..][..SOFT_WORDS], words[12 + at], words[14 + at]))
        && words[16] < 2;
    whole.then_some(pattern)
}

/// Four colours of four places over one straight pixel, by where it lies;
/// its host defines `law_word` and `table_word` (the file's head has the
/// words and the table). Needs shared/wide.wgsl, drawn.wgsl, [`LINEAR_WGSL`]
/// and [`OKLAB_WGSL`].
pub(crate) const FOUR_WGSL: &str = include_str!("four_colours.wgsl");

/// The words of one such gradient and those of its table — OKLab's, then
/// where the four lie there —, and those the app names one by.
pub(crate) const FOUR_WORDS: usize = 13;
const FOUR_TABLE: usize = OKLAB_WORDS + 4 * 3;
pub(crate) const FOUR_NAMED: usize = FOUR_WORDS + FOUR_TABLE;

/// Four colours, as `four_colours.wgsl` runs them.
pub(crate) type Four = Tabled<FOUR_WORDS, FOUR_TABLE>;

/// `named` as `four_colours.wgsl` may run it; `None` where a place is 65536
/// pixels away or farther, a throw or how much is laid is past the scale, it
/// is laid by no blend, a colour lies past any there is, or its table is not
/// OKLab's kind ([`InLab`]).
pub(crate) fn four_words(named: [u32; FOUR_NAMED]) -> Option<Four> {
    let four = Four::split(&named)?;
    let near = |at: &u32, within: u32| (*at as i32).unsigned_abs() < within;
    let (words, (oklab, colours)) = (&four.words, four.table.split_at(OKLAB_WORDS));
    let whole = words[..8].iter().all(|at| near(at, 1 << 20))
        && words[9..12].iter().all(|&share| share <= 65535)
        && lays_by(words[12])
        && oklab.chunks_exact(LIGHT_WORDS).all(is_a_light)
        && colours.iter().all(|at| near(at, OKLAB_ONE + 1));
    whole.then_some(four)
}

/// A soft line of two colours over one straight pixel, by how far from it
/// that lies; its host defines `law_word` and `table_word` (the file's head
/// has the words and the table). Needs shared/wide.wgsl and [`SOFT_WGSL`].
pub(crate) const BEAM_WGSL: &str = include_str!("beam.wgsl");

/// The words of one beam and those of its table — its edge's, then its
/// lines', five words each —, and those the app names one by.
pub(crate) const BEAM_WORDS: usize = 18;
pub(crate) const BEAM_TABLE: usize = SOFT_WORDS + 5 * BEAM_LINES as usize;
pub(crate) const BEAM_NAMED: usize = BEAM_WORDS + BEAM_TABLE;
/// The most lines one has: a quarter of an ellipse's outline.
const BEAM_LINES: u32 = 64;

/// A beam, as `beam.wgsl` runs it.
pub(crate) type Beam = Tabled<BEAM_WORDS, BEAM_TABLE>;

/// `named` as `beam.wgsl` may run it; `None` where it is laid neither by
/// itself nor by Normal, its paper holds no pixel, its lines are not as many
/// as may be halved down to one, or it is past what the sums there hold:
/// anything 65536 pixels away or farther, a way longer than one, a lean of
/// more than five, half a thickness of 2048 pixels, or an edge anywhere
/// wider than the table's or none.
pub(crate) fn beam_words(named: [u32; BEAM_NAMED]) -> Option<Beam> {
    const MIRRORED: u32 = 256;
    let beam = Beam::split(&named)?;
    let [blend, inside, outside, lines, _, _, _, _, x, y, half, thickens, lean, edge, widens, widest, begins, each] =
        beam.words;
    let (taken, outline) = beam.table.split_at(SOFT_WORDS);
    let after = |from: u32, more: u32, long: u32| {
        i64::from(from) + ((i64::from(more as i32) * i64::from(long)) >> 20)
    };
    let line = |line: &[u32]| {
        let long = line[4];
        is_near(line[0])
            && is_near(line[1])
            && line[2..4].iter().all(|&way| (way as i32).unsigned_abs() <= 1 << 30)
            && long < 1 << 27
            && (0..1 << 21).contains(&after(half, thickens, long))
            && (1..=i64::from(widest)).contains(&after(edge, widens, long))
    };
    let own = lines & !MIRRORED;
    let whole = (blend == mode::NORMAL || blend == ALONE)
        && inside.max(outside) < 1 << 24
        && own.is_power_of_two()
        && own <= BEAM_LINES
        && is_a_paper(&beam.words[4..8])
        && is_near(x)
        && is_near(y)
        && half < 1 << 21
        && (lean as i32).unsigned_abs() <= 5 << 20
        && (1..=widest).contains(&edge)
        && widest < 1 << 22
        && (begins as i32) < 0
        && is_a_shape(taken, begins, each)
        && outline.chunks_exact(5).all(line);
    whole.then_some(beam)
}

/// One straight pixel over a colour, by whether it lies on the paper; its
/// host defines `law_word` (the file's head has the words).
pub(crate) const SOLID_WGSL: &str = include_str!("solid.wgsl");

/// The words of one solid.
pub(crate) const SOLID_WORDS: usize = 8;

/// `words` as `solid.wgsl` may run them; `None` where the picture is laid by
/// no blend, the colour is none, how much of either there is is past the
/// scale, or its paper holds no pixel.
pub(crate) fn solid_words(words: [u32; SOLID_WORDS]) -> Option<[u32; SOLID_WORDS]> {
    let whole = is_a_blend(words[0])
        && words[1] < 1 << 24
        && words[2..4].iter().all(|&share| share <= 65535)
        && is_a_paper(&words[4..]);
    whole.then_some(words)
}

/// Two noises by where on a lattice a pixel lies; its host defines
/// `perlin_word` and `table_word` (the file's head has the words). Needs
/// drawn.wgsl and shared/wide.wgsl.
pub(crate) const PERLIN_WGSL: &str = concat!(include_str!("lattice.wgsl"), include_str!("perlin.wgsl"));

/// Where a pixel lies on a lattice of cells laid any way over the plane (the
/// file's head has its words) — within [`PERLIN_WGSL`] too. Needs
/// shared/wide.wgsl.
pub(crate) const LATTICE_WGSL: &str = include_str!("lattice.wgsl");

/// The words of one noise, those of one of its lattices, and how many
/// corners of that it draws at one place.
pub(crate) const PERLIN_WORDS: usize = 2;
pub(crate) const LATTICE_WORDS: usize = 13;
pub(crate) const PERLIN_CORNERS: u32 = 8;

/// Whether `noise` and its `lattices` are as `perlin.wgsl` may run them: it
/// comes round, its moment before it does, and none of them a cell of time
/// ahead.
pub(crate) fn perlin_holds<'a>(noise: &[u32], mut lattices: impl Iterator<Item = &'a [u32]>) -> bool {
    let &[moment, round] = noise else { return false };
    (1..=1 << 16).contains(&round) && moment >> 16 < round && lattices.all(|words| words[LATTICE_WORDS - 1] < 1 << 16)
}

/// The grey of what is made of no picture, and that over one straight pixel
/// (the file's head has what a tone is). Needs shared/wide.wgsl and
/// blend/blend.wgsl.
pub(crate) const TONED_WGSL: &str = include_str!("toned.wgsl");

/// Whether a tone is as `toned.wgsl` may run it: under a hundred and
/// twenty-eight times as strong or as bright as it comes, and past black and
/// white as one of its three has it.
fn tone_holds([strong, bright, past]: [u32; 3]) -> bool {
    strong < 1 << 23 && (bright as i32).unsigned_abs() < 1 << 23 && past & 3 < 3 && past < 8
}

/// Six numbers that a corner of a lattice holds, going on in time (the file's
/// head has them). Needs drawn.wgsl and [`PERLIN_WGSL`].
pub(crate) const WANDERED_WGSL: &str = include_str!("wandered.wgsl");

/// How much of a pixel a strip covers: a speed line, and one of a halftone.
pub(crate) const STRIP_WGSL: &str = include_str!("strip.wgsl");

/// Speed lines over one straight pixel by where it lies, as it is put; its
/// host defines `law_word`, `table_word` and `on_the_paper` (the file's head
/// has the words). Needs shared/wide.wgsl, drawn.wgsl, [`PERLIN_WGSL`],
/// [`WANDERED_WGSL`], [`INKED_WGSL`] and [`STRIP_WGSL`].
pub(crate) const STREAKS_WGSL: &str = include_str!("streaks.wgsl");

/// The words of one set of speed lines, and those the app names one by: those
/// of its lattice after them.
pub(crate) const STREAKS_WORDS: usize = 19;
pub(crate) const STREAKS_NAMED: usize = STREAKS_WORDS + LATTICE_WORDS;

/// Speed lines, as `streaks.wgsl` runs them.
pub(crate) type Streaks = Tabled<STREAKS_WORDS, LATTICE_WORDS>;

/// `named` as `streaks.wgsl` may run it; `None` where its lines go neither
/// round nor along, it is laid by no blend or on no paper, its moment is none,
/// or it is past what the sums there hold: a line wider than the place it has,
/// more than all left to chance, one that grows over eight times the ellipse's
/// size or more, a middle 65536 pixels off or farther, an ellipse not eight
/// pixels from there to a side, fewer lines round than four or more than
/// 65535, one's place more than a quarter of the way round, or lines less than
/// a pixel apart or long.
pub(crate) fn streaks_words(named: [u32; STREAKS_NAMED]) -> Option<Streaks> {
    let streaks = Streaks::split(&named)?;
    let words = &streaks.words;
    let [half, chance, over] = [words[10], words[11], words[12]];
    let placed = match words[0] {
        0 => {
            (1..1 << 19).contains(&over)
                && is_near(words[13])
                && is_near(words[14])
                && words[15..17].iter().all(|each| (1..=1 << 19).contains(each))
                && (4..1 << 16).contains(&words[17])
                // A quarter of 2π.
                && (1..=421_657_428).contains(&words[18])
        }
        1 => over <= 1 << 16 && (1 << 10..1 << 26).contains(&words[13]) && (1..=1 << 19).contains(&words[14]),
        _ => false,
    };
    let whole = placed
        && inks(words)
        && perlin_holds(&words[8..10], std::iter::once(&streaks.table[..]))
        && half <= 1 << 15
        && chance <= 1 << 16;
    whole.then_some(streaks)
}

/// A halftone over one straight pixel by where it lies, as it is put; its host
/// defines `law_word` and `table_word` (the file's head has the words and the
/// table). Needs shared/wide.wgsl, shared/luma.wgsl, blend/blend.wgsl and
/// [`LATTICE_WGSL`] and [`STRIP_WGSL`].
pub(crate) const SCREENED_WGSL: &str = include_str!("screened.wgsl");

/// The words of one halftone, the heights its dots stand over, and those the
/// app names one by: three lattices after them.
pub(crate) const SCREENED_WORDS: usize = 6;
pub(crate) const SCREENED_HEIGHTS: usize = 257;
const SCREENED_TABLE: usize = SCREENED_HEIGHTS + 3 * LATTICE_WORDS;
pub(crate) const SCREENED_NAMED: usize = SCREENED_WORDS + SCREENED_TABLE;

/// A halftone, as `screened.wgsl` runs it.
pub(crate) type Screened = Tabled<SCREENED_WORDS, SCREENED_TABLE>;

/// `named` as `screened.wgsl` may run it; `None` where its dots or its inks
/// are none of its three, a colour or how much of the ground there is is past
/// the scale, its cells are less than two pixels wide or more than 500, or a
/// dot stands over more, or less, than one of two pixels does at the most.
pub(crate) fn screened_words(named: [u32; SCREENED_NAMED]) -> Option<Screened> {
    let screened = Screened::split(&named)?;
    let &[shape, inks, ink, ground, share, size] = &screened.words;
    let whole = shape <= 2
        && inks <= 2
        && ink < 1 << 24
        && ground < 1 << 24
        && share <= 65535
        && (32..=8000).contains(&size)
        && screened.table[..SCREENED_HEIGHTS].iter().all(|&height| (-(1 << 16)..=3 << 16).contains(&(height as i32)));
    whole.then_some(screened)
}

/// Cells over one straight pixel by where it lies; its host defines
/// `law_word` and `table_word` (the file's head has the words). Needs
/// shared/wide.wgsl, shared/isqrt.wgsl, drawn.wgsl, [`PERLIN_WGSL`],
/// [`WANDERED_WGSL`] and [`TONED_WGSL`].
pub(crate) const CELLS_WGSL: &str = include_str!("cells.wgsl");

/// The words of one wall of cells, and those the app names one by: those of
/// its lattice after them.
pub(crate) const CELLS_WORDS: usize = 11;
pub(crate) const CELLS_NAMED: usize = CELLS_WORDS + LATTICE_WORDS;

/// A wall of cells, as `cells.wgsl` runs it.
pub(crate) type Cells = Tabled<CELLS_WORDS, LATTICE_WORDS>;

/// `named` as `cells.wgsl` may run it; `None` where its moment is none, its
/// kind or its tone none it has, it is laid by no blend, or it is past what
/// the sums there hold: points farther apart than a cell and a half or looked
/// for less far than they may lie, or a cell 8192 pixels wide or wider.
pub(crate) fn cells_words(named: [u32; CELLS_NAMED]) -> Option<Cells> {
    let cells = Cells::split(&named)?;
    let [moment, round, kind, apart, reach, strong, bright, past, pixels, blend, laid] = cells.words;
    // As far as the next nearest point may lie, and the farthest there is a
    // tube's border to.
    let looked = match reach {
        1 => apart <= 65536 / 5,
        2 => apart <= 65536,
        3 => apart <= 65536 / 2 * 3,
        _ => false,
    };
    let whole = perlin_holds(&[moment, round], std::iter::once(&cells.table[..]))
        && kind < 5
        && looked
        && tone_holds([strong, bright, past])
        && (1..1 << 17).contains(&pixels)
        && lays_by(blend)
        && laid <= 65535;
    whole.then_some(cells)
}

/// How many points the pixel of a wall of cells draws, at two times each: a
/// plate's borders and a tube's are looked for once the nearest is known.
pub(crate) fn points_drawn(cells: &Cells) -> u32 {
    let [_, _, kind, _, reach, ..] = cells.words;
    let looks = if kind == 2 || kind == 4 { 2 } else { 1 };
    2 * looks * (2 * reach + 1).pow(2)
}

/// Clouds over one straight pixel by where it lies; its host defines
/// `law_word` and `table_word` (the file's head has the words). Needs
/// shared/wide.wgsl, drawn.wgsl, [`PERLIN_WGSL`] and [`TONED_WGSL`].
pub(crate) const CLOUDS_WGSL: &str = include_str!("clouds.wgsl");

/// The words of one sky, those of its table — its noises, a lattice each and
/// how much of it goes in —, and those the app names one by.
pub(crate) const CLOUDS_WORDS: usize = 9;
pub(crate) const CLOUDS_TABLE: usize = (LATTICE_WORDS + 1) * CLOUDS_NOISES;
pub(crate) const CLOUDS_NAMED: usize = CLOUDS_WORDS + CLOUDS_TABLE;
const CLOUDS_NOISES: usize = 20;

/// A sky, as `clouds.wgsl` runs it.
pub(crate) type Clouds = Tabled<CLOUDS_WORDS, CLOUDS_TABLE>;

/// `named` as `clouds.wgsl` may run it; `None` where its noise is none, its
/// kind or its overflow none it has, its noises none or more than its table,
/// it is laid by no blend, or it is past what the sums there hold: more than
/// all of a noise, a hundred times as strong or as bright as it comes and
/// more.
pub(crate) fn clouds_words(named: [u32; CLOUDS_NAMED]) -> Option<Clouds> {
    let clouds = Clouds::split(&named)?;
    let [_, _, kind, noises, strong, bright, past, blend, laid] = clouds.words;
    let table = || clouds.table.chunks_exact(LATTICE_WORDS + 1);
    let whole = perlin_holds(&clouds.words[..PERLIN_WORDS], table().map(|noise| &noise[..LATTICE_WORDS]))
        && kind < 3
        && (1..=CLOUDS_NOISES as u32).contains(&noises)
        && tone_holds([strong, bright, past])
        && lays_by(blend)
        && laid <= 65535
        && table().all(|noise| noise[LATTICE_WORDS] <= 1 << 16);
    whole.then_some(clouds)
}

/// How much of a pixel a wipe leaves, by where it lies; its host defines
/// `law_word` and `table_word` (the file's head has the words and the
/// table). Needs shared/wide.wgsl.
pub(crate) const WIPE_WGSL: &str = include_str!("wipe.wgsl");

/// The words of one wipe and those of its table — a star's halves of a
/// corner, seven words each —, and those the app names one by: its own but
/// for its ways' shares ([`wipe_shares`]), and five a half's.
pub(crate) const WIPE_WORDS: usize = 13 + 2 * 2;
pub(crate) const WIPE_TABLE: usize = (WIPE_NAMED_HALF + 2) * WIPE_HALVES;
pub(crate) const WIPE_NAMED: usize = 13 + WIPE_NAMED_HALF * WIPE_HALVES;
const WIPE_NAMED_HALF: usize = 5;
const WIPE_HALVES: usize = 2 * WIPE_CORNERS as usize;
/// The most corners a star has: After Effects' thirty-two points, half of
/// them inner ones.
const WIPE_CORNERS: u32 = 16;

pub(crate) type Wipe = Tabled<WIPE_WORDS, WIPE_TABLE>;

/// `named` as `wipe.wgsl` may run it; `None` where it hides what is none of
/// its four, its paper holds no pixel, or it is past what the sums there
/// hold: anything 65536 pixels away or farther, a way longer than one, a
/// stripe under a pixel or more hidden than it is wide, a star of fewer
/// corners than three or more than its table has.
pub(crate) fn wipe_words(named: [u32; WIPE_NAMED]) -> Option<Wipe> {
    const STRIPES: u32 = 2;
    const STAR: u32 = 3;
    let (own, halves) = named.split_at(WIPE_NAMED - WIPE_NAMED_HALF * WIPE_HALVES);
    let a_way = |way: &[u32]| way.iter().all(|&by| (by as i32).unsigned_abs() <= 1 << 16);
    let (first, other) = (&own[8..10], &own[10..12]);
    let goes = match own[0] {
        STRIPES => a_way(first) && (1024..1 << 26).contains(&other[0]) && other[1] <= other[0],
        STAR => {
            (3..=WIPE_CORNERS).contains(&other[0])
                && halves.chunks_exact(WIPE_NAMED_HALF).all(|half| a_way(&half[..4]) && is_near(half[4]))
        }
        _ => a_way(first) && a_way(other),
    };
    let whole = own[0] < 4
        && own[1] < 2
        && is_a_paper(&own[2..6])
        && is_near(own[6])
        && is_near(own[7])
        && goes
        && own[12] < 2;
    let shares = |way: &[u32]| wipe_shares([way[0], way[1]]);
    let words = [own, &shares(first), &shares(other)].concat();
    let table: Vec<u32> =
        halves.chunks_exact(WIPE_NAMED_HALF).flat_map(|half| [half, &shares(&half[2..4])].concat()).collect();
    whole.then(|| Wipe::split(&[words, table].concat())).flatten()
}

/// What `wipe_past` takes of an edge past which `way` lies: its triangle's
/// share and its trapezoid's, to the nearest — none of one the edge has not:
/// a way along the pixels has no triangle, and none at all neither.
fn wipe_shares(way: [u32; 2]) -> [u32; 2] {
    let [across, down] = way.map(|by| u64::from((by as i32).unsigned_abs()));
    let share = |of: u64, bits: u32| match of {
        0 => 0,
        of => (((65535u64 << bits) + of / 2) / of).min(u64::from(u32::MAX)) as u32,
    };
    [share(8 * across * down, 34), share(2 * across.max(down), 31)]
}

/// The words of one glow as it is laid (blur/glow.wgsl's `Glow`, put.wgsl's
/// three left out), and those the app names one by: its own, then OKLab's.
pub(crate) const GLOW_WORDS: usize = 14;
pub(crate) const GLOW_NAMED: usize = GLOW_WORDS + OKLAB_WORDS;

/// `named` as glow.wgsl may run it; `None` where a word is past what its
/// sums hold: an operation it has none of, an intensity of 256, a place or a
/// cycle that is none, a colour past any there is; or its table is not
/// OKLab's kind ([`InLab`]).
pub(crate) fn glow_words(named: [u32; GLOW_NAMED]) -> Option<InLab<GLOW_WORDS>> {
    let glow: InLab<GLOW_WORDS> = InLab::of(&named)?;
    let [operation, picture, times, part, cycle, loops, phase, middle, colours @ ..] = glow.words;
    let whole = lays_by(operation)
        && picture < 3
        && times < 256
        && part <= 65535
        && cycle < 3
        && loops <= 127 << 8
        && phase < 1 << 16
        && (1..1 << 16).contains(&middle)
        && colours.iter().all(|&at| (at as i32).unsigned_abs() <= OKLAB_ONE);
    whole.then_some(glow)
}
