//! A surface's texels moved by whole pixels (moved.rs): every texel that
//! stays put where the move takes it, word for word, and those it uncovers
//! left as they were — in bands of rows, down and up alike —, its own
//! texels or another surface's; its buffer a spare, taken again from one
//! move to the next and let go at rest; its pass compiled where the
//! executor an app shows through is made — and another surface's texels
//! one copy where the surface takes copies onto it, no spare taken.

use super::Composite;
use super::moved::staying;
use crate::device::{Engine, gpu_engine_timed, storage_texture};
use crate::kernels::fill::Fill;
use crate::kernels::shared::storage_format;
use crate::platform::{SURFACE_USES, stores};
use crate::testing::{a_device_of_its_own, an_engine_of_its_own, first_engine, parts_told};

/// The formats a surface is made in (`platform::Surface`).
const FORMATS: [wgpu::TextureFormat; 2] = [wgpu::TextureFormat::Rgba8Unorm, wgpu::TextureFormat::Bgra8Unorm];

/// A surface's sides: a row's bytes, 1200, short of a multiple of the
/// copy's alignment, so the copy pads every row.
const SIZE: (u32, u32) = (300, 240);

/// Moves across, down, both, by one texel and by many, and by as many as
/// the surface holds and more — nothing staying.
const BY: [(i32, i32); 12] = [
    (0, 0),
    (1, 0),
    (-1, 0),
    (0, 1),
    (0, -1),
    (13, -6),
    (-64, 65),
    (29, 47),
    (299, 0),
    (0, -239),
    (300, 0),
    (-300, -240),
];

/// A surface of `size` made as the app's are — stored to and copied from,
/// and no more —, every texel a word of its own (the fill's).
fn filled(engine: &Engine, size: (u32, u32), format: wgpu::TextureFormat) -> wgpu::Texture {
    filled_by(engine, size, format, 7)
}

/// [`filled`], by the fill of `seed`: another seed's differs at every
/// texel.
fn filled_by(engine: &Engine, (width, height): (u32, u32), format: wgpu::TextureFormat, seed: u32) -> wgpu::Texture {
    let surface = storage_texture(engine.device(), width, height, format);
    Fill::new(engine).run(engine, &surface, seed).expect("fill");
    surface
}

/// A surface as [`filled`]'s that takes no copy onto it — a device's
/// screen made for what it stores into alone (`platform/android.rs`,
/// `COPIED_ONTO`).
fn filled_not_copied_onto(engine: &Engine, (width, height): (u32, u32), format: wgpu::TextureFormat) -> wgpu::Texture {
    let surface = engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("not copied onto"),
        size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: SURFACE_USES.difference(wgpu::TextureUsages::COPY_DST),
        view_formats: &[],
    });
    Fill::new(engine).run(engine, &surface, 7).expect("fill");
    surface
}

/// `before`, a surface of `width` × `height` read back row after row, as a
/// move by (`dx`, `dy`) leaves it.
fn moved_by(before: &[u8], size: (u32, u32), by: (i32, i32)) -> Vec<u8> {
    moved_onto(before, before, size, by)
}

/// `onto`, a surface of `width` × `height` read back row after row, as the
/// texels of `from` — another as large, read back so — stored on it moved
/// by (`dx`, `dy`) leave it.
fn moved_onto(from: &[u8], onto: &[u8], (width, height): (u32, u32), (dx, dy): (i32, i32)) -> Vec<u8> {
    let (width, height) = (width as i32, height as i32);
    let at = |x: i32, y: i32| ((y * width + x) * 4) as usize;
    let mut after = onto.to_vec();
    for y in 0..height {
        for x in 0..width {
            let (from_x, from_y) = (x - dx, y - dy);
            if (0..width).contains(&from_x) && (0..height).contains(&from_y) {
                after[at(x, y)..at(x, y) + 4].copy_from_slice(&from[at(from_x, from_y)..at(from_x, from_y) + 4]);
            }
        }
    }
    after
}

/// Every move of [`BY`] on a filled surface of [`SIZE`] in each format
/// `engine` stores to leaves it as [`moved_by`] does.
fn every_move_on(engine: &Engine) {
    assert!(stores(engine, wgpu::TextureFormat::Rgba8Unorm), "the premise: a surface to move on");
    for format in FORMATS.into_iter().filter(|&format| stores(engine, format)) {
        let composite = Composite::showing(engine, Some(format)).expect("the executor");
        for by in BY {
            let surface = filled(engine, SIZE, format);
            let before = engine.read_texture(&surface).expect("read before");
            composite.moved(engine, &surface, &surface, by).expect("the move");
            let after = engine.read_texture(&surface).expect("read after");
            assert!(after == moved_by(&before, SIZE, by), "{format:?} moved by {by:?}");
        }
    }
}

/// Every move of [`BY`] of one filled surface's texels onto another filled
/// otherwise, in each format `engine` stores to, leaves the one stored
/// onto — made by `onto_of` — as [`moved_onto`] does, and the one read
/// as it was.
fn every_move_from_another_on(
    engine: &Engine,
    onto_of: impl Fn(&Engine, (u32, u32), wgpu::TextureFormat) -> wgpu::Texture,
) {
    assert!(stores(engine, wgpu::TextureFormat::Rgba8Unorm), "the premise: a surface to move on");
    for format in FORMATS.into_iter().filter(|&format| stores(engine, format)) {
        let composite = Composite::showing(engine, Some(format)).expect("the executor");
        for by in BY {
            let from = filled_by(engine, SIZE, format, 11);
            let onto = onto_of(engine, SIZE, format);
            let (read, before) =
                (engine.read_texture(&from).expect("read"), engine.read_texture(&onto).expect("read before"));
            assert!(read != before, "the premise: two surfaces that differ");
            composite.moved(engine, &from, &onto, by).expect("the move");
            let after = engine.read_texture(&onto).expect("read after");
            assert!(after == moved_onto(&read, &before, SIZE, by), "{format:?} moved from another by {by:?}");
            assert!(engine.read_texture(&from).expect("read again") == read, "{format:?}: the one read, by {by:?}");
        }
    }
}

// A move is a hand at work, as a compose is: what is compiled apart for no
// plan now waits for the next rest (device.rs, `Apart`).
#[test]
fn a_move_is_a_hand_at_work() {
    let engine = an_engine_of_its_own();
    let format = wgpu::TextureFormat::Rgba8Unorm;
    let composite = Composite::showing(&engine, Some(format)).expect("the executor");
    let surface = filled(&engine, SIZE, format);
    engine.apart.rests(&engine);
    assert!(engine.apart.resting(), "⛔premise: the hand rests");
    composite.moved(&engine, &surface, &surface, (1, 0)).expect("the move");
    assert!(!engine.apart.resting(), "a move puts it to work");
    engine.apart.rests(&engine);
    let from = filled_by(&engine, SIZE, format, 11);
    composite.moved(&engine, &from, &surface, (1, 0)).expect("the copy");
    assert!(!engine.apart.resting(), "a move from another, one copy, puts it to work");
}

#[test]
fn a_move_puts_every_texel_that_stays_where_it_goes_word_for_word() {
    every_move_on(first_engine());
}

// The frame before's texels, stored onto the surface drawn on: what a
// screen whose camera changed holds on the surface it drew on last, and on
// no other (the head of moved.rs).
#[test]
fn a_move_from_another_surface_stores_its_texels_moved_and_leaves_it_as_it_was() {
    every_move_from_another_on(first_engine(), filled);
}

// One copy, texture to texture, where the surface takes copies onto it:
// no band's buffer made, none taken (moved.rs's 🚨FROM ANOTHER SURFACE).
// On a device of the test's own, whose spares are no other test's.
#[test]
fn a_move_from_another_surface_is_one_copy_and_takes_no_spare() {
    let engine = an_engine_of_its_own();
    let format = wgpu::TextureFormat::Rgba8Unorm;
    let composite = Composite::showing(&engine, Some(format)).expect("the executor");
    let (from, onto) = (filled_by(&engine, SIZE, format, 11), filled(&engine, SIZE, format));
    let before = engine.spares.made();
    composite.moved(&engine, &from, &onto, (5, -3)).expect("the move");
    assert_eq!(engine.spares.made(), before, "no spare made");
    let surface = filled_not_copied_onto(&engine, SIZE, format);
    composite.moved(&engine, &from, &surface, (5, -3)).expect("the move");
    assert_eq!(engine.spares.made(), before + 1, "⛔CONTROL: one taking no copy onto it moves through a spare");
}

// A surface that takes no copy onto it moves another's texels as its own,
// in bands: none of them stores where another reads, the two surfaces
// being two.
#[test]
fn a_move_from_another_surface_onto_one_taking_no_copy_is_the_move_whole_in_bands() {
    let turn = a_device_of_its_own();
    every_move_from_another_on(&turn.engine_binding(1 << 16), filled_not_copied_onto);
}

// A surface of another size or format holds no frame of this screen's: by
// name, nothing stored.
#[test]
fn a_move_from_a_surface_unlike_the_one_stored_onto_is_refused_by_name() {
    let engine = first_engine();
    let format = wgpu::TextureFormat::Rgba8Unorm;
    let composite = Composite::showing(engine, Some(format)).expect("the executor");
    let onto = filled(engine, SIZE, format);
    let before = engine.read_texture(&onto).expect("read before");
    let smaller = filled_by(engine, (SIZE.0 - 4, SIZE.1), format, 11);
    assert_eq!(composite.moved(engine, &smaller, &onto, (0, 0)), None, "one of another size");
    assert!(crate::last_error().contains("are moved onto one of"), "{}", crate::last_error());
    assert!(engine.read_texture(&onto).expect("read after") == before, "nothing stored");
}

// A binding of 64 KiB holds 51 rows of [`SIZE`]'s padded 1280 bytes: a
// move down or up of 60 rows copies out 180, in four bands, each stored
// onto rows a band after it would read were they the other way about.
#[test]
fn a_move_in_bands_stores_each_band_where_no_band_after_it_reads() {
    let turn = a_device_of_its_own();
    let engine = turn.engine_binding(1 << 16);
    let row = u64::from(SIZE.0 * 4).next_multiple_of(u64::from(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT));
    assert!(row * u64::from(SIZE.1 - 65) > 1 << 17, "the premise: a move of BY's in more than two bands");
    every_move_on(&engine);
}

// The buffer a move copies through is one of the engine's spares: kept
// for the next move while a hand is at work, none kept once it rests —
// one made told as a part of the move, where the move asked (spares.rs,
// `Spares::of`). On a device of the test's own, whose spares are no other
// test's.
#[test]
fn a_move_copies_through_a_spare_taken_again_and_let_go_at_rest() {
    let engine = an_engine_of_its_own();
    let composite = Composite::showing(&engine, Some(wgpu::TextureFormat::Rgba8Unorm)).expect("the executor");
    let surface = filled(&engine, SIZE, wgpu::TextureFormat::Rgba8Unorm);
    // SAFETY: the engine is live through every call.
    unsafe { gpu_engine_timed(&engine, true) };
    let before = engine.spares.made();
    composite.moved(&engine, &surface, &surface, (5, -3)).expect("the move");
    assert_eq!(engine.spares.made(), before + 1, "the premise: the move made its buffer");
    let made = parts_told(&engine, "");
    assert_eq!(made.len(), 1, "{made:?}");
    assert!(made[0].contains("composite/moved.rs:"), "told where the move asked: {made:?}");
    composite.moved(&engine, &surface, &surface, (-2, 7)).expect("the next move");
    assert_eq!(engine.spares.made(), before + 1, "taken again");
    assert_eq!(parts_told(&engine, ""), Vec::<String>::new(), "one taken again is no part");
    assert!(engine.spares.bytes() > 0, "kept while a hand is at work");
    engine.spares.rest();
    assert_eq!(engine.spares.bytes(), 0, "none at rest");
}

// An executor an app shows through has the move of its surface's format
// compiled as it is made (`Composite::showing`); one made to show nothing
// has none.
#[test]
fn an_executor_opened_to_show_has_its_move() {
    let engine = first_engine();
    for format in FORMATS {
        let composite = Composite::showing(engine, Some(format)).expect("the executor");
        let shown = storage_format(format).filter(|_| stores(engine, format));
        if let Some(token) = shown {
            assert!(composite.moves.cell(Some(token)).get().is_some(), "{format:?}'s");
        }
        assert_eq!(composite.moves.outputs(), shown.map_or(vec![], |token| vec![Some(token)]), "no other ({format:?})");
    }
    let none = Composite::new(engine).expect("the executor");
    assert!(none.moves.outputs().is_empty(), "none made to show nothing");
}

// What a move copies and stores of a side is what stays on it — nothing
// the move takes past an edge. No pixel shows it: a store past a
// surface's edge is the driver's to drop (WGSL's textureStore), so the
// law is read off its function.
#[test]
fn what_stays_of_a_side_is_what_the_move_keeps_on_it() {
    let side = SIZE.0;
    assert_eq!(staying(0, side), Some((0, 300)));
    assert_eq!(staying(13, side), Some((0, 287)));
    assert_eq!(staying(-13, side), Some((13, 300)));
    assert_eq!(staying(299, side), Some((0, 1)));
    assert_eq!(staying(-299, side), Some((299, 300)));
    assert_eq!(staying(300, side), None);
    assert_eq!(staying(-301, side), None);
}

// ⚠️By its text, for what no pixel here shows: a draw after the move
// stores over texels it moved, through a write-only binding as the move
// does, and two such uses of a texture get no barrier of wgpu's own
// (`land_storage_writes`'s 🚨) — once, after every band, before the work
// is submitted.
#[test]
fn a_move_lands_its_stores_before_what_is_drawn_after_it() {
    let source = include_str!("moved.rs").replace("\r\n", "\n");
    let block = "        land_storage_writes(&mut encoder, surface);\n        \
                 engine.queue.submit([encoder.finish()]);";
    assert!(source.contains(block));
    assert_eq!(source.matches("land_storage_writes(&mut encoder").count(), 1, "once");
}
