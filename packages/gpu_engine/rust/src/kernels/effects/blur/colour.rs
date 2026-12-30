//! A chain's laws of one pixel's colour: a matrix where a blur hands it a
//! plane or it hands one to a blur, and every other wherever it stands
//! (colour.wgsl) — no blur, but kept with them, as it reads and stores a
//! pixel as they do (held.wgsl). Most read that pixel alone; a few the ones
//! a little way round it (round.wgsl).
//!
//! A law more is its kernel's file, a variant of [`Colour`], how the app
//! names it ([`Colour::named`]) and what of its file it runs ([`KERNELS`]).


use super::disc::{DISC_WGSL, Disc, disc_words};
use super::placed::{
    PLACED_WGSL, POLAR_WGSL, Placed, Polar, ROWS_WGSL, Rows, TILED_WGSL, TILED_WORDS, paper_of, placed_words,
    polar_words, rows_words, tiled_words,
};
use super::stirred::{STIRRED_WGSL, Stirred, stirred_words};
use super::warped::{WARPED_WGSL, WARPED_WORDS, Warped, warped_words};
use super::{Dispatch, GROUP, Hands, LAW_READS, Spends, TileRect, compile, run};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::{Lent, TILE};
use crate::kernels::effects::{
    BAND_WORDS, BEAM_WGSL, BRIGHT_WGSL, BRIGHT_WORDS, Beam, CAST_WORDS, CHANGE_WGSL, CHANGE_WORDS, CHANNEL_WGSL,
    CELLS_WGSL, CLOUDS_WGSL, COVERED_WGSL, Cells, Clouds, DEPTH_ACROSS, DEPTH_STRETCH, DEPTH_WGSL, DEPTH_WORDS, DRAWN_WGSL, EDGES_WORDS,
    FOUR_WGSL, Four, GLASS_WGSL, GLASS_WORDS, GRADIENT_WGSL, GRADIENT_WORDS, GREYS_WGSL, GREYS_WORDS, HEIGHT_WORDS,
    HEXCONE_WGSL, HLS_WGSL, HLS_WORDS, INKED_WGSL, IN_LAB_WGSL, InLab, KEPT_WGSL, LINEAR_WGSL, Lit, MATRIX_WGSL, MATRIX_WORDS,
    LATTICE_WGSL, MOVED_WGSL, Moved, NOISE_WGSL, NOISE_WORDS, OKLAB_WGSL, PATTERN_WGSL, PERLIN_CORNERS, PERLIN_WGSL, Pattern,
    RIM_WGSL, RIM_WORDS, SELECTIVE_WGSL, SHARPEN_WORDS, SHIFT_WGSL, SHIFT_WORDS, SIXTHS_WGSL, SOFT_WGSL, SOLID_WGSL,
    SCREENED_WGSL, SOLID_WORDS, STEPS_WGSL, STEPS_WORDS, STREAKS_WGSL, STRIP_WGSL, Screened, Selective, Streaks, TABLES_WGSL, TONED_WGSL, Tables, UNMULT_WGSL, UNMULT_WORDS, VIBRANCE_WGSL,
    VIBRANCE_WORDS, WANDERED_WGSL, WIPE_WGSL, Wipe,
    band_words, beam_words, bright_words, cast_words, cells_words, change_words, clouds_words, depth_words, edges_words, four_words,
    glass_words, gradient_words, greys_words, hls_words, in_lab_words, moved_words, noise_words, pattern_words,
    points_drawn, rim_words, screened_words, selective_words, sharpen_words, shift_words, solid_words, steps_words, streaks_words, unmult_words, vibrance_words,
    wipe_words,
};
use crate::kernels::shared::{LUMA_WGSL, RESAMPLE_PLACE_WGSL, WIDE_WGSL, room, words_buffer};

/// How far pixels lie apart that a law reads between, a pixel's 1024ths
/// (cast.wgsl).
const PART_BITS: u32 = 10;

/// What a pass makes of each pixel's colour, by its words: a law of one
/// pixel — its colour, and where it lies — or of the ones round it
/// ([`Colour::reads`]).
#[derive(Clone)]
pub(crate) enum Colour {
    /// A colour matrix's (`effects::matrix_words`): fx Brightness &
    /// Contrast, Hue/Saturation, Tint and Fill, an onion skin's tint.
    Matrix([u32; MATRIX_WORDS]),
    /// A colour change's (`effects::change_words`): fx Change Color, Change
    /// to Color, Leave Color and Color Balance (HLS).
    Change(InLab<CHANGE_WORDS>),
    /// Each channel through a table of its own, the paper beside them: fx
    /// Levels, Color Balance, Exposure and Gamma/Pedestal/Gain.
    Tables(Tables),
    /// The light it shines with past a threshold (`effects::bright_words`):
    /// the bright part, for fx Glow to blur.
    Bright(Lit<BRIGHT_WORDS>),
    /// A gradient across it (`effects::gradient_words`): fx Gradient Ramp.
    Gradient([u32; GRADIENT_WORDS]),
    /// Grain over it (`effects::noise_words`): fx Noise.
    Noise([u32; NOISE_WORDS]),
    /// What the picture casts (`effects::cast_words`): one colour, fallen
    /// so far away, for fx Drop Shadow and Radial Shadow to blur.
    Cast([u32; CAST_WORDS]),
    /// A turn in HLS's (`effects::hls_words`): what fx Invert turns over
    /// there.
    Hls([u32; HLS_WORDS]),
    /// A cut to steps' (`effects::steps_words`): fx Threshold and Posterize.
    Steps([u32; STEPS_WORDS]),
    /// Channels taken from others, the paper beside them
    /// (`effects::shift_words`): fx Shift Channels.
    Shift([u32; SHIFT_WORDS]),
    /// A grey's by what colour it is (`effects::greys_words`): fx Black &
    /// White.
    Greys(InLab<GREYS_WORDS>),
    /// A coloured glass's (`effects::glass_words`): fx Photo Filter.
    Glass(Lit<GLASS_WORDS>),
    /// A vibrance's and a saturation's (`effects::vibrance_words`): fx
    /// Vibrance.
    Vibrance(InLab<VIBRANCE_WORDS>),
    /// So many times what a pixel is apart from the four beside it
    /// (`effects::sharpen_words`): fx Sharpen.
    Sharpen([u32; SHARPEN_WORDS]),
    /// How unlike the picture is on either side, by the eight round a pixel,
    /// the paper beside it (`effects::edges_words`): fx Find Edges, over
    /// what [`Colour::Lab`] puts.
    Edges([u32; EDGES_WORDS]),
    /// How high the picture stands, as it lies and by its paper's edge
    /// (blur/height.wgsl): what fx Emboss and Color Emboss light, softened.
    Height([u32; HEIGHT_WORDS]),
    /// Each pixel read from another place, by how far out from a centre or
    /// along a line it lies (`effects::moved_words`): fx Twirl, Spherize,
    /// Bulge, Ripple, Wave Warp and Optics Compensation.
    Moved(Moved),
    /// The whole picture laid elsewhere by one map (`placed::placed_words`):
    /// fx Offset, Mirror, Corner Pin and Magnify, and what a Radial Shadow
    /// throws.
    Placed(Placed),
    /// A wall of it, smaller (`placed::tiled_words`): fx Motion Tile.
    Tiled([u32; TILED_WORDS]),
    /// It bent round its middle, or back (`placed::polar_words`): fx Polar
    /// Coordinates.
    Polar(Polar),
    /// It laid a row at a time (`placed::rows_words`): fx Corner Pin where no
    /// one map lays it.
    Rows(Rows),
    /// The most or the least of it within so far of each pixel
    /// (`disc::disc_words`): fx Simple Choker, and the edge of fx Luma Key.
    Disc(Disc),
    /// The paper's rim lit (`effects::rim_words`): fx Bevel Edges.
    Rim([u32; RIM_WORDS]),
    /// Its colours as OKLab has them (`effects::in_lab_words`): what fx Find
    /// Edges tells an edge by.
    Lab(InLab<0>),
    /// How much of a pixel is left by where it lies, that much of it put or
    /// how much alone (`effects::wipe_words`): fx Linear Wipe, Radial Wipe,
    /// Venetian Blinds and Iris Wipe.
    Wipe(Wipe),
    /// What stays by how bright it is, the paper beside it
    /// (`effects::band_words`): fx Luma Key.
    Band([u32; BAND_WORDS]),
    /// A pixel lifted off black or white (`effects::unmult_words`): fx
    /// Unmult.
    Unmult([u32; UNMULT_WORDS]),
    /// A pattern of one colour over it by where it lies
    /// (`effects::pattern_words`): fx Checkerboard, Grid and Circle.
    Pattern(Pattern),
    /// Four colours of four places across it (`effects::four_words`): fx
    /// 4-Color Gradient.
    Four(Four),
    /// A soft line of two colours over it, or an ellipse's outline, by how
    /// far from it a pixel lies (`effects::beam_words`): fx Beam and Ellipse.
    Beam(Beam),
    /// A colour under it (`effects::solid_words`): fx Solid Composite.
    Solid([u32; SOLID_WORDS]),
    /// Its inks moved by which groups of colours each belongs to
    /// (`effects::selective_words`): fx Selective Color.
    Selective(Selective),
    /// Clouds over it by where it lies (`effects::clouds_words`): fx Fractal
    /// Noise.
    Clouds(Clouds),
    /// Each pixel read from where a noise pushes it
    /// (`stirred::stirred_words`): fx Turbulent Displace.
    Stirred(Stirred),
    /// How deep within its picture each pixel lies, as an alpha
    /// (`effects::depth_words`): fx Roughen Edges'.
    Depth([u32; DEPTH_WORDS]),
    /// How much of each pixel its picture covers, by how opaque one is that
    /// is not clear: fx Roughen Edges'.
    Covered([u32; 1]),
    /// The picture bent as bicubic patches (`warped::warped_words`): fx
    /// Warp.
    Warped(Warped),
    /// Cells over it by where it lies (`effects::cells_words`): fx Cell
    /// Pattern.
    Cells(Cells),
    /// Lines of one colour over it by where it lies
    /// (`effects::streaks_words`): fx Speed Lines.
    Streaks(Streaks),
    /// It as a screen of dots, as large as it is dark
    /// (`effects::screened_words`): fx Halftone.
    Screened(Screened),
}

impl Colour {
    /// The law the C ABI numbers `law` — `GpuColourLaw`'s order in
    /// `gpu_engine.dart` —, by the `words` the app hands for it: none, the
    /// last error, where it is no law's number, or they are more or fewer
    /// than its own, or one is past what its sums hold.
    pub(crate) fn named(law: u32, words: &[u32]) -> Option<Self> {
        let (name, read) = match law {
            0 => ("a colour change", read(words, change_words, Self::Change)),
            1 => ("tables", read(words, Tables::of, Self::Tables)),
            2 => ("a threshold", read(words, bright_words, Self::Bright)),
            3 => ("a gradient", read(words, gradient_words, Self::Gradient)),
            4 => ("a grain", read(words, noise_words, Self::Noise)),
            5 => ("a cast", read(words, cast_words, Self::Cast)),
            6 => ("a turn in HLS", read(words, hls_words, Self::Hls)),
            7 => ("a cut to steps", read(words, steps_words, Self::Steps)),
            8 => ("a shift of channels", read(words, shift_words, Self::Shift)),
            9 => ("a grey", read(words, greys_words, Self::Greys)),
            10 => ("a glass", read(words, glass_words, Self::Glass)),
            11 => ("a vibrance", read(words, vibrance_words, Self::Vibrance)),
            12 => ("a sharpening", read(words, sharpen_words, Self::Sharpen)),
            13 => ("an edge finder", read(words, edges_words, Self::Edges)),
            14 => ("a height", read(words, Some, Self::Height)),
            15 => ("a move", read(words, moved_words, Self::Moved)),
            16 => ("a wipe", read(words, wipe_words, Self::Wipe)),
            17 => ("a band of light", read(words, band_words, Self::Band)),
            18 => ("a lift off a background", read(words, unmult_words, Self::Unmult)),
            19 => ("a pattern", read(words, pattern_words, Self::Pattern)),
            20 => ("four colours", read(words, four_words, Self::Four)),
            21 => ("a picture laid elsewhere", read(words, placed_words, Self::Placed)),
            22 => ("a wall of tiles", read(words, tiled_words, Self::Tiled)),
            23 => ("a turn round a middle", read(words, polar_words, Self::Polar)),
            24 => ("a picture laid by its rows", rows_words(words).map(Self::Rows)),
            25 => ("a disc", disc_words(words).map(Self::Disc)),
            26 => ("a rim", read(words, rim_words, Self::Rim)),
            27 => ("a picture in OKLab", read(words, in_lab_words, Self::Lab)),
            28 => ("a beam", read(words, beam_words, Self::Beam)),
            29 => ("a solid", read(words, solid_words, Self::Solid)),
            30 => ("a move of inks", read(words, selective_words, Self::Selective)),
            31 => ("a sky", read(words, clouds_words, Self::Clouds)),
            32 => ("a stir", read(words, stirred_words, Self::Stirred)),
            33 => ("a depth", read(words, depth_words, Self::Depth)),
            34 => ("a covering", read(words, |[clear]| (1..=0xffff).contains(&clear).then_some([clear]), Self::Covered)),
            35 => ("a warp", warped_words(words).map(Self::Warped)),
            36 => ("a wall of cells", read(words, cells_words, Self::Cells)),
            37 => ("speed lines", read(words, streaks_words, Self::Streaks)),
            38 => ("a halftone", read(words, screened_words, Self::Screened)),
            _ => return fail(format!("no colour law {law}")),
        };
        read.or_else(|| fail(format!("{name} of {} words, or with one past what it holds", words.len())))
    }

    /// How many pixels it reads to put one, at most ([`Spends`]): what lays
    /// a picture smaller takes the mean of so many places, eight a side the
    /// most, between the four pixels round each.
    fn reads_a_pixel(&self) -> u32 {
        const PLACES: u32 = 8 * 8;
        match self {
            Self::Placed(_) | Self::Warped(_) => 4 * PLACES,
            Self::Rows(rows) => 2 * 4 << (2 * rows.words[4]),
            Self::Tiled(_) => PLACES,
            Self::Disc(disc) => disc.places().max(LAW_READS),
            // Along a row: a middle of each stretch, and of three all.
            Self::Depth([_, reach, step, DEPTH_ACROSS]) if *step > 1 => 2 * (reach / step) + 3 * step + 3,
            Self::Depth([_, count, ..]) => 2 * count + 1,
            Self::Covered(_) => 14,
            // None, but a corner drawn is as long as one read.
            Self::Clouds(sky) => sky.words[3] * PERLIN_CORNERS,
            Self::Stirred(stirred) => stirred.corners(),
            Self::Cells(cells) => points_drawn(cells),
            // Of nine lines at the most, at two times each.
            Self::Streaks(_) => 2 * 9,
            _ => LAW_READS,
        }
    }

    /// The pixels of what it is handed that it reads to put `put`: those —
    /// or, cast, where they fell from, or the ones it reads round them too,
    /// or all a move may read them from.
    pub(crate) fn reads(&self, put: [i32; 4]) -> [i32; 4] {
        let round = |[x, y]: [i32; 2]| [put[0] - x, put[1] - y, put[2] + x, put[3] + y];
        // Past the paper, the nearest of it too.
        let held = |[left, top, right, bottom]: [u32; 4]| {
            let [left, top, right, bottom] = [left, top, right, bottom].map(|side| side as i32);
            [
                put[0].min(put[0].clamp(left, right - 1)),
                put[1].min(put[1].clamp(top, bottom - 1)),
                put[2].max(put[2].clamp(left + 1, right)),
                put[3].max(put[3].clamp(top + 1, bottom)),
            ]
        };
        match self {
            Self::Sharpen(_) | Self::Edges(_) => round([1, 1]),
            Self::Disc(disc) => round(disc.reach()),
            Self::Height(paper) => held(*paper),
            Self::Covered(_) => round([2, 2]),
            Self::Depth([_, count, step, what]) => {
                let [count, step] = [*count, *step].map(|word| word as i32);
                round(match *what {
                    DEPTH_ACROSS => [count + step / 2, 0],
                    DEPTH_STRETCH => [count * step, 0],
                    _ => [0, count * step],
                })
            }
            // Between two pixels where it falls so.
            Self::Cast([_, _, right, down, _]) => {
                let [right, down] = [*right as i32, *down as i32];
                let whole = [right, down].map(|by| by >> PART_BITS);
                let past = [right, down].map(|by| -(-by >> PART_BITS));
                [put[0] - past[0], put[1] - past[1], put[2] - whole[0], put[3] - whole[1]]
            }
            Self::Moved(moved) => moved.reads(put),
            Self::Stirred(stirred) => stirred.round(put),
            Self::Placed(placed) => placed.reads(put),
            // From anywhere on it.
            Self::Tiled(words) => paper_of(words),
            Self::Polar(turn) => paper_of(&turn.words),
            Self::Rows(rows) => paper_of(&rows.words),
            Self::Warped(of) => of.paper(),
            // What stays alone, past the paper, goes by the paper's nearest.
            Self::Band([left, top, right, bottom, 1, ..]) => held([*left, *top, *right, *bottom]),
            _ => put,
        }
    }
}

/// `words` as `law` has them, once `held` finds each no more than it holds —
/// none where they are not as many as it takes.
fn read<const GIVEN: usize, Held>(
    words: &[u32],
    held: fn([u32; GIVEN]) -> Option<Held>,
    law: fn(Held) -> Colour,
) -> Option<Colour> {
    <[u32; GIVEN]>::try_from(words).ok().and_then(held).map(law)
}

/// What a law's kernel makes of the pixel that lies `at`, in its own words.
pub(super) enum Makes {
    /// Of its straight colour, `pixel`, a straight one.
    Straight(&'static str),
    /// Of others, one as it is put: premultiplied.
    Laid(&'static str),
}
use Makes::{Laid, Straight};

impl Makes {
    /// colour.wgsl's `law_at`.
    fn law(&self) -> String {
        let makes = match self {
            Straight(makes) => format!("let pixel = held_straight(at.x, at.y); return blend_premultiplied({makes});"),
            Laid(makes) => format!("return {makes};"),
        };
        format!("fn law_at(at: vec2<i32>) -> vec4<u32> {{ {makes} }}")
    }
}

/// Every law's kernel: the sources it takes, and what they make. Each law's
/// place here is [`ColourPass::run`]'s to name.
const KERNELS: [(&[&str], Makes); 40] = [
    (&[MATRIX_WGSL], Straight("matrix_16(0u, pixel)")),
    (&[HEXCONE_WGSL, LINEAR_WGSL, OKLAB_WGSL, CHANGE_WGSL], Straight("change_16(pixel)")),
    (&[TABLES_WGSL], Straight("tables_16(pixel, on_the_paper(0u, at), law_word(4u) == 1u)")),
    (&[LINEAR_WGSL, BRIGHT_WGSL], Straight("bright_16(pixel)")),
    (&[WIDE_WGSL, DRAWN_WGSL, GRADIENT_WGSL], Straight("gradient_16(pixel, at)")),
    (&[DRAWN_WGSL, NOISE_WGSL], Straight("noise_16(pixel, at)")),
    (&[ROUND_WGSL, CAST_WGSL], Straight("cast_at(at)")),
    (&[HEXCONE_WGSL, HLS_WGSL], Straight("hls_16(pixel)")),
    (&[LUMA_WGSL, STEPS_WGSL], Straight("steps_16(pixel)")),
    (&[LUMA_WGSL, HEXCONE_WGSL, CHANNEL_WGSL, SHIFT_WGSL], Straight("shift_16(pixel, on_the_paper(1u, at))")),
    (&[LINEAR_WGSL, OKLAB_WGSL, SIXTHS_WGSL, GREYS_WGSL], Straight("greys_16(pixel)")),
    (&[LINEAR_WGSL, GLASS_WGSL], Straight("glass_16(pixel)")),
    (&[HEXCONE_WGSL, LINEAR_WGSL, OKLAB_WGSL, VIBRANCE_WGSL], Straight("vibrance_16(pixel)")),
    (&[ROUND_WGSL, SHARPEN_WGSL], Straight("sharpen_16(pixel, at)")),
    (&[ROUND_WGSL, EDGES_WGSL], Straight("edges_16(pixel, at)")),
    (&[LUMA_WGSL, ROUND_WGSL, HEIGHT_WGSL], Laid("height_at(at)")),
    (&[WIDE_WGSL, ROUND_WGSL, KEPT_WGSL, MOVED_WGSL], Laid("moved_at(at)")),
    (&[WIDE_WGSL, WIPE_WGSL], Laid("wipe_at(held_read(at.x, at.y), at)")),
    (&[ROUND_WGSL, LUMA_WGSL, BAND_WGSL], Laid("band_at(at)")),
    (&[UNMULT_WGSL], Laid("unmult_16(held_straight(at.x, at.y))")),
    (&[WIDE_WGSL, SOFT_WGSL, INKED_WGSL, PATTERN_WGSL], Laid("pattern_16(held_straight(at.x, at.y), at)")),
    (&[WIDE_WGSL, DRAWN_WGSL, LINEAR_WGSL, OKLAB_WGSL, FOUR_WGSL], Straight("four_16(pixel, at)")),
    (&[WIDE_WGSL, SOFT_WGSL, RESAMPLE_PLACE_WGSL, ROUND_WGSL, PLACED_WGSL], Laid("placed_at(at)")),
    (&[WIDE_WGSL, ROUND_WGSL, TILED_WGSL], Laid("tiled_at(at)")),
    (&[WIDE_WGSL, ROUND_WGSL, POLAR_WGSL], Laid("polar_at(at)")),
    (&[WIDE_WGSL, ROUND_WGSL, ROWS_WGSL], Laid("rows_at(at)")),
    (&[DISC_WGSL], Laid("disc_at(at)")),
    (&[RIM_WGSL], Straight("rim_16(pixel, at)")),
    (&[LINEAR_WGSL, OKLAB_WGSL, IN_LAB_WGSL], Straight("in_lab_16(pixel)")),
    (&[WIDE_WGSL, SOFT_WGSL, BEAM_WGSL], Laid("beam_16(held_straight(at.x, at.y), at)")),
    (&[SOLID_WGSL], Laid("solid_16(held_straight(at.x, at.y), at)")),
    (&[LINEAR_WGSL, OKLAB_WGSL, SIXTHS_WGSL, SELECTIVE_WGSL], Straight("selective_16(pixel)")),
    (&[WIDE_WGSL, DRAWN_WGSL, PERLIN_WGSL, TONED_WGSL, CLOUDS_WGSL], Straight("clouds_16(pixel, at)")),
    (&[WIDE_WGSL, DRAWN_WGSL, PERLIN_WGSL, ROUND_WGSL, KEPT_WGSL, STIRRED_WGSL], Laid("stirred_at(at)")),
    (&[DEPTH_WGSL], Laid("depth_at(at)")),
    (&[COVERED_WGSL], Laid("covered_at(at)")),
    (&[ROUND_WGSL, WARPED_WGSL], Laid("warped_at(at)")),
    (&[WIDE_WGSL, DRAWN_WGSL, PERLIN_WGSL, WANDERED_WGSL, TONED_WGSL, CELLS_WGSL], Straight("cells_16(pixel, at)")),
    (
        &[WIDE_WGSL, DRAWN_WGSL, PERLIN_WGSL, WANDERED_WGSL, INKED_WGSL, STRIP_WGSL, STREAKS_WGSL],
        Laid("streaks_16(held_straight(at.x, at.y), at)"),
    ),
    (
        &[WIDE_WGSL, LUMA_WGSL, LATTICE_WGSL, STRIP_WGSL, SCREENED_WGSL],
        Laid("screened_16(held_straight(at.x, at.y), at)"),
    ),
];

/// `makes` compiled, a pixel of the picture at a time, from its `sources`.
pub(super) fn kernel(engine: &Engine, sources: &[&str], makes: &Makes) -> wgpu::ComputePipeline {
    compile(engine, &[sources, &[&makes.law()]].concat(), include_str!("colour.wgsl"), "colour_run")
}

/// What the law compiled as `pipeline` ([`kernel`]) makes of what is handed
/// in over `rect` (`hands[0]`), by its `words` and what `more` it reads — its
/// table, the row that tells it —, handed on as `hands[1]` says; it reads
/// `reads` pixels to put one, at most. Submits the work; the caller waits.
pub(super) fn put_by(
    engine: &Engine,
    pipeline: &wgpu::ComputePipeline,
    (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
    (words, more): (&[u32], &[&wgpu::Buffer]),
    reads: u32,
) -> Option<Lent> {
    let per_tile = TILE / GROUP;
    let mut words = words.to_vec();
    words.resize(MATRIX_WORDS, 0);
    let dispatch = Dispatch {
        from: hands[0].held(rect),
        to: hands[1].held(rect),
        words,
        groups: (rect.columns * per_tile, rect.rows * per_tile),
        spends: Spends::square(reads),
    };
    run(engine, pipeline, (tiles, rect, hands), (0, room(engine)), &[dispatch], (more, None))
}

/// What the laws that read round a pixel read it by, and they.
pub(super) const ROUND_WGSL: &str = include_str!("round.wgsl");
const SHARPEN_WGSL: &str = include_str!("sharpen.wgsl");
const EDGES_WGSL: &str = include_str!("edges.wgsl");
const HEIGHT_WGSL: &str = include_str!("height.wgsl");
const BAND_WGSL: &str = include_str!("band.wgsl");
const CAST_WGSL: &str = include_str!("cast.wgsl");

pub(crate) struct ColourPass(Vec<wgpu::ComputePipeline>);

impl ColourPass {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self(engine.side_by_side(KERNELS.map(|(sources, makes)| move || kernel(engine, sources, &makes))))
    }

    /// `colour` over what is handed in over `rect` (`hands[0]`), handed on
    /// as `hands[1]` says. Submits the work; the caller waits.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        colour: &Colour,
    ) -> Option<Lent> {
        let told = match colour {
            Colour::Tables(of) => of.told(),
            _ => [0; 5],
        };
        let bent = match colour {
            Colour::Warped(of) => of.known(rect.pixels()),
            _ => ([0; WARPED_WORDS], Vec::new()),
        };
        let (kernel, words, table): (_, &[u32], Option<&[u32]>) = match colour {
            Colour::Matrix(words) => (0, words, None),
            Colour::Change(of) => (1, &of.words, Some(&of.table[..])),
            Colour::Tables(of) => (2, &told, Some(&of.words[..])),
            Colour::Bright(of) => (3, &of.words, Some(&of.table[..])),
            Colour::Gradient(words) => (4, words, None),
            Colour::Noise(words) => (5, words, None),
            Colour::Cast(words) => (6, words, None),
            Colour::Hls(words) => (7, words, None),
            Colour::Steps(words) => (8, words, None),
            Colour::Shift(words) => (9, words, None),
            Colour::Greys(of) => (10, &of.words, Some(&of.table[..])),
            Colour::Glass(of) => (11, &of.words, Some(&of.table[..])),
            Colour::Vibrance(of) => (12, &of.words, Some(&of.table[..])),
            Colour::Sharpen(words) => (13, words, None),
            Colour::Edges(words) => (14, words, None),
            Colour::Height(words) => (15, words, None),
            Colour::Moved(of) => (16, &of.words, Some(&of.table[..])),
            Colour::Wipe(of) => (17, &of.words, Some(&of.table[..])),
            Colour::Band(words) => (18, words, None),
            Colour::Unmult(words) => (19, words, None),
            Colour::Pattern(of) => (20, &of.words, Some(&of.table[..])),
            Colour::Four(of) => (21, &of.words, Some(&of.table[..])),
            Colour::Placed(of) => (22, &of.words, Some(&of.table[..])),
            Colour::Tiled(words) => (23, words, None),
            Colour::Polar(of) => (24, &of.words, Some(&of.table[..])),
            Colour::Rows(of) => (25, &of.words, Some(&of.table[..])),
            Colour::Disc(of) => (26, &of.words, Some(&of.table[..])),
            Colour::Rim(words) => (27, words, None),
            Colour::Lab(of) => (28, &of.words, Some(&of.table[..])),
            Colour::Beam(of) => (29, &of.words, Some(&of.table[..])),
            Colour::Solid(words) => (30, words, None),
            Colour::Selective(of) => (31, &of.words, Some(&of.table[..])),
            Colour::Clouds(sky) => (32, &sky.words, Some(&sky.table[..])),
            Colour::Stirred(of) => (33, &of.words, Some(&of.table[..])),
            Colour::Depth(words) => (34, words, None),
            Colour::Covered(words) => (35, words, None),
            Colour::Warped(_) => (36, &bent.0, Some(&bent.1)),
            Colour::Cells(of) => (37, &of.words, Some(&of.table[..])),
            Colour::Streaks(of) => (38, &of.words, Some(&of.table[..])),
            Colour::Screened(of) => (39, &of.words, Some(&of.table[..])),
        };
        let table = table.map(|table| words_buffer(engine, "a law's table", table, wgpu::BufferUsages::STORAGE));
        let more = table.as_ref();
        put_by(engine, &self.0[kernel], (tiles, rect, hands), (words, more.as_slice()), colour.reads_a_pixel())
    }
}
