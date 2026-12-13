//! The frame grid's C ABI on a real GPU, checked by hand: a tile drawn
//! through it holds what its stream says, its letters read from the words
//! where their places put them, a batch draws each of its tiles and sounds
//! as it would alone, and what it cannot make or draw is refused with why
//! — told by the batch's own word and its caller's next done, the batch
//! handed the engine's thread unwaited (`gpu_engine_grid_flush`).

use std::time::Duration;

use super::*;
use crate::kernels::pool::folded_tests::{numbered, told, told_within};
use crate::kernels::timeline::grid::ATLAS_SIDE;
use crate::kernels::timeline::wave::abi::{
    gpu_engine_wave_free, gpu_engine_wave_new, gpu_engine_wave_peaks_free, gpu_engine_wave_peaks_new,
};
use crate::testing::{done_here, first_engine, last_error};

const FILL_RECT: i32 = 1;
const GLYPH: i32 = 4;

/// The count of an atlas started over the tests' batches place their
/// letters under, but where a test starts one over itself.
const LETTERS: u64 = 1;

/// As long as a batch's word is waited for before its test fails.
const LONG: Duration = Duration::from_secs(120);

/// An RGBA word, as the grids pack one.
fn rgba(r: u32, g: u32, b: u32, a: u32) -> i32 {
    (r | g << 8 | b << 16 | a << 24) as i32
}

/// Pictures of `sizes` handed out through the ABI, all on one call.
fn pictures(sizes: &[(u32, u32)]) -> Vec<*mut GridPicture> {
    let words: Vec<u32> = sizes.iter().flat_map(|&(width, height)| [width, height]).collect();
    let mut made = vec![std::ptr::null_mut(); sizes.len()];
    // SAFETY: the engine is live, and each holds its count.
    unsafe { gpu_engine_grid_pictures_new(first_engine(), words.as_ptr(), sizes.len(), made.as_mut_ptr()) };
    made
}

/// A `width` × `height` tile handed out through the ABI.
fn picture(width: u32, height: u32) -> *mut GridPicture {
    pictures(&[(width, height)])[0]
}

/// A grid's pass and a sound's, through the ABI.
fn passes() -> (*mut GridPass, *mut Held<WaveTile>) {
    let engine = first_engine();
    // SAFETY: the engine is live.
    unsafe { (gpu_engine_grid_new(engine), gpu_engine_wave_new(engine)) }
}

/// Lets go of `passes` ([`passes`]).
fn let_go_of((grid, wave): (*mut GridPass, *mut Held<WaveTile>)) {
    // SAFETY: each came from its new, let go of once.
    unsafe {
        gpu_engine_grid_free(grid);
        gpu_engine_wave_free(wave);
    }
}

/// Letters to put: where, and their bytes.
type Letters<'a> = &'a [([u32; 4], &'a [u8])];

/// Sounds to lay: over which tile, what, and its view's eleven words.
type Sounds<'a> = &'a [(*mut GridPicture, *mut WavePeaks, [i32; 11])];

/// `letters` put, each of `streams` drawn into its tile and each of
/// `sounds` laid over its own by `passes` in one batch through the ABI,
/// under the atlas started over `under` times: whether it drew, as its
/// body told it — and, where it did not, why: the next done of this
/// thread's, as this thread's last error.
fn batch_under(
    under: u64,
    passes: (*mut GridPass, *mut Held<WaveTile>),
    letters: Letters,
    streams: &[(*mut GridPicture, &[i32])],
    sounds: Sounds,
) -> bool {
    let puts: Vec<u32> = letters.iter().flat_map(|(at, _)| *at).collect();
    let bytes: Vec<u8> = letters.iter().flat_map(|(_, bytes)| bytes.iter().copied()).collect();
    let tiles: Vec<*const GridPicture> = streams.iter().map(|(tile, _)| tile.cast_const()).collect();
    let ops: Vec<i32> = streams.iter().flat_map(|(_, ops)| ops.iter().copied()).collect();
    let ends: Vec<u32> = streams
        .iter()
        .scan(0, |end, (_, ops)| {
            *end += ops.len() as u32;
            Some(*end)
        })
        .collect();
    let waved: Vec<*const GridPicture> = sounds.iter().map(|(tile, ..)| tile.cast_const()).collect();
    let peaks: Vec<*const WavePeaks> = sounds.iter().map(|(_, peaks, _)| peaks.cast_const()).collect();
    let views: Vec<i32> = sounds.iter().flat_map(|(.., view)| *view).collect();
    let number = numbered();
    // SAFETY: every pointer is live and holds what it is said to.
    let handed = unsafe {
        gpu_engine_grid_flush(
            passes.0,
            passes.1,
            first_engine(),
            puts.as_ptr(),
            letters.len(),
            bytes.as_ptr(),
            tiles.as_ptr(),
            ends.as_ptr(),
            tiles.len(),
            ops.as_ptr(),
            waved.as_ptr(),
            peaks.as_ptr(),
            views.as_ptr(),
            sounds.len(),
            under,
            Listener::of(told),
            number,
        )
    };
    if !handed {
        return false;
    }
    let drew = told_within(number, LONG).expect("a batch handed over is told");
    if !drew {
        let why = done_here(first_engine()).expect_err("a batch that drew nothing fails the next done");
        crate::fail::<()>(why);
    }
    drew
}

/// [`batch_under`] the tests' letters.
fn batch(
    passes: (*mut GridPass, *mut Held<WaveTile>),
    letters: Letters,
    streams: &[(*mut GridPicture, &[i32])],
    sounds: Sounds,
) -> bool {
    batch_under(LETTERS, passes, letters, streams, sounds)
}

/// [`batch`], of no sound.
fn flushed(
    passes: (*mut GridPass, *mut Held<WaveTile>),
    letters: Letters,
    streams: &[(*mut GridPicture, &[i32])],
) -> bool {
    batch(passes, letters, streams, &[])
}

/// `picture`'s bytes read through the ABI, `size` of them.
fn read(picture: *mut GridPicture, (width, height): (u32, u32)) -> Vec<u8> {
    let mut bytes = vec![0; (width * height * 4) as usize];
    // SAFETY: it came from its new, and `bytes` holds its length.
    let read = unsafe { gpu_engine_grid_picture_read(first_engine(), picture, bytes.as_mut_ptr(), bytes.len()) };
    assert!(read, "{}", last_error());
    bytes
}

/// `ops` drawn into a fresh `size` tile through the ABI by a pass whose
/// atlas holds `letters`: whether it drew, and the tile's bytes.
fn drawn(size: (u32, u32), ops: &[i32], letters: Letters) -> (bool, Vec<u8>) {
    let passes = passes();
    let tile = picture(size.0, size.1);
    assert!(!tile.is_null(), "{}", last_error());
    let ok = flushed(passes, letters, &[(tile, ops)]);
    let bytes = read(tile, size);
    // SAFETY: it came from its new, let go of once.
    unsafe { gpu_engine_grid_picture_free(tile) };
    let_go_of(passes);
    (ok, bytes)
}

/// The pixel at (x, y) of a tile `width` across.
fn at(bytes: &[u8], width: u32, x: u32, y: u32) -> [u8; 4] {
    let i = ((y * width + x) * 4) as usize;
    [bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]]
}

// A tile of no side, or past what the device makes, is handed out all the
// same — the call waits for no turn of the engine's thread — and the batch
// that draws it draws nothing and says why; one beside it on the same call
// is made.
#[test]
fn a_tile_of_no_side_or_past_the_device_is_refused_with_why_by_the_batch_that_draws_it() {
    let most = first_engine().device().limits().max_texture_dimension_2d;
    for (width, height) in [(0, 4), (4, 0), (most + 1, 4), (4, most + 1)] {
        let passes = passes();
        let made = pictures(&[(4, 4), (width, height)]);
        assert!(made.iter().all(|picture| !picture.is_null()), "handed out at once");
        assert!(!flushed(passes, &[], &[(made[1], &[])]), "{width} × {height}");
        assert!(last_error().contains(&format!("a grid tile {width} × {height}")), "{}", last_error());
        assert_eq!(read(made[0], (4, 4)), vec![0; 64], "the one beside it, made clear");
        // SAFETY: each came from its new, let go of once.
        unsafe { made.into_iter().for_each(|picture| gpu_engine_grid_picture_free(picture)) };
        let_go_of(passes);
    }
    let passes = passes();
    // SAFETY: the pass is live.
    assert_eq!(unsafe { gpu_engine_grid_most_side(passes.0) }, most, "what a caller asks within");
    let largest = pictures(&[(most, 1), (1, most)]);
    let streams = [(largest[0], &[][..]), (largest[1], &[][..])];
    assert!(flushed(passes, &[], &streams), "as large as the device makes: {}", last_error());
    // SAFETY: each came from its new.
    unsafe { largest.into_iter().for_each(|picture| gpu_engine_grid_picture_free(picture)) };
    let_go_of(passes);
    assert!(pictures(&[]).is_empty(), "a call for none");
}

#[test]
fn a_stream_drawn_through_the_abi_is_over_clear() {
    let red = rgba(255, 0, 0, 255);
    let (ok, bytes) = drawn((4, 3), &[FILL_RECT, 1, 1, 2, 1, red], &[]);
    assert!(ok, "{}", last_error());
    assert_eq!(at(&bytes, 4, 1, 1), [255, 0, 0, 255]);
    assert_eq!(at(&bytes, 4, 2, 1), [255, 0, 0, 255]);
    for (x, y) in [(0, 0), (0, 1), (3, 1), (1, 2), (3, 2)] {
        assert_eq!(at(&bytes, 4, x, y), [0; 4], "({x}, {y})");
    }
}

// A read copies as many bytes as it is handed room for, and no more.
#[test]
fn a_tile_read_through_the_abi_fills_the_room_it_is_handed() {
    let engine = first_engine();
    let passes = passes();
    let tile = picture(2, 1);
    assert!(flushed(passes, &[], &[(tile, &[FILL_RECT, 0, 0, 2, 1, rgba(255, 0, 0, 255)])]));
    let mut bytes = [7; 8];
    // SAFETY: as above; `bytes` holds 8, and the read is handed 4.
    assert!(unsafe { gpu_engine_grid_picture_read(engine, tile, bytes.as_mut_ptr(), 4) }, "{}", last_error());
    assert_eq!(bytes, [255, 0, 0, 255, 7, 7, 7, 7]);
    // SAFETY: it came from its new, let go of once.
    unsafe { gpu_engine_grid_picture_free(tile) };
    let_go_of(passes);
}

// Two words put apart, the second below and right of the first: each
// letter reads the atlas where its op says. Opaque white scaled by a
// coverage c over clear is white at c, stored straight.
#[test]
fn a_letter_reads_the_atlas_where_its_op_says() {
    // [255, 128] at (0, 0), [64] over [32] at (2, 1).
    let letters: Letters = &[([0, 0, 2, 1], &[255, 128]), ([2, 1, 1, 2], &[64, 32])];
    let white = rgba(255, 255, 255, 255);
    let ops = [[GLYPH, 0, 0, 0, 0, 2, 1, white], [GLYPH, 3, 0, 2, 1, 1, 2, white]].concat();
    let (ok, bytes) = drawn((4, 2), &ops, letters);
    assert!(ok, "{}", last_error());
    assert_eq!(at(&bytes, 4, 0, 0), [255; 4]);
    assert_eq!(at(&bytes, 4, 1, 0), [255, 255, 255, 128]);
    assert_eq!(at(&bytes, 4, 3, 0), [255, 255, 255, 64]);
    assert_eq!(at(&bytes, 4, 3, 1), [255, 255, 255, 32]);
    // What lies between the words in the atlas is nothing.
    let (_, between) = drawn((2, 2), &[GLYPH, 0, 0, 0, 1, 2, 1, white], letters);
    assert_eq!(at(&between, 2, 0, 0), [0; 4]);
    assert_eq!(at(&between, 2, 1, 0), [0; 4]);
}

#[test]
fn a_stream_the_pass_refuses_draws_nothing_and_says_why() {
    let white = rgba(255, 255, 255, 255);
    let (ok, bytes) = drawn((2, 2), &[GLYPH, 0, 0, 0, 0, 1, 1, white], &[]);
    assert!(!ok);
    assert!(last_error().contains("tile 0: ") && last_error().contains("has no atlas"), "{}", last_error());
    assert!(bytes.iter().all(|&byte| byte == 0));
}

/// The `size` pixels of `ops` from `at` drawn on the CPU through the ABI
/// with `rim` clear pixels round them, into `capacity` bytes of 7s: whether
/// it drew, and the bytes.
fn drawn_on_cpu_rimmed(
    (x, y): (i32, i32),
    (width, height): (u32, u32),
    rim: u32,
    ops: &[i32],
    capacity: usize,
) -> (bool, Vec<u8>) {
    let mut bytes = vec![7; capacity];
    // SAFETY: `ops` holds its length and `bytes` its capacity.
    let ok = unsafe {
        gpu_engine_grid_cpu_draw(x, y, width, height, rim, ops.as_ptr(), ops.len(), bytes.as_mut_ptr(), capacity)
    };
    (ok, bytes)
}

/// [`drawn_on_cpu_rimmed`] with no rim.
fn drawn_on_cpu_at(at: (i32, i32), size: (u32, u32), ops: &[i32], capacity: usize) -> (bool, Vec<u8>) {
    drawn_on_cpu_rimmed(at, size, 0, ops, capacity)
}

/// [`drawn_on_cpu_at`] from the stream's first pixel.
fn drawn_on_cpu(size: (u32, u32), ops: &[i32], capacity: usize) -> (bool, Vec<u8>) {
    drawn_on_cpu_at((0, 0), size, ops, capacity)
}

// A paper's rounded box at a fractional place, a ring left open on one side
// and a grip on it, each half seen: what the CPU draws through the ABI is
// what the pass draws, byte for byte (the random tiles of cpu_tests.rs hold
// the raster itself to the pass).
#[test]
fn a_stream_drawn_on_the_cpu_through_the_abi_is_the_passs() {
    let ops = [
        &[5, 77, 140, 2900, 2100, 1536, 15, rgba(240, 236, 220, 255)][..],
        &[6, -300, 90, 2400, 1800, 1024, 15, 384, 4, rgba(90, 90, 90, 200)],
        &[7, 1500, 900, 1800, 1300, 1536, 256, 2, rgba(0, 0, 0, 97)],
    ]
    .concat();
    let size = (12, 9);
    let (ok, pass) = drawn(size, &ops, &[]);
    assert!(ok, "{}", last_error());
    let (ok, cpu) = drawn_on_cpu(size, &ops, 12 * 9 * 4);
    assert!(ok, "{}", last_error());
    assert_eq!(cpu, pass);
    assert!(cpu.chunks(4).any(|pixel| pixel[3] != 0 && pixel[3] != 255), "an edge is drawn");
    // A window from anywhere — inside the tile, past its edges either way
    // — is those pixels of a wider one: a pixel's ops are its own place's.
    let (ok, wide) = drawn_on_cpu_at((-4, -4), (20, 17), &ops, 20 * 17 * 4);
    assert!(ok, "{}", last_error());
    assert!(at(&wide, 20, 3, 6)[3] != 0, "the ring reaches past the tile's left");
    for (x, y, width, height) in [(3, 2, 5, 4), (-2, -1, 6, 5), (9, 6, 6, 6), (0, 0, 12, 9)] {
        let (ok, window) = drawn_on_cpu_at((x, y), (width, height), &ops, (width * height * 4) as usize);
        assert!(ok, "{}", last_error());
        for row in 0..height {
            for column in 0..width {
                let (px, py) = ((x + 4) as u32 + column, (y + 4) as u32 + row);
                let i = ((row * width + column) * 4) as usize;
                assert_eq!(window[i..i + 4], at(&wide, 20, px, py), "({px}, {py}) of the window from ({x}, {y})");
            }
        }
    }
}

// The stand-in's rim (the app's `paintTimelineGridShapes`): drawn into the
// caller's bytes with clear pixels round it, the picture is the one drawn
// with none, each row where the rim puts it — and the rim is cleared over
// whatever the bytes held.
#[test]
fn a_picture_drawn_with_a_rim_is_its_bare_one_inside_clear_pixels() {
    let ops = [
        &[5, 77, 140, 2900, 2100, 1536, 15, rgba(240, 236, 220, 255)][..],
        &[7, -300, 900, 1800, 1300, 1536, 256, 2, rgba(0, 0, 0, 97)],
    ]
    .concat();
    let (width, height) = (12, 9);
    let (ok, bare) = drawn_on_cpu((width, height), &ops, (width * height * 4) as usize);
    assert!(ok, "{}", last_error());
    assert!(bare.chunks(4).any(|pixel| pixel[3] != 0), "premise: something is drawn");
    for rim in [1, 3] {
        let (rimmed_width, rimmed_height) = (width + 2 * rim, height + 2 * rim);
        let capacity = (rimmed_width * rimmed_height * 4) as usize;
        let (ok, rimmed) = drawn_on_cpu_rimmed((0, 0), (width, height), rim, &ops, capacity);
        assert!(ok, "{}", last_error());
        for y in 0..rimmed_height {
            for x in 0..rimmed_width {
                let inside = (rim..rim + width).contains(&x) && (rim..rim + height).contains(&y);
                let bare_pixel = || at(&bare, width, x - rim, y - rim);
                let want = if inside { bare_pixel() } else { [0; 4] };
                assert_eq!(at(&rimmed, rimmed_width, x, y), want, "({x}, {y}) with a rim of {rim}");
            }
        }
    }
    let (ok, bytes) = drawn_on_cpu_rimmed((0, 0), (2, 2), 1, &[], 16);
    assert!(!ok, "the bare picture's length is not the rimmed one's");
    assert!(last_error().contains("with a rim of 1 is 64 bytes, not 16"), "{}", last_error());
    assert_eq!(bytes, [7; 16]);
}

#[test]
fn what_the_cpu_cannot_draw_writes_nothing_and_says_why() {
    let white = rgba(255, 255, 255, 255);
    let (ok, bytes) = drawn_on_cpu((2, 2), &[GLYPH, 0, 0, 0, 0, 1, 1, white], 16);
    assert!(!ok);
    assert!(last_error().contains("has no atlas"), "{}", last_error());
    assert_eq!(bytes, [7; 16]);
    let (ok, bytes) = drawn_on_cpu((2, 2), &[FILL_RECT, 0, 0, 1, 1, white], 12);
    assert!(!ok);
    assert!(last_error().contains("is 16 bytes, not 12"), "{}", last_error());
    assert_eq!(bytes, [7; 12]);
    let (ok, _) = drawn_on_cpu((1 << 16, 1 << 16), &[], 0);
    assert!(!ok);
    assert!(last_error().contains("past a length"), "{}", last_error());
    let (ok, bytes) = drawn_on_cpu((1, 1), &[], 4);
    assert!(ok, "none over clear: {}", last_error());
    assert_eq!(bytes, [0; 4]);
}

#[test]
fn letters_past_the_atlas_are_refused_with_why() {
    let side = ATLAS_SIDE;
    let (ok, bytes) = drawn((1, 1), &[FILL_RECT, 0, 0, 1, 1, rgba(9, 9, 9, 255)], &[([side, 0, 1, 1], &[255])]);
    assert!(!ok);
    assert!(last_error().contains("past the atlas"), "{}", last_error());
    assert_eq!(bytes, [0; 4], "nothing is drawn of the batch");
    let (ok, _) = drawn((1, 1), &[], &[([side - 1, side - 1, 1, 1], &[255])]);
    assert!(ok, "letters at the atlas's last pixel: {}", last_error());
}

// One batch: two tiles, their letters, and a sound over the second — each
// as it is drawn alone, on one trip and one submit.
#[test]
fn a_batch_through_the_abi_draws_each_tile_and_sound_as_alone() {
    let engine = first_engine();
    let white = rgba(255, 255, 255, 255);
    let letters: Letters = &[([0, 0, 2, 1], &[255, 128])];
    let first: &[i32] = &[GLYPH, 1, 1, 0, 0, 2, 1, white];
    let second: &[i32] = &[FILL_RECT, 0, 0, 6, 2, rgba(40, 80, 120, 255)];
    let peaks: Vec<u16> = (0..16u32).map(|i| (i * 4099 % 65536) as u16 | 0x2000).collect();
    let view = [1, 6, 0, 256, 24, 1, 4, 0, 4 * 256, 65536, 0xff30_a0c8_u32 as i32];
    let draw = |together: bool| -> Vec<Vec<u8>> {
        let passes = passes();
        let made = pictures(&[(4, 3), (6, 4)]);
        // SAFETY: the engine is live, and `peaks` holds its one lane.
        let kept = unsafe { gpu_engine_wave_peaks_new(engine, peaks.as_ptr(), 1, peaks.len()) };
        let streams = [(made[0], first), (made[1], second)];
        let sounds = [(made[1], kept, view)];
        if together {
            assert!(batch(passes, letters, &streams, &sounds), "{}", last_error());
        } else {
            for stream in streams {
                assert!(flushed(passes, letters, &[stream]), "{}", last_error());
            }
            assert!(batch(passes, &[], &[], &sounds), "{}", last_error());
        }
        let read = vec![read(made[0], (4, 3)), read(made[1], (6, 4))];
        // SAFETY: each came from its new, let go of once.
        unsafe {
            made.into_iter().for_each(|picture| gpu_engine_grid_picture_free(picture));
            gpu_engine_wave_peaks_free(kept);
        }
        let_go_of(passes);
        read
    };
    let alone = draw(false);
    assert_eq!(draw(true), alone);
    assert!(alone[0].chunks(4).any(|pixel| pixel[3] > 0), "premise: the letters drew");
    assert!(
        alone[1].chunks(4).any(|pixel| pixel != [40, 80, 120, 255]),
        "premise: the sound drew over the fill"
    );
}

// What the passes keep between batches is counted, and goes when they are
// told to let it go.
#[test]
fn what_a_batch_keeps_is_counted_and_let_go_of() {
    let passes = passes();
    // SAFETY: the passes are live, and no batch is under way.
    let kept = || unsafe { gpu_engine_grid_kept_bytes(passes.0, passes.1) };
    assert_eq!(kept(), 0, "nothing before a batch");
    let tile = picture(2, 2);
    assert!(flushed(passes, &[([0, 0, 1, 1], &[255])], &[(tile, &[FILL_RECT, 0, 0, 1, 1, rgba(1, 2, 3, 255)])]));
    let atlas = u64::from(ATLAS_SIDE) * u64::from(ATLAS_SIDE);
    assert!(kept() > atlas, "the atlas and the plane: {}", kept());
    // SAFETY: every pointer is live.
    unsafe { gpu_engine_grid_let_go_kept(passes.0, passes.1, first_engine()) };
    assert_eq!(kept(), 0);
    // SAFETY: it came from its new, let go of once.
    unsafe { gpu_engine_grid_picture_free(tile) };
    let_go_of(passes);
}

// Through the ABI a box is eight doubles, the tile's part then the
// screen's: the right half of a red-and-green tile laid on the screen's
// top-left pixel is green there, and the rest of the rect — the pixel
// below it among it — is made clear.
#[test]
fn a_tile_laid_through_the_abi_takes_its_part_onto_the_screens() {
    let engine = first_engine();
    let passes = passes();
    let tile = picture(2, 1);
    let ops = [[FILL_RECT, 0, 0, 1, 1, rgba(255, 0, 0, 255)], [FILL_RECT, 1, 0, 1, 1, rgba(0, 255, 0, 255)]].concat();
    assert!(flushed(passes, &[], &[(tile, &ops)]), "{}", last_error());
    let screen = crate::device::storage_texture(engine.device(), 3, 2, wgpu::TextureFormat::Rgba8Unorm);
    // SAFETY: the engine is live.
    let lay = unsafe { gpu_engine_grid_lay_new(engine) };
    let tiles = [tile.cast_const()];
    // What a lay is told by: the next done of this thread's.
    let laid = |rect: [u32; 4], boxes: [f64; 8]| {
        // SAFETY: as above.
        unsafe { gpu_engine_grid_lay(lay, engine, &screen, rect.as_ptr(), tiles.as_ptr(), boxes.as_ptr(), 1) };
        done_here(engine)
    };
    assert_eq!(laid([0, 0, 3, 2], [1.0, 0.0, 2.0, 1.0, 0.0, 0.0, 1.0, 1.0]), Ok(()));
    let bytes = engine.read_texture(&screen).expect("read back");
    let mut want = vec![0; 4 * 6];
    want[..4].copy_from_slice(&[0, 255, 0, 255]);
    assert_eq!(bytes, want);
    let refused = laid([0, 0, 4, 2], [0.0, 0.0, 2.0, 1.0, 0.0, 0.0, 2.0, 1.0]).expect_err("refused");
    assert!(refused.contains("is no rectangle of a 3 × 2 screen"), "{refused}");
    // SAFETY: each came from its new, let go of once.
    unsafe {
        gpu_engine_grid_lay_free(lay);
        gpu_engine_grid_picture_free(tile);
    }
    let_go_of(passes);
}
