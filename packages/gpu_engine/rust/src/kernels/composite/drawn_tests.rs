//! The screen drawn from sheets on a real GPU (drawn.rs, sheet.rs): the
//! sheet against the walk's show of its screens at their own pixels, and
//! the draws against the walk's show through the same camera — GPU
//! against GPU, never a CPU copy of a formula (`kernels/mod.rs` has why).

use super::drawn::DrawStep;
use super::screen::tests::{CANVAS, SCREEN, camera, composite_of, laid, noise};
use super::screen::{Camera, Screen, ShowStep, show_screens};
use super::sheet::{Sheet, SheetRow};
use super::shown::Shown;
use super::tests::{Rig, rig};
use super::{Outline, Paint, WHOLE};
use crate::device::Engine;
use crate::kernels::shared::ResampleMode;
use crate::platform::SURFACE_USES;
use crate::testing::last_error;

/// The page and what a camera sees past it: the world a screen keeps.
const WORLD: [i32; 4] = [-40, -30, CANVAS.0 as i32 + 40, CANVAS.1 as i32 + 30];

/// The whole screen.
const WHOLE_SCREEN: [u32; 4] = [0, 0, SCREEN.0, SCREEN.1];

/// A screen of `seed`'s noise over the page — see-through and opaque
/// pixels both —, composed whole.
fn screen_of(seed: u32) -> Screen {
    let Rig { engine, composite } = rig();
    let (pages, set, _) = composite_of(noise(seed), CANVAS);
    let mut screen = Screen::new(WORLD, 1.0).expect("screen");
    screen.compose(engine, composite, &laid(&pages, &set), WORLD, composite.widest()).expect("compose");
    screen
}

/// A screen of a picture smooth at every scale — a filter's weights part
/// it by little where noise parts by its whole range —, see-through in
/// part, composed whole.
fn smooth_screen() -> Screen {
    let Rig { engine, composite } = rig();
    let wave = |x: i32, y: i32, k: f64| {
        let (x, y) = (f64::from(x) / k, f64::from(y) / (k * 1.3));
        (x.sin() * y.cos() * 127.0 + 128.0) as u32
    };
    let pixel = move |x, y| {
        wave(x, y, 9.0) | wave(x, y, 13.0) << 8 | wave(x, y, 17.0) << 16 | wave(x, y, 23.0).max(64) << 24
    };
    let (pages, set, _) = composite_of(pixel, CANVAS);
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
fn target(engine: &Engine, (width, height): (u32, u32)) -> wgpu::Texture {
    engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("a screen drawn"),
        size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: SURFACE_USES | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
    })
}

/// Level `level` of `texture`, read back.
fn level_of(engine: &Engine, texture: &wgpu::Texture, level: u32) -> Vec<u8> {
    let (width, height) = ((texture.width() >> level).max(1), (texture.height() >> level).max(1));
    let copy = target(engine, (width, height));
    let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
    encoder.copy_texture_to_texture(
        wgpu::TexelCopyTextureInfo {
            texture,
            mip_level: level,
            origin: wgpu::Origin3d::ZERO,
            aspect: wgpu::TextureAspect::All,
        },
        copy.as_image_copy(),
        wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
    );
    engine.queue.submit([encoder.finish()]);
    engine.read_texture(&copy).expect("read the level back")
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
fn boxed([left, top, right, bottom]: [i32; 4]) -> Outline {
    let [left, top, right, bottom] = [left, top, right, bottom].map(|edge| edge * 256);
    Outline::new([[left, top], [right, top], [right, bottom], [left, bottom]]).expect("convex")
}

/// The app's checker under a plane that shows nothing.
const CHECKER: Paint = Paint::Checker { light: 0xffff_ffff, dark: 0xffcc_cccc, cell: 8 * 256, origin: [0, 0] };

// A sheet holds its screens composited at their own pixels: the walk's
// show of the same rows through no camera but the sheet's place, texel for
// texel, premultiplied as a surface holds them.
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
    assert!(level_of(engine, sheet.texture(), 0) == shown);
}

// A sheet laid again over the pixels its screen changed is the sheet laid
// whole anew, at its own pixels and at every halving — what it kept
// elsewhere is still what its screens show there.
#[test]
fn a_sheet_laid_again_where_its_screen_changed_is_the_sheet_laid_whole() {
    let Rig { engine, composite } = rig();
    let budget = composite.widest();
    let rows = [SheetRow { screen: 0, opacity: WHOLE }];
    let mut screen = screen_of(3);
    let sheet = sheet_of(&[&screen], &rows);
    sheet.halved_now(engine);
    let before = level_of(engine, sheet.texture(), 0);
    // A plan that differs from the one laid inside `changed` alone, as a
    // compose is told where its plan changed.
    let changed = [101, 63, 299, 187];
    let (first, other) = (noise(3), noise(7));
    let inside = |x: i32, y: i32| changed[0] <= x && x < changed[2] && changed[1] <= y && y < changed[3];
    let (pages, set, _) = composite_of(|x, y| if inside(x, y) { other(x, y) } else { first(x, y) }, CANVAS);
    screen.compose(engine, composite, &laid(&pages, &set), changed, budget).expect("compose");
    sheet.laid(engine, composite, &[&screen], &rows, changed, budget).expect("lay");
    sheet.halved_now(engine);
    let anew = sheet_of(&[&screen], &rows);
    anew.halved_now(engine);
    assert!(level_of(engine, sheet.texture(), 0) != before, "the premise: it changed");
    let levels = sheet.texture().mip_level_count();
    assert_eq!(levels, 5, "the premise: halvings down to 1/16");
    for level in 0..levels {
        let (kept, whole) = (level_of(engine, sheet.texture(), level), level_of(engine, anew.texture(), level));
        assert!(kept == whole, "level {level}");
    }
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
                DrawStep::Sheet { sheet: 0, camera, opacity },
            ];
            let (walked, drawn) = (walked(&[&screen], &walk, WHOLE_SCREEN), drawn(&[&sheet], &draw, WHOLE_SCREEN));
            let (most, past, mean) = apart(&walked, &drawn, 1);
            eprintln!("{:?} at {opacity}: most {most}, past 1 {past}, mean {mean:.4}", camera.inverse);
            assert!(past == 0, "{:?} at {opacity}: most {most}, {past} channels past 1", camera.inverse);
        }
    }
}

// A buffer opened, laid on, cut to an outline and closed at an opacity is
// the walk's, to a rounding a draw — the stack an O.L shows a cut by.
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
    ];
    let draw = [
        DrawStep::Quad { paint: CHECKER, outline: ground },
        DrawStep::Sheet { sheet: 0, camera, opacity: WHOLE },
        DrawStep::Open,
        DrawStep::Sheet { sheet: 1, camera, opacity: 50000 },
        DrawStep::Quad { paint: Paint::Colour(0x8030_60c0), outline: ink },
        DrawStep::Within { outline: cut },
        DrawStep::Close { opacity: 30000 },
    ];
    let sheets = [&sheets[0], &sheets[1]];
    let (walked, drawn) = (walked(&[&one, &two], &walk, WHOLE_SCREEN), drawn(&sheets, &draw, WHOLE_SCREEN));
    let (most, past, mean) = apart(&walked, &drawn, 2);
    eprintln!("a buffer: most {most}, past 2 {past}, mean {mean:.4}");
    assert!(past == 0, "most {most}, {past} channels past 2");
}

// Under 100% the sampler reads between texels, and under 50% between
// halvings, where the walk takes R1's tent: over a picture smooth at every
// scale the screen is the walk's to what a filter's weights part by.
#[test]
fn a_screen_drawn_under_100_percent_is_the_walk_s_to_a_filter() {
    let screen = smooth_screen();
    let sheet = sheet_of(&[&screen], &[SheetRow { screen: 0, opacity: WHOLE }]);
    let turned = (20f64.to_radians().cos(), 20f64.to_radians().sin());
    let under = [
        (ResampleMode::Bilinear, camera(0.75, (1.0, 0.0), (-20.0, -10.0))),
        (ResampleMode::Bilinear, camera(0.6, turned, (10.0, -30.0))),
        (ResampleMode::Blend, camera(0.4, (1.0, 0.0), (-3.0, -2.0))),
        (ResampleMode::Blend, camera(0.25, (1.0, 0.0), (0.0, 0.0))),
        (ResampleMode::Blend, camera(0.1, turned, (8.0, 4.0))),
    ];
    for (mode, camera) in under {
        let camera = Camera { mode, ..camera };
        let walk = [ShowStep::Screen { screen: 0, camera, opacity: WHOLE }];
        let draw = [DrawStep::Sheet { sheet: 0, camera, opacity: WHOLE }];
        let (walked, drawn) = (walked(&[&screen], &walk, WHOLE_SCREEN), drawn(&[&sheet], &draw, WHOLE_SCREEN));
        let (most, past, mean) = apart(&walked, &drawn, 16);
        eprintln!("{mode:?} {:?}: most {most}, past 16 {past}, mean {mean:.4}", camera.inverse);
        assert!(mean < 4.0, "{mode:?} {:?}: mean {mean}", camera.inverse);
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
        DrawStep::Sheet { sheet: 0, camera, opacity: WHOLE },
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
        (vec![DrawStep::Sheet { sheet: 1, camera, opacity: WHOLE }], "sheet 1 of 1"),
    ];
    for (steps, why) in refused {
        assert!(composite.drawn.draw(engine, &[&sheet], &steps, &texture, WHOLE_SCREEN).is_none(), "{why}");
        assert!(last_error().contains(why), "{why}: {}", last_error());
    }
}

/// `steps` of `screens` shown through a view's sheets `shown` onto a screen
/// holding nothing before, read back.
fn shown_through(shown: &mut Shown, screens: &[&Screen], steps: &[ShowStep]) -> Vec<u8> {
    let Rig { engine, composite } = rig();
    let texture = target(engine, SCREEN);
    shown.show(engine, composite, screens, steps, &texture, WHOLE_SCREEN, composite.widest()).expect("show");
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
    // Through two cameras, two sheets.
    let other = Camera { mode: ResampleMode::Nearest, ..camera(1.0, (1.0, 0.0), (-40.0, -20.0)) };
    let apart = [steps[0], steps[1], ShowStep::Screen { screen: 1, camera: other, opacity: WHOLE }];
    let _ = shown_through(&mut kept, &[&screen, &tags], &apart);
    assert_eq!(kept.bytes(), 2 * one);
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
