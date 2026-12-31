//! The effect chain on a real GPU: each op as its kernel or the executor's
//! row puts it, the ops one after another, and the rectangle a chain runs
//! over — checked against the executor's and the matrix's own hands, never
//! against a CPU copy of a kernel (`kernels/mod.rs` has why).

use std::sync::OnceLock;

use super::{
    Against, Chain, ChainRead, Colour, Kept, LensSince, MapTiles, Op, Put, Stored, each_pixel, laid_as, picture_bytes, tiles_of,
};
use crate::kernels::composite::tests::{
    KEY_GREEN, KEY_RED, Pool, contrast, half, key_run, keyed_by_hand, pixel_at, rig as composite_rig,
    spotted, texel,
};
use crate::device::Engine;
use crate::kernels::composite::{Composite, KeyChain, Lent, TILE, TILE_TEXELS, TileAt, WHOLE};
use crate::kernels::effects::blur::{Hands, TileRect};
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::blur::gaussian::{Blur, Way};
use crate::kernels::effects::blur::iris::{Focus, Iris};
use crate::kernels::effects::blur::lens::{BlurMap, Lens, Light, MapChannel};
use crate::kernels::effects::blur::line::LinePass;
use crate::kernels::effects::blur::mix::Laying;
use crate::kernels::effects::change_tests::{change, told as changing};
use crate::kernels::effects::matrix_tests::{each, graded};
use crate::kernels::effects::tables_tests::tables;
use crate::kernels::effects::{Tables, matrix_words};
use crate::kernels::effects::tests::rgba;
use crate::kernels::composite::abi::gpu_engine_lens_render_read_unwaited;
use crate::kernels::plugin::{GivenUp, Pace};
use crate::kernels::plugin::abi::gpu_engine_plugin_made_free;
use crate::kernels::pool::folded_tests::{has_told, numbered, told, told_within};
use crate::kernels::shared::{built_here, le_words};
use crate::testing::{an_engine_of_its_own, last_error, read_buffer};
use crate::told::Listener;

/// The chain's blurs, compiled once on the executor's device for every
/// test here (blend's tests have why), and that device's pace measured with
/// them, as an app has the two made ready (`gpu_engine_composite_chains`).
fn chain() -> &'static Chain {
    static CHAIN: OnceLock<Chain> = OnceLock::new();
    CHAIN.get_or_init(|| {
        let engine = composite_rig().engine;
        Pace::of(engine).expect("the pace");
        Chain::new(engine)
    })
}

// One more effect is one more compile, and no more of a wait: the app
// stands behind its window till the chain's are through (`Chain::new`). At
// the least the 28 there are first: eight passes', the lens's three and the
// seventeen colour laws'.
#[test]
fn a_chains_passes_are_handed_to_the_compiler_at_once() {
    let engine = an_engine_of_its_own();
    let handed = |there: &dyn Fn(usize) -> bool| {
        let begun = std::time::Instant::now();
        while !there(engine.compiles_handed_not_taken()) && begun.elapsed().as_secs() < 20 {
            std::thread::yield_now();
        }
        engine.compiles_handed_not_taken()
    };
    let held = engine.compiles_held();
    assert_eq!(handed(&|jobs| jobs == 0), 0, "each hold on a thread of its own");
    std::thread::scope(|scope| {
        scope.spawn(|| Chain::new(&engine));
        let at_once = handed(&|jobs| jobs >= 28);
        drop(held);
        assert!(at_once >= 28, "{at_once} at once");
    });
}

/// Wider than tall and left of the origin, so a tile counted by the wrong
/// side or from the wrong corner lands elsewhere.
const RECT: TileRect = TileRect {
    x0: -1,
    y0: 0,
    columns: 3,
    rows: 2,
};

/// [`RECT`]'s tiles, row by row.
const TILES: [(i32, i32); 6] = [(-1, 0), (0, 0), (1, 0), (-1, 1), (0, 1), (1, 1)];

/// [`RECT`]'s tiles holding `pixel`, as a chain reads them: the store's
/// page of them, tile after tile row by row.
pub(super) fn tiles(pixel: impl Fn(i32, i32) -> u32) -> wgpu::Buffer {
    tiles_on(composite_rig().engine, pixel)
}

/// [`tiles`], on `engine`.
fn tiles_on(engine: &Engine, pixel: impl Fn(i32, i32) -> u32) -> wgpu::Buffer {
    let mut pool = Pool::default();
    pool.drawn(pixel, (RECT.x0, RECT.y0), (RECT.columns, RECT.rows), |_, _| Some(0));
    pool.upload(engine).swap_remove(0)
}

/// `tiles` through `ops`, held as the chain put them — a spare of the
/// tests' engine, the next run's to write over once let go of —, or
/// `None` where the chain refused them.
pub(super) fn chained(tiles: wgpu::Buffer, ops: &[Op]) -> Option<Lent> {
    chained_over(tiles, Stored { pages: &[], sets: &[] }, ops)
}

/// [`chained`], the ops reading `stored` beside the tiles.
fn chained_over(tiles: wgpu::Buffer, stored: Stored, ops: &[Op]) -> Option<Lent> {
    let (rig, chain) = (composite_rig(), chain());
    let built = built_here();
    let put = chain.run(rig.engine, &rig.composite, stored, Some(Lent::alone(tiles)), (RECT, RECT), ops);
    // The app stands behind its window till the chain's kernels are made
    // (`Chain::new`): one made as an effect is first run stops the canvas.
    assert_eq!(built_here(), built, "an effect runs on the kernels a chain is made with");
    put
}

/// The tiles over `rect` holding `pixels` at `picture`, clear elsewhere:
/// a plug-in's picture as a chain lays it, made here by hand — what the
/// device's tiled run of a plug-in is checked against (plugin/tests.rs).
pub(crate) fn put_over(engine: &Engine, rect: TileRect, picture: [i32; 4], pixels: &[u8]) -> Option<wgpu::Buffer> {
    if pixels.len() != picture_bytes(picture) {
        return crate::fail(format!("{} bytes put over {picture:?}", pixels.len()));
    }
    let mut tiles = vec![0u8; (rect.columns * rect.rows) as usize * TILE_TEXELS as usize * 4];
    each_pixel(picture, rect, |at, tile| {
        tiles[tile..tile + 4].copy_from_slice(&pixels[at..at + 4]);
    });
    Some(engine.filled(
        "chain put",
        &tiles,
        wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
    ))
}

/// Every pixel of [`RECT`], row by row of the canvas.
pub(super) fn pixels() -> impl Iterator<Item = (i32, i32)> {
    let side = TILE as i32;
    (0..2 * side).flat_map(move |y| (-side..2 * side).map(move |x| (x, y)))
}

/// What `out` holds over [`RECT`], A<<24|B<<16|G<<8|R, in [`pixels`]'
/// order.
pub(super) fn held(out: &Lent) -> Vec<u32> {
    let bytes = read_buffer(composite_rig().engine, out.buffer());
    pixels()
        .map(|(x, y)| u32::from_le_bytes(pixel_at(&bytes, &TILES, x, y)))
        .collect()
}

/// Asserts `got` is `want`, naming the first pixel where it is not.
fn assert_same(got: &[u32], want: &[u32]) {
    if let Some(i) = (0..want.len()).find(|&i| got[i] != want[i]) {
        let (x, y) = pixels().nth(i).expect("a pixel of the rectangle");
        panic!("({x}, {y}) holds {:#010x}, not {:#010x}", got[i], want[i]);
    }
}

/// A square, standing square — its turns by square roots alone.
fn square() -> Iris {
    let half = 0.5f64.sqrt();
    Iris {
        sides: 4,
        roundness: 0.0,
        aspect: 1.0,
        turn: [1.0, 0.0],
        half_side: [half, half],
        side: [0.0, 1.0],
    }
}

/// A lens blur 3 pixels out, nothing past its picture — so the picture an op
/// names is the one it blurs over (a paper repeated hid it, mutant c08).
pub(crate) fn lens() -> Lens {
    Lens {
        iris: square(),
        radius: 3.0,
        fringe: 0.0,
        softness: 0.0,
        colours: [1.0; 3],
        light: Light::STORED,
        paper: None,
    }
}

/// The pixels of [`RECT`], [left, top, right, bottom).
const PICTURE: [i32; 4] = [-128, 0, 256, 256];

/// A Gaussian of sigma `across` reaching 3 and `down` reaching 2, reading
/// the picture inside [`RECT`]'s by `edge` and putting past it.
pub(crate) fn blur(across: f64, down: f64, edge: Edge) -> Blur {
    Blur {
        across: Way { sigma: across, reach: 3 },
        down: Way { sigma: down, reach: 2 },
        picture: [-90, 20, 180, 230],
        edge,
        puts: [-100, 10, 200, 240],
    }
}

/// Tile k of a chain's rectangle is slot k of its page, the rectangle's
/// tiles taken row by row — as a blur lays them, and the store a row's.
#[test]
fn a_chain_s_tiles_lie_row_by_row() {
    assert_eq!(tiles_of(RECT), TILES);
    let set = laid_as(RECT, 3);
    assert_eq!((set.x0, set.y0, set.columns, set.rows), (-1, 0, 3, 2));
    let slots: Vec<_> = (0..6).map(|slot| Some(TileAt { page: 3, slot })).collect();
    assert_eq!(*set.tiles, slots);
}

/// A colour matrix lays what the executor's row lays through it: every
/// stored pixel through the matrix, and nothing where that leaves no alpha
/// — a faint pixel's colour through a matrix of no exact sums too, which
/// premultiplied on the 16-bit scale and stored back would lie a level off
/// it here and there (mutant m17, 12-16: the colour's pass between tiles).
#[test]
fn a_colour_matrix_is_the_executor_s_row_through_it() {
    let hashed: fn(i32, i32) -> u32 = |x, y| texel(91, x, y);
    let faint: fn(i32, i32) -> u32 =
        |x, y| texel(92, x, y) & 0x00ff_ffff | (1 + (x + y).rem_euclid(3) as u32) << 24;
    for (picture, matrix) in [(hashed, contrast()), (faint, graded(1.37, -41.2))] {
        let words = matrix_words(&matrix).expect("a matrix in range");
        let out = chained(tiles(picture), &[Op::Colour(Colour::Matrix(words))]).expect("chain");
        let stored: Vec<u32> = pixels().map(|(x, y)| picture(x, y)).collect();
        let want: Vec<u32> = each(matrix, &stored)
            .into_iter()
            .map(|word| if word >> 24 == 0 { 0 } else { word })
            .collect();
        assert_same(&held(&out), &want);
    }
}

/// A run of keys keys every pixel it reads against that pixel's alpha, in
/// each of the executor's runs it is held in — two here, as a run of more
/// keys than one of them holds is.
#[test]
fn a_key_run_keys_what_it_reads() {
    let picture = |x, y| spotted(92, x, y);
    let keys = KeyChain {
        runs: vec![key_run(KEY_RED, false, half), key_run(KEY_GREEN, false, half)],
    };
    let out = chained(tiles(picture), &[Op::Keys(keys)]).expect("chain");
    let keyed = |pixel| keyed_by_hand(keyed_by_hand(pixel, KEY_RED, half), KEY_GREEN, half);
    let want: Vec<u32> = pixels().map(|(x, y)| keyed(picture(x, y))).collect();
    assert_same(&held(&out), &want);
}

/// Each blur of a chain is its kernel's, run on the chain's rectangle with
/// the op's own settings — a Gaussian's two sigmas each its way, a lens
/// through its map. Each case is told from a near one, so a setting lost on
/// the way could not pass.
#[test]
fn each_blur_of_a_chain_is_its_kernel_s() {
    let engine = composite_rig().engine;
    let picture = |x, y| texel(93, x, y);
    let blurred = |op: Op| held(&chained(tiles(picture), &[op]).expect("chain"));

    let gaussian = |blur: Blur| {
        let out = chain().gaussian.run(engine, (&tiles(picture), RECT, [Hands::Tiles; 2]), &blur);
        held(&out.expect("blur"))
    };
    let repeated = blur(1.0, 0.7, Edge::Repeat);
    assert_same(&blurred(Op::Gaussian(repeated)), &gaussian(repeated));
    assert_ne!(gaussian(repeated), gaussian(blur(0.7, 1.0, Edge::Repeat)));
    assert_ne!(blurred(Op::Gaussian(blur(1.0, 0.7, Edge::Nothing))), gaussian(repeated));

    let plate = [-100, 10, 200, 240];
    let passes = vec![LinePass::along([1.5, 0.5], 7)];
    let line = |edge| {
        let out = chain().line.run(engine, (&tiles(picture), RECT, [Hands::Tiles; 2]), (plate, edge), &passes);
        held(&out.expect("blur"))
    };
    let wrapped = Op::Line { plate, edge: Edge::Wrap, passes: passes.clone() };
    assert_same(&blurred(wrapped), &line(Edge::Wrap));
    assert_ne!(line(Edge::Wrap), line(Edge::Nothing));

    let map_tiles = tiles(|x, y| texel(94, x, y));
    let laid = Lent::alone(map_tiles.clone());
    let map = BlurMap {
        tiles: &map_tiles,
        channel: MapChannel::Red,
        focus: Focus {
            focal: 0.0,
            inverts: false,
        },
    };
    let by_lens = |map| {
        let out = chain().lens.run(engine, (&tiles(picture), RECT, [Hands::Tiles; 2]), PICTURE, &lens(), map);
        held(&out.expect("blur"))
    };
    let mapped = Op::Lens {
        picture: PICTURE,
        lens: lens(),
        map: Some(BlurMap {
            tiles: MapTiles::Laid(&laid),
            channel: map.channel,
            focus: map.focus,
        }),
    };
    assert_same(&blurred(mapped), &by_lens(Some(map)));
    assert_ne!(by_lens(Some(map)), by_lens(None));
}

/// From one blur to the next a chain hands the pixels on as a blur keeps
/// them between its own passes, no byte rounded (I-226 ①, 🗣️유저
/// 2026-12-16 「공통 바닥부터」 — fx 사이 16bit 이상): so a blur cut into
/// its passes, an op each, is the blur byte for byte — a Gaussian's two
/// ways, the columns' reading the whole of what the rows' put, and a blur
/// along a way's passes. Handed tiles between them, as each op run alone
/// hands, it is not.
#[test]
fn a_blur_cut_into_its_passes_is_the_blur() {
    let picture = |x, y| spotted(97, x, y);
    let in_turn = |ops: &[Op]| held(&chained(tiles(picture), ops).expect("chain"));
    let one_by_one = |ops: &[Op]| {
        let first = chained(tiles(picture), &ops[..1]).expect("chain");
        held(&chained(first.buffer().clone(), &ops[1..]).expect("chain"))
    };

    let whole = blur(1.0, 0.7, Edge::Nothing);
    let rows = Blur {
        down: Way { sigma: 0.0, reach: 0 },
        ..whole
    };
    let columns = Blur {
        across: Way { sigma: 0.0, reach: 0 },
        picture: whole.puts,
        ..whole
    };
    let gaussian = in_turn(&[Op::Gaussian(whole)]);
    let ways = [Op::Gaussian(rows), Op::Gaussian(columns)];
    assert_same(&in_turn(&ways), &gaussian);
    assert_ne!(one_by_one(&ways), gaussian, "the premise: a byte between the two is lost");

    // A pass that moves no pixel hands them on as they were read: the
    // Gaussian after it, both its ways reading what it handed, is the
    // Gaussian alone.
    let still = Op::Line {
        plate: [-100, 10, 200, 240],
        edge: Edge::Nothing,
        passes: vec![LinePass::along([0.0, 0.0], 1)],
    };
    assert_same(&in_turn(&[still, Op::Gaussian(whole)]), &gaussian);

    // Over the whole rectangle, so what is handed reaches its first column
    // and its last (a plane a pixel off lost one, mutant m8, 12-16).
    let plate = PICTURE;
    let passes = [LinePass::along([1.5, 0.5], 7), LinePass::along([-0.5, 1.5], 5)];
    let along = in_turn(&[Op::Line { plate, edge: Edge::Nothing, passes: passes.to_vec() }]);
    let each = passes.map(|pass| Op::Line { plate, edge: Edge::Nothing, passes: vec![pass] });
    assert_same(&in_turn(&each), &along);
    assert_ne!(one_by_one(&each), along, "the premise: a byte between the two is lost");
}

/// A colour matrix a blur meets takes the blur's pixels and hands its own
/// on as the blur keeps them, no byte rounded (I-226 ①): the straight
/// pixel worked out of a plane's and premultiplied again is the very
/// pixel, and a stored word's widened and premultiplied is what a blur
/// reads of it — so the identity before a blur, after it and between two
/// is no op at all. A matrix that changes the pixels puts other bytes than
/// it puts handed tiles.
#[test]
fn a_colour_a_blur_meets_is_handed_unrounded() {
    let picture = |x, y| spotted(98, x, y);
    let in_turn = |ops: &[Op]| held(&chained(tiles(picture), ops).expect("chain"));
    let one_by_one = |ops: &[Op]| {
        let first = chained(tiles(picture), &ops[..1]).expect("chain");
        held(&chained(first.buffer().clone(), &ops[1..]).expect("chain"))
    };
    let matrix = |m| Op::Colour(Colour::Matrix(matrix_words(&m).expect("a matrix in range")));
    let gaussian = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let line = Op::Line {
        plate: PICTURE,
        edge: Edge::Nothing,
        passes: vec![LinePass::along([1.5, 0.5], 7)],
    };
    let both = in_turn(&[gaussian.clone(), line.clone()]);
    let same: fn(u32) -> u32 = |c| c * 257;
    let turned: fn(u32) -> u32 = |c| (255 - c) * 257;
    let laid = |channels| Op::Colour(Colour::Tables(Tables { words: tables(channels), paper: PICTURE, whole: false }));
    for identity in [matrix(graded(1.0, 0.0)), AS_IT_IS, chooses_nothing(), laid([same; 4])] {
        assert_same(&in_turn(&[gaussian.clone(), identity.clone(), line.clone()]), &both);
        for blurred in [&gaussian, &line] {
            let alone = in_turn(std::slice::from_ref(blurred));
            assert_same(&in_turn(&[blurred.clone(), identity.clone()]), &alone);
            assert_same(&in_turn(&[identity.clone(), blurred.clone()]), &alone);
        }
    }
    for steep in [matrix(graded(3.0, -255.0)), greens_reds(), laid([turned, turned, turned, same])] {
        for blurred in [&gaussian, &line] {
            let ops = [blurred.clone(), steep.clone()];
            assert_ne!(in_turn(&ops), one_by_one(&ops), "the premise: a byte between the two is lost");
        }
    }
}

/// Each channel taken from itself, on no paper (`shift.wgsl`'s words): an op
/// that leaves every pixel as it was, for what comes after to read a plane.
pub(super) const AS_IT_IS: Op = Op::Colour(Colour::Shift([0, 1, 2, 3, 0, 0, 0, 0]));

/// A colour change that chooses no colour but one no picture here has.
fn chooses_nothing() -> Op<'static> {
    Op::Colour(Colour::Change(changing(change(0, [257, 0, 0, 0], [0; 5], [0; 8]))))
}

/// One that makes green of every colour whose hue lies within a sixth of the
/// way round of red's, less the further it is.
fn greens_reds() -> Op<'static> {
    let green = [0, 0, -61313, 47055, 0, 0, 0, 227132];
    Op::Colour(Colour::Change(changing(change(1, [14297, 8001, 0, 0], [16, 16368, 0, 0, 0], green))))
}

/// A colour change between tiles: no pixel of a colour it does not choose
/// is another, at any alpha, and one it chooses keeps its alpha.
#[test]
fn a_colour_change_leaves_what_it_does_not_choose() {
    let picture = |x: i32, y: i32| match (x + y).rem_euclid(4) {
        0 => rgba(255, 0, 0, 255),
        1 => rgba(255, 0, 0, (x & 0xff) as u32),
        _ => rgba(12, (y & 0xff) as u32, 240, (x & 0xff) as u32),
    };
    let ran = |change| held(&chained(tiles(picture), &[change]).expect("chain"));
    let (kept, greened) = (ran(chooses_nothing()), ran(greens_reds()));
    for ((x, y), (kept, greened)) in pixels().zip(kept.into_iter().zip(greened)) {
        let was = picture(x, y);
        let is_clear = was >> 24 == 0;
        let red = (x + y).rem_euclid(4) < 2;
        let green = rgba(0, 255, 0, was >> 24);
        assert_eq!(kept, if is_clear { 0 } else { was }, "({x}, {y})");
        assert_eq!(greened, if is_clear { 0 } else if red { green } else { was }, "({x}, {y})");
    }
}

/// Tables between tiles: each channel of a pixel by its own table, a clear
/// pixel black, shown where the paper holds it — its first row and column
/// in, its last ones the last it holds — and clear past it, whatever its
/// bytes hold; ink past the paper goes through them as ink on it does.
#[test]
fn tables_show_what_is_clear_on_the_paper_alone() {
    let paper = [-3, 5, 70, 200];
    let ink = |x: i32, y: i32| (x + y).rem_euclid(3) == 0;
    let picture = |x: i32, y: i32| if ink(x, y) { rgba(10, 20, 30, 128) } else { rgba(9, 9, 9, 0) };
    let words = tables([|c| c * 257 + 257, |c| c * 514, |c| (255 - c) * 257, |c| 8 * 257 + c * 257 / 2]);
    let ops = [Op::Colour(Colour::Tables(Tables { words, paper, whole: false }))];
    let got = held(&chained(tiles(picture), &ops).expect("chain"));
    for ((x, y), got) in pixels().zip(got) {
        let on_paper = (-3..70).contains(&x) && (5..200).contains(&y);
        let want = if ink(x, y) {
            rgba(11, 40, 225, 72)
        } else if on_paper {
            rgba(1, 0, 255, 8)
        } else {
            0
        };
        assert_eq!(got, want, "({x}, {y})");
    }
}

/// A lens blur a blur meets takes the blur's pixels and hands its own on
/// as the blur keeps them, no byte rounded (I-226 ①): a lens of one pixel
/// in its stored light gives each pixel back — so before a blur, after it
/// and between two it is no op at all, as is a lens wherever its map is in
/// focus. In linear light it hands an opaque picture's bytes back through
/// sRGB's curve on the 16-bit scale, so is no op before a blur either; and
/// it puts other bytes than it puts handed tiles.
#[test]
fn a_lens_a_blur_meets_is_handed_unrounded() {
    let picture = |x, y| spotted(99, x, y);
    let in_turn = |ops: &[Op]| held(&chained(tiles(picture), ops).expect("chain"));
    let one_by_one = |ops: &[Op]| {
        let first = chained(tiles(picture), &ops[..1]).expect("chain");
        held(&chained(first.buffer().clone(), &ops[1..]).expect("chain"))
    };
    let opaque = |ops: &[Op]| {
        held(&chained(tiles(|x, y| texel(97, x, y) | 0xff00_0000), ops).expect("chain"))
    };
    let lensed = |radius, light| Op::Lens {
        picture: PICTURE,
        lens: Lens { radius, light, ..lens() },
        map: None,
    };
    let pixel = lensed(0.5, Light::STORED);
    let gaussian = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let line = Op::Line {
        plate: PICTURE,
        edge: Edge::Nothing,
        passes: vec![LinePass::along([1.5, 0.5], 7)],
    };
    let blurred = in_turn(std::slice::from_ref(&gaussian));
    assert_same(&in_turn(&[gaussian.clone(), pixel.clone()]), &blurred);
    assert_same(&in_turn(&[pixel.clone(), gaussian.clone()]), &blurred);
    // Where its map is in focus the lens gives the pixel it is handed back.
    let map_tiles = Lent::alone(tiles(|_, _| 0xff00_0000));
    let in_focus = Op::Lens {
        picture: PICTURE,
        lens: lens(),
        map: Some(BlurMap {
            tiles: MapTiles::Laid(&map_tiles),
            channel: MapChannel::Red,
            focus: Focus {
                focal: 0.0,
                inverts: false,
            },
        }),
    };
    assert_same(&in_turn(&[gaussian.clone(), in_focus]), &blurred);
    let both = in_turn(&[gaussian.clone(), line.clone()]);
    assert_same(&in_turn(&[gaussian.clone(), pixel, line]), &both);
    let linear = Light { linear: true, ..Light::STORED };
    let gaussian_alone = opaque(std::slice::from_ref(&gaussian));
    assert_same(&opaque(&[lensed(0.5, linear), gaussian.clone()]), &gaussian_alone);
    for ops in [[gaussian.clone(), lensed(3.0, linear)], [lensed(3.0, linear), gaussian]] {
        assert_ne!(in_turn(&ops), one_by_one(&ops), "the premise: a byte between the two is lost");
    }
}

/// What each op puts into buffers taken again — every spare scribbled
/// over, as holding what another run left there — is what it puts into
/// ones made new: a blur zeroes the tiles it puts before its passes and
/// reads its planes only where a pass put them, and a colour step puts
/// every tile whole. On a device of the test's own, whose spares are no
/// other test's.
#[test]
fn each_op_puts_into_buffers_taken_again_what_it_puts_into_new_ones() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let chain = Chain::new(&engine);
    let map_tiles = tiles_on(&engine, |x, y| texel(96, x, y));
    let laid = Lent::alone(map_tiles.clone());
    let map = BlurMap {
        tiles: MapTiles::Laid(&laid),
        channel: MapChannel::Luminance,
        focus: Focus {
            focal: 128.0,
            inverts: true,
        },
    };
    let ops = [
        Op::Keys(KeyChain {
            runs: vec![key_run(KEY_RED, false, half)],
        }),
        Op::Colour(Colour::Matrix(matrix_words(&graded(0.5, 40.0)).expect("a matrix in range"))),
        Op::Gaussian(blur(1.0, 0.7, Edge::Nothing)),
        Op::Line {
            plate: [-100, 10, 200, 240],
            edge: Edge::Nothing,
            passes: vec![LinePass::along([1.5, 0.5], 7), LinePass::along([-0.5, 1.5], 5)],
        },
        // Over a picture inside the rectangle, as the other two put.
        Op::Lens {
            picture: [-100, 10, 200, 240],
            lens: lens(),
            map: Some(map),
        },
        // The map's tiles as a set a plug-in made.
        Op::Put(Put::Landed(0)),
    ];
    let sets = [laid_as(RECT, 0)];
    let ran = |op: &Op| {
        let tiles = Lent::alone(tiles_on(&engine, |x, y| spotted(95, x, y)));
        let stored = Stored { pages: std::slice::from_ref(&map_tiles), sets: &sets };
        let put = chain.run(&engine, &composite, stored, Some(tiles), (RECT, RECT), std::slice::from_ref(op));
        let bytes = read_buffer(&engine, put.expect("chain").buffer());
        bytes[..TILES.len() * TILE_TEXELS as usize * 4].to_vec()
    };
    // The buffers each makes, every one a spare: the tiles it puts and,
    // of a blur, the planes its passes put in — the Gaussian's rows and
    // the blur along a way's first pass one each, the pass after reading
    // it —, and of the lens blur its sums and run totals.
    let buffers = [1, 1, 2, 2, 3, 1];
    for (at, op) in ops.iter().enumerate() {
        engine.spares.let_go();
        let before = engine.spares.made();
        let new = ran(op);
        assert!(new.iter().any(|&byte| byte != 0), "the premise: op {at} puts a picture");
        let made = engine.spares.made();
        assert_eq!(made - before, buffers[at], "each buffer op {at} made is a spare");
        engine.spares.scribble(&engine);
        assert!(ran(op) == new, "op {at}");
        assert_eq!(engine.spares.made(), made, "the premise: op {at} took each of its buffers again");
    }
}

/// A chain's ops run one after another, each on what the one before put —
/// so the chain is its ops chained one at a time, but a blur or a colour and
/// the blur after it at once, which hand their pixels on unrounded
/// ([`a_blur_cut_into_its_passes_is_the_blur`],
/// [`a_colour_a_blur_meets_is_handed_unrounded`]); and not them in
/// another order.
#[test]
fn a_chain_runs_its_ops_one_after_another() {
    let picture = |x, y| spotted(95, x, y);
    let map_tiles = Lent::alone(tiles(|x, y| texel(96, x, y)));
    let ops = || {
        let tint = matrix_words(&graded(0.5, 40.0)).expect("a matrix in range");
        vec![
            Op::Keys(KeyChain {
                runs: vec![key_run(KEY_RED, false, half)],
            }),
            Op::Colour(Colour::Matrix(matrix_words(&contrast()).expect("a matrix in range"))),
            Op::Gaussian(blur(1.0, 0.7, Edge::Nothing)),
            Op::Line {
                plate: [-100, 10, 200, 240],
                edge: Edge::Nothing,
                passes: vec![LinePass::along([1.5, 0.5], 7)],
            },
            Op::Lens {
                picture: PICTURE,
                lens: lens(),
                map: Some(BlurMap {
                    tiles: MapTiles::Laid(&map_tiles),
                    channel: MapChannel::Luminance,
                    focus: Focus {
                        focal: 128.0,
                        inverts: true,
                    },
                }),
            },
            Op::Colour(Colour::Matrix(tint)),
        ]
    };
    let whole = held(&chained(tiles(picture), &ops()).expect("chain"));

    let steps = ops();
    let mut put = Lent::alone(tiles(picture));
    // The contrast, the three blurs and the tint after them, at once.
    for at in [0..1, 1..6] {
        put = chained(put.buffer().clone(), &steps[at]).expect("chain");
    }
    assert_same(&whole, &held(&put));

    let mut turned = ops();
    turned.reverse();
    assert_ne!(whole, held(&chained(tiles(picture), &turned).expect("chain")));
}

/// A chain of no op is no chain: a plan leaves it out.
#[test]
fn a_chain_of_no_op_is_refused() {
    assert!(chained(tiles(|_, _| 0), &[]).is_none());
}

/// A map drawn from rows is the executor's to draw before the chain runs
/// (`Composite::chained`): a chain handed one refuses it, and reads it as
/// no map nowhere.
#[test]
fn a_chain_refuses_a_map_still_to_be_drawn() {
    let map = BlurMap {
        tiles: MapTiles::Drawn(&[]),
        channel: MapChannel::Red,
        focus: Focus {
            focal: 0.0,
            inverts: false,
        },
    };
    let op = Op::Lens {
        picture: PICTURE,
        lens: lens(),
        map: Some(map),
    };
    assert!(chained(tiles(|x, y| texel(95, x, y)), &[op]).is_none());
}

/// A plug-in's step reads what the chain had come to: what the op before
/// it put is handed on as it is, and what the host is given of it is those
/// pixels, clear past the tiles the chain ran over.
#[test]
fn a_read_keeps_what_the_chain_came_to_and_hands_it_on() {
    let side = TILE as i32;
    let came_to = |x, y| texel(96, x, y);
    let read = ChainRead::default();
    let op = Op::Read { read: read.clone(), rows: Vec::new(), map: None, unrounded: false };
    let out = chained(tiles(came_to), &[op]).expect("chain");
    assert_same(&held(&out), &pixels().map(|(x, y)| came_to(x, y)).collect::<Vec<_>>());

    // A pixel left of the chain's rectangle, then pixels of its first two
    // tiles either side of their seam, one row a tile up.
    let (left, right, y) = (-side - 1, -side + 2, side - 1);
    let bytes = read
        .pixels(composite_rig().engine, [left, y, right, y + 1], None)
        .expect("kept");
    let want: Vec<u8> = (left..right)
        .flat_map(|x| if x < -side { 0 } else { came_to(x, y) }.to_le_bytes())
        .collect();
    assert_eq!(bytes, want);
}

/// A read for a lens run apart keeps what the op before it put as the lens
/// in the chain reads it — a blur's pixels unrounded (🗣️I-226-Q1) — and
/// hands it on so: a blur past it reads what it would with no read
/// between, and tiles go where no plane is taken. The lens run over what
/// it kept puts what the lens in the chain puts, byte for byte. A plug-in's
/// read keeps tiles, as its SDK reads them: a blur past it reads them
/// rounded.
#[test]
fn a_read_for_a_lens_keeps_and_hands_on_a_blur_s_pixels_unrounded() {
    let picture = |x, y| texel(95, x, y);
    let in_turn = |ops: &[Op]| held(&chained(tiles(picture), ops).expect("chain"));
    let gaussian = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let line = Op::Line { plate: PICTURE, edge: Edge::Nothing, passes: vec![LinePass::along([1.5, 0.5], 7)] };
    let keys = Op::Keys(KeyChain { runs: vec![key_run(KEY_RED, false, half)] });
    let read = |unrounded| Op::Read { read: ChainRead::default(), rows: Vec::new(), map: None, unrounded };
    let blurs = in_turn(&[gaussian.clone(), line.clone()]);
    assert_same(&in_turn(&[gaussian.clone(), read(true), line.clone()]), &blurs);
    assert_ne!(in_turn(&[gaussian.clone(), read(false), line.clone()]), blurs, "the premise: a plug-in's read rounds");
    assert_same(&in_turn(&[gaussian.clone(), read(true)]), &in_turn(std::slice::from_ref(&gaussian)));
    assert_same(&in_turn(&[gaussian.clone(), read(true), keys.clone()]), &in_turn(&[gaussian.clone(), keys.clone()]));
    assert_same(&in_turn(&[keys.clone(), read(true), line.clone()]), &in_turn(&[keys, line]));

    let kept = ChainRead::default();
    let op = Op::Read { read: kept.clone(), rows: Vec::new(), map: None, unrounded: true };
    chained(tiles(picture), &[gaussian.clone(), op]).expect("chain");
    let Kept { tiles: handed, hands, rect, .. } = kept.kept().expect("kept");
    assert_eq!(hands, Hands::Plane);
    let engine = composite_rig().engine;
    let apart = chain().lens.run(engine, (handed.buffer(), rect, [hands, Hands::Tiles]), PICTURE, &lens(), None);
    let lensed = Op::Lens { picture: PICTURE, lens: lens(), map: None };
    assert_same(&held(&apart.expect("lens")), &in_turn(&[gaussian, lensed]));
}

/// A lens run apart over a read for it — handed over with no wait, on the
/// executor's blurs — puts what the lens in the chain puts, byte for byte:
/// a blur before it read unrounded, its map read as it was laid, and its
/// own mix after it, where its effect lays less than all of it — and a blur
/// after it reads what it made as one after the lens in the chain does,
/// unrounded. It is told once it has, its picture over the chain's
/// rectangle, put by a plan as it is; told failed over a read no plan ran
/// through; and a lens or a mix refused as it is asked is handed over to
/// none.
#[test]
fn a_lens_run_apart_puts_what_the_lens_in_the_chain_puts() {
    let rig = composite_rig();
    let picture = |x, y| texel(95, x, y);
    let gaussian = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let laid = Lent::alone(tiles(|x, y| texel(94, x, y)));
    let focus = Focus { focal: 100.0, inverts: false };
    let map = BlurMap { tiles: MapTiles::Laid(&laid), channel: MapChannel::Luminance, focus };
    let read = ChainRead::default();
    let reading = Op::Read { read: read.clone(), rows: Vec::new(), map: Some(map), unrounded: true };
    chained(tiles(picture), &[gaussian.clone(), reading]).expect("chain");
    let lensed = Op::Lens { picture: PICTURE, lens: lens(), map: Some(map) };
    let in_the_chain = held(&chained(tiles(picture), &[gaussian.clone(), lensed.clone()]).expect("chain"));
    let mixed = Op::Mix { mix: WHOLE / 3, against: Against::Back(1), by: None };
    let mixing = [gaussian.clone(), lensed.clone(), mixed.clone()];
    let mixed_in_the_chain = held(&chained(tiles(picture), &mixing).expect("chain"));
    assert_ne!(mixed_in_the_chain, in_the_chain, "⛔premise: the mix lays the lens over less");
    // What it made is handed on unrounded, its mix too, and rounded once
    // past them (-Q2 a): as the lens and its mix in the chain hand a blur
    // after them, and as they are laid at the chain's end — where the lens
    // was rounded before its mix till 2026-12-23 (`Laying`).
    let unrounded = Op::Read { read: ChainRead::default(), rows: Vec::new(), map: None, unrounded: true };
    let handing_on = [gaussian.clone(), lensed.clone(), mixed, unrounded];
    assert_same(&held(&chained(tiles(picture), &handing_on).expect("chain")), &mixed_in_the_chain);

    let Lens { iris, radius, fringe, softness, colours: [red, green, blue], light, .. } = lens();
    let eighteen = [
        iris.roundness,
        iris.aspect,
        iris.turn[0],
        iris.turn[1],
        iris.half_side[0],
        iris.half_side[1],
        iris.side[0],
        iris.side[1],
        radius,
        fringe,
        light.gain,
        light.threshold,
        light.saturation,
        softness,
        red,
        green,
        blue,
        light.preserves,
    ];
    let run_while = |read: &ChainRead, edge, mix, given_up: u32| {
        let (mut rect, mut made) = ([0; 4], std::ptr::null_mut());
        let number = numbered();
        // SAFETY: each holds what its count says and lives till it is
        // told; the composite was made on the engine.
        let handed = unsafe {
            gpu_engine_lens_render_read_unwaited(
                &rig.composite,
                rig.engine,
                read,
                PICTURE.as_ptr(),
                iris.sides,
                eighteen.as_ptr(),
                light.linear,
                std::ptr::null(),
                edge,
                mix,
                std::ptr::null(),
                std::ptr::null(),
                &given_up,
                rect.as_mut_ptr(),
                &mut made,
                Listener::of(told),
                number,
            )
        };
        if !handed {
            return Err(last_error());
        }
        let ran = told_within(number, std::time::Duration::from_secs(120)).expect("it told");
        Ok((ran, rect, made))
    };
    let run = |read: &ChainRead, edge, mix| run_while(read, edge, mix, 0);
    let line = Op::Line { plate: PICTURE, edge: Edge::Nothing, passes: vec![LinePass::along([1.5, 0.5], 7)] };
    let lined_in_the_chain = held(&chained(tiles(picture), &[gaussian, lensed.clone(), line.clone()]).expect("chain"));
    for (mix, expected) in [(WHOLE, &in_the_chain), (WHOLE / 3, &mixed_in_the_chain)] {
        let (ran, rect, made) = run(&read, 0, mix).expect("handed over");
        assert!(ran, "it put its picture");
        assert_eq!(rect, [RECT.x0, RECT.y0, RECT.columns as i32, RECT.rows as i32]);
        // SAFETY: made by the run, freed below.
        let put = unsafe { Put::Made { tiles: (*made).tiles.clone(), rect: (*made).rect, hands: (*made).hands } };
        let put_then = |ops: &[Op]| {
            let ops: Vec<Op> = std::iter::once(Op::Put(put.clone())).chain(ops.iter().cloned()).collect();
            chained(tiles(picture), &ops).expect("chain")
        };
        assert_same(&held(&put_then(&[])), expected);
        if mix == WHOLE {
            // What it made is handed the blur after it unrounded, as the
            // lens in the chain hands it (-Q2 a): put as landed tiles, the
            // blur reads it rounded.
            assert_same(&held(&put_then(std::slice::from_ref(&line))), &lined_in_the_chain);
            let rounded = Put::Made { tiles: put_then(&[]), rect: RECT, hands: Hands::Tiles };
            let landed = held(&chained(tiles(picture), &[Op::Put(rounded), line.clone()]).expect("chain"));
            assert_ne!(landed, lined_in_the_chain, "⛔premise: a blur reads tiles rounded");
        }
        // SAFETY: made by the run, freed once.
        unsafe { gpu_engine_plugin_made_free(made) };
    }
    let (ran, _, made) = run(&ChainRead::default(), 0, WHOLE).expect("handed over");
    assert!(!ran && made.is_null(), "a read no plan ran through");
    let (ran, _, made) = run_while(&read, 0, WHOLE, 1).expect("handed over");
    assert!(!ran && made.is_null(), "one given up made nothing");
    assert_eq!(run(&read, 4, WHOLE).map(|_| ()), Err("an edge of 4 for a paper of None".into()));
    assert_eq!(run(&read, 0, WHOLE + 1).map(|_| ()), Err("a mix of 65536, past whole".into()));
}

/// What a read kept stays held till the lens run apart over it is through,
/// whoever lets go of the read meanwhile: a spare that came home is the
/// next walk's to write over. The read is let go of in the body right
/// behind the lens's, and nothing comes home to the spares.
///
/// 🚨WHILE IT RUNS BY THE THREAD'S TURNS, NOT BY THE CLOCK (card a-lens-
/// test-loses-its-race-when-the-machine-is-busy, 2026-12-22): that a lens
/// is through is told in a body handed over once the GPU is
/// (`batched_then`), so a body handed over before the lens has begun is
/// run before its end, however slow the machine. Both are handed over
/// while the engine's thread stands — by a word of this test's, with no
/// limit of its own as `gpu_engine_stand_hold` has. ↩️Till then the lens
/// was made long, 1536 square at a radius of 150, and the read let go of
/// as this thread came to it: a landing's gate on a busy machine came to
/// it after the lens (11:10), and the landing went back 25 minutes.
#[test]
fn a_lens_run_apart_holds_what_it_reads_till_it_is_through() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let tiles = || Lent::alone(tiles_on(&engine, |x, y| texel(95, x, y)));
    let read = ChainRead::default();
    // A spare of the executor's, kept unrounded: what the read keeps.
    let first = Op::Colour(Colour::Matrix(matrix_words(&graded(1.0, 0.0)).expect("a matrix in range")));
    let reading = Op::Read { read: read.clone(), rows: Vec::new(), map: None, unrounded: true };
    let stored = Stored { pages: &[], sets: &[] };
    composite.chains(&engine).run(&engine, &composite, stored, Some(tiles()), (RECT, RECT), &[first, reading]).expect("read");
    let alone = Kept { tiles: tiles(), hands: Hands::Tiles, rect: RECT, rows: Vec::new(), map: None };

    let Lens { iris, radius, fringe, softness, colours: [red, green, blue], light, .. } = lens();
    let eighteen = [
        iris.roundness,
        iris.aspect,
        iris.turn[0],
        iris.turn[1],
        iris.half_side[0],
        iris.half_side[1],
        iris.side[0],
        iris.side[1],
        radius,
        fringe,
        light.gain,
        light.threshold,
        light.saturation,
        softness,
        red,
        green,
        blue,
        light.preserves,
    ];
    let (mut put, mut made) = ([0; 4], std::ptr::null_mut());
    let number = numbered();
    let (go, stands) = std::sync::mpsc::channel::<()>();
    engine.posted(move || stands.recv().ok());
    // SAFETY: each holds what its count says and lives till it is told;
    // the composite was made on the engine.
    let handed = unsafe {
        gpu_engine_lens_render_read_unwaited(
            &composite,
            &engine,
            &read,
            PICTURE.as_ptr(),
            iris.sides,
            eighteen.as_ptr(),
            light.linear,
            std::ptr::null(),
            0,
            WHOLE,
            std::ptr::null(),
            std::ptr::null(),
            std::ptr::null(),
            put.as_mut_ptr(),
            &mut made,
            Listener::of(told),
            number,
        )
    };
    assert!(handed, "{}", last_error());
    let (home, let_go) = (engine.clone(), read.clone());
    let (tell, heard) = std::sync::mpsc::channel();
    engine.posted(move || {
        let running = !has_told(number);
        let before = home.spares.bytes();
        let_go.keep(alone);
        tell.send((running, before, home.spares.bytes())).ok()
    });
    go.send(()).expect("the thread stands");
    let (running, before, after) = heard.recv().expect("the read let go of");
    assert_eq!(told_within(number, std::time::Duration::from_secs(120)), Some(true));
    // SAFETY: made by the run, freed once.
    unsafe { gpu_engine_plugin_made_free(made) };
    assert!(running, "⛔premise: the lens still ran as the read was let go of");
    assert_eq!(after, before, "what the read kept came home while the lens read it");
}

/// 🚨A LENS RUN APART SINCE ANOTHER PUTS WHAT IT PUTS WHOLE (관제 2026-12-19,
/// a-stroke-under-a-lens-blurs-the-whole-row-again 「시험의 기준은 화소」):
/// what changed in a tile, run since the run before over what that made —
/// gathered over it, or mixed over it where the mix is less than whole —
/// is what the lens run whole puts, byte for byte; what reaches nothing
/// that changed is what that made, as it is; and one since a run over
/// another rectangle, or reading a map — read anew, its rows' changes none
/// of the picture's — is run whole.
#[test]
fn a_lens_run_apart_since_another_puts_what_it_puts_whole() {
    let engine = composite_rig().engine;
    let (rect, other) = (TileRect { x0: 0, y0: 0, columns: 6, rows: 4 }, TileRect { x0: -1, y0: 0, columns: 6, rows: 4 });
    let changed = TileRect { x0: 2, y0: 1, columns: 1, rows: 1 };
    let [left, top, right, bottom] = changed.pixels();
    let after = move |x: i32, y: i32| {
        let inside = (left..right).contains(&x) && (top..bottom).contains(&y);
        texel(if inside { 31 } else { 95 }, x, y)
    };
    let laid = |rect: TileRect, pixel: &dyn Fn(i32, i32) -> u32| {
        let mut pool = Pool::default();
        pool.drawn(pixel, (rect.x0, rect.y0), (rect.columns, rect.rows), |_, _| Some(0));
        Lent::alone(pool.upload(engine).swap_remove(0))
    };
    let focus = Focus { focal: 100.0, inverts: false };
    let kept = |rect, pixel: &dyn Fn(i32, i32) -> u32, map: Option<&dyn Fn(i32, i32) -> u32>| Kept {
        tiles: laid(rect, pixel),
        hands: Hands::Tiles,
        rect,
        rows: Vec::new(),
        map: map.map(|map| BlurMap { tiles: laid(rect, map), channel: MapChannel::Luminance, focus }),
    };
    let apart = |kept: Kept, mix: u32, since: Option<LensSince>| {
        let rect = kept.rect;
        let (tell, told) = std::sync::mpsc::channel();
        chain().lens_apart(engine, kept, rect.pixels(), (&lens(), mix), (since, GivenUp::NEVER), move |_, out| {
            let _ = tell.send(out);
        });
        let (made, hands) = told.recv().expect("it told").expect("it ran");
        let mut bytes = read_buffer(engine, made.buffer());
        bytes.truncate(hands.bytes(rect) as usize);
        (made, bytes)
    };
    let before = |x, y| texel(95, x, y);
    for mix in [WHOLE, WHOLE / 3] {
        let (made, _) = apart(kept(rect, &before, None), mix, None);
        let since = |made: &Lent, rect, changed| Some(LensSince { made: made.clone(), rect, changed });
        let (_, whole) = apart(kept(rect, &after, None), mix, None);
        let (_, again) = apart(kept(rect, &after, None), mix, since(&made, rect, changed));
        assert!(again == whole, "mix {mix}: put again, the whole's bytes");
        let elsewhere = TileRect { x0: 40, y0: 40, columns: 1, rows: 1 };
        let (handed, _) = apart(kept(rect, &after, None), mix, since(&made, rect, elsewhere));
        assert!(handed.buffer() == made.buffer(), "mix {mix}: reaching nothing changed, what it made");
        let (made_there, _) = apart(kept(other, &before, None), mix, None);
        let (_, there) = apart(kept(rect, &after, None), mix, since(&made_there, other, changed));
        assert!(there == whole, "mix {mix}: since a run over another rectangle, whole");
        let (map_before, map_after) = (|x, y| texel(94, x, y), |x, y| texel(31, y, x));
        let (mapped, _) = apart(kept(rect, &before, Some(&map_before)), mix, None);
        let (_, want) = apart(kept(rect, &after, Some(&map_after)), mix, None);
        let (_, got) = apart(kept(rect, &after, Some(&map_after)), mix, since(&mapped, rect, changed));
        assert!(got == want, "mix {mix}: reading a map, whole");
    }
}

/// What a step made is put as it holds it — tiles handed on as they are,
/// what the chain was handed read by none —, and over the chain's own
/// rectangle alone: one made over another is refused.
#[test]
fn what_a_step_made_is_put_over_its_own_rectangle_alone() {
    let made = || Lent::alone(tiles(|x, y| texel(96, x, y)));
    let put = |rect| Op::Put(Put::Made { tiles: made(), rect, hands: Hands::Tiles });
    let out = chained(tiles(|x, y| texel(95, x, y)), &[put(RECT)]).expect("chain");
    assert_same(&held(&out), &pixels().map(|(x, y)| texel(96, x, y)).collect::<Vec<_>>());
    let elsewhere = TileRect { x0: RECT.x0 + 1, ..RECT };
    assert!(chained(tiles(|x, y| texel(95, x, y)), &[put(elsewhere)]).is_none());
    assert!(last_error().contains("is put in a chain over"), "{}", last_error());
}

/// [`RECT`]'s pixels, as a picture's four edges.
fn whole() -> [i32; 4] {
    let side = TILE as i32;
    [RECT.x0 * side, RECT.y0 * side, (RECT.x0 + RECT.columns as i32) * side, (RECT.y0 + RECT.rows as i32) * side]
}

/// `pixel` where `stands` has a tile of it, clear elsewhere, over
/// [`RECT`] in [`pixels`]' order.
fn where_it_stands(pixel: impl Fn(i32, i32) -> u32, stands: impl Fn(i32, i32) -> bool) -> Vec<u32> {
    let side = TILE as i32;
    pixels()
        .map(|(x, y)| if stands(x.div_euclid(side), y.div_euclid(side)) { pixel(x, y) } else { 0 })
        .collect()
}

/// A read keeps the rows it names — the plan's tile sets, by slot — as
/// they are stored over the chain's rectangle: a low alpha's colour as it
/// is, nothing where a row has no tile, and nothing of a tile past the
/// rectangle.
#[test]
fn a_read_keeps_each_row_it_names_as_it_is_stored() {
    let engine = composite_rig().engine;
    let mut pool = Pool::default();
    // Each row past the rectangle on one side, and short of it elsewhere.
    let first = |column: i32, row: i32| column >= 0 && row == 0;
    let second = |column: i32, row: i32| column == -1 && row == 1;
    let sets = [
        pool.drawn(|x, y| texel(101, x, y), (0, 0), (3, 1), |column, row| first(column, row).then_some(0)),
        pool.drawn(|x, y| texel(102, x, y), (-2, 1), (2, 1), |column, _| (column <= -1).then_some(1)),
    ];
    let pages = pool.upload(engine);
    let read = ChainRead::default();
    // The second set in slot 0: a slot is the set it names, not its place.
    let op = Op::Read { read: read.clone(), rows: vec![1, 0], map: None, unrounded: false };
    let came_to = |x, y| texel(103, x, y);
    let out = chained_over(tiles(came_to), Stored { pages: &pages, sets: &sets }, &[op]).expect("chain");
    assert_same(&held(&out), &pixels().map(|(x, y)| came_to(x, y)).collect::<Vec<_>>());

    let row = |slot| le_words(&read.pixels(engine, whole(), Some(slot)).expect("kept"));
    assert_same(&row(0), &where_it_stands(|x, y| texel(102, x, y), second));
    assert_same(&row(1), &where_it_stands(|x, y| texel(101, x, y), |column, row| first(column, row) && column < 2));
    assert!(read.pixels(engine, whole(), Some(2)).is_none());
    assert_eq!(crate::last_error(), "no row 2 of 2");
}

/// What a plug-in made replaces what the op before it put: the tiles of
/// the set it names as they are stored, and nothing past them.
#[test]
fn a_put_lays_the_set_it_names_and_nothing_else() {
    let engine = composite_rig().engine;
    let mut pool = Pool::default();
    let stands = |column: i32, row: i32| (column, row) == (0, 0) || (column, row) == (1, 1);
    let made = |x, y| texel(97, x, y);
    let sets = [pool.drawn(made, (0, 0), (2, 2), |column, row| stands(column, row).then_some(0))];
    let pages = pool.upload(engine);
    let stored = Stored { pages: &pages, sets: &sets };
    let out = chained_over(tiles(|x, y| texel(98, x, y)), stored, &[Op::Put(Put::Landed(0))]).expect("chain");
    assert_same(&held(&out), &where_it_stands(made, stands));
}

/// A step under a hold run is refused: the hold keeps none of its chain,
/// and what the chain would put is no picture.
#[test]
fn a_step_under_a_hold_run_is_refused() {
    assert!(chained(tiles(|x, y| texel(99, x, y)), &[Op::Held]).is_none());
    assert_eq!(crate::last_error(), "a step under a hold is run, and the hold keeps none of its chain");
}

/// A read or a put of a set the plan has not is refused, by its number.
#[test]
fn a_read_or_a_put_of_a_set_the_plan_has_not_is_refused() {
    let read = ChainRead::default();
    for op in [Op::Put(Put::Landed(0)), Op::Read { read: read.clone(), rows: vec![0], map: None, unrounded: false }] {
        assert!(chained(tiles(|x, y| texel(99, x, y)), &[op]).is_none());
        assert_eq!(crate::last_error(), "no tile set 0 of 0");
    }
    assert!(read.kept().is_none(), "a read refused keeps nothing");
}

/// A mix of what [`RECT`]'s tiles hand — every pixel `handed`, straight
/// RGBA8 — and a plane of `put` everywhere, premultiplied on the 16-bit
/// scale, at `mix`, on `engine` and its `chain`: each pixel of the plane
/// it puts over [`RECT`].
///
/// 🔬Put into a spare larger than it, scribbled over, the one just its size
/// held: a spare is the smallest kept that holds the bytes, as large as a
/// binding takes, and past them holds what its last holder left
/// (`composite/spares.rs`) — on the tests' shared device, the one a test
/// beside it was holding. Read whole, that tail failed the whole share
/// once (the RTX's landing gate, 12-17, board
/// a-mix-at-whole-share-came-back-not-what-was-put-on-the-rtx).
fn mixed_by(
    (engine, chain): (&Engine, &Chain),
    (handed, put): (u32, [u32; 4]),
    (mix, by): (u32, Option<u32>),
) -> Vec<[u32; 4]> {
    let pixels = (RECT.columns * RECT.rows) as usize * TILE_TEXELS as usize;
    let bytes = Hands::Plane.bytes(RECT);
    let just = engine.spares.of(engine, bytes);
    drop(engine.spares.of(engine, bytes + 1));
    engine.spares.scribble(engine);
    let pair = [put[0] | put[1] << 16, put[2] | put[3] << 16];
    let words: Vec<u32> = (0..pixels).flat_map(|_| pair).collect();
    let usage = wgpu::BufferUsages::STORAGE;
    let put = crate::kernels::shared::words_buffer(engine, "a put plane", &words, usage);
    let tiles = tiles_on(engine, |_, _| handed);
    let by = by.map(|by| tiles_on(engine, |_, _| by));
    let laying = Laying { handed: (&tiles, Hands::Tiles), put: (&put, Hands::Plane), rect: RECT, to: Hands::Plane };
    let out = chain.mix.run(engine, laying, (mix, by.as_ref()), None).expect("mix");
    assert!(out.buffer().size() > bytes, "the premise: a spare larger than what is put");
    drop(just);
    let words = le_words(&read_buffer(engine, out.buffer()));
    let channels = |pair: &[u32]| [pair[0] & 0xffff, pair[0] >> 16, pair[1] & 0xffff, pair[1] >> 16];
    words[..pixels * 2].chunks_exact(2).map(channels).collect()
}

/// 🚨A mix is (1 − m)·handed + m·put, premultiplied on the 16-bit scale and
/// rounded once, to the nearest (I-226 ②): an opaque (128, 255, 0) against
/// (0, 1000, 65535, 65535) at 30000 is 32896 · 35535 / 65535 = 17837.18 —
/// 17837 —, 35535 + 30,000,000 / 65535 = 35992.77 — 35993, where a
/// division alone gives 35992 —, 30000 and whole; at nothing it is what
/// was handed, and at whole what was put. On a device of the test's own,
/// whose spares are no other test's.
#[test]
fn a_mix_lays_what_was_put_over_what_was_handed_by_its_share() {
    let engine = an_engine_of_its_own();
    let chain = Chain::new(&engine);
    let handed = rgba(128, 255, 0, 255);
    let put = [0, 1000, 65535, 65535];
    let at = |mix| mixed_by((&engine, &chain), (handed, put), (mix, None));
    assert!(at(30000).iter().all(|&pixel| pixel == [17837, 35993, 30000, 65535]));
    assert!(at(0).iter().all(|&pixel| pixel == [32896, 65535, 0, 65535]));
    assert!(at(65535).iter().all(|&pixel| pixel == put));
}

/// A mix by a picture lays at each pixel as much of its share as the
/// picture covers it, whatever its colour: where it covers 128 of 255 —
/// 32896 of 65535 — a mix of 30000 is one of 15059 (15058.8), so the pair
/// above comes to 25337, 50706, 15059 and whole; where it covers nothing
/// it is what was handed, and where it covers all, the mix with none.
#[test]
fn a_mix_by_a_picture_lays_as_much_as_the_picture_covers() {
    let engine = an_engine_of_its_own();
    let chain = Chain::new(&engine);
    let handed = rgba(128, 255, 0, 255);
    let put = [0, 1000, 65535, 65535];
    let covered = |alpha| mixed_by((&engine, &chain), (handed, put), (30000, Some(rgba(9, 200, 77, alpha))));
    assert!(covered(128).iter().all(|&pixel| pixel == [25337, 50706, 15059, 65535]));
    assert!(covered(0).iter().all(|&pixel| pixel == [32896, 65535, 0, 65535]));
    assert!(covered(255).iter().all(|&pixel| pixel == [17837, 35993, 30000, 65535]));
}

/// A mix between two blurs takes the first's pixels and hands its own on
/// as the blurs keep them, no byte rounded (I-226 ②): at whole it is no op
/// at all, at nothing the second blurs what the first was handed, and
/// between them it is neither — what the first was handed laid against
/// what it put, not the chain's head. A mix the chain's head names lays
/// what the chain put against what it was handed, wherever it stands.
#[test]
fn a_mix_between_two_blurs_hands_its_pixels_on_unrounded() {
    let picture = |x, y| spotted(98, x, y);
    let in_turn = |ops: &[Op]| held(&chained(tiles(picture), ops).expect("chain"));
    let first = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let second = Op::Line {
        plate: PICTURE,
        edge: Edge::Nothing,
        passes: vec![LinePass::along([1.5, 0.5], 7)],
    };
    let mixed = |mix, against| {
        let mix = Op::Mix { mix, against, by: None };
        in_turn(&[first.clone(), mix, second.clone()])
    };
    assert_same(&mixed(WHOLE, Against::Back(1)), &in_turn(&[first.clone(), second.clone()]));
    assert_same(&mixed(0, Against::Back(1)), &in_turn(std::slice::from_ref(&second)));
    let halfway = mixed(32768, Against::Back(1));
    assert_ne!(halfway, mixed(WHOLE, Against::Back(1)));
    assert_ne!(halfway, mixed(0, Against::Back(1)));
    let second_first = Op::Gaussian(blur(0.6, 1.2, Edge::Nothing));
    let after = |against| {
        let mix = Op::Mix { mix: 32768, against, by: None };
        in_turn(&[second_first.clone(), first.clone(), mix, second.clone()])
    };
    assert_ne!(after(Against::Back(1)), after(Against::Head), "against the op, not the head");
    assert_same(&mixed(32768, Against::Head), &halfway);
    // A mix of what keys put — their pass on bytes, no plane of theirs —
    // hands the blur after it tiles.
    let keys = Op::Keys(KeyChain {
        runs: vec![key_run(KEY_RED, false, half)],
    });
    let keyed = |mix| {
        let mix = Op::Mix { mix, against: Against::Back(1), by: None };
        in_turn(&[keys.clone(), mix, second.clone()])
    };
    assert_same(&keyed(WHOLE), &in_turn(&[keys.clone(), second.clone()]));
    // A mix of a mix — an adjustment's of an effect's own — hands on as the
    // op they mix does: a blur's plane, keys' tiles.
    let twice = |mixed: &Op| {
        let mixes = [Against::Back(1), Against::Head].map(|against| Op::Mix { mix: WHOLE, against, by: None });
        in_turn(&[mixed.clone(), mixes[0].clone(), mixes[1].clone(), second.clone()])
    };
    assert_same(&twice(&first), &in_turn(&[first.clone(), second.clone()]));
    assert_same(&twice(&keys), &in_turn(&[keys.clone(), second.clone()]));
}
