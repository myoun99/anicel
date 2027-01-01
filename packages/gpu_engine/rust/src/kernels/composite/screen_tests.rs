//! The editing screen on a real GPU: the kept canvas against the canvas
//! composited anew — made whole on pages of any size, made again where it
//! changed — and the screen against R1's own harness over that composite
//! and against the composite shown through the camera unkept; never
//! against a CPU copy of a formula (`kernels/mod.rs` has why).

use super::{Camera, Screen, ShowStep, affine, meets, row, show_screens};
use crate::device::{Engine, gpu_engine_waits_here};
use crate::kernels::blend::mode::NORMAL;
use crate::kernels::composite::abi::{gpu_engine_pictures_give_back, gpu_engine_pictures_idle_bytes, work_bytes};
use crate::kernels::composite::kept::tests::{kept_bytes, kept_bytes_on, moved, rested, rested_on, resting};
use crate::kernels::composite::kept::{self, Film, Kept, Tiles, plan};
use crate::kernels::composite::tests::{Pool, Rig, picture_of, rig, surface, surface_on, texel};
use crate::kernels::composite::{
    Budget, Composite, Outline, Paint, Plan, Step, TILE, TILE_BYTES, TileAt, TileSet, WHOLE,
};
use crate::kernels::fold::{Fold, SUBMITS_NOTHING};
use crate::kernels::pool::folded_tests::told_within;
use crate::kernels::pool::{Pictures, Weighs};
use crate::kernels::shared::tests::{Picture, premultiplied, window};
use crate::kernels::shared::{ResampleMap, ResampleMode};
use crate::testing::{a_device_of_its_own, an_engine_of_its_own, assert_pinned, last_error, read_buffer};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, LazyLock, OnceLock, Weak};
use std::time::Duration;

/// The canvas: odd both ways, its last column and row of tiles part full.
pub(crate) const CANVAS: (u32, u32) = (517, 301);
/// The canvas's pixels, [left, top, right, bottom): its page.
const PAGE: [i32; 4] = [0, 0, CANVAS.0 as i32, CANVAS.1 as i32];
pub(crate) const SCREEN: (u32, u32) = (64, 48);
/// The screen's floor, 1 (`resampleRadiusFloor`), and a wider one: the
/// camera samples on the floor the screen was made with.
const FLOORS: [f64; 2] = [1.0, 4.0];

/// A composite of `pixel` over a canvas of `size`, nothing past it, as a
/// composite ending at the canvas leaves it: its page, its tile set and its
/// pixels as R1's harness takes a source.
pub(crate) fn composite_of(
    pixel: impl Fn(i32, i32) -> u32,
    size: (u32, u32),
) -> (Vec<wgpu::Buffer>, TileSet, Picture) {
    composite_on(rig().engine, pixel, size)
}

/// [`composite_of`] on `engine`.
pub(crate) fn composite_on(
    engine: &Engine,
    pixel: impl Fn(i32, i32) -> u32,
    (width, height): (u32, u32),
) -> (Vec<wgpu::Buffer>, TileSet, Picture) {
    let inside = |x: i32, y: i32| {
        let within = x < width as i32 && y < height as i32;
        if within { pixel(x, y) } else { 0 }
    };
    let tiles = (width.div_ceil(TILE), height.div_ceil(TILE));
    let mut pool = Pool::default();
    let set = pool.drawn(&inside, (0, 0), tiles, |_, _| Some(0));
    let picture = picture_of(&inside, (tiles.0 * TILE, tiles.1 * TILE));
    (pool.upload(engine), set, picture)
}

pub(crate) fn noise(seed: u32) -> impl Fn(i32, i32) -> u32 {
    move |x, y| texel(seed, x, y)
}

/// The camera at `scale`, turned by (cos, sin), the canvas's origin at
/// `pan` on the screen, in Blend.
pub(crate) fn camera(scale: f64, (cos, sin): (f64, f64), (x, y): (f64, f64)) -> Camera {
    let (a, b, d, e) = (cos / scale, sin / scale, -sin / scale, cos / scale);
    Camera {
        inverse: [a, b, -(a * x + b * y), d, e, -(d * x + e * y)],
        mode: ResampleMode::Blend,
    }
}

/// The scale `camera` shows at: what a failure names it by.
fn scale_of(camera: Camera) -> f64 {
    1.0 / camera.inverse[0].hypot(camera.inverse[1])
}

/// The one step laying a tile set whole and unposed: the canvas a composite
/// of it is.
static LAID: LazyLock<[Step; 1]> = LazyLock::new(|| [row(0, ResampleMap::moved(0, 0), WHOLE)]);

/// The plan laying `set`, on `pages`, by [`LAID`].
pub(crate) fn laid<'a>(pages: &'a [wgpu::Buffer], set: &'a TileSet) -> Plan<'a> {
    plan(Tiles { pages, set }, &*LAID)
}

/// `pixel` over the canvas, nothing past it, composited whole in one run:
/// what every kept canvas of it is held to.
fn composited_whole(pixel: impl Fn(i32, i32) -> u32) -> Vec<u8> {
    let (pages, set, _) = composite_of(pixel, CANVAS);
    run_over_the_page(&laid(&pages, &set))
}

/// The page's tiles, row after row: every output tile of a run over it.
fn page_tiles() -> Vec<(i32, i32)> {
    let size = (CANVAS.0.div_ceil(TILE) as i32, CANVAS.1.div_ceil(TILE) as i32);
    (0..size.1).flat_map(|row| (0..size.0).map(move |column| (column, row))).collect()
}

/// `plan` composited over every tile of the page in one run.
fn run_over_the_page(plan: &Plan) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let done = composite.run(engine, plan, &page_tiles(), PAGE, composite.widest()).expect("run");
    read_buffer(engine, &done.out)
}

fn inside([left, top, right, bottom]: [i32; 4], x: i32, y: i32) -> bool {
    left <= x && x < right && top <= y && y < bottom
}

/// `plan` composited over the page and kept in `pictures`.
fn kept_in(pictures: &Pictures, plan: &Plan) -> Kept {
    let Rig { engine, composite } = rig();
    Kept::made_in(engine, composite, plan, PAGE, None, pictures, composite.widest()).expect("kept")
}

/// What `pictures` keeps and no picture holds ([`Pictures::idle_bytes`]),
/// once the pages' thread has made the page its pictures asked for ahead —
/// where less than half a page was left free (`Pool::make_a_page_ahead`).
fn idle_of(pictures: &Pictures) -> u64 {
    rig().engine.on_pages_thread(|| ());
    pictures.idle_bytes()
}

// A canvas of 5 × 3 tiles kept in a pool of a tile a page, two, four — the
// last page part full — and all on one is the canvas composited in one
// run, on as many pages as its tiles take.
#[test]
fn a_canvas_kept_on_pages_of_any_size_is_the_canvas_composited() {
    let want = composited_whole(noise(31));
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    for per_page in [1, 2, 4, 15] {
        let pictures = Pictures::sized(per_page).expect("a pool");
        let kept = kept_in(&pictures, &laid(&pages, &set));
        assert_eq!(pictures.pages().len(), 15usize.div_ceil(per_page), "{per_page} a page");
        assert!(kept_bytes(&kept) == want, "{per_page} a page");
    }
}

// A canvas whose run takes several passes — its row's tiles on three
// pages, a page a pass — is kept as that run puts it: its output tiles
// wait in the work buffer past the stack one pass keeps for the next, and
// go to their slots from there.
#[test]
fn a_canvas_composited_in_several_passes_is_kept_as_the_run_puts_it() {
    let Rig { engine, composite } = rig();
    let mut pool = Pool::default();
    let set = pool.drawn(noise(31), (0, 0), (5, 3), |column, _| Some(column as u16 % 3));
    let pages = pool.upload(engine);
    let plan = laid(&pages, &set);
    let budget = Budget { pages: 1, ..composite.widest() };
    let tiles: Vec<(i32, i32)> = (0..3).flat_map(|row| (0..5).map(move |column| (column, row))).collect();
    let done = composite.run(engine, &plan, &tiles, PAGE, budget).expect("run");
    assert!(done.passes > 1, "the premise: a page a pass");
    let pictures = Pictures::sized(4).expect("a pool");
    let kept = Kept::made_in(engine, composite, &plan, PAGE, None, &pictures, budget).expect("kept");
    assert!(kept_bytes(&kept) == read_buffer(engine, &done.out));
}

// A picture let go leaves its slots free and its pages made: the next is
// kept on them — no page made for it — and is its own canvas composited,
// whatever the last left there.
#[test]
fn a_picture_let_go_leaves_its_pages_to_the_next() {
    let pictures = Pictures::sized(4).expect("a pool");
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    let first = kept_in(&pictures, &laid(&pages, &set));
    let made = pictures.pages();
    assert_eq!(made.len(), 4);
    assert_eq!(idle_of(&pictures), 5 * TILE_BYTES, "15 tiles on pages of 16, and the page made ahead");
    drop(first);
    assert_eq!(idle_of(&pictures), 20 * TILE_BYTES);
    let (pages, set, _) = composite_of(noise(53), CANVAS);
    let next = kept_in(&pictures, &laid(&pages, &set));
    assert!(pictures.pages() == made, "a page is made for it");
    assert!(kept_bytes(&next) == composited_whole(noise(53)));
}

// Given back, the pool keeps no page no picture is on, and no picture
// keeps one made: a picture names the pages its tiles are on and no other,
// so one on the second page is as it was with the first given back, the
// next picture is kept in the place given back, and the last page, no
// picture's, is cut off.
#[test]
fn a_page_no_picture_is_on_is_given_back_and_no_picture_keeps_it_made() {
    let engine = rig().engine;
    let pictures = Pictures::sized(15).expect("a pool");
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    let plan = laid(&pages, &set);
    let want = composited_whole(noise(31));
    let (first, second) = (kept_in(&pictures, &plan), kept_in(&pictures, &plan));
    let made = pictures.pages();
    assert_eq!(made.len(), 2);
    assert!(kept::laid(&[&first]).expect("laid").pages() == &made[..1], "a picture names the pages up to its last");
    assert!(kept::laid(&[&second]).expect("laid").pages().iter().all(|page| *page == made[1]), "and none it is not on");
    drop(first);
    pictures.give_back(engine, 0);
    assert_eq!(idle_of(&pictures), 0, "what stands in the place given back is none of the pool's");
    assert!(kept_bytes(&second) == want);
    let third = kept_in(&pictures, &plan);
    assert_eq!(pictures.pages().len(), 2, "made again in the place given back");
    assert_eq!(idle_of(&pictures), 15 * TILE_BYTES, "the page made ahead of the next");
    assert!(kept_bytes(&third) == want && kept_bytes(&second) == want);
    drop(second);
    pictures.give_back(engine, 0);
    assert_eq!(pictures.pages().len(), 1, "the last page, no picture's, is cut off");
    assert!(kept_bytes(&third) == want);
}

// Given back past what may stay idle, the pool gives back its pages no
// picture is on, the last first, till the slots no picture holds are that
// many bytes — not till its pages are: the page a picture is on is none of
// what is idle, so of two pages no picture's one stays where a page may.
#[test]
fn the_pictures_pool_gives_back_till_what_is_idle_is_what_may_stay() {
    let engine = rig().engine;
    let pictures = Pictures::sized(15).expect("a pool");
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    let plan = laid(&pages, &set);
    let kept = kept_in(&pictures, &plan);
    drop((kept_in(&pictures, &plan), kept_in(&pictures, &plan)));
    let page = 15 * TILE_BYTES;
    assert_eq!(pictures.pages().len(), 3, "the premise: a page a picture");
    assert_eq!(idle_of(&pictures), 3 * page, "two pages no picture is on, and the page made ahead");
    pictures.give_back(engine, page);
    assert_eq!(pictures.pages().len(), 2);
    assert_eq!(idle_of(&pictures), page);
    assert!(kept_bytes(&kept) == composited_whole(noise(31)));
}

// Kept two tiles a page, the canvas is made again on the tiles each change
// meets — a stripe on a tile's last column, one on the next tile's first,
// a dot in each far corner, a block across four tiles of three pages — and
// is then the changed canvas composited anew. A change the stale tiles do
// not hold is kept as it was.
#[test]
fn a_kept_canvas_is_made_again_on_the_tiles_a_change_meets() {
    let Rig { engine, composite } = rig();
    let (pages, set, _) = composite_of(noise(53), CANVAS);
    let budget = composite.widest();
    let pictures = Pictures::sized(2).expect("a pool");
    let mut kept = kept_in(&pictures, &laid(&pages, &set));
    let mut pixel: Box<dyn Fn(i32, i32) -> u32> = Box::new(noise(53));
    let rounds = [
        vec![[127, 40, 128, 90]],
        vec![[128, 200, 129, 260]],
        vec![[0, 0, 1, 1], [516, 300, 517, 301]],
        vec![[250, 120, 270, 140]],
    ];
    for changes in rounds {
        for change in &changes {
            let (before, change) = (pixel, *change);
            pixel = Box::new(move |x, y| if inside(change, x, y) { 0xff00_ff00 } else { before(x, y) });
        }
        let (pages, set, _) = composite_of(&pixel, CANVAS);
        let stale = |tile| changes.iter().any(|&change| meets(tile, change));
        kept.made_again(engine, composite, &laid(&pages, &set), stale, budget).expect("made again");
        assert!(kept_bytes(&kept) == composited_whole(&pixel), "{changes:?}");
    }
    let before = kept_bytes(&kept);
    let unmarked = move |x, y| if inside([400, 10, 420, 30], x, y) { 0 } else { pixel(x, y) };
    let (pages, set, _) = composite_of(&unmarked, CANVAS);
    kept.made_again(engine, composite, &laid(&pages, &set), |tile| tile == (0, 2), budget).expect("made again");
    assert!(kept_bytes(&kept) == before, "the tile made again holds no change");
    assert!(composited_whole(&unmarked) != before, "the change not marked is one the canvas shows");
}

/// The tile pixel (`x`, `y`) lies on.
fn tile_of(x: i32, y: i32) -> (i32, i32) {
    let side = TILE as i32;
    (x.div_euclid(side), y.div_euclid(side))
}

// Over a film, a canvas is made from its own plan on the tiles fresh marks
// meet — a stripe on a tile's last column, a block across four tiles of
// three pages — and is the film's as it is on every other; over a film of
// fewer tiles, its own past them too. Kept in a pool of a tile a page,
// two, and fifteen alike — and the film is as it was under it.
#[test]
fn a_canvas_made_over_a_film_is_its_own_where_fresh_and_the_films_elsewhere() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let marks = [[127, 40, 128, 90], [250, 120, 270, 140]];
    let fresh = |tile| marks.iter().any(|&mark| meets(tile, mark));
    let (pages, set, _) = composite_of(noise(53), CANVAS);
    let film = laid(&pages, &set);
    let (pages, set, _) = composite_of(noise(71), CANVAS);
    let frame = laid(&pages, &set);
    let wants = [(5, 3), (2, 2)].map(|(columns, rows)| {
        composited_whole(|x, y| {
            let (column, row) = tile_of(x, y);
            let theirs = !fresh((column, row)) && column < columns && row < rows;
            if theirs { noise(53)(x, y) } else { noise(71)(x, y) }
        })
    });
    for per_page in [1, 2, 15] {
        let pictures = Pictures::sized(per_page).expect("a pool");
        let wide = kept_in(&pictures, &film);
        let narrow = Kept::made_in(engine, composite, &film, [0, 0, 256, 256], None, &pictures, budget).expect("film");
        for (under, want) in [&wide, &narrow].into_iter().zip(&wants) {
            let theirs = kept_bytes(under);
            let over: Film = (under, &fresh);
            let kept = Kept::made_in(engine, composite, &frame, PAGE, Some(over), &pictures, budget).expect("over");
            assert!(kept_bytes(&kept) == *want, "{per_page} a page");
            assert!(kept_bytes(under) == theirs, "{per_page} a page: the film under it");
        }
    }
}

// A picture laid over a film holds the film's own slots where it is not
// fresh — one slot more for its one fresh tile, nothing copied — and
// neither writes over a slot the other holds: a tile made again on either
// goes to a fresh slot, the other's bytes as they were. The film let go,
// its tiles the picture shows stay the picture's, whatever the next
// picture is kept on.
#[test]
fn a_picture_over_a_film_holds_the_films_slots_and_neither_writes_over_them() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let pictures = Pictures::sized(15).expect("a pool");
    let (pages, set, _) = composite_of(noise(53), CANVAS);
    let mut film = kept_in(&pictures, &laid(&pages, &set));
    let (pages, set, _) = composite_of(noise(71), CANVAS);
    let frame = laid(&pages, &set);
    let fresh = |tile| tile == (0, 0);
    let over: Film = (&film, &fresh);
    let mut kept = Kept::made_in(engine, composite, &frame, PAGE, Some(over), &pictures, budget).expect("over");
    let idle = || idle_of(&pictures) / TILE_BYTES;
    assert_eq!((pictures.pages().len(), idle()), (2, 14), "16 slots held of 30");
    let weighed = |film: &Kept, kept: &Kept| [film.bytes(), kept.bytes(), pictures.unowned_bytes()].map(|bytes| bytes / TILE_BYTES);
    assert_eq!(weighed(&film, &kept), [15, 1, 0], "a tile shared is weighed once, by the picture that made it");
    let (theirs, its) = (kept_bytes(&film), kept_bytes(&kept));
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    let other = laid(&pages, &set);
    film.made_again(engine, composite, &other, |tile| tile == (1, 0), budget).expect("made again");
    assert!(kept_bytes(&film) != theirs, "the film's tile is made again");
    assert!(kept_bytes(&kept) == its, "the film wrote over a tile the picture holds");
    assert_eq!(weighed(&film, &kept), [15, 1, 1], "the tile the film let go and the picture holds is nobody's own");
    let theirs = kept_bytes(&film);
    kept.made_again(engine, composite, &frame, |tile| tile == (2, 0), budget).expect("made again");
    let want = composited_whole(|x, y| match tile_of(x, y) {
        (0, 0) | (2, 0) => noise(71)(x, y),
        _ => noise(53)(x, y),
    });
    assert!(kept_bytes(&kept) == want);
    assert!(kept_bytes(&film) == theirs, "the picture wrote over a tile the film holds");
    assert_eq!(idle(), 12, "each tile made again took a slot the other left held");
    assert_eq!(weighed(&film, &kept), [15, 2, 1]);
    drop(film);
    assert_eq!(idle(), 15, "the film's own three are free");
    assert_eq!((kept.bytes(), pictures.unowned_bytes()), (2 * TILE_BYTES, 13 * TILE_BYTES), "and the picture's 15 held");
    let next = kept_in(&pictures, &other);
    assert_eq!((pictures.pages().len(), idle()), (2, 15), "and the page made ahead of the next");
    assert!(kept_bytes(&next) == composited_whole(noise(31)));
    assert!(kept_bytes(&kept) == want, "the next picture took a slot the picture holds");
}

// A picture is not laid over a film kept in another pool: a tile of one is
// no tile of the other's pages.
#[test]
fn a_picture_is_not_laid_over_a_film_of_another_pool() {
    let Rig { engine, composite } = rig();
    let (pages, set, _) = composite_of(noise(53), CANVAS);
    let plan = laid(&pages, &set);
    let (one, other) = (Pictures::sized(15).expect("a pool"), Pictures::sized(15).expect("a pool"));
    let film = kept_in(&one, &plan);
    let over: Film = (&film, &|_| false);
    let laid_over = Kept::made_in(engine, composite, &plan, PAGE, Some(over), &other, composite.widest());
    assert!(laid_over.is_none());
    assert!(last_error().contains("kept in another pool"), "{}", last_error());
    assert!(other.pages().is_empty(), "and nothing is held for it");
}

// The work buffer is the engine's, kept from one run to the next: a run
// that needs no more than the one kept makes none — a tile composited
// after the whole canvas runs in the canvas's —, and what the wider run
// left there is nothing to it: the tile as it was composited before. Let
// go, the next run makes its own. On an engine of its own: the tests' one
// runs every test's composites at once.
#[test]
fn a_run_takes_the_work_buffer_the_last_run_left() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let (pages, set, _) = composite_on(&engine, noise(31), CANVAS);
    // The canvas laid over itself from a page apart, a page a pass: the
    // stack waits in `work` between the two passes, a tile's worth a
    // tile. One pass keeps nothing there — its last puts each tile where
    // it goes itself (to_tiles.wgsl).
    let (both, mut apart) = ([pages[0].clone(), pages[0].clone()], set.clone());
    apart.tiles = set.tiles.iter().map(|at| at.map(|at| TileAt { page: 1, ..at })).collect();
    let sets = [set.clone(), apart];
    let over = Step::Row {
        set: 1,
        keys: None,
        chain: None,
        map: ResampleMap::moved(1, 1),
        matrix: None,
        opacity: 32768,
        mode: NORMAL,
        masked: false,
    };
    let steps = [row(0, ResampleMap::moved(0, 0), WHOLE), over];
    let plan = Plan { pages: &both, sets: &sets, steps: &steps, ..laid(&pages, &set) };
    let a_page_a_pass = Budget { pages: 1, ..composite.widest() };
    let run = |tiles: &[(i32, i32)]| {
        let done = composite.run(&engine, &plan, tiles, PAGE, a_page_a_pass).expect("run");
        assert_eq!(done.passes, 2, "the premise");
        engine.read_buffer(&done.out).expect("read back")
    };
    assert_eq!(engine.work.bytes(), 0);
    // The canvas's last tile, where the whole canvas's run leaves its
    // first.
    let last = [(4, 2)];
    let alone = run(&last);
    let narrow = engine.work.bytes();
    assert!(narrow > 0);
    let whole: Vec<(i32, i32)> = (0..3).flat_map(|row| (0..5).map(move |column| (column, row))).collect();
    let all = run(&whole);
    let wide = engine.work.bytes();
    assert!(wide > narrow, "a wider run makes one that holds it");
    assert!(all[..TILE_BYTES as usize] != alone[..], "the tiles are told apart");
    assert!(run(&last) == alone, "what the wider run left is read");
    assert_eq!(engine.work.bytes(), wide, "a buffer is made for a run the one kept holds");
    engine.work.let_go();
    assert_eq!(engine.work.bytes(), 0);
    assert!(run(&last) == alone);
    assert_eq!(engine.work.bytes(), narrow, "let go, the next run makes its own");
}

// What an engine keeps for pictures and no picture holds is counted and
// given back: nothing before a picture is kept; under a screen's canvas,
// the slots it leaves free on its pool's page and the work buffer its
// composite ran in; the screen let go, that page whole; given back past
// the work buffer's bytes, that buffer alone; and given back whole,
// nothing — the next screen shown as the first was. On an engine of its
// own: the tests' one keeps every test's pictures.
#[test]
fn an_engine_counts_what_no_picture_holds_and_gives_it_back() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let (pages, set, _) = composite_on(&engine, noise(23), CANVAS);
    let plan = laid(&pages, &set);
    // SAFETY: the engine is live through every call.
    let idle = || unsafe { gpu_engine_pictures_idle_bytes(&engine) };
    let shown = || {
        let mut screen = Screen::new(PAGE, 1.0).expect("screen");
        screen.compose(&engine, &composite, &plan, PAGE, composite.widest()).expect("compose");
        let texture = surface_on(&engine, SCREEN, wgpu::TextureFormat::Rgba8Unorm);
        let (camera, whole) = (camera(0.1, (1.0, 0.0), (3.0, 2.0)), [0, 0, SCREEN.0, SCREEN.1]);
        screen.show(&engine, &composite, camera, &texture, whole, composite.widest()).expect("show");
        (screen, engine.read_texture(&texture).expect("read the surface back"))
    };
    // Every page the screen took — pages grow as the pool does — and the one
    // made ahead of the next picture, on a thread of its own: waited for.
    let made = || {
        engine.on_pages_thread(|| ());
        let pages: u64 = engine.pictures.pages().iter().map(|page| page.size()).sum();
        pages + engine.pictures.ahead_bytes()
    };
    assert_eq!(idle(), 0);
    let (screen, first) = shown();
    let (pages, work) = (made(), work_bytes(&engine));
    assert!(0 < work && work < engine.pictures.pages()[0].size(), "the premise");
    assert_eq!(idle(), pages - screen.bytes() + work);
    drop(screen);
    assert_eq!(idle(), pages + work);
    // SAFETY: as above.
    unsafe { gpu_engine_pictures_give_back(&engine, work) };
    assert_eq!(idle(), work);
    // SAFETY: as above.
    unsafe { gpu_engine_pictures_give_back(&engine, 0) };
    assert_eq!(idle(), 0);
    assert!(engine.pictures.pages().is_empty());
    let (screen, next) = shown();
    assert!(next == first);
    // The page made ahead waited for before what no picture holds is read:
    // read first, it raced the thread making it (a release run's red, the
    // page's 4 MiB short).
    let pages = made();
    assert_eq!(idle(), pages - screen.bytes() + work);
}

// A screen is composed over a film before anything is composed on it: the
// film's canvas but where fresh marks, the whole canvas over a film of
// nothing composed — and then refused, with the engine's reason.
#[test]
fn a_screen_is_composed_over_a_film_before_anything_else_is() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let (pages, set, _) = composite_of(noise(53), CANVAS);
    let (frame_pages, frame_set, _) = composite_of(noise(71), CANVAS);
    let frame = laid(&frame_pages, &frame_set);
    let mut film = Screen::new(PAGE, 1.0).expect("film");
    let mut over_nothing = Screen::new(PAGE, 1.0).expect("screen");
    over_nothing.compose_over(engine, composite, &frame, &film, [0, 0, 1, 1], budget).expect("over nothing");
    assert!(kept_bytes(over_nothing.canvas.as_ref().expect("composed")) == composited_whole(noise(71)));
    film.compose(engine, composite, &laid(&pages, &set), PAGE, budget).expect("film");
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    screen.compose_over(engine, composite, &frame, &film, [0, 0, 1, 1], budget).expect("over the film");
    let want = composited_whole(|x, y| if tile_of(x, y) == (0, 0) { noise(71)(x, y) } else { noise(53)(x, y) });
    assert!(kept_bytes(screen.canvas.as_ref().expect("composed")) == want);
    assert!(screen.compose_over(engine, composite, &frame, &film, PAGE, budget).is_none());
    assert!(last_error().contains("before anything is composed"), "{}", last_error());
}

/// `screen` shown through `camera`, the surface read back.
fn shown_by(screen: &Screen, camera: Camera) -> Vec<u8> {
    shown_on(&rig().composite, screen, camera)
}

/// A composite of its own whose passes read through a workgroup's window
/// ([`Composite::window`]) — the debug window's switch thrown — for the
/// tests of the window: the rig's is the switch's default, off.
fn windowed() -> &'static Composite {
    static WINDOWED: OnceLock<Composite> = OnceLock::new();
    WINDOWED.get_or_init(|| {
        let composite = Composite::new(rig().engine).expect("its executor");
        composite.window(true);
        composite
    })
}

/// [`shown_by`] by [`windowed`]'s pass with the window: shown once to
/// ask for it, compiled apart meanwhile, and shown again once it is made
/// ([`Composite::settle`]) — the first show is the full pass's, which has
/// none.
fn shown_windowed(screen: &Screen, camera: Camera) -> Vec<u8> {
    let _asks = shown_on(windowed(), screen, camera);
    windowed().settle();
    shown_on(windowed(), screen, camera)
}

/// [`shown_by`] by `composite`.
fn shown_on(composite: &Composite, screen: &Screen, camera: Camera) -> Vec<u8> {
    let engine = rig().engine;
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let whole = [0, 0, SCREEN.0, SCREEN.1];
    screen.show(engine, composite, camera, &texture, whole, composite.widest()).expect("show");
    engine.read_texture(&texture).expect("read the surface back")
}

/// `canvas` shown through `camera` as it is, kept by no screen: the one
/// row a screen lays, over the composite's own tiles on a floor of 1.
fn shown_unkept(canvas: Tiles, camera: Camera) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let whole = [0, 0, SCREEN.0, SCREEN.1];
    let map = ResampleMap::new(affine(camera.inverse), 1.0, camera.mode, 1, 1).expect("lands");
    let steps = [row(0, map, WHOLE)];
    composite.show(engine, &plan(canvas, &steps), &texture, whole, composite.widest()).expect("show");
    engine.read_texture(&texture).expect("read the surface back")
}

/// The screen through `camera` by R1's harness on `floor` over the canvas,
/// premultiplied as the app's one premultiply leaves it.
fn screen_by_r1(canvas: &Picture, floor: f64, camera: Camera) -> Vec<u8> {
    let map = ResampleMap::new(affine(camera.inverse), floor, camera.mode, 1, 1).expect("lands");
    let straight = window(&map, canvas, SCREEN, (0, 0));
    premultiplied(&straight).into_iter().flat_map(u32::to_le_bytes).collect()
}

/// Cameras each side of 1/16: at a half and at 1/16, and under it — where
/// a pixel's tent is cut at Blend's ceiling — at 1/20, at 1/40 turned
/// 3-4-5 and at 1/100.
fn cameras() -> [Camera; 5] {
    [
        camera(0.5, (1.0, 0.0), (-40.25, -20.5)),
        camera(0.0625, (1.0, 0.0), (10.5, 3.25)),
        camera(0.05, (1.0, 0.0), (12.25, 9.0)),
        camera(0.025, (0.8, 0.6), (30.0, 4.5)),
        camera(0.01, (1.0, 0.0), (20.75, 18.0)),
    ]
}

// The screen is R1 over its canvas through the camera at every scale, on
// the floor it was made with — under 1/16 too, where it read a halving
// stage of the canvas till 2026-11-19 (`Screen::show`): the one composite,
// a tent cut where R1 cuts it.
#[test]
fn the_screen_shows_r1_over_its_canvas_at_every_scale() {
    let Rig { engine, composite } = rig();
    let (pages, set, picture) = composite_of(noise(71), CANVAS);
    for floor in FLOORS {
        let mut screen = Screen::new(PAGE, floor).expect("screen");
        screen.compose(engine, composite, &laid(&pages, &set), PAGE, composite.widest()).expect("compose");
        for camera in cameras() {
            let scale = scale_of(camera);
            assert!(shown_by(&screen, camera) == screen_by_r1(&picture, floor, camera), "{floor} at {scale}");
        }
    }
}

// The screen is R1 over its canvas where a workgroup's window holds the
// box its pixels' taps fall in at most, and just past (composite.wgsl's
// stage_row: 40 × 40 words): at 1/2.2 on a floor of 1 a box of 33 or 34
// centres and a reach of 3 either side — the window whole, or a word
// short —, at 1/2.25 some blocks' boxes 40 a side and some 41, at 1/2.3
// every one past it, read as before; on a floor of 4, a reach of 4, past
// it at all three. Turned, the box holds more.
#[test]
fn the_screen_is_r1_at_the_edge_of_what_a_workgroup_s_window_holds() {
    let Rig { engine, composite } = rig();
    let (pages, set, picture) = composite_of(noise(71), CANVAS);
    let cameras = [
        camera(1.0 / 2.2, (1.0, 0.0), (-3.25, 1.5)),
        camera(1.0 / 2.25, (1.0, 0.0), (-3.25, 1.5)),
        camera(1.0 / 2.3, (1.0, 0.0), (-3.25, 1.5)),
        camera(1.0 / 2.2, (0.96, 0.28), (5.0, 2.0)),
    ];
    for floor in FLOORS {
        let mut screen = Screen::new(PAGE, floor).expect("screen");
        screen.compose(engine, composite, &laid(&pages, &set), PAGE, composite.widest()).expect("compose");
        for camera in cameras {
            let scale = scale_of(camera);
            assert!(shown_windowed(&screen, camera) == screen_by_r1(&picture, floor, camera), "{floor} at {scale}");
        }
    }
}

// Bilinear is the screen's over 50% and under 100% (the app's display law,
// 유저 2026-11-25 Q16): R1's over the canvas there, through the window and
// past it — at three quarters and just over a half, turned too.
#[test]
fn a_bilinear_screen_is_r1_through_the_window_and_without_it() {
    let Rig { engine, composite } = rig();
    let (pages, set, picture) = composite_of(noise(71), CANVAS);
    let bilinear = |camera: Camera| Camera { mode: ResampleMode::Bilinear, ..camera };
    let cameras = [
        bilinear(camera(0.75, (1.0, 0.0), (-3.25, 1.5))),
        bilinear(camera(0.55, (1.0, 0.0), (-40.5, -20.25))),
        bilinear(camera(0.75, (0.96, 0.28), (5.0, 2.0))),
    ];
    for floor in FLOORS {
        let mut screen = Screen::new(PAGE, floor).expect("screen");
        screen.compose(engine, composite, &laid(&pages, &set), PAGE, composite.widest()).expect("compose");
        for camera in cameras {
            let (scale, want) = (scale_of(camera), screen_by_r1(&picture, floor, camera));
            assert!(shown_by(&screen, camera) == want, "{floor} at {scale}");
            assert!(shown_windowed(&screen, camera) == want, "{floor} at {scale}, windowed");
        }
    }
}

#[test]
fn every_device_shows_the_pinned_far_screens() {
    let Rig { engine, composite } = rig();
    let (pages, set, _) = composite_of(noise(71), CANVAS);
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), PAGE, composite.widest()).expect("compose");
    let screens: Vec<u8> = cameras().into_iter().flat_map(|camera| shown_by(&screen, camera)).collect();
    assert_pinned("composite/screen-far", &screens);
}

// A screen over no pixel is refused, saying so: an extent with no width or
// no height, or turned inside out.
#[test]
fn a_screen_over_no_pixel_is_refused() {
    for extent in [[5, 0, 5, 9], [0, 9, 4, 9], [6, 0, 5, 9], [0, 9, 4, 8]] {
        assert!(Screen::new(extent, 1.0).is_none(), "{extent:?}");
        assert_eq!(crate::last_error(), format!("a screen over {extent:?} holds no pixel"));
    }
}

// The screen composes the canvas and shows it as that composite is shown
// through the camera unkept — magnified and turned, shrunk, and past 1/16
// — and a change composed on it is shown at every scale: the screen is
// the canvas's composite through the camera.
#[test]
fn the_screen_shows_its_canvas_as_the_composite_shown_through_the_camera() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let cameras = [
        camera(3.0, (0.8, 0.6), (-200.25, -40.5)),
        camera(0.4, (1.0, 0.0), (3.0, 2.0)),
        camera(0.03, (1.0, 0.0), (20.75, 18.0)),
    ];
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    let (pages, set, _) = composite_of(noise(17), CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), [0, 0, 1, 1], budget).expect("compose");
    for &camera in &cameras {
        assert!(shown_by(&screen, camera) == shown_unkept(Tiles { pages: &pages, set: &set }, camera));
    }
    let change = [60, 30, 300, 200];
    let red = move |x, y| if inside(change, x, y) { 0xff00_00ff } else { noise(17)(x, y) };
    let (pages, set, _) = composite_of(red, CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), change, budget).expect("compose");
    for &camera in &cameras {
        assert!(shown_by(&screen, camera) == shown_unkept(Tiles { pages: &pages, set: &set }, camera));
    }
}

/// `screen` shown through `camera` over `ground` across `rect` — a
/// quadrilateral of that colour, whole texels — of a surface holding
/// nothing before, the surface read back.
fn shown_over(screen: &Screen, camera: Camera, ground: u32, rect: [u32; 4]) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let [left, top, right, bottom] = rect.map(|edge| edge as i32 * 256);
    let outline = Outline::new([[left, top], [right, top], [right, bottom], [left, bottom]]).expect("convex");
    let steps = [
        ShowStep::Quad { paint: Paint::Colour(ground), outline },
        ShowStep::Screen { screen: 0, camera, opacity: WHOLE },
    ];
    show_screens(&[screen], &steps, engine, composite, &texture, rect, composite.widest()).expect("show");
    engine.read_texture(&texture).expect("read the surface back")
}

// A screen shown over a colour holds its canvas laid over that colour as
// one picture — the engine's one law for a row laid over another: at its
// own pixels (the camera at 100%, Nearest) it is what a canvas with that
// colour for its paper under the same rows shows, texel for texel, an
// opaque ground and a see-through one; where the canvas holds nothing —
// past its page — it is the ground, premultiplied as the app's one
// premultiply leaves it. A colour of no alpha under it changes no texel.
// And of the surface only `rect` is written, the ground with it.
#[test]
fn a_screen_shown_over_a_ground_is_its_canvas_laid_over_that_colour() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    // The page and what the camera sees past it.
    let world = [0, 0, CANVAS.0 as i32 + SCREEN.0 as i32, CANVAS.1 as i32 + SCREEN.1 as i32];
    let (pages, set, _) = composite_of(noise(29), CANVAS);
    let mut screen = Screen::new(world, 1.0).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), world, budget).expect("compose");
    // The page's last pixels on the screen, and 24 × 18 past them.
    let (left, top) = (CANVAS.0 as f64 - 40.0, CANVAS.1 as f64 - 30.0);
    let camera = Camera { inverse: [1.0, 0.0, left, 0.0, 1.0, top], mode: ResampleMode::Nearest };
    let whole = [0, 0, SCREEN.0, SCREEN.1];
    let bare = shown_by(&screen, camera);
    let texel_at = |shown: &[u8], x: u32, y: u32| {
        let at = ((y * SCREEN.0 + x) * 4) as usize;
        u32::from_le_bytes(shown[at..at + 4].try_into().expect("a texel"))
    };
    assert!(bare.chunks(4).any(|texel| texel[3] != 0 && texel[3] != 255), "the premise: see-through ink is on it");
    assert_eq!(texel_at(&bare, 60, 44), 0, "the premise: nothing is past the page");
    for ground in [0xff40_80c0u32, 0x8040_80c0] {
        let over = shown_over(&screen, camera, ground, whole);
        let steps = [Step::Solid { colour: ground, rect: world }, row(0, ResampleMap::moved(0, 0), WHOLE)];
        let mut on_paper = Screen::new(world, 1.0).expect("screen");
        let paper = plan(Tiles { pages: &pages, set: &set }, &steps);
        on_paper.compose(engine, composite, &paper, world, budget).expect("compose");
        assert!(over == shown_by(&on_paper, camera), "over {ground:#010x}");
        assert!(over != bare, "over {ground:#010x}");
        assert_eq!(texel_at(&over, 60, 44), premultiplied(&[ground])[0], "past the page, over {ground:#010x}");
        // A part of the surface: that part's texels, and nothing past it.
        let part = [8, 6, 50, 46];
        let in_part = shown_over(&screen, camera, ground, part);
        for (x, y) in (0..SCREEN.1).flat_map(|y| (0..SCREEN.0).map(move |x| (x, y))) {
            let inside = inside(part.map(|edge| edge as i32), x as i32, y as i32);
            let want = if inside { texel_at(&over, x, y) } else { 0 };
            assert_eq!(texel_at(&in_part, x, y), want, "({x}, {y}) over {ground:#010x}");
        }
    }
    assert!(shown_over(&screen, camera, 0, whole) == bare);
    assert!(shown_over(&screen, camera, 0x00ff_ffff, whole) == bare, "a colour of no alpha is no ground");
}


// The first composite lays the canvas whole, whatever it is told changed;
// after it an empty change composites nothing — a plan of other pixels
// leaves the canvas as it was.
#[test]
fn the_first_composite_is_whole_and_an_empty_change_composites_nothing() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    let (pages, set, _) = composite_of(noise(5), CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), [0, 0, 0, 0], budget).expect("compose");
    let whole = canvas_bytes(&screen);
    assert!(whole == composited_whole(noise(5)));
    let (pages, set, _) = composite_of(noise(6), CANVAS);
    for empty in [[0, 0, 0, 0], [40, 40, 40, 90], [40, 40, 90, 40], [90, 40, 40, 90]] {
        screen.compose(engine, composite, &laid(&pages, &set), empty, budget).expect("compose");
        assert!(canvas_bytes(&screen) == whole, "{empty:?}");
    }
}

/// The canvas `screen` keeps, read back.
fn canvas_bytes(screen: &Screen) -> Vec<u8> {
    kept_bytes(screen.canvas.as_ref().expect("a canvas"))
}

// A screen keeps nothing before its canvas is composed, then its canvas's
// tiles, every one a tile's bytes — the 5 × 3 tiles the canvas covers —
// and nothing more however far it is shown reduced (↩️the halvings it
// showed through under 1/16 besides, till 2026-11-19).
#[test]
fn a_screen_keeps_the_bytes_of_its_canvas_however_far_it_is_shown() {
    let Rig { engine, composite } = rig();
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    assert_eq!(screen.bytes(), 0);
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), PAGE, composite.widest()).expect("compose");
    let canvas = 5 * 3 * TILE_BYTES;
    assert_eq!(screen.bytes(), canvas);
    for scale in [0.5, 0.03125, 0.0125] {
        shown_by(&screen, camera(scale, (1.0, 0.0), (0.0, 0.0)));
        assert_eq!(screen.bytes(), canvas, "at {scale} the canvas alone is read");
    }
}

// A screen shows its canvas once one is composed, and says so before.
#[test]
fn a_screen_is_shown_once_its_canvas_is_composed() {
    let Rig { engine, composite } = rig();
    let screen = Screen::new(PAGE, 1.0).expect("screen");
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let shown = screen.show(engine, composite, camera(1.0, (1.0, 0.0), (0.0, 0.0)), &texture, [0, 0, 1, 1], composite.widest());
    assert!(shown.is_none());
    assert_eq!(crate::last_error(), "a screen is shown before anything is composed on it");
}

// 🚨A canvas a compose failed on is none (`Screen::compose`'s 🚨): the
// show after it fails by why the compose did, not with a canvas made again
// in part — the frame a screen puts up stays what it was — and the next
// compose lays it whole. As one refused onto a screen of nothing does, and
// one refused over a film.
#[test]
fn a_compose_that_fails_leaves_no_canvas_to_show() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    let (pages, set, _) = composite_of(noise(41), CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), PAGE, budget).expect("compose");
    let refused = Plan { sets: &[], ..laid(&pages, &set) };
    assert!(screen.compose(engine, composite, &refused, [0, 0, 1, 1], budget).is_none());
    assert_eq!(crate::last_error(), "step 0 lays tile set 0 of 0");
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let to = camera(1.0, (1.0, 0.0), (0.0, 0.0));
    let shown = screen.show(engine, composite, to, &texture, [0, 0, 1, 1], budget);
    assert!(shown.is_none(), "a canvas a compose failed on was shown");
    assert_eq!(crate::last_error(), "step 0 lays tile set 0 of 0");
    let (pages, set, _) = composite_of(noise(42), CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), [0, 0, 1, 1], budget).expect("compose");
    assert!(canvas_bytes(&screen) == composited_whole(noise(42)), "not laid whole again");
    screen.show(engine, composite, to, &texture, [0, 0, 1, 1], budget).expect("shown");

    let refused = Plan { sets: &[], ..laid(&pages, &set) };
    let mut anew = Screen::new(PAGE, 1.0).expect("screen");
    assert!(anew.compose(engine, composite, &refused, PAGE, budget).is_none());
    let mut over = Screen::new(PAGE, 1.0).expect("screen");
    assert!(over.compose_over(engine, composite, &refused, &screen, [0, 0, 1, 1], budget).is_none());
    for none in [anew, over] {
        let _: Option<()> = crate::fail("another job's");
        assert!(none.show(engine, composite, to, &texture, [0, 0, 1, 1], budget).is_none());
        assert_eq!(crate::last_error(), "step 0 lays tile set 0 of 0");
    }
}

// A tile meets a rectangle holding one of its pixels: its first and last
// column and row, and not the pixel just past either.
#[test]
fn a_tile_meets_a_rectangle_holding_a_pixel_of_it() {
    assert!(meets((1, 0), [128, 0, 129, 1]));
    assert!(meets((1, 0), [255, 127, 256, 128]));
    assert!(!meets((1, 0), [127, 0, 128, 1]));
    assert!(!meets((1, 0), [256, 0, 257, 1]));
    assert!(!meets((1, 0), [128, 128, 129, 129]));
    assert!(meets((-1, -1), [-1, -1, 0, 0]));
    assert!(!meets((1, 0), [130, 10, 130, 20]));
    assert!(!meets((1, 0), [130, 10, 140, 10]));
    assert!(!meets((1, 0), [130, -20, 140, 0]));
}

// A screen shown waits for no GPU on the thread that asked
// (Composite::show's 🚨) — no wait is counted there —, and the engine's
// thread says once all of it is done (Engine::done_then): on a device of
// its own — the tests' one is worked by every test at once, and so is an
// engine beside it (testing::an_engine_of_its_own; 🔬12-09 17:5x, its
// queue never empty) —, the work
// submitted before the show is seen done by then, and nothing is left
// after it. ↩️It was done on the GPU when show returned, until a screen's
// frame was put up as the GPU finished it
// (a-float-in-hand-draws-the-frame-as-it-stands-Q2, 2026-11-12).
#[test]
fn a_screen_shown_waits_here_for_nothing_and_is_told_done() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let composite = Composite::new(&engine).expect("its executor");
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    let (pages, set, _) = composite_on(&engine, noise(23), CANVAS);
    screen.compose(&engine, &composite, &laid(&pages, &set), [0, 0, 1, 1], composite.widest()).expect("compose");
    let seen = Arc::new(AtomicBool::new(false));
    let flag = Arc::clone(&seen);
    engine.queue.on_submitted_work_done(move || flag.store(true, Ordering::SeqCst));
    let size = (1024, 768);
    let texture = surface_on(&engine, size, wgpu::TextureFormat::Rgba8Unorm);
    let camera = camera(1.7, (0.6, 0.8), (500.0, 100.0));
    let whole = [0, 0, size.0, size.1];
    let waits = gpu_engine_waits_here();
    screen.show(&engine, &composite, camera, &texture, whole, composite.widest()).expect("show");
    assert_eq!(gpu_engine_waits_here(), waits, "the show waited here");
    let (tell, told) = std::sync::mpsc::channel();
    engine.done_then(move |done| {
        let _ = tell.send(done);
    });
    assert_eq!(told.recv_timeout(Duration::from_secs(60)), Ok(Ok(())), "told it is done");
    assert!(seen.load(Ordering::SeqCst), "told done before the work was");
    let after = engine.device().poll(wgpu::PollType::Poll).expect("poll");
    assert!(after.is_queue_empty(), "done left {after:?}");
}

/// `pixel` over the pixels `extent`, nothing past it, on the tiles holding
/// them — before the origin too.
fn drawn_over(pixel: impl Fn(i32, i32) -> u32, extent: [i32; 4]) -> (Vec<wgpu::Buffer>, TileSet) {
    let side = TILE as i32;
    let [left, top, right, bottom] = extent;
    let first = (left.div_euclid(side), top.div_euclid(side));
    let end = ((right - 1).div_euclid(side) + 1, (bottom - 1).div_euclid(side) + 1);
    let tiles = ((end.0 - first.0) as u32, (end.1 - first.1) as u32);
    let held = |x, y| if inside(extent, x, y) { pixel(x, y) } else { 0 };
    let mut pool = Pool::default();
    let set = pool.drawn(held, first, tiles, |_, _| Some(0));
    (pool.upload(rig().engine), set)
}

// A screen over pixels before the page — left of it and over it, where a
// stroke on the pasteboard takes a frame's world — shows what one at the
// origin over the same picture shows through the camera moved with it:
// moved off the tile grid and by whole tiles, at 1/16 and over and under
// it.
#[test]
fn a_screen_before_the_page_shows_as_one_at_the_origin() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let near = [camera(0.5, (1.0, 0.0), (-40.25, -20.5)), camera(2.0, (1.0, 0.0), (-300.5, -100.25))];
    let far = [camera(0.03125, (1.0, 0.0), (20.5, 18.0)), camera(0.0078125, (1.0, 0.0), (2.0, 1.5))];
    let cameras = [near, far].concat();
    for (x, y) in [(200, 150), (256, 128)] {
        let before = [-x, -y, PAGE[2] - x, PAGE[3] - y];
        let mut screen = Screen::new(before, 1.0).expect("screen");
        let (pages, set) = drawn_over(move |at_x, at_y| noise(29)(at_x + x, at_y + y), before);
        screen.compose(engine, composite, &laid(&pages, &set), before, budget).expect("compose");
        let mut origin = Screen::new(PAGE, 1.0).expect("screen");
        let (pages, set, _) = composite_of(noise(29), CANVAS);
        origin.compose(engine, composite, &laid(&pages, &set), PAGE, budget).expect("compose");
        for &camera in &cameras {
            let mut moved = camera;
            moved.inverse[2] += f64::from(x);
            moved.inverse[5] += f64::from(y);
            let scale = scale_of(camera);
            let shown = shown_by(&screen, camera);
            assert!(shown.iter().any(|&byte| byte != 0), "({x}, {y}) at {scale} shows nothing");
            assert!(shown == shown_by(&origin, moved), "({x}, {y}) at {scale}");
        }
    }
}

// The screen is its two stages as R1 does each (c6 ④'s pins, 관제 11-08):
// a row turned 17° about the canvas's middle laid on the canvas at its own
// pixels, then the camera at zooms of no whole number — 1.37 in Nearest
// and 0.61 in Blend, as the app samples each — over the canvas's tile
// edges at x = 128 and y = 128: R1's harness over R1's harness, so no seam
// lies where one kept tile meets the next.
#[test]
fn the_screen_is_r1_through_the_camera_over_r1_laying_a_turned_row() {
    let Rig { engine, composite } = rig();
    let size = (2 * TILE, 2 * TILE);
    let (pages, set, source) = composite_of(noise(37), size);
    let (sin, cos) = 17f64.to_radians().sin_cos();
    let middle = f64::from(TILE);
    let turned = [cos, sin, middle * (1.0 - cos - sin), -sin, cos, middle * (1.0 - cos + sin), 0.0, 0.0, 1.0];
    let turned = ResampleMap::new(turned, 1.0, ResampleMode::Blend, size.0, size.1).expect("lands");
    let canvas = window(&turned, &source, size, (0, 0));
    let canvas = picture_of(|x, y| canvas[(y as u32 * size.0 + x as u32) as usize], size);
    let steps = [row(0, turned, WHOLE)];
    let whole = [0, 0, size.0 as i32, size.1 as i32];
    let mut screen = Screen::new(whole, 1.0).expect("screen");
    screen.compose(engine, composite, &plan(Tiles { pages: &pages, set: &set }, &steps), whole, composite.widest()).expect("compose");
    // The canvas's middle at the screen's.
    let at_middle = |scale: f64| (f64::from(SCREEN.0 / 2) - middle * scale, f64::from(SCREEN.1 / 2) - middle * scale);
    let cameras = [
        Camera { mode: ResampleMode::Nearest, ..camera(1.37, (1.0, 0.0), at_middle(1.37)) },
        camera(0.61, (1.0, 0.0), at_middle(0.61)),
    ];
    for camera in cameras {
        let map = ResampleMap::new(affine(camera.inverse), 1.0, camera.mode, 1, 1).expect("lands");
        let by_r1: Vec<u8> = premultiplied(&window(&map, &canvas, SCREEN, (0, 0))).into_iter().flat_map(u32::to_le_bytes).collect();
        let scale = scale_of(camera);
        assert!(shown_by(&screen, camera) == by_r1, "at {scale}");
    }
}

/// A canvas kept over the page as a run over every tile of it puts it: its
/// tiles' bytes where it keeps them, nothing where it keeps none.
fn kept_over_the_page(kept: &Kept) -> Vec<u8> {
    let bytes = kept_bytes(kept);
    let mut placed = bytes.chunks(TILE_BYTES as usize);
    let nothing = vec![0; TILE_BYTES as usize];
    let tiles = &kept.named().tiles;
    assert_eq!(tiles.len(), page_tiles().len(), "the premise: a canvas over the page");
    tiles
        .iter()
        .flat_map(|tile| tile.map_or(&nothing[..], |_| placed.next().expect("its bytes")).to_vec())
        .collect()
}

/// `pixel`'s row over the canvas, nothing past it, with a tile where
/// `inked` says and none elsewhere: a sheet's ink, a few tiles a pen wrote
/// on.
fn inked_where(
    pixel: impl Fn(i32, i32) -> u32,
    inked: impl Fn(i32, i32) -> bool,
) -> (Vec<wgpu::Buffer>, TileSet) {
    let within = |x: i32, y: i32| x < CANVAS.0 as i32 && y < CANVAS.1 as i32;
    let pixel = |x, y| if within(x, y) { pixel(x, y) } else { 0 };
    let mut pool = Pool::default();
    let size = (CANVAS.0.div_ceil(TILE), CANVAS.1.div_ceil(TILE));
    let set = pool.drawn(pixel, (0, 0), size, |column, row| inked(column, row).then_some(0));
    (pool.upload(rig().engine), set)
}

/// Which of a tile set's tiles are there, row after row.
fn there(set: &TileSet) -> Vec<bool> {
    set.tiles.iter().map(Option::is_some).collect()
}

// A canvas keeps no tile nothing lays on — its row's tiles alone, a
// checker of them — and is the canvas composited all the same: nothing
// where it keeps none. Shown, magnified and under 1/16 alike, it is the
// row shown through the camera unkept — onto a surface that showed another
// canvas the frame before, so nothing of that stays where it keeps no
// tile.
#[test]
fn a_canvas_keeps_no_tile_nothing_lays_on_and_shows_nothing_there() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let (pages, set) = inked_where(noise(41), |column, row| (column + row) % 2 == 0);
    let plan = laid(&pages, &set);
    let pictures = Pictures::sized(15).expect("a pool");
    let kept = kept_in(&pictures, &plan);
    assert_eq!(there(kept.named()), there(&set));
    assert_eq!(kept.bytes(), 8 * TILE_BYTES, "8 of 15 tiles");
    assert_eq!(
        Kept::tiles_made(&plan, PAGE, &Pictures::sized(15).expect("a pool")),
        Some(8),
        "weighed before it is made as it is kept"
    );
    assert!(kept_over_the_page(&kept) == run_over_the_page(&plan));

    let (full_pages, full_set, _) = composite_of(noise(17), CANVAS);
    let mut full = Screen::new(PAGE, 1.0).expect("screen");
    full.compose(engine, composite, &laid(&full_pages, &full_set), PAGE, budget).expect("compose");
    let mut screen = Screen::new(PAGE, 1.0).expect("screen");
    screen.compose(engine, composite, &plan, PAGE, budget).expect("compose");
    for camera in [camera(0.4, (1.0, 0.0), (3.0, 2.0)), camera(0.03, (1.0, 0.0), (20.75, 18.0))] {
        let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
        let whole = [0, 0, SCREEN.0, SCREEN.1];
        full.show(engine, composite, camera, &texture, whole, budget).expect("the frame before");
        screen.show(engine, composite, camera, &texture, whole, budget).expect("show");
        let shown = engine.read_texture(&texture).expect("read the surface back");
        assert!(shown == shown_unkept(Tiles { pages: &pages, set: &set }, camera), "{}", scale_of(camera));
    }
}

// Made again, a canvas takes a tile a change first lays on and lets go of
// one a change leaves nothing on — its slot free for the one taken — and
// is then the changed canvas composited anew. A tile marked that nothing
// lays on, before or after, stays none.
#[test]
fn a_canvas_made_again_takes_a_tile_first_laid_on_and_lets_go_of_one_left_bare() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let before = |column, row| (column + row) % 2 == 0;
    let (pages, set) = inked_where(noise(41), before);
    let pictures = Pictures::sized(15).expect("a pool");
    let mut kept = kept_in(&pictures, &laid(&pages, &set));
    let idle = idle_of(&pictures);
    // (1, 0) is inked now and (0, 0) wiped; (3, 0) was bare and stays so.
    let after = move |column, row| (column, row) != (0, 0) && (before(column, row) || (column, row) == (1, 0));
    let (pages, set) = inked_where(noise(41), after);
    let plan = laid(&pages, &set);
    let stale = |tile| [(0, 0), (1, 0), (3, 0)].contains(&tile);
    kept.made_again(engine, composite, &plan, stale, budget).expect("made again");
    assert_eq!(there(kept.named()), there(&set));
    assert!(kept_over_the_page(&kept) == run_over_the_page(&plan));
    assert_eq!(kept.bytes(), 8 * TILE_BYTES);
    assert_eq!(idle_of(&pictures), idle, "a slot taken, a slot let go");
}

// A solid lays the tiles its rectangle meets — the paper under a cut's
// rows — and a buffer opened and closed around the rows lays nothing of
// its own: a canvas keeps those and its row's one tile, and is the canvas
// composited.
#[test]
fn a_solid_lays_the_tiles_it_meets_and_a_buffer_lays_nothing_of_its_own() {
    let (pages, set) = inked_where(noise(41), |column, row| (column, row) == (4, 2));
    let steps = [
        Step::Solid {
            colour: 0xffff_ffff,
            rect: [10, 10, 140, 100],
        },
        Step::Open,
        row(0, ResampleMap::moved(0, 0), WHOLE),
        Step::Close {
            opacity: 65535,
            mode: NORMAL,
            matrix: None,
            chain: None,
        },
    ];
    let plan = plan(Tiles { pages: &pages, set: &set }, &steps);
    let kept = kept_in(&Pictures::sized(15).expect("a pool"), &plan);
    let held: Vec<(i32, i32)> = kept.named().placed_under(None).map(|(tile, _)| tile).collect();
    assert_eq!(held, [(0, 0), (1, 0), (4, 2)]);
    assert_eq!(
        Kept::tiles_made(&plan, PAGE, &Pictures::sized(15).expect("a pool")),
        Some(held.len()),
        "weighed as it is kept"
    );
    assert!(kept_over_the_page(&kept) == run_over_the_page(&plan));
}

/// A checker of two colours, a square 16 pixels a side: tiles a fold folds
/// small.
fn checker(x: i32, y: i32) -> u32 {
    if (x / 16 + y / 16) % 2 == 0 { 0xff30_60c0 } else { 0xff10_2040 }
}

/// A screen whose canvas is `kept`, whatever pool keeps it: shown as any
/// screen's is.
fn screen_of(kept: Kept) -> Screen {
    Screen { extent: PAGE, floor: 1.0, canvas: Ok(kept) }
}

/// The tiles `screen`'s canvas names.
fn named(screen: &Screen) -> Vec<TileAt> {
    screen.canvas.as_ref().expect("a canvas").named().tiles.iter().flatten().copied().collect()
}

/// The checker kept on `engine` — one of a test's own
/// ([`a_device_of_its_own`]) — in a pool of pages of 4, by a composite
/// of its own: 15 tiles on four pages, none folded yet.
fn a_checker_kept_on(engine: &Engine) -> (Composite, Pictures, Screen) {
    let composite = Composite::new(engine).expect("its executor");
    let pictures = Pictures::sized(4).expect("a pool");
    let (pages, set, _) = composite_on(engine, checker, CANVAS);
    let kept = Kept::made_in(engine, &composite, &laid(&pages, &set), PAGE, None, &pictures, composite.widest());
    let screen = screen_of(kept.expect("kept"));
    (composite, pictures, screen)
}

const FOLDED_CAMERAS: [(f64, (f64, f64), (f64, f64)); 3] =
    [(3.0, (0.8, 0.6), (-200.25, -40.5)), (0.4, (1.0, 0.0), (3.0, 2.0)), (0.03, (1.0, 0.0), (20.75, 18.0))];

// A picture is read and shown as it was once a rest has folded its tiles —
// those a fold folds small, the checker's, and those it leaves a tile
// whole, the noise's, alike —, every one lying off its slot from there on
// and the pages their slots are on given back: the show lays the picture
// where its tiles lie (`kept::laid`), magnified, shrunk and past 1/16.
#[test]
fn a_picture_a_rest_folded_is_read_and_shown_as_it_was() {
    let engine = rig().engine;
    let pictures = Pictures::sized(4).expect("a pool");
    let pixel = |x, y| if x < 256 { checker(x, y) } else { noise(31)(x, y) };
    let (pages, set, _) = composite_of(pixel, CANVAS);
    let screen = screen_of(kept_in(&pictures, &laid(&pages, &set)));
    let cameras = FOLDED_CAMERAS.map(|(scale, turned, pan)| camera(scale, turned, pan));
    let (bytes, shown) = (canvas_bytes(&screen), cameras.map(|camera| shown_by(&screen, camera)));
    let names = named(&screen);
    let made = pictures.bytes();
    assert_eq!((names.len(), moved(&pictures, &names)), (15, 0), "the premise: 15 tiles, each in its slot");
    rested_on(engine, &pictures);
    assert_eq!(moved(&pictures, &names), 15, "every tile lies off its slot");
    assert!(pictures.bytes() < made, "the pages of the slots are given back: {} of {made}", pictures.bytes());
    assert!(canvas_bytes(&screen) == bytes, "read as it was");
    assert!(cameras.map(|camera| shown_by(&screen, camera)) == shown, "shown as it was");
}

// A picture whose tiles all fold small — a checker, 15 tiles on four
// pages of 4 — is kept after a rest on one page of folded tiles, the
// pool's room beside it, and reads as it did on four. (The next picture
// made of the same holding them by their names is made_of_tests.rs's:
// a plan here is told by nothing.)
#[test]
fn a_picture_folded_small_is_kept_on_a_page_of_folded_tiles() {
    let engine = rig().engine;
    let pictures = Pictures::sized(4).expect("a pool");
    let (pages, set, _) = composite_of(checker, CANVAS);
    let plan = laid(&pages, &set);
    let screen = screen_of(kept_in(&pictures, &plan));
    let bytes = canvas_bytes(&screen);
    assert_eq!(pictures.bytes(), 16 * TILE_BYTES, "the premise: four pages of tiles");
    rested_on(engine, &pictures);
    assert_eq!(pictures.bytes(), 8 * TILE_BYTES, "a page of folded tiles, and the room");
    assert!(canvas_bytes(&screen) == bytes, "read as it was");
}

// A folded picture let go leaves nothing of it: its folded places are
// free, the rest after gives back the page of folded tiles no tile lies
// on — the pool's law, a fold's to give back (`folded.rs`) — and, given
// back, the pool keeps no page.
#[test]
fn a_folded_picture_let_go_leaves_no_page_of_it() {
    let engine = rig().engine;
    let pictures = Pictures::sized(4).expect("a pool");
    let (pages, set, _) = composite_of(checker, CANVAS);
    let screen = screen_of(kept_in(&pictures, &laid(&pages, &set)));
    rested_on(engine, &pictures);
    assert!(pictures.bytes() > 0, "the premise: it lies folded on a page");
    drop(screen);
    rested_on(engine, &pictures);
    pictures.give_back(engine, 0);
    assert_eq!((pictures.bytes(), idle_of(&pictures)), (0, 0));
}

// A hand at work stops a rest's folds behind the batch they wait for: of
// 15 tiles on pages of 4 — a batch is a page of folded tiles' at most, 4 —
// the first batch alone is folded, and settled, where a picture is made
// before it is told; the next rest folds the rest. Asked on the engine's
// thread, where the first batch is handed over as the rest is asked, its
// answer held till the hand is at work ([`Engine::polls_held`]): told
// while the ask is still in hand, the ask takes it up and hands the next
// batch over, the hand at rest still, as it is to (`Pictures::folds_on`).
// 🔬WSL lavapipe 2026-11-24, every test of the crate at once (card
// a-rest-s-folds-count-otherwise-under-the-asked-limits): 8 of 4, the
// answer unheld. On an engine of its own, whose polls no other test waits
// for.
#[test]
fn a_hand_at_work_stops_a_rest_s_folds_behind_their_batch() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let (_composite, pictures, screen) = a_checker_kept_on(&engine);
    let read = || kept_bytes_on(&engine, screen.canvas.as_ref().expect("a canvas"));
    let (names, bytes) = (named(&screen), read());
    engine.on_thread(|| Fold::new(&engine)).expect("the fold's kernels");
    let held = engine.polls_held();
    let rest = engine.on_thread(|| {
        let rest = resting(&engine, &pictures);
        pictures.hand_at_work();
        rest
    });
    drop(held);
    assert_eq!(rested(rest), Some(false), "ended by the hand at work, the pictures unweighed");
    assert_eq!(moved(&pictures, &names), 4, "the batch handed over before the hand was at work, and no more");
    assert!(read() == bytes);
    rested_on(&engine, &pictures);
    assert_eq!(moved(&pictures, &names), 15, "the next rest folds the rest");
    assert!(read() == bytes);
}

/// What a test has told to weigh by the pictures' tiles, and how many
/// times it was told to weigh again.
#[derive(Default)]
struct ToldToWeigh(AtomicU64);

impl Weighs for ToldToWeigh {
    fn weighs_again(&self) {
        self.0.fetch_add(1, Ordering::Relaxed);
    }
}

/// One more told to weigh by `pictures`' tiles.
fn told_to_weigh_by(pictures: &Pictures) -> Arc<ToldToWeigh> {
    let told = Arc::new(ToldToWeigh::default());
    let weighs: Weak<ToldToWeigh> = Arc::downgrade(&told);
    pictures.weighed_by(weighs);
    told
}

// What weighs by the pictures' tiles is told to weigh again once a rest's
// folds are through with the hand at rest still — at every rest's, for
// as long as it lives —, and not where a hand at work ended them, tiles
// moved though they are: the walk is the engine's thread's, a stroke's
// dab behind it, and the next rest's folds tell all the same. Those
// dropped are struck off as the list would grow, and told nothing. The
// first batch's answer held as the hand is put at work, on an engine of
// its own (`a_hand_at_work_stops_a_rest_s_folds_behind_their_batch` has
// why).
#[test]
fn a_rest_s_folds_through_tell_what_weighs_by_the_pictures_to_weigh_again() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let (_composite, pictures, screen) = a_checker_kept_on(&engine);
    let names = named(&screen);
    let told = told_to_weigh_by(&pictures);
    let times = || told.0.load(Ordering::Relaxed);
    engine.on_thread(|| Fold::new(&engine)).expect("the fold's kernels");
    let held = engine.polls_held();
    let rest = engine.on_thread(|| {
        let rest = resting(&engine, &pictures);
        pictures.hand_at_work();
        rest
    });
    drop(held);
    assert_eq!(rested(rest), Some(false), "the rest is told so: ended, the pictures unweighed");
    assert_eq!((moved(&pictures, &names), times()), (4, 0), "a hand at work ended them: tiles moved, none told");
    rested_on(&engine, &pictures);
    assert_eq!((moved(&pictures, &names), times()), (15, 1), "through, the hand at rest");
    for _ in 0..64 {
        drop(told_to_weigh_by(&pictures));
    }
    assert!(pictures.told_to_weigh() < 16, "those dropped stay listed: {}", pictures.told_to_weigh());
    rested_on(&engine, &pictures);
    assert_eq!(times(), 2, "and at every rest's since, those dropped beside it told nothing");
}

// A picture weighs each tile it made by what the pool keeps made for it,
// as it was last weighed: a tile's bytes as it is made, and — weighed
// again once a rest has folded it — its granules, every tile's together
// the pool's pages less what is idle on them. A tile made again since
// weighs a tile's bytes beside those, the one let go for it weighed no
// more by what it weighed; and a tile its maker lets go while another
// picture holds it is nobody's own as it lies.
#[test]
fn a_picture_weighed_again_weighs_its_tiles_as_they_lie() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let pictures = Pictures::sized(4).expect("a pool");
    let (pages, set, _) = composite_of(checker, CANVAS);
    let mut kept = kept_in(&pictures, &laid(&pages, &set));
    let whole = 15 * TILE_BYTES;
    assert_eq!((kept.bytes(), pictures.held_bytes()), (whole, whole), "the premise: 15 tiles, each as it is made");
    rested_on(engine, &pictures);
    assert_eq!(kept.bytes(), whole, "told by nothing, it weighs what it was weighed at");
    kept.weighed_again();
    let folded = kept.bytes();
    assert!(folded < whole / 2, "the premise: a checker folds small — {folded} of {whole}");
    assert_eq!(folded, pictures.held_bytes(), "each as it lies");
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    let other = laid(&pages, &set);
    kept.made_again(engine, composite, &other, |tile| tile == (1, 0), budget).expect("made again");
    assert!(kept.bytes() > folded, "the tile made again weighs a tile's bytes");
    assert_eq!(kept.bytes(), pictures.held_bytes(), "the one let go for it weighed no more, by what it weighed");
    let fresh = |tile| tile == (0, 0);
    let over: Film = (&kept, &fresh);
    let late = Kept::made_in(engine, composite, &other, PAGE, Some(over), &pictures, budget).expect("over");
    drop(kept);
    assert_eq!(late.bytes(), TILE_BYTES, "the premise: its one fresh tile");
    assert_eq!(late.bytes() + pictures.unowned_bytes(), pictures.held_bytes(), "let go by their maker, as they lie");
}

// The tiles no picture weighs are weighed again once a rest's folds are
// through, as the pictures are: a tile's bytes each as their maker let
// them go unfolded, their granules after the rest — with the picture
// that holds them, the pool's pages less what is idle on them.
#[test]
fn the_tiles_no_picture_weighs_are_weighed_again_once_a_rest_s_folds_are_through() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let pictures = Pictures::sized(4).expect("a pool");
    let (pages, set, _) = composite_of(checker, CANVAS);
    let film = kept_in(&pictures, &laid(&pages, &set));
    let (pages, set, _) = composite_of(noise(71), CANVAS);
    let frame = laid(&pages, &set);
    let fresh = |tile| tile == (0, 0);
    let over: Film = (&film, &fresh);
    let mut kept = Kept::made_in(engine, composite, &frame, PAGE, Some(over), &pictures, budget).expect("over");
    drop(film);
    let made = (TILE_BYTES, 14 * TILE_BYTES);
    assert_eq!((kept.bytes(), pictures.unowned_bytes()), made, "the premise: each as it was made");
    rested_on(engine, &pictures);
    kept.weighed_again();
    let nobody_s = pictures.unowned_bytes();
    assert!(nobody_s < 7 * TILE_BYTES, "the premise: a checker folds small — {nobody_s}");
    assert_eq!(kept.bytes() + nobody_s, pictures.held_bytes(), "each as it lies");
}

// A rest folds nothing on an engine that has the fold's kernels compiled
// not yet — the engine's thread compiles none for it, a pen's dab behind
// it —, and folds at the rest after they are: on an engine of its own,
// which compiles none ahead.
#[test]
fn a_rest_folds_nothing_before_the_fold_s_kernels_are_compiled() {
    let engine = an_engine_of_its_own();
    let (_composite, pictures, screen) = a_checker_kept_on(&engine);
    let names = named(&screen);
    assert_eq!(rested(resting(&engine, &pictures)), Some(false), "told all the same: nothing folded, none weighed");
    engine.on_thread(|| ());
    assert_eq!(moved(&pictures, &names), 0, "folded with no kernel compiled for it");
    rested_on(&engine, &pictures);
    assert_eq!(moved(&pictures, &names), 15);
}

// 🚨A fold the device refuses is told at once, on the engine's thread, as
// its batch is handed over — the books still in that step's hand
// (`Pictures::folds_on`): the step takes the telling up itself, its tiles
// stay as they are and no more is asked at that rest; the rest after
// folds them. ↩️Gone on from the telling, the step took the books it held
// and the engine's thread stood for ever (read in the code, 2026-11-21).
#[test]
fn a_fold_refused_as_it_is_handed_over_ends_the_rest_and_holds_no_thread() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let (composite, pictures, screen) = a_checker_kept_on(&engine);
    let names = named(&screen);
    engine.on_thread(|| Fold::new(&engine)).expect("the fold's kernels");
    engine.on_thread(|| SUBMITS_NOTHING.set(true));
    let ended = told_within(resting(&engine, &pictures), Duration::from_secs(20));
    if ended.is_none() {
        // The engine's thread stands with the books: nothing of this test
        // is let go on it.
        std::mem::forget((screen, pictures, composite, engine));
        panic!("the rest's folds never ended: the engine's thread holds the books");
    }
    assert_eq!(ended, Some(false), "a rest a fold failed in weighs nothing");
    assert_eq!(moved(&pictures, &names), 0, "a tile of a fold refused lies off its slot");
    engine.on_thread(|| SUBMITS_NOTHING.set(false));
    rested_on(&engine, &pictures);
    assert_eq!(moved(&pictures, &names), 15, "the rest after folds them");
}

// ---- Screens shown on one target, and what a show lays besides ----

/// `steps` of `screens` shown onto a surface of [`SCREEN`] holding nothing
/// before, the surface read back.
fn stacked(screens: &[&Screen], steps: &[ShowStep]) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let whole = [0, 0, SCREEN.0, SCREEN.1];
    show_screens(screens, steps, engine, composite, &texture, whole, composite.widest()).expect("show");
    engine.read_texture(&texture).expect("read the surface back")
}

/// A screen over the page, `plan` composed on it whole.
fn composed(plan: &Plan, floor: f64) -> Screen {
    let Rig { engine, composite } = rig();
    let mut screen = Screen::new(PAGE, floor).expect("screen");
    screen.compose(engine, composite, plan, PAGE, composite.widest()).expect("compose");
    screen
}

/// Two rows over the canvas, `under`'s pixels and `over`'s, nothing past
/// it — each on a page of its own, so one plan lays both.
fn two_rows(under: impl Fn(i32, i32) -> u32, over: impl Fn(i32, i32) -> u32) -> (Vec<wgpu::Buffer>, Vec<TileSet>) {
    let (width, height) = CANVAS;
    let tiles = (width.div_ceil(TILE), height.div_ceil(TILE));
    let on_the_page = |pixel: &dyn Fn(i32, i32) -> u32, x: i32, y: i32| {
        if x < width as i32 && y < height as i32 { pixel(x, y) } else { 0 }
    };
    let mut pool = Pool::default();
    let first = pool.drawn(|x, y| on_the_page(&under, x, y), (0, 0), tiles, |_, _| Some(0));
    let second = pool.drawn(|x, y| on_the_page(&over, x, y), (0, 0), tiles, |_, _| Some(1));
    (pool.upload(rig().engine), vec![first, second])
}

/// A camera at 100 %, the canvas's pixel (x, y) at the target's origin.
fn panned((x, y): (f64, f64)) -> Camera {
    Camera { inverse: [1.0, 0.0, x, 0.0, 1.0, y], mode: ResampleMode::Nearest }
}

// A screen shown among others is shown as it is alone — whichever of them
// it is, each through its own camera on its own floor: its tiles are its
// set of the one plan, on the pages of the one pool all of them lie on.
#[test]
fn a_screen_shown_among_others_is_shown_as_it_is_alone() {
    let (pages, sets) = two_rows(noise(41), noise(43));
    let screens = [composed(&laid(&pages, &sets[0]), FLOORS[0]), composed(&laid(&pages, &sets[1]), FLOORS[1])];
    let both = [&screens[0], &screens[1]];
    for camera in [camera(0.4, (0.8, 0.6), (3.0, 2.0)), camera(2.5, (1.0, 0.0), (-40.25, -20.5))] {
        let scale = scale_of(camera);
        let alone = stacked(&both[..1], &[ShowStep::Screen { screen: 0, camera, opacity: WHOLE }]);
        assert!(alone == shown_by(&screens[0], camera), "one screen at {scale}");
        for (k, screen) in screens.iter().enumerate() {
            let among = stacked(&both, &[ShowStep::Screen { screen: k, camera, opacity: WHOLE }]);
            assert!(among == shown_by(screen, camera), "screen {k} of two at {scale}");
        }
    }
}

// 🚨TWO SCREENS SHOWN AS A STACK ARE MIXED AS ONE SCREEN COMPOSED OF BOTH:
// the first's row, a buffer, the second's row, the buffer closed at a
// strength — each row through its own camera — is, texel for texel, a
// canvas composed of the two rows so, each moved where its camera reads
// it, shown through the first's camera: the composite's one law for a row
// over another, whichever surface it is laid on. Not at whole, and not the
// other way up: the strength and the order are each the stack's.
#[test]
fn two_screens_shown_as_a_stack_mix_as_one_screen_composed_of_both() {
    let (pages, sets) = two_rows(noise(41), noise(43));
    let screens = [composed(&laid(&pages, &sets[0]), 1.0), composed(&laid(&pages, &sets[1]), 1.0)];
    let (under, over, strength) = (panned((5.0, 3.0)), panned((12.0, 5.0)), 0x9999);
    let close = |opacity| Step::Close { opacity, mode: NORMAL, matrix: None, chain: None };
    // The second row read 7 and 2 pixels further on than the first.
    let steps = [row(0, ResampleMap::moved(0, 0), WHOLE), Step::Open, row(1, ResampleMap::moved(-7, -2), WHOLE), close(strength)];
    let both = Plan { pages: &pages, sets: &sets, steps: &steps, ..laid(&pages, &sets[0]) };
    let want = shown_by(&composed(&both, 1.0), under);
    let stack = |first: usize, opacity: u32| {
        let (second, cameras) = (1 - first, if first == 0 { [under, over] } else { [over, under] });
        let steps = [
            ShowStep::Screen { screen: first, camera: cameras[0], opacity: WHOLE },
            ShowStep::Open,
            ShowStep::Screen { screen: second, camera: cameras[1], opacity: WHOLE },
            ShowStep::Close { opacity },
        ];
        stacked(&[&screens[0], &screens[1]], &steps)
    };
    let mixed = stack(0, strength);
    assert!(mixed.chunks(4).any(|texel| texel[3] != 0 && texel[3] != 255), "the premise: see-through ink");
    assert!(mixed == want);
    assert!(stack(0, WHOLE) != want, "the strength is the close's");
    assert!(stack(1, strength) != want, "the order is the stack's");
}

// 🚨A SCREEN COMPOSED OF WHAT A SHOW SHOWS HOLDS THE SHOW'S TEXELS, a pixel
// each, and a camera of its own shows them: through one that shows a pixel a
// texel it is that show; made again over the tiles a change meets, it is the
// show of what its screens hold by then there, and as it was elsewhere; and
// of a screen nothing is composed on it is none, by why, till it is laid
// whole again.
#[test]
fn a_screen_composed_of_a_show_is_that_show_s_picture() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let (pages, sets) = two_rows(noise(41), noise(43));
    let (first, second) = (composed(&laid(&pages, &sets[0]), 1.0), composed(&laid(&pages, &sets[1]), 1.0));
    let camera = camera(0.4, (1.0, 0.0), (3.0, 2.0));
    let ground = ShowStep::Quad {
        paint: Paint::Colour(0xff20_4060),
        outline: box_outline([-512.0, -64.0, 512.0, 64.0], 0, true),
    };
    // As the show lays them `on` texels further right.
    let steps = |on: f64| {
        let [a, b, c, d, e, f] = camera.inverse;
        let camera = Camera { inverse: [a, b, c + a * on, d, e, f + d * on], ..camera };
        [ground, ShowStep::Screen { screen: 0, camera, opacity: WHOLE }]
    };
    // Two tiles, and what a target over the first of each shows of them.
    let whole = [0, 0, TILE as i32 + SCREEN.0 as i32, SCREEN.1 as i32];
    let seen = |made: &Screen| [0.0, f64::from(TILE)].map(|on| shown_by(made, panned((on, 0.0))));
    let show = |screen: &Screen| [0.0, f64::from(TILE)].map(|on| stacked(&[screen], &steps(on)));

    let mut made = Screen::new(whole, 1.0).expect("screen");
    made.compose_shown(engine, composite, (&[&first], &steps(0.0)), whole, budget).expect("compose");
    let (of_first, of_second) = (show(&first), show(&second));
    assert!((0..2).all(|tile| of_first[tile] != of_second[tile]), "the premise");
    assert!(seen(&made) == of_first);

    // Over its first tile alone, of the other screen.
    made.compose_shown(engine, composite, (&[&second], &steps(0.0)), [0, 0, 1, 1], budget).expect("compose again");
    assert!(seen(&made) == [of_second[0].clone(), of_first[1].clone()]);

    let nothing = Screen::new(PAGE, 1.0).expect("screen");
    assert!(made.compose_shown(engine, composite, (&[&nothing], &steps(0.0)), whole, budget).is_none());
    assert!(made.shows().is_none());
    let why = crate::last_error();
    assert!(why.contains("before anything is composed"), "{why}");
    made.compose_shown(engine, composite, (&[&first], &steps(0.0)), [0, 0, 1, 1], budget).expect("laid whole");
    assert!(seen(&made) == of_first);
}

/// The plan of a show of no screen laying `steps`.
fn no_screen_s(steps: &[Step]) -> Plan<'_> {
    Plan { pages: &[], sets: &[], keys: &[], matrices: &[], chains: &[], steps, mask: None, stamps: None, variant: 0 }
}

/// `steps` laid by a show's plan of no screen onto a surface of [`SCREEN`]
/// holding nothing before, the surface read back.
fn shown_plan(steps: &[Step]) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let whole = [0, 0, SCREEN.0, SCREEN.1];
    composite.show(engine, &no_screen_s(steps), &texture, whole, composite.widest()).expect("show");
    engine.read_texture(&texture).expect("read the surface back")
}

/// `pixels` on Q.8.
fn q8(pixels: f64) -> i32 {
    (pixels * 256.0).round() as i32
}

/// The outline of the box `[left, top, right, bottom)` in pixels, its
/// corners from corner `first` on — clockwise on the screen, or the other
/// way round.
fn box_outline([left, top, right, bottom]: [f64; 4], first: usize, clockwise: bool) -> Outline {
    let mut corners = [[left, top], [right, top], [right, bottom], [left, bottom]].map(|corner| corner.map(q8));
    if !clockwise {
        corners.reverse();
    }
    corners.rotate_left(first);
    Outline::new(corners).expect("a box is convex")
}

/// Every way round a box's corners go: from each, either way.
fn every_way_round(sides: [f64; 4]) -> impl Iterator<Item = Outline> {
    (0..4).flat_map(move |first| [true, false].map(|clockwise| box_outline(sides, first, clockwise)))
}

const GROUND: u32 = 0xff20_4060;
const HALF_SEEN: u32 = 0x8040_c020;
/// A box of whole pixels inside the target, and the same in pixels.
const BOX: [i32; 4] = [8, 6, 40, 30];
const BOX_SIDES: [f64; 4] = [8.0, 6.0, 40.0, 30.0];

fn whole_target() -> [i32; 4] {
    [0, 0, SCREEN.0 as i32, SCREEN.1 as i32]
}

// A quadrilateral whose corners are an upright box of whole pixels lays a
// solid's bytes over that box, whichever corner it starts from and
// whichever way round it goes — over nothing and over a ground, at a
// colour seen whole and half seen: the coverage it lays at is the whole
// inside and nothing past.
#[test]
fn a_quadrilateral_of_an_upright_box_of_whole_pixels_lays_a_solid_s_bytes() {
    for colour in [0xff10_e0a0, HALF_SEEN] {
        let solid = shown_plan(&[Step::Solid { colour, rect: BOX }]);
        let over = shown_plan(&[Step::Solid { colour: GROUND, rect: whole_target() }, Step::Solid { colour, rect: BOX }]);
        assert!(solid.chunks(4).any(|texel| texel == [0; 4]), "the premise: the box is not the whole target");
        for outline in every_way_round(BOX_SIDES) {
            let quad = Step::Quad { paint: Paint::Colour(colour), outline };
            assert!(shown_plan(&[quad]) == solid, "{colour:#010x} {outline:?}");
            let ground = Step::Solid { colour: GROUND, rect: whole_target() };
            assert!(shown_plan(&[ground, quad]) == over, "over a ground, {colour:#010x} {outline:?}");
        }
    }
}

// A checker over a quadrilateral lays its dark colour where the cell a
// texel's centre falls in has an odd column + row, its light where even —
// cells of their side from their origin, a texel and a half a side from a
// part of a texel off the box, as a display of 1.5 and a box past a
// whole pixel give the app's (paper_background.dart): what solids over
// each cell's texels lay.
#[test]
fn a_checker_lays_its_light_and_dark_cells_from_its_origin() {
    let (light, dark) = (0xffff_ffffu32, 0xffcc_ccccu32);
    for (cell, origin) in [(8.0, (8.0, 6.0)), (12.0, (7.25, 5.5))] {
        let paint = Paint::Checker { light, dark, cell: q8(cell), origin: [q8(origin.0), q8(origin.1)] };
        // Which cell a texel's centre falls in, along one side.
        let cell_of = |texel: i32, from: f64| ((f64::from(texel) + 0.5 - from) / cell).floor() as i64;
        let mut cells = Vec::new();
        for y in BOX[1]..BOX[3] {
            for x in BOX[0]..BOX[2] {
                let odd = (cell_of(x, origin.0) + cell_of(y, origin.1)) & 1 == 1;
                cells.push(Step::Solid { colour: if odd { dark } else { light }, rect: [x, y, x + 1, y + 1] });
            }
        }
        let want = shown_plan(&cells);
        assert!(want.chunks(4).any(|texel| texel == [0xcc, 0xcc, 0xcc, 0xff]), "the premise: dark cells");
        for outline in every_way_round(BOX_SIDES) {
            assert!(shown_plan(&[Step::Quad { paint, outline }]) == want, "cells of {cell} from {origin:?}");
        }
    }
}

// A buffer cut to a quadrilateral of an upright box of whole pixels keeps
// what it holds inside the box as it was, and holds nothing past it: over
// a ground, the ground and the box's colour over it there, as a solid over
// the box lays — however its corners go.
#[test]
fn a_buffer_cut_to_an_upright_box_of_whole_pixels_keeps_its_inside_and_nothing_past_it() {
    let ground = Step::Solid { colour: GROUND, rect: whole_target() };
    let want = shown_plan(&[ground, Step::Solid { colour: HALF_SEEN, rect: BOX }]);
    let alone = shown_plan(&[Step::Solid { colour: HALF_SEEN, rect: BOX }]);
    let close = Step::Close { opacity: WHOLE, mode: NORMAL, matrix: None, chain: None };
    let everywhere = Step::Solid { colour: HALF_SEEN, rect: whole_target() };
    for outline in every_way_round(BOX_SIDES) {
        let cut = [Step::Open, everywhere, Step::Within { outline }, close];
        assert!(shown_plan(&cut) == alone, "{outline:?}");
        assert!(shown_plan(&[&[ground][..], &cut[..]].concat()) == want, "over a ground, {outline:?}");
    }
}

/// The outline through `corners` in pixels, on Q.8 — and each edge as a
/// point on its line and its unit normal into the outline, whichever way
/// round the corners go.
fn outline_through(corners: [[f64; 2]; 4]) -> (Outline, Vec<([f64; 2], [f64; 2])>) {
    let edge = |k: usize| (corners[k], corners[(k + 1) % 4]);
    let inward = (0..4).map(edge).map(|([ax, ay], [bx, by])| ax * by - bx * ay).sum::<f64>().signum();
    let edges = (0..4)
        .map(edge)
        .map(|([ax, ay], [bx, by])| {
            let length = ((bx - ax) * (bx - ax) + (by - ay) * (by - ay)).sqrt() * inward;
            ([ax, ay], [-(by - ay) / length, (bx - ax) / length])
        })
        .collect();
    (Outline::new(corners.map(|corner| corner.map(q8))).expect("convex"), edges)
}

/// The box `BOX`'s size about the target's middle turned by `turn`
/// radians ([`outline_through`]).
fn turned_box(turn: f64) -> (Outline, Vec<([f64; 2], [f64; 2])>) {
    let (middle, half) = ([32.0, 24.0], [16.0, 12.0]);
    let (cos, sin) = (turn.cos(), turn.sin());
    let at = |[x, y]: [f64; 2]| [middle[0] + x * cos - y * sin, middle[1] + x * sin + y * cos];
    outline_through([[-half[0], -half[1]], [half[0], -half[1]], [half[0], half[1]], [-half[0], half[1]]].map(at))
}

/// A kite whose left corner is sharp — 11° — so its half-pixel fringe
/// runs ≈5 px past that corner, past the corners' box by more than a
/// pixel.
const KITE: [[f64; 2]; 4] = [[10.0, 20.5], [50.0, 16.5], [60.0, 20.5], [50.0, 24.5]];

// A turned quadrilateral covers the texels on its edges in part and those
// well inside whole, and none well past it: what it covers sums to its
// area, to within its texels' rounding. A buffer cut to it is left as
// much of each texel as the quadrilateral covers.
#[test]
fn a_turned_quadrilateral_covers_its_edges_in_part_and_its_inside_whole() {
    let white = 0xffff_ffffu32;
    let close = Step::Close { opacity: WHOLE, mode: NORMAL, matrix: None, chain: None };
    let everywhere = Step::Solid { colour: white, rect: whole_target() };
    for turn in [0.3, 1.1, 2.6] {
        let (outline, edges) = turned_box(turn);
        let covered = shown_plan(&[Step::Quad { paint: Paint::Colour(white), outline }]);
        let (mut part, mut sum) = (0, 0.0);
        for (texel, bytes) in covered.chunks(4).enumerate() {
            let (x, y) = ((texel % SCREEN.0 as usize) as f64 + 0.5, (texel / SCREEN.0 as usize) as f64 + 0.5);
            let inside = edges.iter().map(|([ax, ay], [nx, ny])| nx * (x - ax) + ny * (y - ay)).fold(f64::MAX, f64::min);
            let alpha = bytes[3];
            if inside >= 0.6 {
                assert_eq!(alpha, 255, "({x}, {y}) {inside} inside, turned {turn}");
            } else if inside <= -0.6 {
                assert_eq!(alpha, 0, "({x}, {y}) {inside} outside, turned {turn}");
            }
            part += usize::from(alpha != 0 && alpha != 255);
            sum += f64::from(alpha) / 255.0;
        }
        assert!(part > 40, "edges covered in part: {part} texels, turned {turn}");
        let area = 32.0 * 24.0;
        assert!((sum - area).abs() < 2.0, "{sum} covered of an area of {area}, turned {turn}");
        let cut = shown_plan(&[Step::Open, everywhere, Step::Within { outline }, close]);
        assert!(cut == covered, "a cut to it, turned {turn}");
    }
}

// A quadrilateral that is not convex, or has a corner past an outline's
// reach, is refused as it is made, and a checker of no cell as it is laid
// — each saying why. One of no area covers nothing, and two corners in one
// place make a triangle.
#[test]
fn a_quadrilateral_is_convex_within_reach_and_a_checker_has_cells() {
    let bent = [[0, 0], [q8(20.0), 0], [q8(5.0), q8(5.0)], [0, q8(20.0)]];
    assert!(Outline::new(bent).is_none());
    assert_eq!(crate::last_error(), format!("the quadrilateral {bent:?} is not convex"));
    let far = Outline::REACH as i32 + 1;
    assert!(Outline::new([[0, 0], [far, 0], [far, 10], [0, 10]]).is_none());
    assert!(crate::last_error().contains("past 2^22 px"), "{}", crate::last_error());
    assert!(Outline::new([[0, 0], [Outline::REACH as i32, 0], [0, 10], [0, 10]]).is_some(), "at its reach");
    let outline = box_outline(BOX_SIDES, 0, true);
    let Rig { engine, composite } = rig();
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let paint = Paint::Checker { light: !0, dark: 0xff00_0000, cell: 0, origin: [0, 0] };
    let steps = [Step::Quad { paint, outline }];
    let plan = no_screen_s(&steps);
    assert!(composite.show(engine, &plan, &texture, [0, 0, SCREEN.0, SCREEN.1], composite.widest()).is_none());
    assert_eq!(crate::last_error(), "step 0 lays a checker of cells 0/256 px from [0, 0]");
    let flat = Outline::new([[0, 0], [q8(30.0), q8(20.0)], [q8(60.0), q8(40.0)], [q8(15.0), q8(10.0)]]).expect("flat");
    let shown = shown_plan(&[Step::Quad { paint: Paint::Colour(!0), outline: flat }]);
    assert!(shown.iter().all(|&byte| byte == 0), "no area");
    let corners = [[q8(8.0), q8(6.0)], [q8(40.0), q8(6.0)], [q8(40.0), q8(6.0)], [q8(8.0), q8(30.0)]];
    let triangle = Outline::new(corners).expect("a triangle");
    let shown = shown_plan(&[Step::Quad { paint: Paint::Colour(!0), outline: triangle }]);
    let alpha = |x: u32, y: u32| shown[((y * SCREEN.0 + x) * 4 + 3) as usize];
    assert_eq!((alpha(10, 8), alpha(38, 28)), (255, 0), "inside the triangle, and past its long edge");
}

// An outline's reach holds every pixel it may cover — each whose centre
// lies less than half a pixel outside every edge's line, a turned box's
// fringe past its corners' box too, and a sharp corner's, which runs
// further — and reaches no further than a pixel or two past that. The
// kernel lays what the reach holds: a sharp corner's fringe is shown.
#[test]
fn an_outline_s_reach_holds_every_pixel_it_may_cover() {
    let turned = [0.0, 0.3, std::f64::consts::FRAC_PI_4, 1.1, 2.6].map(turned_box);
    for (outline, edges) in turned.into_iter().chain([outline_through(KITE)]) {
        let [left, top, right, bottom] = outline.reach();
        let (mut low, mut high) = ([i32::MAX; 2], [i32::MIN; 2]);
        for (x, y) in (-10..60).flat_map(|y| (-10..80).map(move |x| (x, y))) {
            let centre = [f64::from(x) + 0.5, f64::from(y) + 0.5];
            let inside = edges
                .iter()
                .map(|([ax, ay], [nx, ny])| nx * (centre[0] - ax) + ny * (centre[1] - ay))
                .fold(f64::MAX, f64::min);
            if inside > -0.5 {
                assert!(left <= x && x < right && top <= y && y < bottom, "({x}, {y}) of {outline:?}");
                (low, high) = ([low[0].min(x), low[1].min(y)], [high[0].max(x), high[1].max(y)]);
            }
        }
        let past = [low[0] - left, low[1] - top, right - 1 - high[0], bottom - 1 - high[1]];
        assert!(past.iter().all(|&by| by <= 2), "{past:?} past what {outline:?} covers");
    }
    let (kite, _) = outline_through(KITE);
    let shown = shown_plan(&[Step::Quad { paint: Paint::Colour(!0), outline: kite }]);
    let alpha = |x: u32| i32::from(shown[((20 * SCREEN.0 + x) * 4 + 3) as usize]);
    // Pixel 6's centre lies 3.5 · 4 / √1616 px outside both long edges.
    let fringe = ((0.5 - 14.0 / 1616f64.sqrt()) * 255.0).round() as i32;
    assert!((alpha(6) - fringe).abs() <= 1, "{} of {fringe} 3.5 px past the sharp corner", alpha(6));
}

/// Outlines of every kind a cut or a quadrilateral lays: upright boxes of
/// whole pixels and of parts of them, slivers a pixel or two across,
/// turned boxes and the sharp kite — every upright one every way round.
fn every_kind_of_outline() -> Vec<Outline> {
    let upright = [
        BOX_SIDES,
        [8.5, 6.25, 39.75, 29.5],
        [8.3, 6.7, 40.1, 29.9],
        [10.2, 20.0, 50.7, 21.3],
        [30.0, 4.4, 31.6, 44.0],
    ];
    let turned = [0.3, 1.1, 2.6, std::f64::consts::FRAC_PI_4].map(|turn| turned_box(turn).0);
    let upright = upright.into_iter().flat_map(every_way_round);
    upright.chain(turned).chain([outline_through(KITE).0]).collect()
}

// A pixel an outline covers whole is laid as its edges lay it: a
// quadrilateral, and a buffer cut to it, lay the same bytes whether the
// kernel reads the pixels it covers whole as such or sums every edge at
// every pixel (card playback-over-green-frames-is-slow-on-the-tab) — of
// every kind. Opaque, so a coverage a step short shows in the alpha.
#[test]
fn a_pixel_an_outline_covers_whole_is_laid_as_its_edges_lay_it() {
    let close = Step::Close { opacity: WHOLE, mode: NORMAL, matrix: None, chain: None };
    let everywhere = Step::Solid { colour: 0xffff_ffff, rect: whole_target() };
    let paint = Paint::Colour(0xff10_e0a0);
    let quad = |outline: Outline| shown_plan(&[Step::Quad { paint, outline }]);
    let cut = |outline: Outline| {
        shown_plan(&[Step::Open, everywhere, Step::Within { outline }, close])
    };
    for outline in every_kind_of_outline() {
        let summed = outline.summed_everywhere();
        assert!(quad(outline) == quad(summed), "{outline:?}");
        assert!(cut(outline) == cut(summed), "cut to {outline:?}");
    }
}

// All but an outline is what the outline leaves of each pixel: a
// quadrilateral of it, and a buffer cut to it — so the two together cover
// every pixel once, whatever the outline's edges do.
#[test]
fn all_but_an_outline_is_what_it_leaves_of_every_pixel() {
    let white = Paint::Colour(!0);
    let close = Step::Close { opacity: WHOLE, mode: NORMAL, matrix: None, chain: None };
    let everywhere = Step::Solid { colour: !0, rect: whole_target() };
    let corners = [[0, 0], [q8(30.0), q8(20.0)], [q8(60.0), q8(40.0)], [q8(15.0), q8(10.0)]];
    let flat = Outline::new(corners).expect("flat");
    for outline in every_kind_of_outline().into_iter().chain([flat]) {
        let covered = shown_plan(&[Step::Quad { paint: white, outline }]);
        let left = shown_plan(&[Step::Quad { paint: white, outline: outline.all_but() }]);
        for (texel, (covered, left)) in covered.chunks(4).zip(left.chunks(4)).enumerate() {
            assert_eq!(left[3], 255 - covered[3], "texel {texel} past {outline:?}");
        }
        let cut = shown_plan(&[Step::Open, everywhere, Step::Within { outline: outline.all_but() }, close]);
        assert!(cut == left, "a cut to all but {outline:?}");
        let [l, t, r, b] = outline.all_but().reach();
        assert!(l <= 0 && t <= 0 && r >= SCREEN.0 as i32 && b >= SCREEN.1 as i32, "all of a target");
    }
}

// What an outline covers whole is all of an upright box's inside — of
// whole pixels, those pixels; of parts of them, the pixels whose centres
// lie half a pixel or more inside —, some of every other kind's within its
// reach, and nothing of one of no area.
#[test]
fn an_outline_covers_whole_an_upright_box_s_inside_and_some_of_every_kind() {
    for outline in every_way_round(BOX_SIDES) {
        assert_eq!(outline.covered_whole(), BOX, "{outline:?}");
    }
    for outline in every_way_round([130.5, 140.25, 300.75, 200.5]) {
        assert_eq!(outline.covered_whole(), [131, 141, 300, 200], "{outline:?}");
    }
    for outline in every_kind_of_outline() {
        let [left, top, right, bottom] = outline.covered_whole();
        assert!(left < right && top < bottom, "some of {outline:?} covered whole");
        let [l, t, r, b] = outline.reach();
        assert!(l <= left && t <= top && right <= r && bottom <= b, "within reach: {outline:?}");
    }
    let corners = [[0, 0], [q8(30.0), q8(20.0)], [q8(60.0), q8(40.0)], [q8(15.0), q8(10.0)]];
    let flat = Outline::new(corners).expect("flat");
    assert_eq!(flat.covered_whole(), [0; 4], "no area");
}

// A quadrilateral lays the tiles its outline may cover, and a cut to one
// lays nothing of its own: a canvas keeps those and its row's one tile —
// though the cut leaves nothing of it —, and is the canvas composited.
#[test]
fn a_quadrilateral_lays_the_tiles_it_may_cover_and_a_cut_lays_nothing_of_its_own() {
    let (pages, set) = inked_where(noise(41), |column, row| (column, row) == (4, 2));
    let quad = box_outline([130.5, 140.25, 300.75, 200.5], 0, true);
    let close = Step::Close { opacity: WHOLE, mode: NORMAL, matrix: None, chain: None };
    let steps = [
        Step::Quad { paint: Paint::Colour(HALF_SEEN), outline: quad },
        Step::Open,
        row(0, ResampleMap::moved(0, 0), WHOLE),
        Step::Within { outline: box_outline([0.0, 0.0, 100.0, 100.0], 0, true) },
        close,
    ];
    let plan = plan(Tiles { pages: &pages, set: &set }, &steps);
    let kept = kept_in(&Pictures::sized(15).expect("a pool"), &plan);
    let held: Vec<(i32, i32)> = kept.named().placed_under(None).map(|(tile, _)| tile).collect();
    assert_eq!(held, [(1, 1), (2, 1), (4, 2)]);
    assert!(kept_over_the_page(&kept) == run_over_the_page(&plan));
}

// Screens whose pictures two pools keep are not shown as one — a tile of
// one is no tile of the other's pages —, refused by name. And a show of no
// screen is a show still: what its steps lay alone.
#[test]
fn screens_of_two_pools_are_not_shown_as_one_and_a_show_of_none_lays_its_steps() {
    let (pages, sets) = two_rows(noise(41), noise(43));
    let ours = composed(&laid(&pages, &sets[0]), 1.0);
    let theirs = screen_of(kept_in(&Pictures::sized(15).expect("a pool"), &laid(&pages, &sets[1])));
    let Rig { engine, composite } = rig();
    let texture = surface(SCREEN, wgpu::TextureFormat::Rgba8Unorm);
    let (whole, budget) = ([0, 0, SCREEN.0, SCREEN.1], composite.widest());
    let steps = [ShowStep::Screen { screen: 0, camera: panned((0.0, 0.0)), opacity: WHOLE }];
    assert!(show_screens(&[&ours, &theirs], &steps, engine, composite, &texture, whole, budget).is_none());
    assert_eq!(crate::last_error(), "pictures kept in two pools are laid as one");
    let outline = box_outline(BOX_SIDES, 0, true);
    let quad = ShowStep::Quad { paint: Paint::Colour(HALF_SEEN), outline };
    assert!(stacked(&[], &[quad]) == shown_plan(&[Step::Quad { paint: Paint::Colour(HALF_SEEN), outline }]));
}
