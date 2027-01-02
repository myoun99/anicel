//! A stroke's tiles on a real GPU: what it makes of a cel, by hand from
//! what a whole dab of a colour lays.

use std::collections::HashMap;

use super::super::blur::{Blurs, Cover, window_of};
use super::super::tests::{radial, round, table};
use super::super::{Dab, EVENING_ENTRIES, Edge, KEPT_WORDS, Paper, Shape, Texture, Turn};
use super::{Asked, DRIVER_HANDS, Laid, Landed, Stroke, TILES_A_PAGE, ground_of_rubs};
use crate::device::{Engine, gpu_engine_timed};
use crate::kernels::blend::mode::{ERASE, MULTIPLY, NORMAL};
use crate::kernels::cel_pixel::ink::InkBox;
use crate::kernels::composite::{Composite, TILE_BYTES, TileAt};
use crate::kernels::mask::{Mask, MaskBox};
use crate::kernels::pool::{Cel, Pool};
use crate::kernels::shared::words_buffer;
use crate::kernels::write::Change;
use crate::testing::{an_engine_of_its_own, first_engine, parts_told};

const WHOLE: u32 = 65535;
const SIDE: i32 = 128;
const RED: [u8; 4] = [200, 100, 50, 255];
const CEL_PIXEL: [u8; 4] = [10, 20, 30, 255];
/// The box of a tile inked whole: what a tile over an opaque cel holds.
const ALL_OF_IT: Option<InkBox> = Some(InkBox { left: 0, top: 0, right: 128, bottom: 128 });

/// A square dab of `colour`, whole, over `region`.
fn square(region: [i32; 4], colour: [u8; 4]) -> Dab<'static> {
    Dab {
        centre: [0.0, 0.0],
        region,
        colour,
        opacity: 1.0,
        flow: 1.0,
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

fn tile_region(column: i32, row: i32) -> [i32; 4] {
    [column * SIDE, row * SIDE, (column + 1) * SIDE, (row + 1) * SIDE]
}

struct Fixture {
    engine: &'static Engine,
    composite: Composite,
    pool: Pool,
    cel: Cel,
    stroke: Stroke,
    blurs: Option<Blurs>,
    /// How many of a call's dabs stay ([`super::super::Ahead`]).
    kept: usize,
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
        blurs: None,
        kept: usize::MAX,
    }
}

impl Fixture {
    /// A tile of the cel, every pixel `pixel`.
    fn stored(&mut self, pixel: [u8; 4]) -> TileAt {
        let bytes = pixel.repeat(TILE_BYTES as usize / 4);
        let places = self.pool.store(self.engine, self.cel, &[&bytes]).expect("a store");
        places[0]
    }

    fn pile(&mut self, dabs: &[Dab]) {
        self.stroke.pile_mixed(self.engine, (dabs, self.kept), None, None, None).expect("a pile");
    }

    fn land(
        &mut self,
        asked: &[Asked],
        laid: &Laid,
        compared: bool,
    ) -> Vec<Landed> {
        let kit = (&self.composite, &mut self.pool, self.cel);
        self.stroke.land(self.engine, kit, asked, laid, compared).expect("a landing")
    }

    fn read(&self, at: TileAt) -> Vec<u8> {
        let mut bytes = vec![0; TILE_BYTES as usize];
        self.pool.read(self.engine, &[at], &mut bytes).expect("a read");
        bytes
    }
}

fn pixel(bytes: &[u8], x: usize, y: usize) -> [u8; 4] {
    bytes[(y * 128 + x) * 4..][..4].try_into().unwrap()
}

const NORMAL_WHOLE: Laid<'static> = Laid { opacity: WHOLE, mode: NORMAL, mask: None };

fn asked(column: i32, row: i32, under: Option<TileAt>) -> Asked {
    Asked { column, row, under }
}

#[test]
fn a_dab_lands_on_the_cel_under_it_in_a_slot_of_its_own() {
    let mut f = fixture();
    let under = f.stored(CEL_PIXEL);
    f.pile(&[square([10, 10, 20, 20], RED)]);
    let landed = f.land(&[asked(0, 0, Some(under))], &NORMAL_WHOLE, true);
    assert_eq!(landed.len(), 1);
    let (change, at, ink) = landed[0];
    assert_eq!(change, Change::Inked);
    assert_eq!(ink, ALL_OF_IT, "the cel's ink and its");
    let at = at.expect("a slot");
    assert_ne!(at, under, "a stored tile is never written over");
    let bytes = f.read(at);
    assert_eq!(pixel(&bytes, 12, 12), RED);
    assert_eq!(pixel(&bytes, 5, 5), CEL_PIXEL);
    assert_eq!(pixel(&f.read(under), 12, 12), CEL_PIXEL);
}

/// A dab half as strong, so what lies under it and how often it was laid
/// both show.
fn faint(region: [i32; 4], colour: [u8; 4]) -> Dab<'static> {
    Dab { flow: 0.5, ..square(region, colour) }
}

/// The stroke's tile (0, 0) over nothing.
fn shown_at_first(f: &mut Fixture) -> Vec<u8> {
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
    f.read(landed[0].1.expect("a slot"))
}

/// The stroke's tiles (0, 0) to (2, 0) over nothing.
fn shown(f: &mut Fixture) -> Vec<Vec<u8>> {
    (0..3)
        .map(|column| {
            let landed = f.land(&[asked(column, 0, None)], &NORMAL_WHOLE, false);
            f.read(landed[0].1.expect("a slot"))
        })
        .collect()
}

#[test]
fn a_dab_shown_ahead_is_seen_as_one_that_stays_and_leaves_nothing_behind() {
    let stays = faint([10, 10, 30, 30], RED);
    // Over the one that stays, past it on its tile, and on two more.
    let ahead = [
        faint([20, 20, 40, 40], INK),
        faint([100, 60, 110, 70], RED),
        faint([120, 10, 300, 20], INK),
    ];
    let goes_on = faint([25, 5, 60, 25], CEL_PIXEL);
    let mut alone = fixture();
    let mut f = fixture();
    let all: Vec<Dab> = [stays].into_iter().chain(ahead).collect();
    f.kept = 1;
    f.pile(&all);
    f.kept = usize::MAX;
    alone.pile(&all);
    assert!(shown(&mut f) == shown(&mut alone), "seen as they would be if they stayed");
    // Taken back by the next step, wherever that one is.
    let mut alone = fixture();
    f.pile(&[goes_on]);
    alone.pile(&[stays]);
    alone.pile(&[goes_on]);
    let left = shown(&mut f);
    assert!(left[0] == shown_at_first(&mut alone), "nothing of them is left");
    assert!(left[1..].iter().flatten().all(|&byte| byte == 0), "nor on the tiles they alone reached");
}

#[test]
fn a_dab_shown_ahead_is_taken_back_by_a_step_that_lays_nothing() {
    let mut f = fixture();
    f.pile(&[faint([10, 10, 30, 30], RED)]);
    let before = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false)[0].1.expect("a slot");
    f.kept = 0;
    f.pile(&[faint([20, 20, 100, 40], INK)]);
    let seen = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false)[0].1.expect("a slot");
    assert!(f.read(seen) != f.read(before), "⛔premise: it shows");
    f.pile(&[]);
    let after = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false)[0].1.expect("a slot");
    assert!(f.read(after) == f.read(before));
}

#[test]
fn a_second_tips_dab_shown_ahead_leaves_nothing_on_its_plane() {
    let first = faint([10, 10, 60, 60], RED);
    let second = Dab { second: true, ..faint([10, 10, 30, 30], INK) };
    let ahead = Dab { second: true, ..faint([20, 20, 50, 50], INK) };
    let landed = |shows: bool| {
        let mut f = fixture();
        let shown = Some((MULTIPLY, 1.0));
        let calls: &[(&[Dab], usize)] =
            if shows { &[(&[first, second, ahead], 2), (&[], 0)] } else { &[(&[first, second], 2)] };
        for &(dabs, kept) in calls {
            f.stroke.pile_mixed(f.engine, (dabs, kept), None, shown, None).expect("a pile");
        }
        f.stroke.pile_mixed(f.engine, (&[second], 1), None, shown, None).expect("a pile");
        let at = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false)[0].1.expect("a slot");
        f.read(at)
    };
    assert!(landed(true) == landed(false));
}

#[test]
fn a_stroke_cleared_takes_back_nothing_of_the_one_before() {
    let mut f = fixture();
    f.kept = 0;
    f.pile(&[faint([10, 10, 300, 30], RED)]);
    f.stroke.clear(f.engine);
    // Its tiles went with it: a step that walked them again would find none.
    f.kept = usize::MAX;
    f.pile(&[faint([10, 10, 20, 20], RED)]);
    let at = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false)[0].1.expect("a slot");
    assert_eq!(pixel(&f.read(at), 100, 20), [0; 4]);
}

#[test]
fn a_tile_where_the_cel_has_none_is_the_stroke_alone() {
    let mut f = fixture();
    f.pile(&[square([10, 10, 20, 20], RED)]);
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, true);
    let bytes = f.read(landed[0].1.expect("a slot"));
    assert_eq!(pixel(&bytes, 12, 12), RED);
    assert_eq!(pixel(&bytes, 5, 5), [0, 0, 0, 0]);
}

#[test]
fn a_stroke_that_changes_nothing_takes_no_slot_when_compared() {
    let mut f = fixture();
    let under = f.stored(CEL_PIXEL);
    f.pile(&[square([10, 10, 20, 20], CEL_PIXEL)]);
    let landed = f.land(&[asked(0, 0, Some(under))], &NORMAL_WHOLE, true);
    assert_eq!(landed, vec![(Change::Same, None, ALL_OF_IT)]);
}

#[test]
fn a_stroke_on_its_way_lands_without_asking() {
    let mut f = fixture();
    let under = f.stored(CEL_PIXEL);
    f.pile(&[square([10, 10, 20, 20], CEL_PIXEL)]);
    let landed = f.land(&[asked(0, 0, Some(under))], &NORMAL_WHOLE, false);
    assert_eq!(landed[0].0, Change::Inked);
    assert_eq!(landed[0].2, None, "not compared, it is told no box");
    assert_eq!(pixel(&f.read(landed[0].1.expect("a slot")), 12, 12), CEL_PIXEL);
}

#[test]
fn an_eraser_that_leaves_nothing_takes_no_slot_when_compared() {
    let mut f = fixture();
    let under = f.stored(CEL_PIXEL);
    f.pile(&[square(tile_region(0, 0), RED)]);
    let erase = Laid { opacity: WHOLE, mode: ERASE, mask: None };
    let landed = f.land(&[asked(0, 0, Some(under))], &erase, true);
    assert_eq!(landed, vec![(Change::Cleared, None, None)]);
}

#[test]
fn the_stroke_lays_at_its_opacity_in_its_mode() {
    let mut f = fixture();
    let under = f.stored(CEL_PIXEL);
    f.pile(&[square([10, 10, 20, 20], RED)]);
    let erase = Laid { opacity: WHOLE, mode: ERASE, mask: None };
    let erased = f.land(&[asked(0, 0, Some(under))], &erase, false);
    assert_eq!(pixel(&f.read(erased[0].1.unwrap()), 12, 12), [0, 0, 0, 0]);
    let half = Laid { opacity: 32768, mode: NORMAL, mask: None };
    let laid = f.land(&[asked(0, 0, Some(under))], &half, false);
    let [red, green, blue, alpha] = pixel(&f.read(laid[0].1.unwrap()), 12, 12);
    assert_eq!(alpha, 255);
    assert!((104..=106).contains(&red), "{red}");
    assert!((59..=61).contains(&green), "{green}");
    assert!((39..=41).contains(&blue), "{blue}");
}

#[test]
fn only_the_pixels_a_mask_covers_take_the_stroke() {
    let mut f = fixture();
    let under = f.stored(CEL_PIXEL);
    f.pile(&[square(tile_region(0, 0), RED)]);
    // The mask covers a box of 32 from (16, 16), every pixel whole.
    let size = MaskBox { width: 32, height: 32 };
    let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC;
    let plane = words_buffer(f.engine, "mask", &size.words_of(&[255; 32 * 32]), usage);
    let mask = Mask { plane: &plane, at: (16, 16), size };
    let laid = Laid { opacity: WHOLE, mode: NORMAL, mask: Some(&mask) };
    let landed = f.land(&[asked(0, 0, Some(under))], &laid, true);
    let bytes = f.read(landed[0].1.expect("a slot"));
    assert_eq!(pixel(&bytes, 20, 20), RED);
    assert_eq!(pixel(&bytes, 5, 5), CEL_PIXEL);
}

#[test]
fn a_tile_asked_that_no_dab_reached_is_the_cels() {
    let mut f = fixture();
    let under = f.stored(CEL_PIXEL);
    f.pile(&[square([10, 10, 20, 20], RED)]);
    let landed = f.land(&[asked(1, 0, Some(under))], &NORMAL_WHOLE, true);
    assert_eq!(landed, vec![(Change::Same, None, ALL_OF_IT)]);
}

#[test]
fn the_tiles_asked_answer_in_their_order_wherever_they_lie() {
    let mut f = fixture();
    f.pile(&[
        square(tile_region(-2, 3), RED),
        square(tile_region(1, -1), CEL_PIXEL),
    ]);
    let asks = [asked(1, -1, None), asked(-2, 3, None)];
    let landed = f.land(&asks, &NORMAL_WHOLE, true);
    assert_eq!(pixel(&f.read(landed[0].1.unwrap()), 64, 64), CEL_PIXEL);
    assert_eq!(pixel(&f.read(landed[1].1.unwrap()), 64, 64), RED);
}

#[test]
fn tiles_past_a_page_land_from_the_next_and_do_not_read_as_the_pools() {
    let mut f = fixture();
    // Every tile of a page and one more: the last is slot 0 of page 1.
    let wide = TILES_A_PAGE as i32;
    let last = wide;
    let mut dabs: Vec<Dab> = (0..wide).map(|column| square(tile_region(column, 0), RED)).collect();
    dabs.push(square(tile_region(last, 0), CEL_PIXEL));
    f.pile(&dabs);
    assert_eq!(f.stroke.planes.len(), 2);
    // The pool holds a page of its own the stroke's would be read as, were
    // a plan's places not told apart.
    let under = f.stored([1, 2, 3, 255]);
    let asks = [asked(last, 0, Some(under)), asked(0, 0, None)];
    let landed = f.land(&asks, &NORMAL_WHOLE, true);
    assert_eq!(pixel(&f.read(landed[0].1.unwrap()), 64, 64), CEL_PIXEL);
    assert_eq!(pixel(&f.read(landed[1].1.unwrap()), 64, 64), RED);
}

#[test]
fn a_cleared_stroke_starts_from_nothing_and_keeps_its_pages() {
    let mut f = fixture();
    f.pile(&[square(tile_region(0, 0), RED), square(tile_region(1, 0), RED)]);
    f.land(&[asked(0, 0, None), asked(1, 0, None)], &NORMAL_WHOLE, true);
    let bytes = f.stroke.bytes();
    f.stroke.clear(f.engine);
    assert_eq!(f.stroke.bytes(), bytes);
    // A dab elsewhere on the same slot: nothing of the last stroke is left.
    f.pile(&[square([200, 200, 210, 210], CEL_PIXEL)]);
    assert_eq!(f.stroke.tiles[&(1, 1)], TileAt { page: 0, slot: 0 });
    let landed = f.land(&[asked(1, 1, None)], &NORMAL_WHOLE, true);
    let result = f.read(landed[0].1.unwrap());
    assert_eq!(pixel(&result, 10, 10), [0, 0, 0, 0]);
    assert_eq!(pixel(&result, 75, 75), CEL_PIXEL);
    // The slot after it, too: every slot the stroke wrote is cleared.
    f.pile(&[square([520, 200, 530, 210], CEL_PIXEL)]);
    assert_eq!(f.stroke.tiles[&(4, 1)], TileAt { page: 0, slot: 1 });
    let landed = f.land(&[asked(4, 1, None)], &NORMAL_WHOLE, true);
    assert_eq!(pixel(&f.read(landed[0].1.unwrap()), 10, 10), [0, 0, 0, 0]);
}

#[test]
fn a_cleared_second_plane_starts_from_nothing() {
    let mut f = fixture();
    let screen = crate::kernels::blend::mode::SCREEN;
    let first = Dab { second: true, ..square(tile_region(0, 0), RED) };
    f.stroke.pile(f.engine, &[first], None, Some((screen, 1.0))).expect("a pile");
    f.stroke.clear(f.engine);
    // Screen of the second's level over the first's alpha: a level left from
    // the last stroke would raise this dab's alpha past what it lays.
    let mut dab = square(tile_region(0, 0), RED);
    dab.opacity = 0.5;
    f.stroke.pile(f.engine, &[dab], None, Some((screen, 1.0))).expect("a pile");
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
    let alpha = pixel(&f.read(landed[0].1.unwrap()), 64, 64)[3];
    assert!((127..=128).contains(&alpha), "{alpha}");
}

#[test]
fn a_second_tip_piles_on_a_plane_that_starts_at_nothing() {
    let mut f = fixture();
    // Multiply of the second's level over the first's alpha: with no dab on
    // the second plane its level is 0, so the view shows nothing.
    let multiply = crate::kernels::blend::mode::MULTIPLY;
    let dab = square([10, 10, 20, 20], RED);
    f.stroke.pile(f.engine, &[dab], None, Some((multiply, 1.0))).expect("a pile");
    assert_eq!(f.stroke.levels.len(), 1);
    // What is counted as each page is made is what the pages are: the
    // planes', the view's and the second plane's.
    let of = |pages: &[wgpu::Buffer]| pages.iter().map(wgpu::Buffer::size).sum::<u64>();
    assert_eq!(f.stroke.bytes(), of(&f.stroke.planes) + of(&f.stroke.view) + of(&f.stroke.levels));
    assert!(of(&f.stroke.planes) > 0 && of(&f.stroke.view) > 0, "LIVENESS");
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, true);
    assert_eq!(landed, vec![(Change::Same, None, None)]);
}

#[test]
fn an_empty_region_reaches_no_tile() {
    let mut f = fixture();
    f.pile(&[square([20, 20, 20, 40], RED), square([20, 20, 40, 20], RED)]);
    assert!(f.stroke.tiles.is_empty());
    assert_eq!(f.stroke.bytes(), 0);
}

#[test]
fn a_full_pool_lands_the_first_it_has_room_for() {
    let mut f = fixture();
    f.pile(&[square(tile_region(0, 0), RED), square(tile_region(1, 0), RED)]);
    f.pool.set_most_bytes(0);
    let asks = [asked(0, 0, None), asked(1, 0, None)];
    let landed = f.land(&asks, &NORMAL_WHOLE, false);
    assert!(landed.is_empty());
}

#[test]
fn a_stroke_asked_nothing_lands_nothing() {
    let mut f = fixture();
    f.pile(&[square([10, 10, 20, 20], RED)]);
    assert!(f.land(&[], &NORMAL_WHOLE, true).is_empty());
}

// 🔬A launch's first stroke on the Surface took a block of wgpu's allocator
// more for its pages, and its screen 61 ms (검증/서피스 2026-12-16): they
// are made apart, as the pool's are, and the allocator names none of them.
// Wherever that is one of blocks, D3D12's and Vulkan's: Metal's has no report.
#[cfg(any(windows, target_os = "android", target_os = "linux"))]
#[test]
fn a_strokes_pages_are_made_apart_from_wgpus_allocator() {
    let f = fixture();
    let premise = f.engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("premise: a stroke test's buffer of wgpu's own"),
        size: TILE_BYTES,
        usage: wgpu::BufferUsages::COPY_DST,
        mapped_at_creation: false,
    });
    let mut stroke = Stroke::new(f.engine).expect("a stroke");
    stroke.page_ahead(f.engine).expect("a page ahead");
    stroke.pile(f.engine, &[square(tile_region(0, 0), RED)], None, Some((NORMAL, 1.0))).expect("a pile");
    assert_eq!((stroke.planes.len(), stroke.view.len(), stroke.levels.len()), (1, 1, 1));
    let report = f.engine.device().generate_allocator_report().expect("an allocator of blocks");
    let named = |name: &str| report.allocations.iter().filter(|made| made.name == name).count();
    assert_eq!(named("premise: a stroke test's buffer of wgpu's own"), 1, "premise: the report names it");
    for page in ["stroke planes", "stroke view", "stroke levels"] {
        assert_eq!(named(page), 0, "{page} in wgpu's allocator");
    }
    drop(premise);
}

// A page made apart holds what the driver handed over (Vulkan's), where a
// pile adds to what the planes hold: a page the stroke makes is zeroed
// before a pass runs over it. ⚠️Only the page made ahead can be handed
// other bytes here — a page a pile makes is zeroed in that pile, and
// D3D12's start at zero.
#[test]
fn a_page_made_ahead_starts_at_nothing_whatever_the_driver_handed() {
    DRIVER_HANDS.set(Some(0xA5));
    let mut f = fixture();
    f.stroke.page_ahead(f.engine).expect("a page ahead");
    f.pile(&[square([10, 10, 20, 20], RED)]);
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
    let tile = f.read(landed[0].1.expect("a slot"));
    assert_eq!(pixel(&tile, 15, 15), RED);
    assert_eq!(pixel(&tile, 64, 64), [0; 4]);
}

// The pages made ahead are zeroed where they are made: the first stroke's
// first pile zeroes none in its frame (🔬검증/메인PC 12-16, card the-first-
// stroke-after-launch-holds-one-screen-61-ms-on-the-surface).
#[test]
fn the_pages_made_ahead_are_zeroed_where_they_are_made() {
    let mut f = fixture();
    f.stroke.page_ahead(f.engine).expect("a page ahead");
    assert_eq!(f.stroke.planes.len(), 1, "⛔premise: a page made ahead");
    assert!(f.stroke.unzeroed.is_empty(), "none left for the first pile");
}

// A rub zeroes the pages it makes where it makes them, as a page made ahead
// is: left among the unzeroed, the next stroke's first pile would zero them
// in its frame, the cost the pages made ahead took out of it. What lands is
// the same either way — a rub reads only what it filled whole, and a pile
// zeroes what is left before it runs —, so only where they are zeroed says
// it (🔬검증/메인PC 12-16, card the-first-stroke-after-launch-holds-one-
// screen-61-ms-on-the-surface: the rub's zeroing taken out, all green).
#[test]
fn a_rub_zeroes_the_pages_it_makes_where_it_makes_them() {
    let mut f = fixture();
    f.rub(&[rubbing([40, 40, 60, 60])], |_| None);
    assert_eq!(f.stroke.planes.len(), 1, "⛔premise: a page the rub made");
    assert!(f.stroke.unzeroed.is_empty(), "none left for the next pile");
}

// ⛔The hand the pins below hand pages over with ([`DRIVER_HANDS`]): a page
// made where a test names a byte holds it till it is zeroed — else each
// pin that lands the same over 0xA5 as over nothing compares nothing with
// nothing (🔬검증/메인PC 12-16, the same card: the hand taken out, every
// pin of it green).
#[test]
fn a_page_made_over_a_drivers_byte_holds_it_till_it_is_zeroed() {
    let f = fixture();
    DRIVER_HANDS.set(Some(0xA5));
    let (mut made, mut unzeroed, counted) = (Vec::new(), Vec::new(), Default::default());
    let page = super::make_pages(f.engine, (&mut made, &mut unzeroed, &counted), 1, TILE_BYTES, "a test's page");
    DRIVER_HANDS.set(None);
    page.expect("a page");
    let held = f.engine.read_buffer(&made[0]).expect("read the page back");
    assert!(held.iter().all(|&byte| byte == 0xA5), "every byte the hand's");
    assert_eq!(unzeroed.len(), 1, "and among those a pass zeroes");
}

/// What a stroke lands at (`column`, `row`) after `drawn`, every page it
/// makes holding `driver` till it is written — what a Vulkan device may
/// hand over ([`DRIVER_HANDS`]).
fn landed_over(driver: Option<u8>, drawn: impl Fn(&mut Fixture), column: i32, row: i32) -> Vec<u8> {
    DRIVER_HANDS.set(driver);
    let mut f = fixture();
    drawn(&mut f);
    let landed = f.land(&[asked(column, row, None)], &NORMAL_WHOLE, false);
    let tile = f.read(landed[0].1.expect("a slot"));
    DRIVER_HANDS.set(None);
    tile
}

// Every page a stroke makes is zeroed before a pass runs over it, whatever
// the driver handed: a page the stroke grows into, a second tip's plane and
// a rub's — what only a Vulkan device would show (🔬검증/메인PC 12-16: the
// growing pages left unzeroed passed every test, on D3D12).
#[test]
fn a_stroke_lands_the_same_whatever_its_pages_held_when_made() {
    // Into its second page: a dab on every tile of the first, then one on
    // the next tile, slot 0 of the second.
    let grown = |f: &mut Fixture| {
        let wide = TILES_A_PAGE as i32;
        let mut dabs: Vec<Dab> =
            (0..wide).map(|column| square([column * SIDE, 0, column * SIDE + 4, 4], RED)).collect();
        dabs.push(square([10, SIDE + 10, 20, SIDE + 20], RED));
        f.pile(&dabs);
        assert_eq!(f.stroke.planes.len(), 2, "⛔premise: a second page");
    };
    let made = landed_over(None, grown, 0, 1);
    assert_eq!(pixel(&made, 15, 15), RED, "⛔premise: the dab");
    assert_eq!(landed_over(Some(0xA5), grown, 0, 1), made, "a page grown into");
    // A second tip's plane: screen of its level over the first's alpha.
    let seconded = |f: &mut Fixture| {
        let screen = crate::kernels::blend::mode::SCREEN;
        let second = Dab { second: true, ..square([10, 10, 30, 30], RED) };
        let dabs = [second, square([20, 20, 40, 40], RED)];
        f.stroke.pile(f.engine, &dabs, None, Some((screen, 0.5))).expect("a pile");
    };
    let made = landed_over(None, seconded, 0, 0);
    assert_eq!(landed_over(Some(0xA5), seconded, 0, 0), made, "a second tip's plane");
    // A rub's page, and the stroke after it: the rub fills the tiles it
    // meets alone, and the next stroke takes the slots past them — zeroed
    // by the rub, or by that stroke's pile where the rub left them, alike
    // here (where, a_rub_zeroes_the_pages_it_makes_where_it_makes_them
    // says). ⚠️What the stroke before left in the slots it took is the
    // clear's to zero, and the clear's pins say so: both strokes here leave
    // it alike, over 0xA5 or nothing (🔬검증/메인PC 12-16).
    let rubbed = |f: &mut Fixture| {
        f.rub(&[rubbing([40, 40, 60, 60])], |_| None);
        f.stroke.clear(f.engine);
        f.pile(&[square([10, 10, 20, 20], RED), square([SIDE + 10, 10, SIDE + 20, 20], RED)]);
    };
    let made = landed_over(None, rubbed, 1, 0);
    assert_eq!(pixel(&made, 15, 15), RED, "⛔premise: the dab");
    assert_eq!(landed_over(Some(0xA5), rubbed, 1, 0), made, "a rub's page");
}

// --- a blur stroke ----------------------------------------------------------

/// A blur dab, whole, over `region`, at a box radius of 2: three boxes of
/// five, which read six pixels each way, by 1, 3, 6, 10, 15, 18, 19, 18, 15,
/// 10, 6, 3, 1 of 125.
fn rubbing(region: [i32; 4]) -> (Dab<'static>, u32) {
    (square(region, RED), 2)
}

const WHOLE_COVER: Cover<'static> = Cover { opacity: WHOLE, mask: None };

impl Fixture {
    /// Rubs `dabs` over the cel, `under` its tile at a coordinate, told of
    /// every tile the blur reads, as the app tells of them
    /// ([`ground_of_rubs`]): the coordinates the rub met.
    fn rub(
        &mut self,
        dabs: &[(Dab, u32)],
        under: impl Fn((i32, i32)) -> Option<TileAt>,
    ) -> Vec<(i32, i32)> {
        let read = ground_of_rubs(dabs).expect("a blur's ground");
        let told: HashMap<(i32, i32), Option<TileAt>> =
            read.iter().map(|&coordinate| (coordinate, under(coordinate))).collect();
        let tools = (blurs_of(self.engine, &mut self.blurs), &self.composite, self.pool.pages());
        let met = self.stroke.rub(self.engine, tools, &told, (dabs, self.kept), None).expect("a rub");
        assert!(met.iter().all(|tile| read.contains(tile)), "it met no tile past what it reads");
        met
    }

    fn land_blur(
        &mut self,
        asked: &[Asked],
        cover: Cover,
        compared: bool,
    ) -> Vec<Landed> {
        let blurs = self.blurs.as_ref().expect("a rub first");
        let kit = (blurs, &self.composite, &mut self.pool, self.cel);
        self.stroke.land_picture(self.engine, kit, asked, cover, NORMAL, compared).expect("a landing")
    }

    /// The tile the blur makes at (`column`, `row`), `under` the cel's.
    fn finished(&mut self, column: i32, row: i32, under: Option<TileAt>) -> Vec<u8> {
        let landed = self.land_blur(&[asked(column, row, under)], WHOLE_COVER, false);
        self.read(landed[0].1.expect("a slot"))
    }
}

/// The blurs the rubs run, compiled the first time they are asked for — by
/// strips, as a stroke goes once the app has compiled them.
fn blurs_of<'a>(engine: &Engine, blurs: &'a mut Option<Blurs>) -> &'a mut Blurs {
    blurs.get_or_insert_with(|| {
        Blurs::compile_strips(engine).expect("the strips' kernels");
        Blurs::new(engine).expect("blurs")
    })
}

/// `tiles`, sorted: a rub meets them in the order its windows walk.
fn sorted(mut tiles: Vec<(i32, i32)>) -> Vec<(i32, i32)> {
    tiles.sort_unstable();
    tiles
}

const INK: [u8; 4] = [255, 255, 255, 255];

#[test]
fn a_blur_reads_three_radii_past_its_dab() {
    assert_eq!(window_of([10, 20, 30, 40], 3), Some([1, 11, 39, 49]));
    assert_eq!(window_of([10, 20, 30, 40], 0), None);
}

#[test]
fn a_rub_meets_every_tile_its_window_reads() {
    let mut f = fixture();
    // Its window is on (0, 0) alone.
    assert_eq!(f.rub(&[rubbing([60, 60, 68, 68])], |_| None), vec![(0, 0)]);
    // Six pixels past its right edge is past the tile's, and six above
    // its top edge past the row's.
    let met = f.rub(&[rubbing([124, 2, 128, 8])], |_| None);
    assert_eq!(sorted(met), vec![(0, -1), (1, -1), (1, 0)]);
}

#[test]
fn a_dab_of_no_area_meets_no_tile() {
    let mut f = fixture();
    assert!(f.rub(&[rubbing([60, 60, 68, 60])], |_| None).is_empty());
    assert!(f.rub(&[rubbing([60, 60, 60, 68])], |_| None).is_empty());
}

#[test]
fn a_tile_met_is_not_met_again() {
    let mut f = fixture();
    let dab = rubbing([60, 60, 68, 68]);
    assert_eq!(f.rub(&[dab], |_| None), vec![(0, 0)]);
    assert!(f.rub(&[dab], |_| None).is_empty());
}

#[test]
fn a_dab_that_blurs_nothing_meets_nothing() {
    let mut f = fixture();
    let second = (Dab { second: true, ..square([60, 60, 68, 68], RED) }, 2);
    let nowhere = rubbing([60, 60, 60, 68]);
    assert!(f.rub(&[second, nowhere], |_| None).is_empty());
}

#[test]
fn a_blur_of_no_radius_is_refused() {
    let mut f = fixture();
    let dab = (square([60, 60, 68, 68], RED), 0);
    assert!(ground_of_rubs(&[dab]).is_none(), "no ground to tell of");
    let tools = (blurs_of(f.engine, &mut f.blurs), &f.composite, f.pool.pages());
    assert!(f.stroke.rub(f.engine, tools, &HashMap::new(), (&[dab], 1), None).is_none());
}

#[test]
fn a_rub_reads_the_cel_it_met_across_a_tile_edge() {
    let mut f = fixture();
    let ink = f.stored(INK);
    f.rub(&[rubbing([124, 10, 128, 20])], |tile| (tile == (1, 0)).then_some(ink));
    let tile = f.finished(0, 0, None);
    // (127, 15) reads the ink of its six to the right: 18 + 15 + 10 + 6 +
    // 3 + 1 of 125 is 108.1 of 255; (124, 15) its last three: 10 of 125,
    // 20.4; and (123, 15) was not rubbed.
    assert!(pixel(&tile, 127, 15)[3].abs_diff(108) <= 1, "{:?}", pixel(&tile, 127, 15));
    assert!(pixel(&tile, 124, 15)[3].abs_diff(20) <= 1, "{:?}", pixel(&tile, 124, 15));
    assert_eq!(pixel(&tile, 123, 15), [0; 4]);
}

#[test]
fn rubs_apart_are_the_rubs_together() {
    let dabs = [rubbing([124, 10, 128, 20]), rubbing([120, 10, 128, 20])];
    let tile_of = |calls: &[&[(Dab, u32)]]| {
        let mut f = fixture();
        let ink = f.stored(INK);
        for dabs in calls {
            f.rub(dabs, |tile| (tile == (1, 0)).then_some(ink));
        }
        f.finished(0, 0, None)
    };
    let together = tile_of(&[&dabs]);
    assert_eq!(tile_of(&[&dabs[..1], &dabs[1..]]), together);
    // The second reads what the first moved: alone it leaves another.
    assert_ne!(tile_of(&[&dabs[1..]]), together);
}

#[test]
fn a_rub_shown_ahead_is_seen_as_one_that_stays_and_leaves_nothing_behind() {
    let stays = rubbing([124, 10, 128, 20]);
    let ahead = [rubbing([120, 10, 128, 20]), rubbing([116, 12, 136, 30])];
    let goes_on = rubbing([118, 14, 126, 22]);
    let tiles_of = |calls: &[(&[(Dab, u32)], usize)]| {
        let mut f = fixture();
        let ink = f.stored(INK);
        for &(dabs, kept) in calls {
            f.kept = kept;
            f.rub(dabs, |tile| (tile == (1, 0)).then_some(ink));
        }
        [f.finished(0, 0, None), f.finished(1, 0, Some(ink))]
    };
    let all = [stays, ahead[0], ahead[1]];
    let seen = tiles_of(&[(&all, 1)]);
    assert!(seen == tiles_of(&[(&all, 3)]), "seen as they would be if they stayed");
    let left = tiles_of(&[(&[stays], 1), (&[goes_on], 1)]);
    assert!(seen != left, "⛔premise");
    assert!(tiles_of(&[(&all, 1), (&[goes_on], 1)]) == left, "nothing of them is left");
    assert!(tiles_of(&[(&all, 1), (&[], 0)]) == tiles_of(&[(&[stays], 1)]), "by a step of none");
    // Once: a step more takes back nothing of the one that stayed.
    let on = [goes_on, rubbing([122, 16, 130, 24])];
    assert!(
        tiles_of(&[(&all, 1), (&on[..1], 1), (&on[1..], 1)])
            == tiles_of(&[(&[stays], 1), (&on[..1], 1), (&on[1..], 1)]),
        "the step after them stays"
    );
}

#[test]
fn a_blur_stroke_cleared_puts_back_nothing_of_the_one_before() {
    let mut f = fixture();
    let ink = f.stored(INK);
    // Shown ahead on two tiles, and let go of there.
    f.kept = 0;
    f.rub(&[rubbing([124, 10, 136, 20])], |_| Some(ink));
    f.stroke.clear(f.engine);
    // A blur of one tile, whose clear zeroes that one's slot alone.
    f.kept = usize::MAX;
    f.rub(&[rubbing([60, 60, 68, 68])], |_| None);
    f.stroke.clear(f.engine);
    f.pile(&[faint([10, 10, 20, 20], RED), faint([SIDE + 10, 10, SIDE + 20, 20], RED)]);
    let landed = f.land(&[asked(0, 0, None), asked(1, 0, None)], &NORMAL_WHOLE, false);
    for (_, at, _) in landed {
        let bytes = f.read(at.expect("a slot"));
        assert!(pixel(&bytes, 15, 15)[3] > 0, "⛔premise: the dab");
        assert_eq!(pixel(&bytes, 100, 100), [0; 4]);
    }
}

#[test]
fn a_tile_the_blur_moved_nothing_on_takes_no_slot() {
    let mut f = fixture();
    let plain = f.stored(CEL_PIXEL);
    f.rub(&[rubbing([60, 60, 68, 68])], |_| Some(plain));
    let landed = f.land_blur(&[asked(0, 0, Some(plain))], WHOLE_COVER, true);
    assert_eq!(landed, vec![(Change::Same, None, ALL_OF_IT)]);
}

#[test]
fn a_tile_the_blur_moved_takes_a_slot_of_its_own() {
    let mut f = fixture();
    let ink = f.stored(INK);
    f.rub(&[rubbing([124, 10, 128, 20])], |tile| (tile == (1, 0)).then_some(ink));
    let landed = f.land_blur(&[asked(0, 0, None)], WHOLE_COVER, true);
    assert_eq!(landed[0].0, Change::Inked);
    assert!(landed[0].1.is_some());
}

#[test]
fn a_tile_uncompared_takes_a_slot_whatever_it_shows() {
    let mut f = fixture();
    let plain = f.stored(CEL_PIXEL);
    f.rub(&[rubbing([60, 60, 68, 68])], |_| Some(plain));
    let landed = f.land_blur(&[asked(0, 0, Some(plain))], WHOLE_COVER, false);
    assert_eq!(landed[0].0, Change::Inked);
    assert_eq!(pixel(&f.read(landed[0].1.expect("a slot")), 64, 64), CEL_PIXEL);
}

#[test]
fn the_cover_is_how_far_a_pixel_moves() {
    let mut f = fixture();
    let ink = f.stored(INK);
    f.rub(&[rubbing([124, 10, 128, 20])], |tile| (tile == (1, 0)).then_some(ink));
    let half = Cover { opacity: WHOLE / 2, mask: None };
    let landed = f.land_blur(&[asked(0, 0, None)], half, false);
    let alpha = pixel(&f.read(landed[0].1.expect("a slot")), 127, 15)[3];
    assert!(alpha.abs_diff(54) <= 1, "{alpha}");
}

#[test]
fn a_landing_asked_nothing_lands_nothing() {
    let mut f = fixture();
    f.rub(&[rubbing([60, 60, 68, 68])], |_| None);
    assert!(f.land_blur(&[], WHOLE_COVER, true).is_empty());
}

#[test]
fn a_tile_the_blur_never_read_is_refused() {
    let mut f = fixture();
    f.rub(&[rubbing([60, 60, 68, 68])], |_| None);
    let kit = (f.blurs.as_ref().unwrap(), &f.composite, &mut f.pool, f.cel);
    assert!(f.stroke.land_picture(f.engine, kit, &[asked(9, 9, None)], WHOLE_COVER, NORMAL, true).is_none());
}

#[test]
fn a_rub_that_meets_a_tile_it_was_told_nothing_of_is_refused() {
    let mut f = fixture();
    let dab = rubbing([60, 60, 68, 68]);
    let tools = (blurs_of(f.engine, &mut f.blurs), &f.composite, f.pool.pages());
    assert!(f.stroke.rub(f.engine, tools, &HashMap::new(), (&[dab], 1), None).is_none());
    assert!(crate::take_last_error().contains("told nothing of"));
}

#[test]
fn a_rub_told_of_a_tile_it_met_before_reads_it_no_more() {
    let dab = rubbing([124, 10, 128, 20]);
    // Two rubs, the second told `second` under (1, 0): met by the first,
    // it is read no more, whatever the second is told.
    let twice = |second: [u8; 4]| {
        let mut f = fixture();
        let (ink, other) = (f.stored(INK), f.stored(second));
        f.rub(&[dab], |tile| (tile == (1, 0)).then_some(ink));
        let once = f.finished(0, 0, None);
        f.rub(&[dab], |tile| (tile == (1, 0)).then_some(other));
        let after = f.finished(0, 0, None);
        assert_ne!(once, after, "LIVENESS: the second rub moved it");
        after
    };
    assert_eq!(twice(RED), twice(INK));
}

#[test]
fn what_the_blurs_keep_between_strokes_can_be_let_go() {
    let mut f = fixture();
    let ink = f.stored(INK);
    let dab = rubbing([124, 10, 128, 20]);
    f.rub(&[dab], |tile| (tile == (1, 0)).then_some(ink));
    let once = f.finished(0, 0, None);
    assert!(f.blurs.as_ref().unwrap().bytes() > 0);
    f.blurs.as_mut().unwrap().let_go();
    assert_eq!(f.blurs.as_ref().unwrap().bytes(), 0);
    f.rub(&[dab], |_| None);
    assert_ne!(f.finished(0, 0, None), once, "it rubs on");
}

#[test]
fn a_cleared_stroke_reads_the_cel_anew() {
    let mut f = fixture();
    let (one, other) = (f.stored(CEL_PIXEL), f.stored(RED));
    let dab = rubbing([60, 60, 68, 68]);
    f.rub(&[dab], |_| Some(one));
    let before = f.stroke.bytes();
    f.stroke.clear(f.engine);
    assert_eq!(f.stroke.bytes(), before, "its pages stay");
    assert_eq!(f.rub(&[dab], |_| Some(other)), vec![(0, 0)]);
    assert_eq!(pixel(&f.finished(0, 0, Some(other)), 64, 64), RED);
}

#[test]
fn a_stroke_that_rubbed_leaves_a_painting_one_clean_planes() {
    let mut f = fixture();
    let ink = f.stored(INK);
    f.rub(&[rubbing([60, 60, 68, 68])], |_| Some(ink));
    f.stroke.clear(f.engine);
    f.pile(&[square([10, 10, 20, 20], RED)]);
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
    let tile = f.read(landed[0].1.expect("a slot"));
    assert_eq!(pixel(&tile, 15, 15), RED);
    assert_eq!(pixel(&tile, 64, 64), [0; 4]);
}

/// A paper of 16 a side, a texel of each alpha.
fn a_paper() -> Texture {
    Texture::of_alphas(&(0..=255).collect::<Vec<u8>>(), [16; 2]).expect("a paper")
}

fn over(paper: &Texture) -> Paper<'_> {
    Paper { texture: paper, scale: 1.0, mode: MULTIPLY, over: None }
}

/// `count` dabs of red taking half the paper, each 20 a side along row 0.
fn papered_dabs(count: i32) -> Vec<Dab<'static>> {
    (0..count)
        .map(|index| {
            let left = index % 100;
            Dab { density: Some(0.5), ..square([left, 10, left + 20, 30], RED) }
        })
        .collect()
}

#[test]
fn a_paper_placed_ahead_is_written_by_no_pile_after_it() {
    let mut f = fixture();
    let paper = a_paper();
    let before = KEPT_WORDS.get();
    f.stroke.plans().place(f.engine, &[&paper]).expect("placed");
    assert_eq!(KEPT_WORDS.get() - before, 256, "the paper written as it is placed");
    f.stroke.pile(f.engine, &papered_dabs(1), Some(&over(&paper)), None).expect("a pile");
    assert_eq!(KEPT_WORDS.get() - before, 256, "and by no pile after");
}

// A table goes onto the plan with the first pile that reads it, as a
// paper does, and no pile after writes it again — ↩️each pile wrote each
// table it read till 2026-12-17 (card a-pile-sends-a-table-for-every-pace-
// again).
#[test]
fn a_table_read_by_a_pile_is_written_by_no_pile_after_it() {
    let mut f = fixture();
    let evening = table(&[0.5; EVENING_ENTRIES]);
    let dabs = |count: i32| -> Vec<Dab> {
        (0..count).map(|left| Dab { evening: Some(&evening), ..square([left, 10, left + 20, 30], RED) }).collect()
    };
    let before = KEPT_WORDS.get();
    f.stroke.pile(f.engine, &dabs(2), None, None).expect("a pile");
    assert_eq!(KEPT_WORDS.get() - before, EVENING_ENTRIES, "written by the first pile, once for its two dabs");
    f.stroke.pile(f.engine, &dabs(3), None, None).expect("a pile");
    assert_eq!(KEPT_WORDS.get() - before, EVENING_ENTRIES, "and by no pile after");
}

/// A plan made anew holds a table many dabs read once: its room is twice
// what the pile takes, the table counted once, not once a dab.
#[test]
fn a_plan_made_for_dabs_sharing_a_table_holds_it_once() {
    let mut f = fixture();
    let evening = table(&[0.5; EVENING_ENTRIES]);
    let dabs: Vec<Dab> = (0..50).map(|left| Dab { evening: Some(&evening), ..square([left, 10, left + 20, 30], RED) }).collect();
    f.stroke.pile(f.engine, &dabs, None, None).expect("a pile");
    let capacity = f.stroke.plans().held().capacity;
    assert!(capacity < 8 * EVENING_ENTRIES, "a plan of {capacity} words");
}

// A pile over a table a pile before it kept lays what one placing it lays:
// read at its place on the plan, not at the place it would take anew.
#[test]
fn a_pile_over_a_kept_table_lays_as_one_that_placed_it() {
    let landed = |kept: bool| {
        let mut f = fixture();
        let (quarter, another) = (table(&[0.25; EVENING_ENTRIES]), table(&[0.75; EVENING_ENTRIES]));
        let through = |table, region| [Dab { evening: Some(table), ..square(region, RED) }];
        let before = KEPT_WORDS.get();
        if kept {
            // Another first, then the quarter under it, each piled far off.
            for table in [&another, &quarter] {
                f.stroke.pile(f.engine, &through(table, [300, 300, 301, 301]), None, None).expect("a pile");
            }
        }
        f.stroke.pile(f.engine, &through(&quarter, [0, 0, 20, 20]), None, None).expect("a pile");
        let written = (KEPT_WORDS.get() - before) / EVENING_ENTRIES;
        assert_eq!(written, if kept { 2 } else { 1 }, "⛔premise: the quarter read where it was kept, under another");
        let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
        f.read(landed[0].1.expect("a slot"))
    };
    let placed = landed(false);
    assert!((1..255).contains(&pixel(&placed, 5, 5)[3]), "⛔premise: a share of the red laid");
    assert_eq!(landed(true), placed);
}

// 🔬A paper written onto the plan is told as a part of the body that wrote
// it, apart, by where it was asked — ahead of a pile, or by one (took.rs,
// `Whose::Part`): what tells on a device whether a first pile still wrote
// the brush's paper (관제 12-16, card the-first-stroke-after-launch-holds-
// one-screen-61-ms-on-the-surface).
#[test]
fn a_paper_written_is_told_apart_by_where_it_was_asked() {
    let engine = an_engine_of_its_own();
    let mut stroke = Stroke::new(&engine).expect("a stroke");
    // SAFETY: the engine is live through every call.
    unsafe { gpu_engine_timed(&engine, true) };
    let parts = |file: &str| parts_told(&engine, file);
    let (paper, another) = (a_paper(), Texture::of_alphas(&(0..=255).rev().collect::<Vec<u8>>(), [16; 2]).expect("a paper"));
    stroke.plans().place(&engine, &[&paper]).expect("placed");
    let ahead = parts("dab/mod.rs:");
    assert_eq!(ahead.len(), 1, "the paper placed ahead: one part");
    stroke.pile(&engine, &papered_dabs(1), Some(&over(&paper)), None).expect("a pile");
    assert_eq!(parts("dab/mod.rs:"), Vec::<String>::new(), "a pile over it writes none of it");
    stroke.pile(&engine, &papered_dabs(1), Some(&over(&another)), None).expect("a pile");
    let by_a_pile = parts("dab/mod.rs:");
    assert_eq!(by_a_pile.len(), 1, "a paper not placed ahead: written by its pile");
    assert_ne!(by_a_pile, ahead, "told apart by where it was asked");
}

// 🔬A page a stroke makes on the device is told as a part, by where its
// stroke asked for it (pool::page_made, through `make_pages`): who asks
// for the block of memory a launch's first stroke takes more of (관제
// 2026-12-17, card the-first-stroke-after-launch-holds-one-screen-61-ms-
// on-the-surface).
#[test]
fn a_page_a_stroke_makes_is_told_by_where_it_was_asked() {
    let engine = an_engine_of_its_own();
    // SAFETY: the engine is live through every call.
    unsafe { gpu_engine_timed(&engine, true) };
    let pages = || parts_told(&engine, "");
    let mut ahead = Stroke::new(&engine).expect("a stroke");
    assert_eq!(pages(), Vec::<String>::new(), "a stroke made makes no page");
    ahead.page_ahead(&engine).expect("a page ahead");
    let made_ahead = pages();
    assert_eq!(made_ahead.len(), 2, "its planes and its view, each where it asked: {made_ahead:?}");
    assert!(
        made_ahead.iter().all(|place| place.contains("dab/stroke.rs:")),
        "by the stroke's lines that asked, not the maker's: {made_ahead:?}"
    );
    ahead.pile(&engine, &papered_dabs(1), None, None).expect("a pile");
    assert_eq!(pages(), Vec::<String>::new(), "a first pile over a page ahead makes none");
    let mut by_a_pile = Stroke::new(&engine).expect("a stroke");
    by_a_pile.pile(&engine, &papered_dabs(1), None, None).expect("a pile");
    let made_by_a_pile = pages();
    assert_eq!(made_by_a_pile.len(), 2, "{made_by_a_pile:?}");
    assert!(
        made_by_a_pile.iter().all(|place| place.contains("dab/stroke.rs:") && !made_ahead.contains(place)),
        "a first pile's pages told apart from those made ahead: {made_by_a_pile:?} {made_ahead:?}"
    );
}

#[test]
fn a_rub_over_a_paper_placed_ahead_writes_none_of_it() {
    let mut f = fixture();
    let paper = a_paper();
    let before = KEPT_WORDS.get();
    blurs_of(f.engine, &mut f.blurs).plans().place(f.engine, &[&paper]).expect("placed");
    let dabs = [(Dab { density: Some(0.5), ..square([60, 60, 68, 68], RED) }, 2)];
    let told: HashMap<(i32, i32), Option<TileAt>> =
        ground_of_rubs(&dabs).expect("a blur's ground").into_iter().map(|tile| (tile, None)).collect();
    let tools = (blurs_of(f.engine, &mut f.blurs), &f.composite, f.pool.pages());
    f.stroke.rub(f.engine, tools, &told, (&dabs, 1), Some(&over(&paper))).expect("a rub");
    assert_eq!(KEPT_WORDS.get() - before, 256, "the paper written as it was placed alone");
}

// A pile of one dab fits under a paper placed ahead; one of 96 meets it,
// and the plan starts over at twice what the pile takes.
#[test]
fn a_stroke_over_a_paper_placed_ahead_lands_as_one_whose_pile_placed_it() {
    for count in [1, 96] {
        let landed = |ahead: bool| {
            let mut f = fixture();
            let paper = a_paper();
            if ahead {
                f.stroke.plans().place(f.engine, &[&paper]).expect("placed");
            }
            f.stroke.pile(f.engine, &papered_dabs(count), Some(&over(&paper)), None).expect("a pile");
            let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
            f.read(landed[0].1.expect("a slot"))
        };
        let placed_by_its_pile = landed(false);
        assert_ne!(pixel(&placed_by_its_pile, 15, 15), [0; 4], "{count}: the dabs lay something");
        assert_eq!(landed(true), placed_by_its_pile, "{count} dabs");
    }
}

// --- what a pile walks --------------------------------------------------------

/// The workgroups `dabs`' pile on `stroke` dispatched, on `engine` — one
/// of the test's own, whose submits are its alone.
fn walked(engine: &Engine, stroke: &mut Stroke, dabs: &[Dab], second: Option<(u32, f64)>) -> u64 {
    let before = engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
    stroke.pile(engine, dabs, None, second).expect("a pile");
    let after = engine.queue.submits.kept_now();
    after.iter().filter(|submit| submit.number > before).map(|submit| submit.groups).sum()
}

// 🚨A tile a pile wrote whole is walked where its dabs reach (pile.wgsl):
// the first pile to reach one walks its 16 × 16 workgroups of 8 × 8, the
// next only those its dabs reach.
#[test]
fn a_pile_walks_a_tile_it_wrote_where_its_dabs_reach() {
    let engine = an_engine_of_its_own();
    let mut stroke = Stroke::new(&engine).expect("a stroke");
    assert_eq!(walked(&engine, &mut stroke, &[square([10, 10, 20, 20], RED)], None), 256);
    // [30, 45) × [30, 41) lies on workgroups 3 to 5 each way.
    assert_eq!(walked(&engine, &mut stroke, &[square([30, 30, 45, 41], RED)], None), 9);
    // Two dabs on it: the workgroups between and around both.
    let two = [square([8, 8, 9, 9], RED), square([30, 16, 33, 17], RED)];
    assert_eq!(walked(&engine, &mut stroke, &two, None), 4 * 2);
    // A tile beside it reached first, in the same pass: every pass's tile
    // walks the most its run's tiles do, the others' standing.
    let beside = [square([60, 60, 62, 62], RED), square([130, 10, 140, 20], RED)];
    assert_eq!(walked(&engine, &mut stroke, &beside, None), 2 * 256);
}

/// The tiles `piles` make of a stroke over nothing, landed, at (0, 0) and
/// the three around it to the right and below — the stroke's tiles all
/// walked whole where `whole`.
fn landed_after(piles: &[(Vec<Dab>, Option<(u32, f64)>)], whole: bool) -> Vec<Vec<u8>> {
    let mut f = fixture();
    for (dabs, second) in piles {
        if whole {
            f.stroke.written.clear();
        }
        f.stroke.pile(f.engine, dabs, None, *second).expect("a pile");
    }
    let tiles = [(0, 0), (1, 0), (0, 1), (1, 1)];
    let asks: Vec<Asked> = tiles.iter().map(|&(column, row)| asked(column, row, None)).collect();
    let landed = f.land(&asks, &NORMAL_WHOLE, false);
    landed.iter().map(|&(_, at, _)| f.read(at.expect("a slot"))).collect()
}

// What a tile walked where its dabs reach holds is what one walked whole
// holds — dabs across the walk's workgroups and the tiles' edges, at a
// part of the colour, erasing, and under a second tip.
#[test]
fn a_tile_walked_where_its_dabs_reach_lands_as_one_walked_whole() {
    // Round, 20 px of reach: 1 at the centre to 0 at the reach.
    let coverage: Vec<f64> = (0..322).map(|entry| (1.0 - f64::from(entry) / 320.0).max(0.0)).collect();
    let (coverage, pile) = (table(&coverage), table(&[1.0; 322]));
    let profile = radial(&coverage, &pile, 20.0, 2.0);
    let at = |centre: [f64; 2], colour: [u8; 4]| Dab { colour, ..round(&profile, centre) };
    let screen = crate::kernels::blend::mode::SCREEN;
    let piles: Vec<(Vec<Dab>, Option<(u32, f64)>)> = vec![
        (vec![at([130.0, 130.0], RED)], None),
        (vec![Dab { opacity: 0.5, ..square([5, 7, 13, 9], CEL_PIXEL) }, at([128.0, 64.0], INK)], None),
        (vec![Dab { opacity: 0.5, ..at([118.0, 136.5], CEL_PIXEL) }, square([0, 126, 3, 130], RED)], None),
        (vec![Dab { erase: true, ..at([135.0, 135.0], RED) }], None),
        (vec![Dab { second: true, ..at([126.0, 126.0], INK) }], Some((screen, 0.75))),
        (vec![Dab { opacity: 0.5, ..square([127, 127, 129, 129], RED) }], Some((screen, 0.75))),
    ];
    let walked_whole = landed_after(&piles, true);
    assert!(walked_whole.iter().all(|tile| tile.iter().any(|&byte| byte != 0)), "each tile holds ink");
    assert_eq!(landed_after(&piles, false), walked_whole);
}

// A stroke cleared writes its view whole again on a tile it reaches —
// the one it left a whole tile of ink on, too.
#[test]
fn a_tile_reached_again_after_a_clear_is_walked_whole() {
    let mut f = fixture();
    f.pile(&[square(tile_region(0, 0), RED)]);
    f.stroke.clear(f.engine);
    f.pile(&[square([10, 10, 20, 20], CEL_PIXEL)]);
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
    let bytes = f.read(landed[0].1.expect("a slot"));
    assert_eq!(pixel(&bytes, 15, 15), CEL_PIXEL);
    assert_eq!(pixel(&bytes, 100, 100), [0; 4], "nothing of the stroke before");
}

// A second tip's view not shown before is written whole on a tile the
// stroke wrote under another: multiply at 1 of a level of 0 shows nothing
// where the first tip laid ink before it.
#[test]
fn a_view_not_shown_before_is_written_whole() {
    let mut f = fixture();
    let multiply = crate::kernels::blend::mode::MULTIPLY;
    f.pile(&[square(tile_region(0, 0), RED)]);
    let dab = Dab { second: true, ..square([10, 10, 20, 20], INK) };
    f.stroke.pile(f.engine, &[dab], None, Some((multiply, 1.0))).expect("a pile");
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
    let bytes = f.read(landed[0].1.expect("a slot"));
    assert_eq!(pixel(&bytes, 15, 15), RED, "the second tip's own lets the first show");
    assert_eq!(pixel(&bytes, 100, 100), [0; 4], "a level of 0 under multiply shows nothing");
}

// A rub writes a tile's planes and not its view: a pile after it writes
// the view whole — the blurred edge of the ink shows.
#[test]
fn a_pile_after_a_rub_writes_the_view_whole() {
    let mut f = fixture();
    f.pile(&[square([60, 60, 64, 64], RED)]);
    f.rub(&[rubbing([56, 56, 68, 68])], |_| None);
    f.pile(&[square([100, 100, 104, 104], RED)]);
    let landed = f.land(&[asked(0, 0, None)], &NORMAL_WHOLE, false);
    let bytes = f.read(landed[0].1.expect("a slot"));
    assert_ne!(pixel(&bytes, 58, 62)[3], 0, "the ink blurred past its edge");
}
