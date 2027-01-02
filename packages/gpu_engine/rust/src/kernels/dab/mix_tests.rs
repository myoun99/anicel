//! A mixing brush's steps on a real GPU: the colour each lays, worked by
//! hand from the walk's law (mix.wgsl) over canvases whose colour and cover
//! are known.

use std::collections::HashMap;
use std::sync::OnceLock;

use super::super::blur::{Blurs, Cover};
use super::super::landing::Asked;
use super::super::stroke::{Mix, Stroke};
use super::super::{Dab, Edge, Paper, Shape, Texture, Turn};
use super::{Reads, Step, ground_of, met_by, reads_of};
use crate::device::Engine;
use crate::kernels::blend::mode::{MULTIPLY, NORMAL};
use crate::kernels::composite::{Composite, TILE_BYTES, TileAt};
use crate::kernels::pool::{Cel, Pool};
use crate::testing::first_engine;

const RED: [u8; 4] = [255, 0, 0, 255];
const BLUE: [u8; 4] = [0, 0, 255, 255];
const GREEN: [u8; 4] = [0, 255, 0, 255];

/// A loaded brush's step at `centre`, of `radius`, drawing blue: 0.3 of what
/// it lays its own colour, what it carries moved 0.6 toward the canvas.
fn loaded(centre: [f64; 2], radius: f64, density: f64) -> Step {
    Step {
        centre,
        radius,
        colour: BLUE,
        paint: 0.3,
        pull: 0.6,
        density,
    }
}

/// A dry brush's step at `centre`: none of its own colour in what it lays,
/// what it carries moved by `pull`.
fn dry(centre: [f64; 2], pull: f64) -> Step {
    Step { paint: 0.0, pull, ..loaded(centre, 10.0, 0.0) }
}

/// A square dab of `colour`, whole, over `region` — on a mixing brush's
/// stroke, as thick as its alpha, and at twice the flow there is, such a
/// brush's stamp moving what it meets by half of it.
fn square(region: [i32; 4], colour: [u8; 4]) -> Dab<'static> {
    Dab {
        centre: [0.0, 0.0],
        region,
        colour,
        opacity: 1.0,
        flow: 2.0,
        edge: Edge::Contrast(1.0),
        edge_held: false,
        erase: false,
        second: false,
        darkest: false,
        opens: false,
        shape: Shape::Square,
        turn: Turn::STRAIGHT,
        evening: None,
        density: None,
        sweep: None,
    }
}

struct Fixture {
    engine: &'static Engine,
    composite: Composite,
    pool: Pool,
    cel: Cel,
    stroke: Stroke,
    /// How many of a call's steps stay, and of its dabs.
    kept: (usize, usize),
    /// The stroke's paper, and how much of it the whole stroke takes, once.
    paper: Option<(Texture, Option<f64>)>,
}

fn fixture() -> Fixture {
    let engine = first_engine();
    let mut pool = Pool::new(engine, u64::MAX).expect("a pool");
    let cel = pool.cel();
    Fixture {
        engine,
        composite: Composite::new(engine).expect("a composite"),
        pool,
        cel,
        stroke: Stroke::new(engine).expect("a stroke"),
        kept: (usize::MAX, usize::MAX),
        paper: None,
    }
}

impl Fixture {
    /// A tile of the cel, every pixel `pixel`.
    fn stored(&mut self, pixel: [u8; 4]) -> TileAt {
        let bytes = pixel.repeat(TILE_BYTES as usize / 4);
        self.pool.store(self.engine, self.cel, &[&bytes]).expect("a store")[0]
    }

    /// Piles `dabs` with `steps`, `first` the first's place in the chain, the
    /// cel's tile under each tile they meet found in `cel` by its column and
    /// row; `colours` names the dabs that take a step's colour.
    fn pile(
        &mut self,
        steps: &[Step],
        first: u32,
        cel: &[((i32, i32), TileAt)],
        dabs: &[Dab],
        colours: &[(usize, u32)],
    ) {
        self.piled(steps, first, cel, dabs, colours).expect("a pile");
    }

    fn piled(
        &mut self,
        steps: &[Step],
        first: u32,
        cel: &[((i32, i32), TileAt)],
        dabs: &[Dab],
        colours: &[(usize, u32)],
    ) -> Option<()> {
        let told: HashMap<(i32, i32), Option<TileAt>> = met_by(steps, dabs.iter().map(|dab| dab.region))
            .into_iter()
            .map(|tile| (tile, cel.iter().find(|(at, _)| *at == tile).map(|&(_, under)| under)))
            .collect();
        let tools = (blurs(self.engine), &self.composite, self.pool.pages());
        let mixed = Some(Mix { steps, kept: self.kept.0, first, colours, tools, told: &told });
        let paper = self.paper.as_ref();
        let paper = paper.map(|(texture, over)| Paper { texture, scale: 1.0, mode: MULTIPLY, over: *over });
        self.stroke.pile_mixed(self.engine, (dabs, self.kept.1), paper.as_ref(), None, mixed)
    }

    fn mixed(&self, count: usize) -> Vec<u32> {
        self.stroke.mixed(self.engine, count).expect("the steps' colours")
    }

    /// The stroke landed on tile (0, 0) over nothing, its pixel (x, y).
    fn landed(&mut self, x: usize, y: usize) -> [u8; 4] {
        pixel(&self.landed_on((0, 0), None, 65535, NORMAL), x, y)
    }

    /// The stroke landed at `opacity` in `mode` on the tile at (`column`,
    /// `row`), `under` the cel's there.
    fn landed_on(&mut self, (column, row): (i32, i32), under: Option<TileAt>, opacity: u32, mode: u32) -> Vec<u8> {
        let asked = [Asked { column, row, under }];
        let kit = (blurs(self.engine), &self.composite, &mut self.pool, self.cel);
        let cover = Cover { opacity, mask: None };
        let landed = self.stroke.land_picture(self.engine, kit, &asked, cover, mode, false).expect("a landing");
        let mut bytes = vec![0; TILE_BYTES as usize];
        self.pool.read(self.engine, &[landed[0].1.expect("a slot")], &mut bytes).expect("a read");
        bytes
    }
}

/// The kernels a picture is made and finished by, once for every test here.
fn blurs(engine: &Engine) -> &'static Blurs {
    static BLURS: OnceLock<Blurs> = OnceLock::new();
    BLURS.get_or_init(|| Blurs::new(engine).expect("the blurs"))
}

/// Pixel (x, y) of a tile's bytes.
fn pixel(tile: &[u8], x: usize, y: usize) -> [u8; 4] {
    tile[(y * 128 + x) * 4..][..4].try_into().unwrap()
}

/// Whether two pixels lie within a level of each other, channel by channel.
fn near(a: [u8; 4], b: [u8; 4]) -> bool {
    a.iter().zip(b).all(|(a, b)| a.abs_diff(b) <= 1)
}

/// ARGB, as the app's dabs hold a colour.
fn argb([red, green, blue, alpha]: [u8; 4]) -> u32 {
    u32::from_be_bytes([alpha, red, green, blue])
}

#[test]
fn a_loaded_brush_over_red_carries_it_and_lays_its_own_with_it() {
    let mut f = fixture();
    let red = f.stored(RED);
    let cel = [((0, 0), red)];
    f.pile(&[loaded([64.0, 64.0], 10.0, 1.0)], 0, &cel, &[], &[]);
    f.pile(&[loaded([64.0, 64.0], 10.0, 1.0); 2], 1, &cel, &[], &[]);
    // The first picks the red up, 0.6 thick, before it lays: 0.3 of blue
    // beside 0.7 × 0.6 of red — 0.42 of 0.72 —: 148.75, 106.25. The next lays
    // what that one held, and picks up after: 0.84 thick for the third, 0.588
    // of 0.888, 168.85 and 86.15.
    let of = [[149, 0, 106, 255], [149, 0, 106, 255], [169, 0, 86, 255]];
    assert_eq!(f.mixed(3), of.map(argb));
}

#[test]
fn a_step_shown_ahead_colours_its_dab_and_moves_nothing_of_the_chain() {
    let run = |ahead: bool| {
        let mut f = fixture();
        let red = f.stored(RED);
        let cel = [((0, 0), red)];
        let step = loaded([64.0, 64.0], 10.0, 1.0);
        let dabs = [square([0, 0, 8, 8], GREEN), square([64, 0, 72, 8], GREEN)];
        if ahead {
            f.kept = (1, 1);
            f.pile(&[step, step], 0, &cel, &dabs, &[(0, 0), (1, 1)]);
            // What the second step lays, as it would were it to stay.
            assert_eq!(f.landed(68, 4), [149, 0, 106, 255]);
            f.kept = (usize::MAX, usize::MAX);
        } else {
            f.pile(&[step], 0, &cel, &dabs[..1], &[(0, 0)]);
        }
        // Elsewhere, and over no ground: a chain moved by the step shown
        // would lay another colour here.
        f.pile(&[loaded([64.0, 300.0], 10.0, 1.0)], 1, &[], &[square([32, 0, 40, 8], GREEN)], &[(0, 1)]);
        ([4, 36, 68].map(|x| f.landed(x, 4)), f.mixed(2))
    };
    assert_eq!(run(true), run(false));
}

#[test]
fn none_of_the_steps_kept_leaves_the_chain_at_its_start() {
    let mut f = fixture();
    let red = f.stored(RED);
    let cel = [((0, 0), red)];
    let step = loaded([64.0, 64.0], 10.0, 1.0);
    f.kept = (0, 0);
    f.pile(&[step], 0, &cel, &[square([0, 0, 8, 8], GREEN)], &[(0, 0)]);
    assert_eq!(f.landed(4, 4), [149, 0, 106, 255]);
    f.kept = (usize::MAX, usize::MAX);
    f.pile(&[step], 0, &cel, &[], &[]);
    assert_eq!(f.landed(4, 4), [0; 4], "taken back by a pile of no dab");
    assert_eq!(f.mixed(1), [argb([149, 0, 106, 255])]);
}

#[test]
fn bare_canvas_lends_a_loaded_brush_nothing() {
    let mut f = fixture();
    f.pile(&[loaded([64.0, 64.0], 10.0, 0.4)], 0, &[], &[], &[]);
    // Its own colour, 0.4 thick.
    assert_eq!(f.mixed(1), [argb([0, 0, 255, 102])]);
}

#[test]
fn ink_half_under_the_dab_is_carried_half_as_thick() {
    let mut f = fixture();
    let red = f.stored(RED);
    // On the edge of tile (0, 0): as many of its points on it as on tile
    // (1, 0), which the cel has none of.
    f.pile(&[loaded([128.0, 64.0], 8.0, 1.0); 2], 0, &[((0, 0), red)], &[], &[]);
    // Red 0.3 thick: 0.21 of 0.51 beside the blue — 105, 150.
    assert_eq!(f.mixed(2), [argb([105, 0, 150, 255]); 2]);
}

#[test]
fn what_it_carries_goes_toward_the_ink_by_how_much_of_the_dab_that_covers() {
    let mut f = fixture();
    let red = f.stored(RED);
    let green = f.stored(GREEN);
    let cel = [((0, 0), red), ((2, 0), green)];
    f.pile(&[dry([64.0, 64.0], 0.6)], 0, &cel, &[], &[]);
    f.pile(&[Step { radius: 8.0, ..dry([256.0, 64.0], 0.6) }; 2], 1, &cel, &[], &[]);
    // Red 0.6 thick, then half over green: the pull by 0.5 ÷ (0.5 + 0.38 ×
    // 0.5), 0.725 — 0.435 of the way, 144.1 and 110.9 —, and 0.6 toward 0.5
    // thick: 0.54, 137.7.
    assert_eq!(f.mixed(3)[2], argb([144, 111, 0, 138]));
}

#[test]
fn a_dry_brush_lays_what_it_picked_up_as_thick_as_it_holds_it() {
    let mut f = fixture();
    let red = f.stored(RED);
    let steps = [[64.0, 64.0], [64.0, 300.0], [64.0, 300.0]].map(|at| dry(at, 0.4));
    f.pile(&steps, 0, &[((0, 0), red)], &[], &[]);
    // The red it takes up 0.4 of, and lays so the step after too; and over
    // bare canvas it thins by its pull, 0.4 + (0 − 0.4) × 0.4 = 0.24, and is
    // red still.
    assert_eq!(f.mixed(3), [102, 102, 61].map(|alpha| argb([255, 0, 0, alpha])));
}

#[test]
fn a_dry_brush_on_bare_canvas_lays_nothing() {
    let mut f = fixture();
    f.pile(&[dry([64.0, 64.0], 0.4)], 0, &[], &[], &[]);
    assert_eq!(f.mixed(1), [argb([0, 0, 255, 0])]);
}

#[test]
fn a_dab_lays_the_colour_of_the_step_it_names_not_its_own() {
    let mut f = fixture();
    let red = f.stored(RED);
    let steps = [loaded([64.0, 64.0], 10.0, 1.0); 2];
    let dabs = [square([0, 0, 64, 128], GREEN), square([64, 0, 128, 128], GREEN)];
    f.pile(&steps, 0, &[((0, 0), red)], &dabs, &[(0, 1)]);
    assert_eq!(f.landed(10, 10), [149, 0, 106, 255]);
    assert_eq!(f.landed(100, 10), GREEN, "a dab that names no step lays its own");
}

#[test]
fn a_dab_lays_the_steps_alpha_too() {
    let mut f = fixture();
    // Bare canvas: its own blue, 0.4 thick.
    let steps = [loaded([64.0, 64.0], 10.0, 0.4)];
    f.pile(&steps, 0, &[], &[square([0, 0, 8, 8], GREEN)], &[(0, 0)]);
    assert_eq!(f.landed(4, 4), [0, 0, 255, 102]);
}

#[test]
fn a_step_whose_dabs_reach_no_tile_still_moves_what_it_carries() {
    let mut f = fixture();
    let red = f.stored(RED);
    let cel = [((0, 0), red)];
    let nowhere = [square([10, 10, 10, 10], GREEN)];
    f.pile(&[loaded([64.0, 64.0], 10.0, 1.0)], 0, &cel, &nowhere, &[(0, 0)]);
    f.pile(&[loaded([64.0, 64.0], 10.0, 1.0)], 1, &cel, &[], &[]);
    assert_eq!(f.mixed(2)[1], argb([149, 0, 106, 255]));
}

#[test]
fn a_cleared_stroke_starts_with_an_empty_brush() {
    let mut f = fixture();
    let red = f.stored(RED);
    f.pile(&[loaded([64.0, 64.0], 10.0, 1.0)], 0, &[((0, 0), red)], &[], &[]);
    f.stroke.clear(f.engine);
    f.pile(&[loaded([64.0, 300.0], 10.0, 1.0)], 0, &[], &[], &[]);
    assert_eq!(f.mixed(1), [argb(BLUE)], "nothing carried from the stroke before");
}

#[test]
fn steps_run_once_and_in_the_strokes_order() {
    let mut f = fixture();
    let step = loaded([64.0, 64.0], 10.0, 1.0);
    assert!(f.piled(&[step], 1, &[], &[], &[]).is_none(), "the chain starts at 0");
    assert!(f.stroke.mixed(f.engine, 1).is_none(), "none has run");
    f.pile(&[step], 0, &[], &[], &[]);
    assert!(f.piled(&[step], 0, &[], &[], &[]).is_none(), "step 0 has run");
    f.pile(&[step], 1, &[], &[], &[]);
}

#[test]
fn a_steps_ground_is_the_tiles_its_pixels_are_on() {
    let corner = loaded([128.0, 128.0], 20.0, 1.0);
    assert_eq!(ground_of(&[corner]), [(0, 0), (1, 0), (0, 1), (1, 1)]);
    let within = loaded([64.0, 64.0], 20.0, 1.0);
    assert_eq!(ground_of(&[within, corner]), [(0, 0), (1, 0), (0, 1), (1, 1)]);
    assert_eq!(ground_of(&[loaded([-1.0, 64.0], 0.5, 1.0)]), [(-1, 0)]);
    assert!(ground_of(&[loaded([64.0, 64.0], 0.0, 1.0)]).is_empty(), "no circle, no pixel");
}

#[test]
fn a_pile_meets_what_its_steps_read_and_its_dabs_move_each_once() {
    let step = loaded([128.0, 64.0], 20.0, 1.0);
    let regions = [[100, 0, 140, 10], [256, 256, 300, 300], [40, 40, 40, 90]];
    assert_eq!(met_by(&[step], regions.into_iter()), [(0, 0), (1, 0), (2, 2)]);
}

#[test]
fn a_clear_ground_is_lifted_at_its_colour_as_far_as_it_covers() {
    let mut f = fixture();
    // White at alpha 128: its colour is white, however clear — clear
    // pixels hold no colour to darken it — and it covers 128/255.
    let half = f.stored([255, 255, 255, 128]);
    f.pile(&[dry([64.0, 64.0], 1.0); 2], 0, &[((0, 0), half)], &[], &[]);
    assert_eq!(f.mixed(2)[1], argb([255, 255, 255, 128]));
}

#[test]
fn a_dab_names_a_step_an_earlier_pile_ran() {
    let mut f = fixture();
    let red = f.stored(RED);
    f.pile(&[loaded([64.0, 64.0], 10.0, 1.0); 2], 0, &[((0, 0), red)], &[], &[]);
    f.pile(&[], 2, &[], &[square([0, 0, 8, 8], GREEN)], &[(0, 1)]);
    assert_eq!(f.landed(4, 4), [149, 0, 106, 255]);
}

#[test]
fn a_step_reads_a_lattice_of_the_canvas_as_wide_apart_as_its_size() {
    let of = |centre, radius| reads_of(&loaded(centre, radius, 1.0));
    let read = of([64.0, 64.0], 8.0);
    assert_eq!(read, Reads { left: 56, top: 56, wide: 16, tall: 16, apart: 1, radius: 8.0 });
    // Past 16 across, every other pixel — the even ones, wherever it lies.
    let read = of([-3.0, 64.0], 10.0);
    assert_eq!(read, Reads { left: -12, top: 54, wide: 10, tall: 10, apart: 2, radius: 10.0 });
    let read = of([5000.0, 5000.0], 4000.0);
    assert_eq!((read.left, read.wide, read.apart), (1024, 16, 512));
    // A dab under a pixel reads the pixel it lies in.
    let read = of([10.5, 20.5], 0.1);
    assert_eq!((read.left, read.top, read.wide, read.tall), (10, 20, 1, 1));
    assert_eq!(of([64.0, 64.0], f64::NAN).wide, 0);
}

#[test]
fn a_step_reads_what_the_stroke_itself_has_laid() {
    let mut f = fixture();
    let square = square([40, 40, 88, 88], GREEN);
    // On bare canvas, a dab of plain green; then dry steps over it.
    f.pile(&[], 0, &[], &[square], &[]);
    f.pile(&[dry([64.0, 64.0], 1.0); 2], 0, &[], &[], &[]);
    assert_eq!(f.mixed(2)[1], argb(GREEN), "of the pile before");
    // And one laid in the same pile, by the step before — not its own, which
    // lays nothing.
    let mut f = fixture();
    let dry = dry([64.0, 64.0], 1.0);
    f.pile(&[loaded([64.0, 64.0], 10.0, 1.0), dry, dry], 0, &[], &[square, square], &[(0, 0), (1, 1)]);
    assert_eq!(f.mixed(3)[2], argb(BLUE), "of the step before");
}

// 🚨A dab MOVES the canvas toward its colour as thick as that is: laid over
// it, a thin one would leave the ink under it whole.
#[test]
fn a_dab_thinner_than_the_ink_it_meets_thins_it() {
    let mut f = fixture();
    let red = f.stored(RED);
    let cel = [((0, 0), red)];
    let half = Dab { flow: 1.0, ..square([0, 0, 64, 128], [0, 0, 255, 0]) };
    let thin = square([64, 0, 128, 128], [0, 0, 255, 128]);
    f.pile(&[], 0, &cel, &[half, thin], &[]);
    let landed = f.landed_on((0, 0), Some(red), 65535, NORMAL);
    let told = pixel(&landed, 10, 10);
    assert!(near(told, [255, 0, 0, 128]), "half of nothing over red: half the red, {told:?}");
    assert_eq!(pixel(&landed, 100, 10), [0, 0, 255, 128], "whole: the dab's own, as thick as it is");
}

// 🔬Clip Studio's single stamps (검증/메인PC 2027-01-01 06:33): on bare canvas
// as thick as the paint at any setting, on solid ink half.
#[test]
fn a_stamp_moves_what_it_meets_half_way_and_the_strokes_first_lays_bare_canvas_whole() {
    let mut f = fixture();
    let red = f.stored(RED);
    let faint = f.stored([255, 0, 0, 128]);
    let cel = [((0, 0), red), ((1, 0), faint)];
    let of = |left, opens| Dab { flow: 1.0, opens, ..square([left, 0, left + 64, 128], BLUE) };
    let dabs = [0, 64, 128, 192, 256, 320].map(|left| of(left, left % 128 == 0));
    f.pile(&[], 0, &cel, &dabs, &[]);
    let mut told = |column, under| {
        let tile = f.landed_on((column, 0), under, 65535, NORMAL);
        [pixel(&tile, 10, 10), pixel(&tile, 100, 10)]
    };
    let ink = told(0, Some(red));
    assert!(ink.iter().all(|&of| near(of, [127, 0, 128, 255])), "on solid ink either moves half: {ink:?}");
    // 0.502 thick: the first moves it 1 − 0.502 ÷ 2, 0.749 of the way — red
    // 0.126 of 0.875 —, and another half — 0.251 of 0.751.
    let [first, other] = told(1, Some(faint));
    assert!(near(first, [37, 0, 218, 223]) && near(other, [85, 0, 170, 191]), "{first:?} {other:?}");
    assert_eq!(told(2, None), [BLUE, [0, 0, 255, 128]], "bare canvas");
}

#[test]
fn what_no_dab_reached_lands_as_the_cel_had_it() {
    let mut f = fixture();
    let faint = f.stored([13, 200, 7, 3]);
    f.pile(&[], 0, &[((0, 0), faint)], &[square([0, 0, 8, 8], GREEN)], &[]);
    let landed = f.landed_on((0, 0), Some(faint), 65535, NORMAL);
    assert_eq!(pixel(&landed, 60, 60), [13, 200, 7, 3]);
    assert_eq!(pixel(&landed, 4, 4), GREEN);
}

#[test]
fn a_stroke_lands_at_its_opacity_and_in_its_mode_once() {
    let mut f = fixture();
    let grey = f.stored([128, 128, 128, 255]);
    // Over itself: its opacity is the stroke's, not each dab's.
    let dab = square([0, 0, 64, 64], [255, 128, 0, 255]);
    f.pile(&[], 0, &[((0, 0), grey)], &[dab, dab, dab], &[]);
    let mut told = |opacity, mode| pixel(&f.landed_on((0, 0), Some(grey), opacity, mode), 10, 10);
    let half = told(32768, NORMAL);
    assert!(near(half, [192, 128, 64, 255]), "{half:?}");
    let multiplied = told(65535, MULTIPLY);
    assert!(near(multiplied, [128, 64, 0, 255]), "{multiplied:?}");
    let both = told(32768, MULTIPLY);
    assert!(near(both, [128, 96, 64, 255]), "{both:?}");
}

#[test]
fn a_paper_over_the_whole_stroke_is_how_much_of_its_ink_lands() {
    // Bare across its second quarter: the ink there does not show.
    let grain: Vec<u8> = (0..256).map(|at| if at < 64 { 255 } else if at < 128 { 0 } else { 255 }).collect();
    let mut f = fixture();
    let red = f.stored(RED);
    f.paper = Some((Texture::of_alphas(&grain, [256, 1]).expect("a paper"), Some(1.0)));
    let dab = square([0, 0, 128, 128], BLUE);
    f.pile(&[], 0, &[((0, 0), red)], &[dab, dab], &[]);
    let landed = f.landed_on((0, 0), Some(red), 65535, NORMAL);
    assert_eq!((pixel(&landed, 10, 10), pixel(&landed, 100, 10)), (BLUE, RED));
}

/// A mixing stroke of `count` dabs along a row, of sizes that go up and down,
/// half of it over red.
fn stroke_of(count: usize) -> (Vec<Step>, Vec<Dab<'static>>) {
    (0..count)
        .map(|at| {
            let (x, radius) = (20.3 + at as f64 * 2.4, 4.0 + 14.0 * (at as f64 * 0.21).sin().abs());
            // Along the edge of two rows of tiles, over both.
            let y = 122.0 + 9.0 * (at as f64 * 0.13).cos();
            let step = Step { density: 0.4, paint: 0.25, pull: 0.3, ..loaded([x, y], radius, 1.0) };
            let near = |at: f64, by: f64| (at + by).round() as i32;
            let region = [near(x, -radius), near(y, -radius), near(x, radius), near(y, radius)];
            (step, Dab { opacity: 0.6, flow: 0.5, density: Some(0.8), ..square(region, GREEN) })
        })
        .unzip()
}

// 🚨A stroke is one stroke however its dabs are cut into piles: the frames
// of a slow device hand over longer ones, and an undo lays the whole again.
#[test]
fn a_stroke_lays_the_same_however_it_is_cut_into_piles() {
    let (steps, dabs) = stroke_of(150);
    // On no paper, on one each dab meets, and on one the stroke meets once.
    let grain: Vec<u8> = (0..35).map(|at| (at * 37 % 256) as u8).collect();
    let paper = |over| Some((Texture::of_alphas(&grain, [7, 5]).expect("a paper"), over));
    let by = |cut: usize, paper: Option<(Texture, Option<f64>)>| {
        let mut f = fixture();
        f.paper = paper;
        let red = f.stored(RED);
        let cel = [((1, 0), red), ((2, 1), red)];
        for (index, (steps, dabs)) in steps.chunks(cut).zip(dabs.chunks(cut)).enumerate() {
            let first = (index * cut) as u32;
            let colours: Vec<(usize, u32)> =
                (0..dabs.len()).map(|at| (at, first + at as u32)).collect();
            f.pile(steps, first, &cel, dabs, &colours);
        }
        let landed = [(0, 0), (1, 0), (2, 1)].map(|tile| {
            let under = cel.iter().find(|(at, _)| *at == tile).map(|&(_, under)| under);
            f.landed_on(tile, under, 65535, NORMAL)
        });
        (f.mixed(steps.len()), landed)
    };
    let on: [&dyn Fn() -> Option<(Texture, Option<f64>)>; 3] = [&|| None, &|| paper(None), &|| paper(Some(0.9))];
    let wholes = on.map(|paper| {
        let whole = by(steps.len(), paper());
        for cut in [1, 7, 64] {
            assert!(by(cut, paper()) == whole, "cut every {cut}");
        }
        whole
    });
    assert!(wholes[0] != wholes[1], "LIVENESS: the paper shows");
    assert!(wholes[1] != wholes[2], "LIVENESS: met once, or by each dab");
    let whole = &wholes[0].0;
    let told = |argb: u32| argb.to_be_bytes()[1];
    assert!(whole.iter().any(|&laid| told(laid) > 60), "LIVENESS: it met the red");
    assert!(whole[..20].iter().all(|&laid| told(laid) == 0), "LIVENESS: not from the start");
}

// 🚨Undo and a device lost lay a stroke again by its dabs alone, each with
// the colour and the thickness its step laid: the same picture.
#[test]
fn a_stroke_laid_again_by_the_colours_its_steps_laid_is_the_same() {
    let (steps, dabs) = stroke_of(60);
    let mut f = fixture();
    let red = f.stored(RED);
    let cel = [((0, 0), red), ((1, 0), red)];
    let colours: Vec<(usize, u32)> = (0..dabs.len()).map(|at| (at, at as u32)).collect();
    f.pile(&steps, 0, &cel, &dabs, &colours);
    let drawn = f.landed_on((0, 0), Some(red), 65535, NORMAL);
    let laid = f.mixed(steps.len());
    f.stroke.clear(f.engine);
    let baked: Vec<Dab> = dabs
        .iter()
        .zip(laid)
        .map(|(dab, argb)| {
            let [alpha, red, green, blue] = argb.to_be_bytes();
            Dab { colour: [red, green, blue, alpha], ..*dab }
        })
        .collect();
    f.pile(&[], 0, &cel, &baked, &[]);
    assert!(f.landed_on((0, 0), Some(red), 65535, NORMAL) == drawn);
    assert!(drawn.chunks_exact(4).any(|at| at[3] < 255 && at[3] > 0), "LIVENESS: it thinned the red");
}
