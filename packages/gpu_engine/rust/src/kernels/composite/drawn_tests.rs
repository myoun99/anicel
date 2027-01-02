//! The screen drawn from sheets on a real GPU (drawn.rs, sheet.rs): the
//! sheet against the walk's show of its screens at their own pixels, and
//! the draws against the walk's show through the same camera — GPU
//! against GPU, never a CPU copy of a formula (`kernels/mod.rs` has why).

use super::abi::{
    gpu_engine_pictures_give_back, gpu_engine_pictures_idle_bytes, gpu_engine_pictures_rest,
    work_bytes,
};
use super::drawn::{DrawStep, shows_on};
use super::screen::tests::{CANVAS, SCREEN, camera, composite_of, composite_on, laid, noise};
use super::screen::{Camera, Screen, ShowStep, show_screens};
use super::sheet::{Sheet, SheetRow};
use super::shown::Shown;
use super::tests::{Rig, rig};
use super::{Composite, Outline, Paint, WHOLE};
use crate::testing::{an_engine_of_its_own, parts_told};
use crate::device::Engine;
use crate::kernels::shared::ResampleMode;
use crate::platform::{SURFACE_USES, stores};
use crate::testing::last_error;
use crate::kernels::pool::folded_tests::{numbered, told};
use crate::told::Listener;

/// The page and what a camera sees past it: the world a screen keeps.
const WORLD: [i32; 4] = [-40, -30, CANVAS.0 as i32 + 40, CANVAS.1 as i32 + 30];

/// The whole screen.
pub(super) const WHOLE_SCREEN: [u32; 4] = [0, 0, SCREEN.0, SCREEN.1];

/// A screen of `seed`'s noise over the page — see-through and opaque
/// pixels both —, composed whole.
pub(super) fn screen_of(seed: u32) -> Screen {
    let Rig { engine, composite } = rig();
    let (pages, set, _) = composite_of(noise(seed), CANVAS);
    let mut screen = Screen::new(WORLD, 1.0).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), WORLD, composite.widest()).expect("compose");
    screen
}

/// A sheet over the world with `rows` of `screens` laid on it whole.
fn sheet_of(screens: &[&Screen], rows: &[SheetRow]) -> Sheet {
    let Rig { engine, composite } = rig();
    let sheet = Sheet::new(engine, WORLD, wgpu::TextureFormat::Rgba8Unorm).expect("sheet");
    sheet.laid(engine, composite, screens, rows, WORLD, composite.widest()).expect("lay");
    sheet
}

/// A screen's surface as the app's are made: stored to, drawn on, read.
pub(super) fn target(engine: &Engine, size: (u32, u32)) -> wgpu::Texture {
    target_as(engine, size, wgpu::TextureFormat::Rgba8Unorm)
}

/// [`target`], stored as `format`.
fn target_as(engine: &Engine, (width, height): (u32, u32), format: wgpu::TextureFormat) -> wgpu::Texture {
    engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("a screen drawn"),
        size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: SURFACE_USES | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
    })
}

/// What `sheet` holds, read back.
fn texels_of(engine: &Engine, sheet: &Sheet) -> Vec<u8> {
    engine.read_texture(sheet.texture()).expect("read the sheet back")
}

/// `steps` of `screens` shown by the walk onto `rect` of a screen holding
/// nothing before, read back.
fn walked(screens: &[&Screen], steps: &[ShowStep], rect: [u32; 4]) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = target(engine, SCREEN);
    show_screens(screens, steps, engine, composite, &texture, rect, composite.widest()).expect("show");
    engine.read_texture(&texture).expect("read the screen back")
}

/// `steps` drawn from `sheets` onto `rect` of a screen holding nothing
/// before, read back.
fn drawn(sheets: &[&Sheet], steps: &[DrawStep], rect: [u32; 4]) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = target(engine, SCREEN);
    composite.drawn.draw(engine, sheets, steps, &texture, rect).expect("draw");
    engine.read_texture(&texture).expect("read the screen back")
}

/// The most two reads part by in a channel, how many channels part by
/// more than `slack`, and the mean they part by.
fn apart(one: &[u8], other: &[u8], slack: u8) -> (u8, usize, f64) {
    assert_eq!(one.len(), other.len());
    let (most, past, sum) = one.iter().zip(other).fold((0, 0, 0u64), |(most, past, sum), (a, b)| {
        let by = a.abs_diff(*b);
        (most.max(by), past + usize::from(by > slack), sum + u64::from(by))
    });
    (most, past, sum as f64 / one.len() as f64)
}

/// A box of whole pixels, [left, top, right, bottom), as an outline.
pub(super) fn boxed([left, top, right, bottom]: [i32; 4]) -> Outline {
    let [left, top, right, bottom] = [left, top, right, bottom].map(|edge| edge * 256);
    Outline::new([[left, top], [right, top], [right, bottom], [left, bottom]]).expect("convex")
}

/// The app's checker under a plane that shows nothing.
pub(super) const CHECKER: Paint = Paint::Checker { light: 0xffff_ffff, dark: 0xffcc_cccc, cell: 8 * 256, origin: [0, 0] };

// A sheet holds its screens composited at their own pixels: the walk's
// show of the same rows through no camera but the sheet's place, texel for
// texel, premultiplied as a surface holds them — and a texel round them that
// holds nothing.
#[test]
fn a_sheet_holds_its_screens_composited_at_their_own_pixels() {
    let Rig { engine, composite } = rig();
    let (one, two) = (screen_of(3), screen_of(5));
    let rows = [SheetRow { screen: 0, opacity: WHOLE }, SheetRow { screen: 1, opacity: 40000 }];
    let sheet = sheet_of(&[&one, &two], &rows);
    let size = ((WORLD[2] - WORLD[0]) as u32, (WORLD[3] - WORLD[1]) as u32);
    let surface = target(engine, size);
    let at_home = Camera {
        inverse: [1.0, 0.0, f64::from(WORLD[0]), 0.0, 1.0, f64::from(WORLD[1])],
        mode: ResampleMode::Nearest,
    };
    let steps = rows.map(|row| ShowStep::Screen { screen: row.screen, camera: at_home, opacity: row.opacity });
    let whole = [0, 0, size.0, size.1];
    show_screens(&[&one, &two], &steps, engine, composite, &surface, whole, composite.widest()).expect("show");
    let shown = engine.read_texture(&surface).expect("read");
    assert!(shown.chunks(4).any(|texel| texel[3] != 0 && texel[3] != 255), "the premise: see-through");
    let texels = texels_of(engine, &sheet);
    let (wide, high) = (size.0 as usize, size.1 as usize);
    for (y, row) in texels.chunks((wide + 2) * 4).enumerate() {
        let (inside, ring) = (&row[4..][..wide * 4], [&row[..4], &row[(wide + 1) * 4..]].concat());
        assert!(ring == [0; 8], "row {y} of its ring");
        match y.checked_sub(1).filter(|&y| y < high) {
            Some(y) => assert!(*inside == shown[y * wide * 4..][..wide * 4], "row {y}"),
            None => assert!(inside.iter().all(|&byte| byte == 0), "row {y} of its ring"),
        }
    }
    assert_eq!(texels.len(), (wide + 2) * (high + 2) * 4);
}

// A sheet laid again over the pixels its screen changed is the sheet laid
// whole anew — what it kept elsewhere is still what its screens show
// there.
#[test]
fn a_sheet_laid_again_where_its_screen_changed_is_the_sheet_laid_whole() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let rows = [SheetRow { screen: 0, opacity: WHOLE }];
    let mut screen = screen_of(3);
    let sheet = sheet_of(&[&screen], &rows);
    let before = texels_of(engine, &sheet);
    // A plan that differs from the one laid inside `changed` alone, as a
    // compose is told where its plan changed.
    let changed = [101, 63, 299, 187];
    let (first, other) = (noise(3), noise(7));
    let inside = |x: i32, y: i32| changed[0] <= x && x < changed[2] && changed[1] <= y && y < changed[3];
    let (pages, set, _) = composite_of(|x, y| if inside(x, y) { other(x, y) } else { first(x, y) }, CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), changed, budget).expect("compose");
    sheet.laid(engine, composite, &[&screen], &rows, changed, budget).expect("lay");
    let laid_again = texels_of(engine, &sheet);
    assert!(laid_again != before, "the premise: it changed");
    assert!(laid_again == texels_of(engine, &sheet_of(&[&screen], &rows)));
}

/// Cameras at 100% and over — panned by whole pixels and by less, zoomed
/// and turned —, in Nearest.
fn cameras_over_100() -> Vec<Camera> {
    let turned = (30f64.to_radians().cos(), 30f64.to_radians().sin());
    [
        camera(1.0, (1.0, 0.0), (-37.0, -21.0)),
        camera(1.0, (1.0, 0.0), (-37.3, -21.6)),
        camera(2.0, (1.0, 0.0), (-130.0, -90.0)),
        camera(1.5, turned, (-60.0, -140.0)),
        camera(3.25, (1.0, 0.0), (0.0, 0.0)),
    ]
    .into_iter()
    .map(|camera| Camera { mode: ResampleMode::Nearest, ..camera })
    .collect()
}

// At 100% and over a screen drawn from its sheet over the checker is the
// walk's show of the screen over it but for a rounding: a pixel takes the
// texel its centre lands on, as R1's Nearest does, and the blender rounds
// once a draw where the walk rounds once a show.
#[test]
fn a_screen_drawn_at_100_percent_and_over_is_the_walk_s_to_a_rounding() {
    let screen = screen_of(11);
    let sheet = sheet_of(&[&screen], &[SheetRow { screen: 0, opacity: WHOLE }]);
    let ground = boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]);
    for camera in cameras_over_100() {
        for opacity in [WHOLE, 30000] {
            let walk = [
                ShowStep::Quad { paint: CHECKER, outline: ground },
                ShowStep::Screen { screen: 0, camera, opacity },
            ];
            let draw = [
                DrawStep::Quad { paint: CHECKER, outline: ground },
                DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity },
            ];
            let (walked, drawn) = (walked(&[&screen], &walk, WHOLE_SCREEN), drawn(&[&sheet], &draw, WHOLE_SCREEN));
            let (most, past, mean) = apart(&walked, &drawn, 1);
            eprintln!("{:?} at {opacity}: most {most}, past 1 {past}, mean {mean:.4}", camera.inverse);
            assert!(past == 0, "{:?} at {opacity}: most {most}, {past} channels past 1", camera.inverse);
        }
    }
}

// A buffer opened, laid on, cut to an outline and closed at an opacity is
// the walk's, to a rounding a draw — the stack an O.L shows a cut by —, and
// so is a colour over all but the outline: what a camera view dims.
#[test]
fn a_buffer_drawn_closed_at_an_opacity_and_cut_is_the_walk_s_to_a_rounding() {
    let (one, two) = (screen_of(13), screen_of(17));
    let row = |screen| SheetRow { screen, opacity: WHOLE };
    let sheets = [sheet_of(&[&one], &[row(0)]), sheet_of(&[&two], &[row(0)])];
    let camera = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-37.0, -21.0)) };
    let ground = boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]);
    let corners = [[5 * 256 + 77, 3 * 256], [57 * 256, 9 * 256 + 128], [50 * 256, 44 * 256], [2 * 256, 40 * 256]];
    let cut = Outline::new(corners).expect("convex");
    let ink = boxed([20, 10, 44, 30]);
    let walk = [
        ShowStep::Quad { paint: CHECKER, outline: ground },
        ShowStep::Screen { screen: 0, camera, opacity: WHOLE },
        ShowStep::Open,
        ShowStep::Screen { screen: 1, camera, opacity: 50000 },
        ShowStep::Quad { paint: Paint::Colour(0x8030_60c0), outline: ink },
        ShowStep::Within { outline: cut },
        ShowStep::Close { opacity: 30000 },
        ShowStep::Quad { paint: Paint::Colour(0x8000_0000), outline: cut.all_but() },
    ];
    let draw = [
        DrawStep::Quad { paint: CHECKER, outline: ground },
        DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity: WHOLE },
        DrawStep::Open,
        DrawStep::Sheet { sheet: 1, camera, floor: 1.0, opacity: 50000 },
        DrawStep::Quad { paint: Paint::Colour(0x8030_60c0), outline: ink },
        DrawStep::Within { outline: cut },
        DrawStep::Close { opacity: 30000 },
        DrawStep::Quad { paint: Paint::Colour(0x8000_0000), outline: cut.all_but() },
    ];
    let sheets = [&sheets[0], &sheets[1]];
    let (walked, drawn) = (walked(&[&one, &two], &walk, WHOLE_SCREEN), drawn(&sheets, &draw, WHOLE_SCREEN));
    let (most, past, mean) = apart(&walked, &drawn, 2);
    eprintln!("a buffer: most {most}, past 2 {past}, mean {mean:.4}");
    assert!(past == 0, "most {most}, {past} channels past 2");
}

// Under 100% a screen drawn from its sheet is R1's tent over its texels,
// as the walk's show is over the screen's tiles — Bilinear's at its floor,
// Blend's as wide as a pixel reaches along each axis, turned and past 1/16
// too —, but for a rounding: the sampler's weights between two texels, and
// the blender's.
// 🔬RTX 4080, 12-13: two levels at most under Bilinear, one under Blend.
#[test]
fn a_screen_drawn_under_100_percent_is_the_walk_s_tent_to_a_rounding() {
    let Rig { engine, composite } = rig();
    let screen = screen_of(19);
    let sheet = sheet_of(&[&screen], &[SheetRow { screen: 0, opacity: WHOLE }]);
    // And a screen whose world is its page, painted to its edges: a tent
    // reaching past the sheet reads nothing there, and weighs it.
    let page = [0, 0, CANVAS.0 as i32, CANVAS.1 as i32];
    let (pages, set, _) = composite_of(noise(41), CANVAS);
    let mut edged = Screen::new(page, 1.0).expect("screen");
    edged.compose(engine, composite, &laid(&pages, &set), page, composite.widest()).expect("compose");
    let edge_sheet = Sheet::new(engine, page, wgpu::TextureFormat::Rgba8Unorm).expect("sheet");
    let rows = [SheetRow { screen: 0, opacity: WHOLE }];
    edge_sheet.laid(engine, composite, &[&edged], &rows, page, composite.widest()).expect("lay");
    let turned = (20f64.to_radians().cos(), 20f64.to_radians().sin());
    let under = [
        (ResampleMode::Bilinear, camera(0.75, (1.0, 0.0), (-20.0, -10.0))),
        (ResampleMode::Bilinear, camera(0.6, turned, (10.0, -30.0))),
        (ResampleMode::Blend, camera(0.4, (1.0, 0.0), (-3.0, -2.0))),
        (ResampleMode::Blend, camera(0.25, (1.0, 0.0), (0.0, 0.0))),
        (ResampleMode::Blend, camera(0.1, turned, (8.0, 4.0))),
        (ResampleMode::Blend, camera(0.04, (1.0, 0.0), (5.0, 3.0))),
        // A frame off its raster's aspect, turned: each axis its own reach.
        (ResampleMode::Blend, Camera { inverse: [3.0, 1.2, -20.0, 0.4, 6.5, -30.0], mode: ResampleMode::Blend }),
    ];
    // Its corner and edges in sight, between the screen's pixels.
    let at_its_edges = [
        (ResampleMode::Bilinear, camera(0.75, (1.0, 0.0), (5.3, 4.6))),
        (ResampleMode::Blend, camera(0.25, (1.0, 0.0), (6.4, 3.7))),
        (ResampleMode::Blend, camera(0.1, turned, (20.0, 8.0))),
    ];
    let shown = under.map(|(mode, camera)| (mode, camera, &screen, &sheet));
    let edges = at_its_edges.map(|(mode, camera)| (mode, camera, &edged, &edge_sheet));
    for (at, (mode, camera, screen, sheet)) in shown.into_iter().chain(edges).enumerate() {
        let camera = Camera { mode, ..camera };
        // Every other one at an opacity: each way of reading a sheet has one.
        let opacity = if at % 2 == 0 { WHOLE } else { 40000 };
        let walk = [ShowStep::Screen { screen: 0, camera, opacity }];
        let draw = [DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity }];
        let (walked, drawn) = (walked(&[screen], &walk, WHOLE_SCREEN), drawn(&[sheet], &draw, WHOLE_SCREEN));
        assert!(walked.chunks(4).any(|pixel| pixel[3] != 0), "the premise: it shows");
        let (most, past, mean) = apart(&walked, &drawn, 2);
        eprintln!("{mode:?} {:?}: most {most}, past 2 {past}, mean {mean:.4}", camera.inverse);
        assert!(past == 0, "{mode:?} {:?}: most {most}, {past} channels past 2", camera.inverse);
    }
}

// What a pixel shows is its canvas's, and not the sheet's that one is drawn
// from: on a sheet of a larger world, whose corner lies elsewhere and whose
// side is another, the same canvas is drawn to the same bytes, its edges
// too — and on one laid on a texture that held more before. A box carries a
// picture past where its canvas reached, and lets go of it there: what floats
// is what lands (F-240).
#[test]
fn a_canvas_is_drawn_alike_from_a_sheet_of_any_world() {
    let Rig { engine, composite } = rig();
    const PAGE: (u32, u32) = (900, 700);
    let page = [0, 0, PAGE.0 as i32, PAGE.1 as i32];
    let (pages, set, _) = composite_of(noise(43), PAGE);
    let lay = |sheet: &Sheet| {
        let world = sheet.world();
        let mut screen = Screen::new(world, 1.0).expect("screen");
        screen.compose(engine, composite, &laid(&pages, &set), world, composite.widest()).expect("compose");
        let rows = [SheetRow { screen: 0, opacity: WHOLE }];
        sheet.laid(engine, composite, &[&screen], &rows, world, composite.widest()).expect("lay");
    };
    let rgba = wgpu::TextureFormat::Rgba8Unorm;
    let on = |world: [i32; 4]| {
        let sheet = Sheet::new(engine, world, rgba).expect("sheet");
        lay(&sheet);
        sheet
    };
    let own = on(page);
    let mut kept = on([-128, -256, 1028, 700]);
    let before = kept.bytes();
    assert_eq!(kept.over(engine, page, rgba), Some(false), "⛔premise: another world");
    assert_eq!(kept.bytes(), before, "⛔premise: on the texture it had");
    lay(&kept);
    let others = [on([0, 0, 977, 830]), on([-128, -256, 1028, 700]), on([-1, -37, 1900, 1311]), kept];
    let turned = (20f64.to_radians().cos(), 20f64.to_radians().sin());
    let straight = [0.98, 0.9, 0.75, 0.7309, 0.6, 0.51, 0.4, 0.25, 0.11];
    let cameras = straight.map(|zoom| camera(zoom, (1.0, 0.0), (6.3, -4.6))).into_iter().chain([camera(0.7, turned, (9.0, 40.0))]);
    let shot = |sheet: &Sheet, camera: Camera| {
        let texture = target(engine, (800, 600));
        let step = DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity: WHOLE };
        composite.drawn.draw(engine, &[sheet], &[step], &texture, [0, 0, 800, 600]).expect("draw");
        engine.read_texture(&texture).expect("read the screen back")
    };
    let mut parted = Vec::new();
    for camera in cameras {
        let zoom = 1.0 / camera.inverse[0].hypot(camera.inverse[1]);
        let mode = if zoom > 0.5 { ResampleMode::Bilinear } else { ResampleMode::Blend };
        let camera = Camera { mode, ..camera };
        let one = shot(&own, camera);
        assert!(one.chunks(4).any(|pixel| pixel[3] != 0), "the premise: it shows");
        for (at, other) in others.iter().enumerate() {
            let (most, past, _) = apart(&one, &shot(other, camera), 0);
            if past > 0 {
                parted.push(format!("at {zoom:.4} from world {at}: {past} channels, {most} at most"));
            }
        }
    }
    assert!(parted.is_empty(), "{}", parted.join("\n"));
}

// A sheet is drawn on the pixels its canvas lands on, and an outline's
// colour on those it reaches: no more than a few past them, so a screen most
// of which lies past its canvas is shaded where that is — and on none of a
// rect it is off. What closes or cuts a buffer is drawn on all of it.
#[test]
fn a_step_is_drawn_on_no_more_than_it_lands_on() {
    let engine = rig().engine;
    let sheet = Sheet::new(engine, [0, 0, 900, 700], wgpu::TextureFormat::Rgba8Unorm).expect("sheet");
    let turned = (90f64.to_radians().cos(), 90f64.to_radians().sin());
    let whole = [0, 0, 2000, 1000];
    let on = |step: DrawStep, rect: [u32; 4]| shows_on(&[&sheet], &step, rect);
    let through = |zoom: f64, turn: (f64, f64), pan: (f64, f64)| {
        let mode = if zoom >= 1.0 { ResampleMode::Nearest } else { ResampleMode::Bilinear };
        DrawStep::Sheet { sheet: 0, camera: Camera { mode, ..camera(zoom, turn, pan) }, floor: 1.0, opacity: WHOLE }
    };
    let near = |told: Option<[u32; 4]>, want: [u32; 4]| {
        let told = told.expect("some of it");
        let holds = |at: usize| if at < 2 { told[at] <= want[at] } else { told[at] >= want[at] };
        assert!((0..4).all(|at| holds(at) && told[at].abs_diff(want[at]) <= 6), "{told:?} for {want:?}");
    };
    let straight = (1.0, 0.0);
    near(on(through(0.5, straight, (300.0, 200.0)), whole), [300, 200, 750, 550]);
    near(on(through(0.75, straight, (-20.0, 10.0)), whole), [0, 10, 655, 535]);
    near(on(through(2.0, straight, (400.0, -100.0)), whole), [400, 0, 2000, 1000]);
    near(on(through(0.5, turned, (400.0, 10.0)), whole), [50, 10, 400, 460]);
    let far = through(0.5, straight, (-3000.0, 0.0));
    assert_eq!(on(far, [0, 0, 100, 100]), None);
    let quad = DrawStep::Quad { paint: CHECKER, outline: boxed([100, 50, 300, 260]) };
    near(on(quad, whole), [100, 50, 300, 260]);
    assert_eq!(on(quad, [400, 0, 500, 500]), None);
    for step in [DrawStep::Close { opacity: WHOLE }, DrawStep::Within { outline: boxed([100, 50, 300, 260]) }] {
        assert_eq!(on(step, whole), Some(whole));
    }
}

// Drawn onto a part of the screen, the screen holds that part of what is
// drawn whole, and nothing past it.
#[test]
fn a_screen_drawn_in_part_is_that_part_of_it_drawn_whole() {
    let screen = screen_of(23);
    let sheet = sheet_of(&[&screen], &[SheetRow { screen: 0, opacity: WHOLE }]);
    let camera = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-37.0, -21.0)) };
    let ground = boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]);
    let draw = [
        DrawStep::Quad { paint: CHECKER, outline: ground },
        DrawStep::Open,
        DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity: WHOLE },
        DrawStep::Close { opacity: 40000 },
    ];
    let whole = drawn(&[&sheet], &draw, WHOLE_SCREEN);
    let part = [8, 6, 50, 46];
    let in_part = drawn(&[&sheet], &draw, part);
    for (y, x) in (0..SCREEN.1).flat_map(|y| (0..SCREEN.0).map(move |x| (y, x))) {
        let at = ((y * SCREEN.0 + x) * 4) as usize;
        let inside = part[0] <= x && x < part[2] && part[1] <= y && y < part[3];
        let want = if inside { &whole[at..at + 4] } else { &[0u8; 4][..] };
        assert_eq!(&in_part[at..at + 4], want, "({x}, {y})");
    }
}

// A show that closes a buffer it never opened, opens one it never closes
// or draws a sheet it is not given is refused, saying so.
#[test]
fn a_show_out_of_turn_or_of_no_sheet_is_refused() {
    let Rig { engine, composite } = rig();
    let screen = screen_of(29);
    let sheet = sheet_of(&[&screen], &[SheetRow { screen: 0, opacity: WHOLE }]);
    let texture = target(engine, SCREEN);
    let camera = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (0.0, 0.0)) };
    let refused = [
        (vec![DrawStep::Close { opacity: WHOLE }], "never opened"),
        (vec![DrawStep::Open], "never closes"),
        (vec![DrawStep::Sheet { sheet: 1, camera, floor: 1.0, opacity: WHOLE }], "sheet 1 of 1"),
    ];
    for (steps, why) in refused {
        assert!(composite.drawn.draw(engine, &[&sheet], &steps, &texture, WHOLE_SCREEN).is_none(), "{why}");
        assert!(last_error().contains(why), "{why}: {}", last_error());
    }
}

/// `steps` of `screens` shown through a view's sheets `shown` onto a screen
/// holding nothing before, read back.
fn shown_through(shown: &mut Shown, screens: &[&Screen], steps: &[ShowStep]) -> Vec<u8> {
    shown_as(shown, screens, steps, wgpu::TextureFormat::Rgba8Unorm)
}

/// [`shown_through`] onto a target stored as `format`.
fn shown_as(shown: &mut Shown, screens: &[&Screen], steps: &[ShowStep], format: wgpu::TextureFormat) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = target_as(engine, SCREEN, format);
    shown.show(engine, composite, screens, steps, &texture, &WHOLE_SCREEN.into(), composite.widest()).expect("show");
    engine.read_texture(&texture).expect("read the screen back")
}

// A view's sheets show its screens as sheets laid anew do, after its
// screen changed by two composes between two shows — the second over the
// tiles the first made again, whose slots the first let go of: the sheet
// holds the slots it was laid from, so none of them is handed to another
// tile while it names them. Rows one over another through one camera are
// one sheet.
#[test]
fn a_view_s_sheets_show_its_screens_as_sheets_laid_anew_do() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let view = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-37.0, -21.0)) };
    let ground = boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]);
    let steps = [
        ShowStep::Quad { paint: CHECKER, outline: ground },
        ShowStep::Screen { screen: 0, camera: view, opacity: WHOLE },
        ShowStep::Screen { screen: 1, camera: view, opacity: 40000 },
    ];
    let (mut screen, tags) = (screen_of(3), screen_of(5));
    let mut kept = Shown::default();
    let first = shown_through(&mut kept, &[&screen, &tags], &steps);
    let one = Sheet::new(engine, WORLD, wgpu::TextureFormat::Rgba8Unorm).expect("sheet").bytes();
    assert_eq!(kept.bytes(), one, "the premise: one sheet");
    let changed = [40, 30, 90, 60];
    for seed in [7, 9] {
        let (under, over) = (noise(3), noise(seed));
        let inside = |x: i32, y: i32| changed[0] <= x && x < changed[2] && changed[1] <= y && y < changed[3];
        let (pages, set, _) = composite_of(|x, y| if inside(x, y) { over(x, y) } else { under(x, y) }, CANVAS);
        screen.compose(engine, composite, &laid(&pages, &set), changed, budget).expect("compose");
    }
    let again = shown_through(&mut kept, &[&screen, &tags], &steps);
    let anew = shown_through(&mut Shown::default(), &[&screen, &tags], &steps);
    assert!(again != first, "the premise: it changed");
    assert!(again == anew);
    // A row laid at another opacity is the sheet laid anew.
    let thinner = [steps[0], steps[1], ShowStep::Screen { screen: 1, camera: view, opacity: 20000 }];
    let thinned = shown_through(&mut kept, &[&screen, &tags], &thinner);
    assert!(thinned != again, "the premise: it changed");
    assert!(thinned == shown_through(&mut Shown::default(), &[&screen, &tags], &thinner));
    // A row gone from the run is the sheet laid anew.
    let alone = [steps[0], steps[1]];
    let one_row = shown_through(&mut kept, &[&screen], &alone);
    assert!(one_row == shown_through(&mut Shown::default(), &[&screen], &alone));
    // Through two cameras, two sheets.
    let other = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-40.0, -20.0)) };
    let two_cameras = [steps[0], steps[1], ShowStep::Screen { screen: 1, camera: other, opacity: WHOLE }];
    let _ = shown_through(&mut kept, &[&screen, &tags], &two_cameras);
    assert_eq!(kept.bytes(), 2 * one);
    // A screen of another world is a sheet over that world: none of the
    // one before shows where that world does not reach — the page's corner
    // the view sees.
    let narrower = [60, 40, WORLD[2], WORLD[3]];
    let (pages, set, _) = composite_of(noise(11), CANVAS);
    let mut elsewhere = Screen::new(narrower, 1.0).expect("screen");
    elsewhere.compose(engine, composite, &laid(&pages, &set), narrower, budget).expect("compose");
    let moved = [steps[0], ShowStep::Screen { screen: 0, camera: view, opacity: WHOLE }];
    let there = shown_through(&mut kept, &[&elsewhere], &moved);
    assert!(there == shown_through(&mut Shown::default(), &[&elsewhere], &moved));
    assert_eq!(kept.bytes(), one, "its texture kept: it holds that world");
    // What lies between two rows of one camera parts them: two runs, each
    // drawn under what is laid over it — the walk's show, to a rounding
    // of each run's draw.
    let veil = ShowStep::Quad { paint: Paint::Colour(0x8020_40c0), outline: boxed([20, 10, 70, 50]) };
    let between = [steps[0], steps[1], veil, steps[2]];
    let parted = shown_through(&mut Shown::default(), &[&screen, &tags], &between);
    let (_, past, _) = apart(&parted, &walked(&[&screen, &tags], &between, WHOLE_SCREEN), 2);
    assert_eq!(past, 0);
}

// A view's sheet keeps its texture as the world it shows moves, where the
// texture holds the world no more than twice over — a played cut's frames
// each hold a world of their own (sheet.rs `Sheet::over`) —, and shows as
// a sheet laid anew does, by either filter and onto a target of another
// format, of which it then is: of one picture over a world
// moved, nothing it laid stays where it was, and nothing past its world is
// read — the worlds' right and bottom cut into the page, and the view sees
// the page's ink past them, where the texture holds what an earlier world
// laid there. Each screen is laid over the one before, a film whose tiles
// it holds where they meet (kept.rs `Kept::made_over`, as a frame over its
// ghosts is): a sheet that kept its rows over a moved world would lay again
// the tiles the film does not hold alone. Two worlds shown by turns,
// neither holding the other, come to one texture as large as both — by its
// height alone too —; a world held more than twice over is a sheet of its
// own size, one held twice over or less is kept. 🔬검증/메인PC 12-15 (card
// a-twelve-row-screen-stack-takes-38-ms-of-the-galaxys-engine-thread): a
// texture kept with the height check gone, or the format's, or twice
// thrice, left this green till the steps of a world grown in height alone,
// of a target of another format and of either side of twice came in.
#[test]
fn a_view_s_sheet_keeps_its_texture_as_its_world_moves() {
    for mode in [ResampleMode::Nearest, ResampleMode::Blend] {
        a_view_s_sheet_keeps_its_texture_through(Camera { mode, ..camera(1.0, (1.0, 0.0), (-420.0, -200.0)) });
    }
}

fn a_view_s_sheet_keeps_its_texture_through(view: Camera) {
    let Rig { engine, composite } = rig();
    let ground = boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]);
    let steps = [
        ShowStep::Quad { paint: CHECKER, outline: ground },
        ShowStep::Screen { screen: 0, camera: view, opacity: WHOLE },
    ];
    let (pages, set, _) = composite_of(noise(3), CANVAS);
    let (plan, budget) = (laid(&pages, &set), composite.widest());
    // A texel round each.
    let bytes = |(width, height): (i32, i32)| ((width + 2) * (height + 2) * 4) as u64;
    let [left, top, right, bottom] = WORLD;
    let (wide, tall) = ([left, top + 20, right, bottom - 100], [left + 30, top, right - 100, bottom]);
    let (mut kept, mut film) = (Shown::default(), None::<Screen>);
    let mut shown_as = |world: [i32; 4], format| {
        let mut screen = Screen::new(world, 1.0).expect("screen");
        match &film {
            Some(before) => screen.compose_over(engine, composite, &plan, before, [0; 4], budget),
            None => screen.compose(engine, composite, &plan, world, budget),
        }
        .expect("compose");
        let shown = shown_as(&mut kept, &[&screen], &steps, format);
        let anew = shown_as(&mut Shown::default(), &[&screen], &steps, format);
        assert!(shown == anew, "{:?} over {world:?} as {format:?}: as laid anew", view.mode);
        film = Some(screen);
        (kept.bytes(), kept.textures())
    };
    let rgba = wgpu::TextureFormat::Rgba8Unorm;
    let mut shown = |world: [i32; 4]| shown_as(world, rgba);
    assert_eq!(shown(tall).0, bytes((right - left - 130, bottom - top)), "the premise: a sheet of its world");
    let both = shown(wide);
    assert_eq!(both.0, bytes((right - left, bottom - top)), "as large as both");
    assert_eq!(shown(tall), both, "kept");
    assert_eq!(shown(wide), both, "kept");
    let small = [left, top, left + (right - left) / 2, top + (bottom - top) / 2];
    assert_eq!(shown(small).0, bytes((small[2] - left, small[3] - top)), "held more than twice over: its own size");
    // Worlds at the world's bottom right, where the view looks: as wide and
    // half as high, then narrower and higher — within twice its texture.
    let at_corner = |(width, height): (i32, i32)| [right - width, bottom - height, right, bottom];
    let low = at_corner((right - left, (bottom - top) / 2));
    assert_eq!(shown(low).0, bytes((right - left, (bottom - top) / 2)), "the premise: as large as both");
    let (higher, high_size) = ((right - left) * 3 / 5, (bottom - top) * 3 / 5);
    let high = at_corner((higher, high_size));
    assert_eq!(shown(high).0, bytes((right - left, high_size)), "grown in height alone: as large as both");
    // The texture's texels twice over a world's, either side.
    let texels = bytes((right - left, high_size));
    let (across, down) = (higher - 28, high_size - 20);
    assert!(bytes((across, down)) * 2 >= texels, "⛔premise: held twice over or less");
    assert!(bytes((across, down - 2)) * 2 < texels, "⛔premise: held more than twice over");
    let held = shown(at_corner((across, down)));
    assert_eq!(held.0, bytes((right - left, high_size)), "held twice over or less: kept");
    assert_eq!(shown(at_corner((across, down - 2))).0, bytes((across, down - 2)), "more: its own size");
    let bgra = wgpu::TextureFormat::Bgra8Unorm;
    if stores(engine, bgra) {
        let (_, textures) = shown_as(at_corner((across, down - 2)), bgra);
        assert!(textures.iter().all(|texture| texture.format() == bgra), "a sheet of the target's format");
    }
}

// A view's sheets hold the tiles they were laid from while they are kept
// — the screen made again over all of them meanwhile — and let go of them
// as they are dropped. On an engine of its own: the tests' one keeps every
// test's pictures.
#[test]
fn a_view_s_sheets_let_go_of_the_tiles_they_hold_as_they_are_dropped() {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let budget = composite.widest();
    let (pages, set, _) = composite_on(&engine, noise(3), CANVAS);
    let mut screen = Screen::new(WORLD, 1.0).expect("screen");
    screen.compose(&engine, &composite, &laid(&pages, &set), WORLD, budget).expect("compose");
    let view = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-37.0, -21.0)) };
    let steps = [ShowStep::Screen { screen: 0, camera: view, opacity: WHOLE }];
    let texture = target(&engine, SCREEN);
    let mut kept = Shown::default();
    kept.show(&engine, &composite, &[&screen], &steps, &texture, &WHOLE_SCREEN.into(), budget).expect("show");
    let (other, other_set, _) = composite_on(&engine, noise(5), CANVAS);
    screen.compose(&engine, &composite, &laid(&other, &other_set), WORLD, budget).expect("compose");
    engine.wait().expect("the GPU done");
    let held = engine.pictures.held_bytes();
    assert!(held > screen.bytes(), "the premise: the sheets hold the tiles laid before");
    drop(kept);
    assert_eq!(engine.pictures.held_bytes(), screen.bytes());
}

// A screen shown on a radius floor of its own is drawn from its sheet on
// it: Bilinear's tent as wide as the floor.
#[test]
fn a_screen_on_a_floor_of_its_own_is_drawn_on_it() {
    let Rig { engine, composite } = rig();
    let (pages, set, _) = composite_of(noise(37), CANVAS);
    let mut screen = Screen::new(WORLD, 2.5).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), WORLD, composite.widest()).expect("compose");
    let view = Camera { mode: ResampleMode::Bilinear, ..camera(0.75, (1.0, 0.0), (-20.0, -10.0)) };
    let steps = [ShowStep::Screen { screen: 0, camera: view, opacity: WHOLE }];
    let drawn = shown_through(&mut Shown::default(), &[&screen], &steps);
    let (most, past, _) = apart(&drawn, &walked(&[&screen], &steps, WHOLE_SCREEN), 2);
    assert!(past == 0, "most {most}, {past} channels past 2");
}

// 🚨A PIECE OF A CANVAS SHOWS ITS OWN INK WHOLE TO ITS EDGE, AND NONE OF
// WHAT LIES PAST IT (card a-stroke-over-two-rows-of-a-sheet-shows-a-seam):
// two cells of a page are each shown so, side by side, and a stroke over both
// is one.
#[test]
fn a_piece_of_a_canvas_is_whole_to_its_edge_and_shows_nothing_past_it() {
    let Rig { engine, composite } = rig();
    let (black, red) = (0xff00_0000, 0xff00_00ff);
    for (scale, mode) in [
        (2.0, ResampleMode::Nearest),
        (1.0, ResampleMode::Nearest),
        (0.75, ResampleMode::Bilinear),
        (0.5, ResampleMode::Blend),
        (0.4, ResampleMode::Blend),
        (0.35, ResampleMode::Blend),
        (0.33, ResampleMode::Blend),
        (0.25, ResampleMode::Blend),
    ] {
        // 40 × 30 of the screen's pixels, whole at some scales and not at others.
        let piece = [100, 50, 100 + (40.0 / scale) as i32, 50 + (30.0 / scale) as i32];
        let inside = |x: i32, y: i32| piece[0] <= x && x < piece[2] && piece[1] <= y && y < piece[3];
        let (pages, set, _) = composite_of(|x, y| if inside(x, y) { black } else { red }, CANVAS);
        let mut screen = Screen::new(WORLD, 1.0).expect("screen");
        screen.compose(engine, composite, &laid(&pages, &set), WORLD, composite.widest()).expect("compose");
        let pan = (8.0 - 100.0 * scale, 6.0 - 50.0 * scale);
        let camera = Camera { mode, ..camera(scale, (1.0, 0.0), pan) };
        let shown = |step| shown_through(&mut Shown::default(), &[&screen], &[step]);
        let drawn = shown(ShowStep::Piece { screen: 0, camera, opacity: WHOLE, piece });
        for (at, texel) in drawn.chunks(4).enumerate() {
            let (x, y) = (at as u32 % SCREEN.0, at as u32 / SCREEN.0);
            // The last pixel each way may lie half on it.
            if (8..48).contains(&x) && (6..36).contains(&y) {
                assert_eq!(texel, [0, 0, 0, 255], "({x}, {y}) at {scale}");
            } else if !(6..50).contains(&x) || !(4..38).contains(&y) {
                assert_eq!(texel, [0; 4], "({x}, {y}) at {scale}, past it");
            }
            assert_eq!(texel[0], 0, "({x}, {y}) at {scale}: what lies past the piece");
        }
        // The premise: read as all of its canvas, what lies past the piece is
        // in the pixels along its edge under 100%.
        let whole = shown(ShowStep::Screen { screen: 0, camera, opacity: WHOLE });
        assert!(whole.chunks(4).any(|texel| texel[0] != 0), "at {scale}");
    }
}

// Away from its edges a piece is its canvas, to the bit.
#[test]
fn a_piece_of_a_canvas_is_the_canvas_within_its_edges() {
    let screen = screen_of(41);
    let piece = [100, 50, 340, 230];
    for (scale, mode) in [(1.0, ResampleMode::Nearest), (0.4, ResampleMode::Blend), (0.25, ResampleMode::Blend)] {
        let pan = (-1.3 - 100.0 * scale, -1.6 - 50.0 * scale);
        let camera = Camera { mode, ..camera(scale, (1.0, 0.0), pan) };
        let shown = |step| shown_through(&mut Shown::default(), &[&screen], &[step]);
        let of = shown(ShowStep::Piece { screen: 0, camera, opacity: 40000, piece });
        let whole = shown(ShowStep::Screen { screen: 0, camera, opacity: 40000 });
        let row = SCREEN.0 as usize * 4;
        for (y, (of, whole)) in of.chunks(row).zip(whole.chunks(row)).enumerate().take(40) {
            assert!(of[4 * 4..50 * 4] == whole[4 * 4..50 * 4], "row {y} at {scale}");
        }
    }
}

// A cel's screen holds what of it the panel shows, which a cell of the sheet
// may be larger than: what it does not hold is not there, and its own last
// pixels are not drawn on in its place.
#[test]
fn a_piece_past_what_its_screen_holds_shows_nothing_there() {
    let Rig { engine, composite } = rig();
    let (pages, set, _) = composite_of(|_, _| 0xff00_0000, CANVAS);
    let held = [100, 50, 140, 80];
    let mut screen = Screen::new(held, 1.0).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), held, composite.widest()).expect("compose");
    for (scale, mode) in [(1.0, ResampleMode::Nearest), (0.5, ResampleMode::Blend)] {
        let camera = Camera { mode, ..camera(scale, (1.0, 0.0), (8.0 - 100.0 * scale, 6.0 - 50.0 * scale)) };
        let shown = |piece| {
            let step = ShowStep::Piece { screen: 0, camera, opacity: WHOLE, piece };
            shown_through(&mut Shown::default(), &[&screen], &[step])
        };
        let (right, bottom) = (8 + (40.0 * scale) as u32, 6 + (30.0 * scale) as u32);
        for (at, texel) in shown([100, 50, 400, 300]).chunks(4).enumerate() {
            let (x, y) = (at as u32 % SCREEN.0, at as u32 / SCREEN.0);
            // Its last pixel each way is the canvas's own edge's, as ever.
            if (8..right - 1).contains(&x) && (6..bottom - 1).contains(&y) {
                assert_eq!(texel, [0, 0, 0, 255], "({x}, {y}) at {scale}");
            } else if x > right || y > bottom {
                assert_eq!(texel, [0; 4], "({x}, {y}) at {scale}, past what is held");
            }
        }
        assert!(shown([150, 50, 400, 300]).iter().all(|&byte| byte == 0), "none of it held, at {scale}");
    }
}

// A world past the most texels a side the device holds is shown by the
// walk itself, and no sheet is kept for it.
#[test]
fn a_world_past_the_device_s_sheets_is_shown_by_the_walk() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let most = engine.device().limits().max_texture_dimension_2d as i32;
    let world = [WORLD[0], WORLD[1], most + 1, WORLD[3]];
    let (pages, set, _) = composite_of(noise(31), CANVAS);
    let mut screen = Screen::new(world, 1.0).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), world, budget).expect("compose");
    let camera = Camera { mode: ResampleMode::Bilinear, ..camera(0.8, (1.0, 0.0), (-37.0, -21.0)) };
    let steps = [ShowStep::Screen { screen: 0, camera, opacity: WHOLE }];
    let mut kept = Shown::default();
    assert!(shown_through(&mut kept, &[&screen], &steps) == walked(&[&screen], &steps, WHOLE_SCREEN));
    assert_eq!(kept.bytes(), 0);
}

/// An engine of its own — its spares counted for one test alone, where the
/// tests' one draws every test's shows —, its executor, and two sheets
/// over the world, each of a screen of `seed`'s noise.
fn own_sheets(seeds: [u32; 2]) -> (Engine, Composite, [Sheet; 2]) {
    let engine = an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("its executor");
    let budget = composite.widest();
    let sheets = seeds.map(|seed| {
        let (pages, set, _) = composite_on(&engine, noise(seed), CANVAS);
        let mut screen = Screen::new(WORLD, 1.0).expect("screen");
        screen.compose(&engine, &composite, &laid(&pages, &set), WORLD, budget).expect("compose");
        let sheet = Sheet::new(&engine, WORLD, wgpu::TextureFormat::Rgba8Unorm).expect("sheet");
        sheet.laid(&engine, &composite, &[&screen], &[SheetRow { screen: 0, opacity: WHOLE }], WORLD, budget)
            .expect("lay");
        sheet
    });
    (engine, composite, sheets)
}

/// The second sheet over the first in `groups` buffers, one after another
/// or one within another — each thinned and cut as one —, on the checker.
fn grouped(groups: usize, within: bool) -> Vec<DrawStep> {
    let camera = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-37.0, -21.0)) };
    let cut = |at: i32| boxed([2 + at, 3 + at, 57 - at, 44 - at]);
    let mut steps = vec![
        DrawStep::Quad { paint: CHECKER, outline: boxed([0, 0, SCREEN.0 as i32, SCREEN.1 as i32]) },
        DrawStep::Sheet { sheet: 0, camera, floor: 1.0, opacity: WHOLE },
    ];
    let opened = |at: usize| {
        [DrawStep::Open, DrawStep::Sheet { sheet: 1, camera, floor: 1.0, opacity: 50000 - at as u32 * 9000 }]
    };
    let closed = |at: usize| [DrawStep::Within { outline: cut(at as i32 * 4) }, DrawStep::Close { opacity: 40000 }];
    if within {
        (0..groups).for_each(|at| steps.extend(opened(at)));
        (0..groups).rev().for_each(|at| steps.extend(closed(at)));
    } else {
        (0..groups).for_each(|at| steps.extend(opened(at).into_iter().chain(closed(at))));
    }
    steps
}

/// `steps` of `sheets` drawn onto a screen of `size` holding nothing
/// before, on `engine`, read back.
fn drawn_on(engine: &Engine, composite: &Composite, sheets: &[Sheet; 2], steps: &[DrawStep], size: (u32, u32)) -> Vec<u8> {
    let texture = target(engine, size);
    let sheets = [&sheets[0], &sheets[1]];
    composite.drawn.draw(engine, &sheets, steps, &texture, [0, 0, size.0, size.1]).expect("draw");
    engine.read_texture(&texture).expect("read the screen back")
}

/// The bytes `engine` keeps for no picture, once its pages' thread has
/// made the page its pictures asked for ahead — as `screen_tests.rs`'s
/// `idle_of` reads them. ↩️Read at once, 4 MiB short of it twice in six
/// crate runs beside another (12-19): the page came between two reads.
fn idle_of(engine: &Engine) -> u64 {
    engine.on_pages_thread(|| ());
    // SAFETY: the engine is live through the call.
    unsafe { gpu_engine_pictures_idle_bytes(engine) }
}

/// The bytes of a show's buffer for a screen of `size` (BUFFER: four a
/// texel).
fn buffer_bytes((width, height): (u32, u32)) -> u64 {
    u64::from(width) * u64::from(height) * 4
}

// 🚨A show's buffers are kept for the next show of the size (spares.rs,
// card the-release-engine-carries-the-read-signal): the next takes them,
// makes none, and shows what the first showed — nothing of what was left
// in them read, a scribble over them showing nowhere. One made is told
// as a part of the show, where it was asked.
#[test]
fn a_show_s_buffers_are_taken_again_by_the_next_and_show_as_ones_made_new() {
    let (engine, composite, sheets) = own_sheets([13, 17]);
    let steps = grouped(1, false);
    // SAFETY: the engine is live through every call.
    unsafe { crate::device::gpu_engine_timed(&engine, true) };
    let first = drawn_on(&engine, &composite, &sheets, &steps, SCREEN);
    assert_eq!(engine.drawn_spares.made(), 1, "the premise: a group makes a buffer");
    let made = parts_told(&engine, "");
    assert_eq!(made.len(), 1, "{made:?}");
    assert!(made[0].contains("composite/drawn.rs:"), "told where the show asked: {made:?}");
    assert_eq!(engine.drawn_spares.bytes(), buffer_bytes(SCREEN), "kept past the show");
    engine.drawn_spares.scribble(&engine);
    let again = drawn_on(&engine, &composite, &sheets, &steps, SCREEN);
    assert_eq!(engine.drawn_spares.made(), 1, "taken again, none made");
    assert_eq!(parts_told(&engine, ""), Vec::<String>::new(), "one taken again is no part");
    assert!(first == again, "a buffer taken again shows as one made new");
}

// 🚨A buffer is opened at its depth: one opened after another closed is
// drawn in that one's — a show takes as many buffers as it opens one
// within another —, and shows as the walk's show of the same steps does,
// buffers apart, but for a rounding at each buffer laid where it closes:
// three for three. 🔬RTX 4080, 12-16: a buffer for each open (master
// cb3f97b91) and one at each depth drew both shows texel for texel alike;
// against the walk, one after another 3 levels at most, one within
// another 2.
#[test]
fn a_buffer_opened_after_one_closed_is_drawn_in_that_one_as_the_walk_shows_it() {
    let (engine, composite, sheets) = own_sheets([13, 17]);
    drawn_on(&engine, &composite, &sheets, &grouped(3, false), SCREEN);
    assert_eq!(engine.drawn_spares.made(), 1, "three one after another: one buffer");
    drawn_on(&engine, &composite, &sheets, &grouped(3, true), SCREEN);
    assert_eq!(engine.drawn_spares.made(), 3, "three one within another: three, one of them kept");
    let (one, two) = (screen_of(13), screen_of(17));
    for within in [false, true] {
        let draw = grouped(3, within);
        let walk: Vec<ShowStep> = draw
            .iter()
            .map(|step| match *step {
                DrawStep::Sheet { sheet, camera, opacity, .. } => ShowStep::Screen { screen: sheet, camera, opacity },
                DrawStep::Piece { sheet, camera, opacity, piece, .. } => {
                    ShowStep::Piece { screen: sheet, camera, opacity, piece }
                }
                DrawStep::Quad { paint, outline } => ShowStep::Quad { paint, outline },
                DrawStep::Within { outline } => ShowStep::Within { outline },
                DrawStep::Open => ShowStep::Open,
                DrawStep::Close { opacity } => ShowStep::Close { opacity },
            })
            .collect();
        let row = |screen| SheetRow { screen, opacity: WHOLE };
        let laid = [sheet_of(&[&one], &[row(0)]), sheet_of(&[&two], &[row(0)])];
        let (walked, drawn) = (walked(&[&one, &two], &walk, WHOLE_SCREEN), drawn(&[&laid[0], &laid[1]], &draw, WHOLE_SCREEN));
        let (most, past, mean) = apart(&walked, &drawn, 3);
        eprintln!("three groups, within {within}: most {most}, past 3 {past}, mean {mean:.4}");
        assert!(past == 0, "within {within}: most {most}, {past} channels past 3");
    }
}

// A show that opens none takes none and lets go of none — a show of the
// canvas between two of the film's takes nothing from it —; one of
// another size takes its own and lets go of those it did not take, as a
// compose that took any (spares.rs).
#[test]
fn a_show_lets_go_of_the_buffers_it_did_not_take_once_it_took_any() {
    let (engine, composite, sheets) = own_sheets([13, 17]);
    drawn_on(&engine, &composite, &sheets, &grouped(2, true), SCREEN);
    assert_eq!(engine.drawn_spares.bytes(), 2 * buffer_bytes(SCREEN), "the premise: two kept");
    drawn_on(&engine, &composite, &sheets, &grouped(0, false), SCREEN);
    assert_eq!(engine.drawn_spares.bytes(), 2 * buffer_bytes(SCREEN), "a show that took none lets go of none");
    drawn_on(&engine, &composite, &sheets, &grouped(1, false), SCREEN);
    assert_eq!(engine.drawn_spares.bytes(), buffer_bytes(SCREEN), "one taken, the other let go of");
    let wider = (SCREEN.0 + 8, SCREEN.1);
    drawn_on(&engine, &composite, &sheets, &grouped(1, false), wider);
    assert_eq!(engine.drawn_spares.bytes(), buffer_bytes(wider), "another size: its own, the old one let go of");
    assert_eq!(engine.drawn_spares.made(), 3);
}

// 🗣️유저 2026-11-20 (spares.rs): 「손을 떼면 바로 놓는다」 — a show's
// buffers are let go of at the hand's rest as a walk's are, counted among
// the bytes kept for no picture, and given back where memory is asked for.
#[test]
fn a_show_s_buffers_are_let_go_of_at_a_rest_and_given_back_with_the_idle_bytes() {
    let (engine, composite, sheets) = own_sheets([13, 17]);
    let steps = grouped(1, false);
    // SAFETY: the engine is live through every call.
    let idle = || idle_of(&engine);
    let before = idle() - work_bytes(&engine);
    drawn_on(&engine, &composite, &sheets, &steps, SCREEN);
    assert_eq!(
        idle() - work_bytes(&engine),
        before + buffer_bytes(SCREEN),
        "counted among the bytes kept for no picture"
    );
    // SAFETY: as above; the rest is waited for below.
    unsafe { gpu_engine_pictures_rest(&engine, Listener::of(told), numbered()) };
    engine.on_thread(|| ());
    assert_eq!(engine.drawn_spares.bytes(), 0, "let go of at the rest");
    drawn_on(&engine, &composite, &sheets, &steps, SCREEN);
    assert_eq!(engine.drawn_spares.made(), 2, "made again after it");
    assert_eq!(engine.drawn_spares.bytes(), buffer_bytes(SCREEN), "a show is a hand at work: kept");
    // SAFETY: as above.
    unsafe { gpu_engine_pictures_give_back(&engine, 0) };
    assert_eq!(engine.drawn_spares.bytes(), 0, "given back where memory is asked for");
}

// 🚨Given back to a budget, a show's buffers leave what is kept past it
// where without them it fits: they go, and the composite's work buffer,
// within the room left, stays (gpu_engine_pictures_give_back). A memory
// warning that asks for part of what is kept — an old device's — goes
// this road. 🔬검증/메인PC 12-16: every give back of a test was to none, so
// leaving the show's buffers out of what is kept showed nowhere.
#[test]
fn a_show_s_buffers_past_a_budget_are_given_back_and_what_fits_stays() {
    let (engine, composite, sheets) = own_sheets([13, 17]);
    drawn_on(&engine, &composite, &sheets, &grouped(1, false), SCREEN);
    // Its pages read once the page asked for ahead is made ([`idle_of`]).
    engine.on_pages_thread(|| ());
    // SAFETY: the engine is live through every call.
    let idle = || idle_of(&engine);
    let shows = engine.drawn_spares.bytes();
    assert_eq!(shows, buffer_bytes(SCREEN), "the premise: a show's buffer kept");
    let pages = engine.pictures.idle_bytes();
    let work = work_bytes(&engine);
    assert!(engine.work.bytes() > 0, "the premise: a work buffer kept");
    assert_eq!(work, engine.work.bytes() + engine.plans.bytes());
    assert!(engine.plans.bytes() > 0, "and the buffer of a show's words");
    let budget = idle() - shows;
    // SAFETY: as above.
    unsafe { gpu_engine_pictures_give_back(&engine, budget) };
    assert_eq!(engine.drawn_spares.bytes(), 0, "past the budget by the show's: given back");
    assert_eq!(work_bytes(&engine), work, "the work buffer fits what is left: kept");
    assert_eq!(engine.pictures.idle_bytes(), pages, "no page given back: the pages fit");
    assert!(idle() <= budget, "within the budget");
}

// A show's buffers, let go of with no one waiting for it, are dropped on
// the engine's thread for pages, as a walk's are (spares.rs: the driver's
// letting go of one stood 48 to 62 ms on the Surface).
#[test]
fn an_engines_draw_buffers_drop_on_its_thread_for_pages() {
    let engine = an_engine_of_its_own();
    let (tell, told) = std::sync::mpsc::channel();
    engine.drawn_spares.unwaited(move || {
        let _ = tell.send(std::thread::current().id());
    });
    let pages = engine.on_pages_thread(|| std::thread::current().id());
    assert_eq!(told.recv_timeout(std::time::Duration::from_secs(20)), Ok(pages));
    assert_ne!(pages, engine.on_thread(|| std::thread::current().id()), "the premise: not the bodies' thread");
}
