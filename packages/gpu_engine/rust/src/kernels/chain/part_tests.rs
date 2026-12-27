//! What of a chain runs for an ask of some of its pixels ([`Chained::asked`])
//! on a real GPU: what the whole chain puts there, to the byte, whatever
//! lies past what it says it reads — and how little that is.

use std::sync::OnceLock;

use super::part::{Part, Pixels};
use super::tests::lens;
use super::{Against, Chain, ChainRead, Chained, Colour, MapTiles, Op, Put, Stored, laid_as, tiles_of};
use crate::device::Engine;
use crate::kernels::composite::held::HeldChains;
use crate::kernels::composite::tests::{Pool, contrast, pixel_at, rig, texel};
use crate::kernels::composite::{Lent, TileSet, WHOLE};
use crate::kernels::effects::blur::boxed::{BoxWay, Boxes};
use crate::kernels::effects::blur::extreme::{ExtremeWay, Extremes};
use crate::kernels::effects::blur::gaussian::{Blur, Way};
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::blur::line::LinePass;
use crate::kernels::effects::blur::median::Median;
use crate::kernels::effects::blur::mosaic::Mosaic;
use crate::kernels::effects::blur::told::Told;
use super::disc_tests::disc;
use super::glow_tests::{bright, screened};
use crate::kernels::effects::blur::{Edge, Hands, TileRect};
use crate::kernels::effects::change_tests::srgb_light;
use crate::kernels::effects::{MOVED_WORDS, WIPE_NAMED, band_words, matrix_words, moved_words, wipe_words};
use crate::testing::read_buffer;

/// The tiles a whole chain runs over here: 640 × 512 pixels, past the
/// origin both ways.
pub(super) const RECT: TileRect = TileRect { x0: -1, y0: -1, columns: 5, rows: 4 };

/// A paper lying in [`RECT`] and on none of its edges, nor on a tile's.
pub(super) const PAPER: Pixels = [-70, -50, 430, 300];


/// A chain's hold, where it names one, keeps what it puts.
const KEPT: bool = true;

/// Every edge a blur may read past.
const EDGES: [Edge; 4] = [Edge::Nothing, Edge::Repeat, Edge::Reflect, Edge::Wrap];

fn chain() -> &'static Chain {
    static CHAIN: OnceLock<Chain> = OnceLock::new();
    CHAIN.get_or_init(|| Chain::new(rig().engine))
}

/// The tiles over `rect` holding `pixel` at each of its pixels.
fn tiles(rect: TileRect, pixel: impl Fn(i32, i32) -> u32) -> wgpu::Buffer {
    tiles_on(rig().engine, rect, pixel)
}

/// [`tiles`], on `engine`.
pub(super) fn tiles_on(engine: &Engine, rect: TileRect, pixel: impl Fn(i32, i32) -> u32) -> wgpu::Buffer {
    let mut pool = Pool::default();
    pool.drawn(pixel, (rect.x0, rect.y0), (rect.columns, rect.rows), |_, _| Some(0));
    pool.upload(engine).swap_remove(0)
}

fn inside([left, top, right, bottom]: Pixels, x: i32, y: i32) -> bool {
    (left..right).contains(&x) && (top..bottom).contains(&y)
}

/// A Gaussian of `(sigma, reach)` both ways over the picture `picture`,
/// putting `puts`.
pub(super) fn gaussian((sigma, reach): (f64, u32), picture: Pixels, edge: Edge, puts: Pixels) -> Op<'static> {
    let way = Way { sigma, reach };
    Op::Gaussian(Blur { across: way, down: Way { reach: reach - 1, ..way }, picture, edge, puts })
}

/// A Gaussian over [`PAPER`] by `edge`, nothing put past it.
fn on_the_paper(way: (f64, u32), edge: Edge) -> Op<'static> {
    gaussian(way, PAPER, edge, PAPER)
}

/// Two boxes of 9.5 pixels either side across and two of 3 down, over
/// [`PAPER`] by `edge`, putting `puts`.
fn boxes(edge: Edge, puts: Pixels) -> Op<'static> {
    let way = |radius| BoxWay { radius, times: 2 };
    Op::Boxes(Boxes { across: way(608), down: way(192), picture: PAPER, edge, puts })
}

/// Two of 61.3 both ways, wide enough to be slid one after another
/// (`Boxes::in_one_sum`).
fn wide_boxes(edge: Edge, puts: Pixels) -> Op<'static> {
    let way = BoxWay { radius: 3921, times: 2 };
    Op::Boxes(Boxes { across: way, down: way, picture: PAPER, edge, puts })
}

/// The most of all but green, 12 pixels either side across and 3 down, over
/// [`PAPER`] by `edge`, putting `puts`.
fn extremes(edge: Edge, puts: Pixels) -> Op<'static> {
    let way = |reach| ExtremeWay { reach, what: 27 };
    Op::Extremes(Extremes { across: way(12), down: way(3), picture: PAPER, edge, puts })
}

/// A turn by `cos` and `sin`, scaled by `by`, as a pass's map.
fn turned((cos, sin): (f64, f64), by: f64) -> [f64; 4] {
    [cos * by, sin * by, -sin * by, cos * by]
}

/// Two passes along a line, two about a point, and two in towards one.
fn lines() -> [Vec<LinePass>; 3] {
    let still = [1.0, 0.0, 0.0, 1.0];
    let about = |first, each| LinePass { taps: 5, step: [0.0, 0.0], centre: [190.5, 90.25], first, each };
    [
        vec![LinePass::along([3.25, -1.5], 4), LinePass::along([12.0, -5.5], 5)],
        vec![
            about(turned((0.98, -0.198), 1.0), turned((0.995, 0.0998), 1.0)),
            about(turned((0.9995, -0.0316), 1.0), turned((0.99988, 0.0158), 1.0)),
        ],
        vec![about(turned((1.0, 0.0), 0.8), still), about(still, turned((1.0, 0.0), 1.05))],
    ]
}

fn matrix() -> Op<'static> {
    Op::Colour(Colour::Matrix(matrix_words(&contrast()).expect("a matrix in range")))
}

/// A sharpening, an edge finder and a height, on [`PAPER`].
fn round_a_pixel() -> [Colour; 3] {
    let paper = PAPER.map(|side| side as u32);
    let [left, top, right, bottom] = paper;
    [Colour::Sharpen([4096]), Colour::Edges([left, top, right, bottom, 0, 2]), Colour::Height(paper)]
}

/// A twirl of 40 pixels across and 25 down, 20 pixels in from [`PAPER`]'s
/// left and halfway down it, that draws in.
pub(super) fn moved() -> Colour {
    let [left, top, _, bottom] = PAPER;
    let (centre, down) = (left + 20, (top + bottom) / 2);
    let steps = 2048;
    let each = [40, 25].map(|reach| (steps * 65536) / reach);
    let mut words = vec![centre * 1024, down * 1024, each[0], each[1]];
    words.extend([centre - 39, down - 24, centre + 40, down + 25, 1, 81]);
    words.resize(MOVED_WORDS, 0);
    for step in 0..=steps {
        let out = f64::from(step) / f64::from(steps);
        let turn = 2.0 * (1.0 - out);
        words.extend([turn.cos(), turn.sin()].map(|times| ((0.4 + 0.6 * out) * times * 16_777_216.0) as i32));
    }
    let words: Vec<u32> = words.into_iter().map(|word| word as u32).collect();
    Colour::Moved(moved_words(words.try_into().expect("a move's words")).expect("a move"))
}

/// A wipe past a slanted line through [`PAPER`]'s middle, put on the picture
/// or `alone`.
fn wipe(alone: bool) -> Colour {
    let [left, top, right, bottom] = PAPER;
    let mut words = vec![0, i32::from(alone), left, top, right, bottom];
    words.extend([(left + right) * 512, (top + bottom) * 512, 39322, 52429]);
    words.resize(WIPE_NAMED, 0);
    let words: Vec<u32> = words.into_iter().map(|word| word as u32).collect();
    Colour::Wipe(wipe_words(words.try_into().expect("a wipe's words")).expect("a wipe"))
}

/// What stays on [`PAPER`] of the light half, put on the picture or `alone`.
fn band(alone: bool) -> Colour {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    let words = [left, top, right, bottom, u32::from(alone), 100 * 25700, 256 * 25700, 0];
    Colour::Band(band_words(words).expect("a band"))
}

/// Chains of every op that reads round a pixel, or lays against what an op
/// before it was handed — each with what tells it apart.
pub(super) fn chains() -> Vec<(String, Vec<Op<'static>>)> {
    let (near, far) = ((2.5, 7), (30.0, 90));
    let past = |[left, top, right, bottom]: Pixels| [left - 20, top - 20, right + 20, bottom + 20];
    let decal = |way| gaussian(way, PAPER, Edge::Nothing, past(PAPER));
    let back = |back| Against::Back(back);
    let cast = Op::Colour(Colour::Cast([0x0020_4080, 60000, 37 * 1024 + 300, (-21 * 1024 + 700) as u32, 3000]));
    let shines = || bright([0, 20000, 30000]);
    let mut chains = vec![
        ("a Gaussian putting past its picture".into(), vec![decal(near)]),
        ("one of two passes a way".into(), vec![decal(far)]),
        ("a colour between two".into(), vec![decal(near), matrix(), decal(near)]),
        ("boxes putting past their picture".into(), vec![boxes(Edge::Nothing, past(PAPER))]),
        ("wide ones".into(), vec![wide_boxes(Edge::Nothing, past(PAPER))]),
        ("the most putting past its picture".into(), vec![extremes(Edge::Nothing, past(PAPER))]),
        ("a mosaic of many blocks".into(), vec![Op::Mosaic(Mosaic { paper: PAPER, blocks: [37, 11], alone: false })]),
        ("one between two others".into(), vec![
            decal(near),
            Op::Mosaic(Mosaic { paper: PAPER, blocks: [5, 200], alone: true }),
            extremes(Edge::Repeat, PAPER),
        ]),
        ("a median".into(), vec![Op::Median(Median { paper: PAPER, reach: 5, with_alpha: true })]),
        ("a wide one between two others".into(), vec![
            decal(near),
            Op::Median(Median { paper: PAPER, reach: 140, with_alpha: false }),
            decal(near),
        ]),
        ("laws round a pixel, one after another".into(), round_a_pixel().map(Op::Colour).into()),
        ("a move between two others".into(), vec![decal(near), Op::Colour(moved()), decal(near)]),
        ("a glow's".into(), vec![shines(), decal(near), screened(2)]),
        ("a shadow's".into(), vec![cast, decal(near), Op::Laid { lays: Lays::Over([]), against: back(2) }]),
        ("a choker's".into(), vec![
            disc(0, &[([0, 0], 30000), ([-2, 0], 0), ([0, 11], 35536)]),
            disc(0, &[([0, 0], 0), ([37, -24], 65536)]),
            Op::Laid { lays: Lays::Matte([0]), against: back(2) },
        ]),
        ("a feathered wipe's".into(), vec![
            Op::Colour(wipe(true)),
            decal(near),
            Op::Laid { lays: Lays::Matte([1]), against: back(2) },
        ]),
        ("a wipe between two others".into(), vec![decal(near), Op::Colour(wipe(false)), decal(near)]),
        ("a softened light's".into(), vec![
            Op::Colour(band(true)),
            decal(near),
            Op::Laid { lays: Lays::Matte([1]), against: back(2) },
        ]),
        ("a light between two others".into(), vec![decal(near), Op::Colour(band(false)), decal(near)]),
        ("one mixed with what the chain was handed".into(), vec![
            decal(near),
            matrix(),
            Op::Mix { mix: 30000, against: Against::Head, by: None },
        ]),
        ("a colour mixed with what it was handed".into(), vec![
            decal(near),
            matrix(),
            Op::Mix { mix: 30000, against: back(1), by: None },
        ]),
        ("a glow's after another".into(), vec![matrix(), shines(), decal(near), screened(2)]),
        ("an unsharp mask's".into(), vec![
            decal(near),
            Op::Laid { lays: Lays::Apart([3, 9000, 700]), against: back(1) },
        ]),
        // One pixel round of what was blurred, and no more of the picture.
        ("a bevel's".into(), vec![
            decal(near),
            Op::Laid { lays: Lays::Bevel([300, 2900, -2800i32 as u32, 60000, 30000, 9]), against: back(1) },
        ]),
        // And one of what was blurred, that of what lies on the paper or by
        // its edge.
        ("a relief's".into(), vec![Op::Colour(Colour::Height(PAPER.map(|side| side as u32))), decal(near), {
            let [left, top, right, bottom] = PAPER.map(|side| side as u32);
            let words = [4000, 2900, -2000i32 as u32, 1, left, top, right, bottom];
            Op::Laid { lays: Lays::Relief(words), against: back(2) }
        }]),
        ("a channel blur's".into(), vec![
            decal(near),
            Op::Laid { lays: Lays::Taken([5, -70i32 as u32, 9, 170, 201]), against: back(1) },
        ]),
    ];
    for edge in EDGES {
        chains.push((format!("a Gaussian on the paper, {edge:?}"), vec![on_the_paper(near, edge)]));
        chains.push((format!("a far one on the paper, {edge:?}"), vec![on_the_paper(far, edge)]));
        chains.push((format!("boxes on the paper, {edge:?}"), vec![boxes(edge, PAPER)]));
        chains.push((format!("the most on the paper, {edge:?}"), vec![extremes(edge, PAPER)]));
        for (name, passes) in ["along", "about", "in"].into_iter().zip(lines()) {
            chains.push((format!("a line {name}, {edge:?}"), vec![Op::Line { plate: PAPER, edge, passes }]));
        }
    }
    chains
}

/// `ops` over `rect`, a part of a chain over `whole`, handed `pixel`: every
/// word it put, by pixel.
fn put(
    ops: &[Op],
    (rect, whole): (TileRect, TileRect),
    stored: Stored,
    pixel: impl Fn(i32, i32) -> u32,
) -> Box<dyn Fn(i32, i32) -> u32> {
    let rig = rig();
    let handed = Lent::alone(tiles(rect, pixel));
    let out = chain().run(rig.engine, &rig.composite, stored, Some(handed), (rect, whole), ops).expect("chain");
    let (bytes, at) = (read_buffer(rig.engine, out.buffer()), tiles_of(rect));
    Box::new(move |x, y| u32::from_le_bytes(pixel_at(&bytes, &at, x, y)))
}

/// What is asked here: a pixel, what a dab reaches — in the middle, over
/// the paper's corner, off it —, a line across, and all of it.
fn asks() -> [Pixels; 6] {
    [
        [200, 100, 201, 101],
        [128, 128, 256, 256],
        [-90, -60, -40, -20],
        [400, 280, 470, 340],
        [-128, 150, 512, 153],
        RECT.pixels(),
    ]
}

const NONE_STORED: Stored = Stored { pages: &[], sets: &[] };

// A part of a chain puts what the whole of it does where it is asked, and
// reads nothing past what it says: what lies there is made another
// picture's, and changes no pixel asked.
#[test]
fn a_part_puts_what_the_whole_does_where_it_is_asked() {
    let picture = |x, y| texel(7, x, y);
    for (name, ops) in chains() {
        let whole = put(&ops, (RECT, RECT), NONE_STORED, picture);
        let chained = Chained { ops, rect: RECT, held: None };
        for ask in asks() {
            let part = chained.asked(Some(ask), KEPT).expect("asked of it");
            let Part { chained: Chained { ops, rect, .. }, reads, .. } = part;
            let reads = reads.unwrap_or([0; 4]);
            let got = put(&ops, (rect, RECT), NONE_STORED, |x, y| {
                if inside(reads, x, y) { picture(x, y) } else { texel(8, x, y) }
            });
            let [left, top, right, bottom] = ask;
            for (x, y) in (top..bottom).flat_map(|y| (left..right).map(move |x| (x, y))) {
                assert_eq!(got(x, y), whole(x, y), "{name}: ({x}, {y}) of {ask:?}, run over {rect:?}");
            }
        }
    }
}

/// Each pixel read from as far off as a red and a green say, 40.5 pixels
/// across and 9 down at the most, and past the paper by `past`; as opaque as
/// a brightness is, or cut to that; lit from the lower left; and blurred by a
/// Gaussian of two pixels at the most.
fn told(past: u32) -> [Told; 4] {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    let displaced = [left, top, right, bottom, 1, 40 * 65537 + 32640, 2, (-9 * 65537i32) as u32, past];
    let matted = [left, top, right, bottom, 4, 1, 0, 9000, 30000, past, 1 - past];
    let light = [left, top, right, bottom, -11585i32 as u32, 11585, 5_000_000];
    let textured = [&light[..], &srgb_light()].concat();
    let blurred = [left, top, right, bottom, 2 << 16, past];
    [(0, &displaced[..]), (1, &matted[..]), (2, &textured[..]), (3, &blurred[..])]
        .map(|(law, words)| Told::named(law, words).expect("a law"))
}

fn told_by<'a>(told: &Told, row: MapTiles<'a>) -> Op<'a> {
    Op::Told { told: told.clone(), row: Some(row) }
}

// What another row tells a part is what it tells the whole there: the row
// drawn over the tiles the part runs over alone, and nothing read past what
// it says.
#[test]
fn a_part_is_told_what_the_whole_is_where_it_is_asked() {
    let (picture, tells) = (|x, y| texel(7, x, y), |x, y| texel(9, x, y));
    let laws = [0, 1].into_iter().flat_map(|past| told(past).map(|told| (told, past == 1)));
    for (nth, (told, wraps)) in laws.enumerate() {
        let by = Lent::alone(tiles(RECT, tells));
        let whole = put(&[told_by(&told, MapTiles::Laid(&by))], (RECT, RECT), NONE_STORED, picture);
        let chained = Chained { ops: vec![told_by(&told, MapTiles::Drawn(&[]))], rect: RECT, held: None };
        for ask in asks() {
            let part = chained.asked(Some(ask), KEPT).expect("asked of it");
            let (rect, reads) = (part.chained.rect, part.reads.expect("it reads some"));
            let by = Lent::alone(tiles(rect, tells));
            let got = put(&[told_by(&told, MapTiles::Laid(&by))], (rect, RECT), NONE_STORED, |x, y| {
                if inside(reads, x, y) { picture(x, y) } else { texel(8, x, y) }
            });
            let [left, top, right, bottom] = ask;
            for (x, y) in (top..bottom).flat_map(|y| (left..right).map(move |x| (x, y))) {
                assert_eq!(got(x, y), whole(x, y), "the {nth}th, wraps {wraps}: ({x}, {y}) of {ask:?}, run over {rect:?}");
            }
        }
    }
}

/// What a chain of `ops` over [`RECT`] reads of what it is handed for
/// `ask`, and the tiles it runs over.
fn read_for(ops: Vec<Op<'static>>, ask: Pixels) -> (Option<Pixels>, (i32, i32, u32, u32)) {
    let part = Chained { ops, rect: RECT, held: None }.asked(Some(ask), KEPT).expect("asked of it");
    let TileRect { x0, y0, columns, rows } = part.chained.rect;
    (part.reads, (x0, y0, columns, rows))
}

// What is read is what each op reaches round what is asked of it, and no
// more: a blur its reach each way, one after another both, a cast where its
// shadow falls from, a pass along a line its taps' way; the chain runs over
// the tiles those lie on, to their last pixel, and a blur puts of them what
// is asked of it.
#[test]
fn a_part_reads_as_far_as_its_ops_reach() {
    let ask = [200, 100, 210, 104];
    let decal = || gaussian((2.5, 7), PAPER, Edge::Nothing, PAPER);
    assert_eq!(read_for(vec![matrix()], ask), (Some(ask), (1, 0, 1, 1)));
    assert_eq!(read_for(vec![decal()], ask), (Some([193, 94, 217, 110]), (1, 0, 1, 1)));
    assert_eq!(read_for(vec![decal()], [200, 100, 250, 104]), (Some([193, 94, 257, 110]), (1, 0, 2, 1)));
    let part = Chained { ops: vec![decal()], rect: RECT, held: None }.asked(Some(ask), KEPT).expect("asked of it");
    assert!(matches!(part.chained.ops[..], [Op::Gaussian(Blur { puts, .. })] if puts == ask));
    assert_eq!(read_for(vec![decal(), matrix(), decal()], ask), (Some([186, 88, 224, 116]), (1, 0, 1, 1)));
    let far = on_the_paper((30.0, 90), Edge::Repeat);
    assert_eq!(read_for(vec![far], ask), (Some([110, 11, 300, 193]), (0, 0, 3, 2)));
    assert_eq!(read_for(vec![boxes(Edge::Nothing, PAPER)], ask), (Some([180, 94, 230, 110]), (1, 0, 1, 1)));
    assert_eq!(read_for(vec![extremes(Edge::Nothing, PAPER)], ask), (Some([188, 97, 222, 107]), (1, 0, 1, 1)));
    // The most and then the least of it: as far again.
    let back = |reach| ExtremeWay { reach, what: 27 | 32 };
    let both = Extremes { across: back(12), down: back(3), picture: PAPER, edge: Edge::Nothing, puts: PAPER };
    assert_eq!(read_for(vec![Op::Extremes(both)], ask), (Some([176, 94, 234, 110]), (1, 0, 1, 1)));
    let read = round_a_pixel().map(|law| read_for(vec![Op::Colour(law)], ask).0);
    assert_eq!(read, [Some([199, 99, 211, 105]), Some([199, 99, 211, 105]), Some(ask)]);
    // Past its paper, the nearest of that too.
    let height = Op::Colour(Colour::Height(PAPER.map(|side| side as u32)));
    assert_eq!(read_for(vec![height], [440, 100, 450, 104]).0, Some([429, 100, 450, 104]));
    // From 40.5 pixels to either side and 9 above and below, and the next.
    let by_a_row = |told: Told| read_for(vec![Op::Told { told, row: Some(MapTiles::Drawn(&[])) }], ask).0;
    // Of a picture halved once, five of its pixels off and half of one, and
    // the two that each is halved of besides.
    let (lit, blurred) = (Some([199, 99, 211, 105]), Some([187, 87, 223, 117]));
    assert_eq!(told(0).map(by_a_row), [Some([158, 89, 252, 115]), Some(ask), lit, blurred]);
    assert_eq!(told(1).map(by_a_row), [Some(PAPER), Some(ask), lit, blurred]);
    let cast = |right: i32, down: i32| Op::Colour(Colour::Cast([0, WHOLE - 1, right as u32, down as u32, 0]));
    let whole = cast(137 * 1024, -21 * 1024);
    assert_eq!(read_for(vec![whole.clone()], ask), (Some([63, 121, 73, 125]), (0, 0, 2, 1)));
    // Between two pixels, both.
    assert_eq!(read_for(vec![cast(137 * 1024 + 1, -21 * 1024 - 1)], ask), (Some([62, 121, 73, 126]), (0, 0, 2, 1)));
    let shadowed = Op::Laid { lays: Lays::Over([]), against: Against::Back(1) };
    assert_eq!(read_for(vec![whole, shadowed], ask), (Some([63, 100, 210, 125]), (0, 0, 2, 1)));
    let mixed = Op::Mix { mix: 9, against: Against::Head, by: None };
    let nothing = gaussian((2.5, 7), PAPER, Edge::Nothing, [0, 0, 9, 9]);
    assert_eq!(read_for(vec![nothing, mixed], ask), (Some(ask), (1, 0, 1, 1)));
    // Taps at ±8 across: a pixel either side of each, and two spare.
    let line = Op::Line { plate: PAPER, edge: Edge::Nothing, passes: vec![LinePass::along([8.0, 0.0], 3)] };
    assert_eq!(read_for(vec![line], ask), (Some([190, 98, 221, 107]), (1, 0, 1, 1)));
}

// Over the paper's edge, what a blur repeats is the edge itself; what one
// mirrors or wraps is taken by how long the paper is, so all of the paper
// that way is read, though every read is past it — and one asked for nothing
// it puts reads nothing.
#[test]
fn a_part_over_the_paper_s_edge_keeps_what_it_reads_past_it_by() {
    let corner = [-60, 290, -50, 296];
    let reads = |edge, ask| read_for(vec![on_the_paper((2.5, 30), edge)], ask).0;
    assert_eq!(reads(Edge::Repeat, corner), Some([-70, 261, -20, 300]));
    assert_eq!(reads(Edge::Nothing, corner), Some([-70, 261, -20, 300]));
    assert_eq!(reads(Edge::Reflect, corner), Some(PAPER));
    assert_eq!(reads(Edge::Wrap, [-60, 100, -50, 104]), Some([-70, 71, 430, 133]));
    assert_eq!(reads(Edge::Wrap, [100, 100, 110, 104]), Some([70, 71, 140, 133]));
    assert_eq!(reads(Edge::Repeat, [440, 100, 450, 104]), None);
    for edge in [Edge::Reflect, Edge::Wrap] {
        assert_eq!(edge.kept([-90, -80], [-70, 430]), [-70, 430], "{edge:?}");
        assert_eq!(edge.kept([440, 450], [-70, 430]), [-70, 430], "{edge:?}");
    }
}

// A chain a hold keeps is run whole, whatever is asked of it, and so is one
// whose tiles are the whole rectangle's: a lens's, a read's or a lens's put
// run apart, a mix by tiles laid already, one told by them. One that takes
// what a plug-in made from the pool is not, and reads nothing before it.
#[test]
fn a_chain_kept_or_run_apart_runs_whole() {
    let ask = Some([200, 100, 201, 101]);
    let held = HeldChains::default();
    let laid = Lent::alone(tiles(RECT, |_, _| 0));
    let runs = |ops: Vec<Op<'static>>| Chained { ops, rect: RECT, held: None }.asked(ask, KEPT).expect("asked").chained.rect;
    let read = Op::Read { read: ChainRead::default(), rows: vec![], map: None, unrounded: false };
    let made = Op::Put(Put::Made { tiles: laid.clone(), rect: RECT, hands: Hands::Tiles });
    let picture = RECT.pixels();
    let whole = [Op::Lens { picture, lens: lens(), map: None }, read, made, Op::Held];
    for (at, op) in whole.into_iter().enumerate() {
        assert_eq!(runs(vec![matrix(), op]), RECT, "op {at}");
    }
    let by = |by| Chained { ops: vec![Op::Mix { mix: 9, against: Against::Head, by }], rect: RECT, held: None };
    assert_eq!(by(Some(MapTiles::Laid(&laid))).asked(ask, KEPT).expect("asked").chained.rect, RECT);
    assert_ne!(by(Some(MapTiles::Drawn(&[]))).asked(ask, KEPT).expect("asked").chained.rect, RECT);
    let told = |row| Chained { ops: vec![Op::Told { told: told(0)[1].clone(), row }], rect: RECT, held: None };
    assert_eq!(told(Some(MapTiles::Laid(&laid))).asked(ask, KEPT).expect("asked").chained.rect, RECT);
    assert_ne!(told(Some(MapTiles::Drawn(&[]))).asked(ask, KEPT).expect("asked").chained.rect, RECT);
    let of_a_hold = Chained { ops: vec![matrix()], rect: RECT, held: Some((&held, 4)) };
    // One its hold does not keep runs in part, as if none were named.
    let past = of_a_hold.asked(ask, false).expect("asked").chained;
    assert!(past.held.is_none() && past.rect != RECT);
    let kept = of_a_hold.asked(ask, KEPT).expect("asked");
    assert_eq!((kept.chained.rect, kept.whole, kept.reads), (RECT, RECT, Some(RECT.pixels())));
    assert!(kept.chained.held.is_some(), "and is kept");
    let lens = Op::Lens { picture, lens: lens(), map: None };
    let landed = Chained { ops: vec![lens, Op::Put(Put::Landed(0)), matrix()], rect: RECT, held: None };
    let part = landed.asked(ask, KEPT).expect("asked");
    assert_eq!((tiles_of(part.chained.rect).len(), part.reads), (1, None));
    let runs = &part.chained.ops[..];
    assert!(matches!(runs, [Op::Put(_), Op::Colour(Colour::Matrix(_))]), "what comes before it is run by none");
}

// A chain nothing is asked of is not run — but for one that keeps what it
// reads for a step run apart: the host waits for that.
#[test]
fn a_chain_nothing_is_asked_of_runs_only_for_what_it_keeps_apart() {
    let held = HeldChains::default();
    let asked = |ops, held, ask| Chained { ops, rect: RECT, held }.asked(ask, KEPT).map(|part| part.chained.rect);
    let off = Some([600, 0, 700, 90]);
    for ask in [None, off] {
        assert_eq!(asked(vec![matrix()], None, ask), None);
        assert_eq!(asked(vec![matrix()], Some((&held, 2)), ask), None);
        assert_eq!(asked(vec![matrix(), Op::Held], None, ask), None);
        let read = Op::Read { read: ChainRead::default(), rows: vec![], map: None, unrounded: false };
        assert_eq!(asked(vec![read], None, ask), Some(RECT));
    }
}

// A part is laid from what a plug-in made in the pool as the whole is: its
// tiles as they are stored there.
#[test]
fn a_part_puts_what_a_plug_in_made() {
    let landed = [tiles(RECT, |x, y| texel(31, x, y))];
    let sets: [TileSet; 1] = [laid_as(RECT, 0)];
    let stored = Stored { pages: &landed, sets: &sets };
    let ops = vec![Op::Put(Put::Landed(0)), gaussian((2.5, 7), PAPER, Edge::Nothing, PAPER)];
    let whole = put(&ops, (RECT, RECT), stored, |_, _| 0);
    let ask = [250, 120, 260, 130];
    let part = Chained { ops, rect: RECT, held: None }.asked(Some(ask), KEPT).expect("asked");
    let rect = part.chained.rect;
    assert_eq!((rect.x0, rect.y0, rect.columns, rect.rows), (1, 0, 2, 2));
    let got = put(&part.chained.ops, (rect, RECT), stored, |_, _| 0);
    for (x, y) in (120..130).flat_map(|y| (250..260).map(move |x| (x, y))) {
        assert_eq!(got(x, y), whole(x, y), "({x}, {y})");
    }
}

// What a part's ops hand each other is the whole chain's to say: one of a
// chain whose plane no binding holds hands tiles, as the whole of it does,
// though its own plane would fit.
#[test]
fn a_part_hands_on_as_the_whole_chain_does() {
    let ops = [gaussian((2.5, 7), PAPER, Edge::Nothing, PAPER), matrix()];
    let picture = |x, y| texel(7, x, y);
    let past_a_binding = TileRect { columns: 1 << 14, rows: 1 << 14, ..RECT };
    let handed_tiles = {
        let blurred = put(&ops[..1], (RECT, RECT), NONE_STORED, picture);
        put(&ops[1..], (RECT, RECT), NONE_STORED, blurred)
    };
    let part = put(&ops, (RECT, past_a_binding), NONE_STORED, picture);
    let unrounded = put(&ops, (RECT, RECT), NONE_STORED, picture);
    let [left, top, right, bottom] = PAPER;
    let pixels = || (top..bottom).flat_map(move |y| (left..right).map(move |x| (x, y)));
    assert!(pixels().all(|(x, y)| part(x, y) == handed_tiles(x, y)));
    assert!(pixels().any(|(x, y)| unrounded(x, y) != handed_tiles(x, y)), "⛔premise: the two hand otherwise");
}
