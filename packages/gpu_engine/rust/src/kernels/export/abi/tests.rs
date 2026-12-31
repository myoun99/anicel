//! The export's C ABI on a real GPU: each call puts what its pass puts run
//! in Rust, its readout holds the bytes its writer takes, the rows copy
//! reads them where it is asked, and what is refused says why.

use std::sync::OnceLock;

use super::*;
use crate::kernels::export::tests::{Rig, frame, mixed, put_in, rig};
use crate::kernels::fill::{gpu_engine_fill_free, gpu_engine_fill_new, gpu_engine_fill_run};
use crate::platform::{gpu_engine_surface_free, gpu_engine_surface_of_a_shot};
use crate::testing::{first_engine, last_error};

/// 37 x 21: no side a tile's or a word's, so a width put for a height, or
/// a pixel's bytes for a row's, reads other pixels.
const WIDTH: u32 = 37;
const HEIGHT: u32 = 21;

/// One export for every test here, as the app keeps one — and as long:
/// never let go of.
fn export() -> &'static Export {
    static EXPORT: OnceLock<usize> = OnceLock::new();
    // SAFETY: the engine is live.
    let made = *EXPORT.get_or_init(|| unsafe { gpu_engine_export_new(first_engine()) } as usize);
    // SAFETY: the export made above, live for the whole process.
    unsafe { &*(made as *const Export) }
}

/// `frame` as the ABI hands one out, let go of by nothing: what a body
/// handed over reads is live as long as the process.
fn handed(frame: Shown) -> &'static ToCome<Shown> {
    let to_come = ToCome { made: OnceLock::from(frame), refused: OnceLock::new() };
    Box::leak(Box::new(to_come))
}

/// A frame shown of a picture of any colours and alphas.
fn ran() -> &'static ToCome<Shown> {
    handed(frame(WIDTH, HEIGHT, mixed(11)))
}

/// A frame of `ground` alone, as the ABI hands one out.
///
/// # Safety
/// Both are live, `export` on `engine`.
pub(super) unsafe fn ground(
    export: *const Export,
    engine: &Engine,
    width: u32,
    height: u32,
    ground: u32,
) -> *mut ToCome<Shown> {
    let none = (std::ptr::null(), std::ptr::null());
    // SAFETY: see the function's contract; none is laid.
    unsafe { gpu_engine_export_stack(export, engine, width, height, ground, none.0, none.1, 0) }
}

/// Why `readout`, whose pass put nothing, is refused — by its map and by
/// its rows alike; the readout is freed.
fn refused(readout: *mut Readout) -> String {
    let mut byte = 0u8;
    // SAFETY: `readout` is live, made on the engine; `byte` holds its row.
    unsafe {
        assert!(!gpu_engine_readout_map(rig().engine, readout), "nothing was put");
        let why = last_error();
        assert!(!gpu_engine_readout_rows(readout, 0, 1, 1, 1, &raw mut byte, 1));
        assert_eq!(last_error(), why);
        gpu_engine_readout_free(readout);
        why
    }
}

/// Whether `frame` stands, once every body handed over for it has run.
fn stands(frame: *const ToCome<Shown>) -> Result<(), String> {
    rig().engine.on_thread(|| ());
    // SAFETY: `frame` is live.
    if unsafe { gpu_engine_export_stands(frame) } { Ok(()) } else { Err(last_error()) }
}

/// What `frame` is, for a pass run in Rust.
fn its(frame: &ToCome<Shown>) -> &Shown {
    frame.its().expect("it stands")
}

/// All the bytes of `readout`, mapped and copied out as one row; the
/// readout is freed.
fn read_out(readout: *mut Readout) -> Vec<u8> {
    read_out_on(rig().engine, readout)
}

/// [`read_out`] of a readout made on `engine`.
pub(super) fn read_out_on(engine: &Engine, readout: *mut Readout) -> Vec<u8> {
    // SAFETY: `readout` is live.
    let bytes = unsafe { gpu_engine_readout_bytes(readout) };
    let mut out = vec![0; bytes as usize];
    // SAFETY: `readout` is live, made on `engine`; `out` holds its bytes.
    unsafe {
        assert!(gpu_engine_readout_map(engine, readout), "{}", last_error());
        assert!(gpu_engine_readout_rows(readout, 0, bytes, bytes, 1, out.as_mut_ptr(), bytes), "{}", last_error());
        gpu_engine_readout_free(readout);
    }
    out
}

/// The first `bytes` a pass put, run in Rust.
fn put(out: Option<Lent>, bytes: u64) -> Vec<u8> {
    put_in(rig().engine, &out.expect("the pass runs"), bytes)
}

fn picture() -> Picture {
    Picture { width: WIDTH, height: HEIGHT }
}

// ---- Each call is its pass ----

// Red is the ground's low byte and blue its third; the fourth is no colour.
#[test]
fn over_ground_lays_the_ground_red_first() {
    let (frame, Rig { engine, over_ground, .. }) = (ran(), rig());
    let want = put(over_ground.run(engine, its(frame), picture(), [0x32, 0x64, 0xc8], None), picture().rgb_bytes());
    assert_eq!(want.len(), (WIDTH * HEIGHT * 3) as usize, "three bytes a pixel, nothing between rows");
    for ground in [0x00c8_6432, 0xffc8_6432] {
        // SAFETY: all are live, made on `engine`.
        let readout = unsafe { gpu_engine_export_shown_over_ground(export(), *engine, frame, WIDTH, HEIGHT, ground, -1) };
        assert_eq!(read_out(readout), want, "{ground:#x}");
    }
}

// -1 is no cut, its shades; 0 a cut no alpha is under; each other alpha
// its own.
#[test]
fn over_ground_cuts_where_it_is_asked() {
    let (frame, Rig { engine, over_ground, .. }) = (ran(), rig());
    for (cut, as_run) in [(-1, None), (0, Some(0)), (200, Some(200)), (255, Some(255))] {
        let want = put(over_ground.run(engine, its(frame), picture(), [9, 99, 199], as_run), picture().rgb_bytes());
        // SAFETY: all are live, made on `engine`.
        let readout = unsafe { gpu_engine_export_shown_over_ground(export(), *engine, frame, WIDTH, HEIGHT, 0xc7_6309, cut) };
        assert_eq!(read_out(readout), want, "cut {cut}");
    }
}

#[test]
fn over_ground_refuses_a_cut_that_is_no_alpha() {
    let frame = ran();
    for cut in [-2, 256] {
        // SAFETY: all are live, made on `engine`.
        let readout = unsafe { gpu_engine_export_shown_over_ground(export(), rig().engine, frame, WIDTH, HEIGHT, 0, cut) };
        assert_eq!(refused(readout), format!("a cut is an alpha or -1, not {cut}"));
    }
}

// The answer is one word: 255 for a picture all opaque, less for one that
// is not — both pictures shown.
#[test]
fn opaque_answers_in_one_word() {
    let Rig { engine, opaque, .. } = rig();
    for (shown, all) in [(ran(), false), (handed(frame(WIDTH, HEIGHT, |_, _| 0xff12_3456)), true)] {
        let want = put(opaque.run(engine, its(shown), picture()), 4);
        // SAFETY: all are live, made on `engine`.
        let readout = unsafe { gpu_engine_export_shown_opaque(export(), *engine, shown, WIDTH, HEIGHT) };
        let bytes = read_out(readout);
        assert_eq!(bytes, want);
        assert_eq!(u32::from_le_bytes(bytes.try_into().expect("a word")) == 255, all);
    }
}

// A frame's own bytes, its colour multiplied by its alpha, are filtered as
// the packed pass filters them; a pixel is of three bytes or of four.
#[test]
fn a_png_of_a_frames_own_bytes_keeps_them() {
    let Rig { engine, png, .. } = rig();
    let (cover, within) = (std::ptr::null(), std::ptr::null());
    // SAFETY: all are live, made on `engine`, and let go of once.
    unsafe {
        let frame = ground(export(), *engine, WIDTH, HEIGHT, 0x4020_80ff);
        gpu_engine_export_lay(export(), *engine, frame, ran(), 0, 0, u16::MAX, cover, within);
        let bytes = read_out(gpu_engine_export_read(*engine, frame, WIDTH, HEIGHT));
        let source = engine.filled("a frame's own", &bytes, wgpu::BufferUsages::STORAGE);
        let want = put(png.packed(engine, (&source, picture().rgba_bytes()), picture(), 4), picture().png_bytes(4));
        let read = gpu_engine_export_read(*engine, frame, WIDTH, HEIGHT);
        let rows = gpu_engine_export_png_of(export(), *engine, read, WIDTH, HEIGHT, 4);
        let of_five = gpu_engine_export_png_of(export(), *engine, read, WIDTH, HEIGHT, 5);
        gpu_engine_readout_free(read);
        assert_eq!(read_out(rows), want);
        assert!(!gpu_engine_readout_map(*engine, of_five), "no such PNG");
        assert_eq!(last_error(), "a packed PNG of 5 bytes a pixel");
        gpu_engine_readout_free(of_five);
        gpu_engine_export_shown_free(frame);
    }
}

// What over_ground put is the RGB rows' source as it stands on the GPU,
// mapped or not.
#[test]
fn a_png_of_what_lies_over_a_ground_is_filtered_from_it() {
    let (frame, Rig { engine, over_ground, png, .. }) = (ran(), rig());
    let rgb = over_ground.run(engine, its(frame), picture(), [5, 6, 7], None).expect("over ground");
    let want = put(png.packed(engine, (rgb.buffer(), picture().rgb_bytes()), picture(), 3), picture().png_bytes(3));
    assert_eq!(want.len(), HEIGHT as usize * 112, "37 x 3 + 1 bytes a row, filled out to 112");
    // SAFETY: all are live, made on `engine`.
    let source = unsafe { gpu_engine_export_shown_over_ground(export(), *engine, frame, WIDTH, HEIGHT, 0x07_0605, -1) };
    for mapped in [false, true] {
        if mapped {
            // SAFETY: `source` is live, made on `engine`.
            assert!(unsafe { gpu_engine_readout_map(*engine, source) }, "{}", last_error());
        }
        // SAFETY: all are live, made on `engine`.
        let readout = unsafe { gpu_engine_export_png_of(export(), *engine, source, WIDTH, HEIGHT, 3) };
        assert_eq!(read_out(readout), want, "mapped {mapped}");
    }
    // SAFETY: `source` is live.
    unsafe { gpu_engine_readout_free(source) };
}

// A picture's straight bytes, handed over as they lie, are filtered as the
// packed pass filters them; bytes that are not the picture's are refused.
#[test]
fn png_straight_filters_the_bytes_it_is_handed() {
    let Rig { engine, png, .. } = rig();
    let pixel = mixed(23);
    let bytes: Vec<u8> = (0..HEIGHT)
        .flat_map(|y| (0..WIDTH).map(move |x| (x, y)))
        .flat_map(|(x, y)| pixel(x, y).to_le_bytes())
        .collect();
    let source = engine.filled("straight", &bytes, wgpu::BufferUsages::STORAGE);
    let want = put(png.packed(engine, (&source, picture().rgba_bytes()), picture(), 4), picture().png_bytes(4));
    // SAFETY: all are live, made on `engine`; `bytes` holds its length.
    let readout = unsafe { gpu_engine_export_png_straight(export(), *engine, bytes.as_ptr(), bytes.len(), WIDTH, HEIGHT) };
    assert_eq!(read_out(readout), want);
    // SAFETY: as above, a byte short of the picture's.
    let short = unsafe { gpu_engine_export_png_straight(export(), *engine, bytes.as_ptr(), bytes.len() - 1, WIDTH, HEIGHT) };
    let why = refused(short);
    assert!(why.contains("bytes, not"), "{why}");
}

#[test]
fn png_rows_are_their_filters_byte_and_their_own_in_words() {
    for (width, pixel_bytes, row) in [(WIDTH, 4, 152), (WIDTH, 3, 112), (1, 3, 4), (1, 4, 8)] {
        assert_eq!(gpu_engine_export_png_row_bytes(width, pixel_bytes), row, "{width} x {pixel_bytes}");
    }
}

#[test]
fn a_frame_its_pass_refuses_reads_out_nothing() {
    let frame = ran();
    let words = [WIDTH, HEIGHT, 37, 22, 40];
    // SAFETY: all are live, made on `engine`; `words` holds five.
    let readout = unsafe { gpu_engine_export_shown_nv12(export(), rig().engine, frame, words.as_ptr()) };
    assert_eq!(refused(readout), "an encoder's frame is even and not empty, not 37x22");
}

// ---- The readout ----

/// The PNG rows of the picture shown, mapped: 21 rows of 152 bytes.
fn mapped_rows() -> (*mut Readout, Vec<u8>) {
    let (frame, engine) = (ran(), rig().engine);
    // SAFETY: all are live, made on `engine`.
    let whole = read_out(unsafe { gpu_engine_export_shown_png_rgba(export(), engine, frame, WIDTH, HEIGHT) });
    // SAFETY: all are live, made on `engine`.
    let readout = unsafe { gpu_engine_export_shown_png_rgba(export(), engine, frame, WIDTH, HEIGHT) };
    // SAFETY: `readout` is live, made on `engine`.
    assert!(unsafe { gpu_engine_readout_map(engine, readout) }, "{}", last_error());
    (readout, whole)
}

// Each of the six numbers its own: the rows a PNG's writer takes without
// their filling, from the second row's second byte, into rows of 150.
#[test]
fn rows_are_copied_from_where_they_are_asked_to_where_they_go() {
    let (readout, whole) = mapped_rows();
    let (offset, stride, row_bytes, rows, dst_stride) = (153, 152, 148, 5, 150);
    let mut dst = vec![0xee; (rows - 1) * dst_stride + row_bytes];
    // SAFETY: `readout` is live and `dst` holds the rows.
    let copied = unsafe {
        gpu_engine_readout_rows(readout, offset as u64, stride as u64, row_bytes as u64, rows as u64, dst.as_mut_ptr(), dst_stride as u64)
    };
    assert!(copied, "{}", last_error());
    for row in 0..rows {
        let (from, to) = (offset + row * stride, row * dst_stride);
        assert_eq!(dst[to..to + row_bytes], whole[from..from + row_bytes], "row {row}");
        if row + 1 < rows {
            assert_eq!(dst[to + row_bytes..to + dst_stride], [0xee, 0xee], "past row {row}");
        }
    }
    // SAFETY: `readout` is live.
    unsafe { gpu_engine_readout_free(readout) };
}

// A second map finds the bytes it mapped, and a second copy reads them
// again.
#[test]
fn a_readout_maps_once() {
    let (readout, whole) = mapped_rows();
    let mut dst = vec![0; whole.len()];
    let bytes = whole.len() as u64;
    for _ in 0..2 {
        // SAFETY: `readout` is live, made on `engine`, and `dst` holds it.
        unsafe {
            assert!(gpu_engine_readout_map(rig().engine, readout), "{}", last_error());
            assert!(gpu_engine_readout_rows(readout, 0, bytes, bytes, 1, dst.as_mut_ptr(), bytes));
        }
        assert_eq!(dst, whole);
    }
    // SAFETY: `readout` is live.
    unsafe { gpu_engine_readout_free(readout) };
}

// Read there and not copied out — asked twice, as a frame held over two of a
// movie's is, and after its rows were.
#[test]
fn a_readout_says_where_its_bytes_lie() {
    let (readout, whole) = mapped_rows();
    let bytes = whole.len() as u64;
    let mut dst = vec![0; whole.len()];
    for _ in 0..2 {
        // SAFETY: `readout` is live and mapped, its bytes where it says till
        // it is freed; `dst` holds them.
        unsafe {
            let lies = gpu_engine_readout_lies(readout);
            assert!(!lies.is_null(), "{}", last_error());
            assert_eq!(std::slice::from_raw_parts(lies, whole.len()), whole);
            assert!(gpu_engine_readout_rows(readout, 0, bytes, bytes, 1, dst.as_mut_ptr(), bytes));
        }
    }
    // SAFETY: `readout` is live.
    unsafe { gpu_engine_readout_free(readout) };
}

// The last of 21 rows of 152 ends at the 3,192nd byte, the readout's last;
// a byte more is past it, as is a stride whose rows do not fit a u64.
#[test]
fn rows_past_the_bytes_read_out_are_refused() {
    let (readout, _) = mapped_rows();
    let mut dst = vec![0; 3192];
    let mut rows = |offset, stride, row_bytes, rows| {
        // SAFETY: `readout` is live and `dst` holds any rows it copies.
        unsafe { gpu_engine_readout_rows(readout, offset, stride, row_bytes, rows, dst.as_mut_ptr(), 0) }
    };
    assert!(rows(0, 152, 152, 21), "{}", last_error());
    assert!(rows(3192, 152, 0, 0), "no rows at the end");
    assert!(!rows(1, 152, 152, 21));
    assert_eq!(last_error(), "21 rows of 152 from 1, 152 apart, reach past the 3192 bytes read out");
    assert!(!rows(0, 152, 153, 21), "a row a byte longer");
    assert!(!rows(0, 153, 152, 21), "rows a byte further apart");
    assert!(!rows(0, 152, 152, 22), "a row more");
    assert!(!rows(3193, 152, 0, 0), "no rows past the end");
    assert!(!rows(0, u64::MAX, 1, 2), "a stride past a u64");
    assert!(!rows(0, 1 << 63, 1, 3), "a stride a u64 wraps round to 0");
    assert!(!rows(u64::MAX, 0, 1, 1), "an end past a u64");
    // SAFETY: `readout` is live.
    unsafe { gpu_engine_readout_free(readout) };
}

#[test]
fn rows_are_read_only_once_mapped() {
    let frame = ran();
    // SAFETY: all are live, made on `engine`.
    let readout = unsafe { gpu_engine_export_shown_opaque(export(), rig().engine, frame, WIDTH, HEIGHT) };
    let mut word = [0u8; 4];
    // SAFETY: `readout` is live and `word` holds its four bytes.
    unsafe {
        assert!(!gpu_engine_readout_rows(readout, 0, 4, 4, 1, word.as_mut_ptr(), 4));
        assert_eq!(last_error(), "a readout is mapped before its rows are read");
        assert!(gpu_engine_readout_lies(readout).is_null());
        assert_eq!(last_error(), "a readout is mapped before its rows are read");
        gpu_engine_readout_free(readout);
    }
}

#[test]
fn null_frees_nothing() {
    // SAFETY: null is what each takes for nothing.
    unsafe {
        gpu_engine_export_free(std::ptr::null_mut());
        gpu_engine_export_shown_free(std::ptr::null_mut());
        gpu_engine_readout_free(std::ptr::null_mut());
    }
}

// ---- A frame of a shot ----

/// A shot's surface, 3 texels wider and taller than the picture, filled
/// with the fill kernel's pattern for 41.
fn filled() -> *mut Surface {
    let engine = rig().engine;
    // SAFETY: `engine` is live.
    let surface = unsafe { gpu_engine_surface_of_a_shot(engine, WIDTH + 3, HEIGHT + 3, false) };
    assert!(!surface.is_null(), "{}", last_error());
    // SAFETY: all are live, made on `engine`.
    unsafe {
        let fill = gpu_engine_fill_new(engine);
        assert!(gpu_engine_fill_run(fill, engine, &(*surface).texture, 41) >= 0, "{}", last_error());
        gpu_engine_fill_free(fill);
    }
    surface
}

/// The frame of the picture of `width` x `height` `surface` shows, over
/// nothing.
///
/// # Safety
/// `surface` is live, made on the rig's engine.
unsafe fn shot_of(surface: *const Surface, width: u32, height: u32) -> *mut ToCome<Shown> {
    let (cover, within) = (std::ptr::null(), std::ptr::null());
    // SAFETY: see the function's contract.
    unsafe { gpu_engine_export_shot(export(), rig().engine, surface, width, height, 0, cover, within) }
}

// The shot's call is its pass by every word it is handed: the ground, the
// cover and the four edges, each where it is named.
#[test]
fn a_shots_call_is_its_pass_over_its_ground_under_its_cover_within_its_edges() {
    let (surface, engine) = (filled(), rig().engine);
    let alpha: Vec<u8> = (0..WIDTH * HEIGHT).map(|at| (at * 37 % 256) as u8).collect();
    let (ground, within) = (0x8040_20ff, [3, 1, 30, 17]);
    let cover = Cover::of(engine, &alpha, picture()).expect("cover");
    // SAFETY: all are live, made on `engine`, and let go of once.
    unsafe {
        let texture = &(*surface).texture;
        let ours = export().shot.run(engine, texture, picture(), ground, (Some(&cover), Some(within)));
        let handed = gpu_engine_export_cover(engine, alpha.as_ptr(), alpha.len(), WIDTH, HEIGHT);
        let shot =
            gpu_engine_export_shot(export(), engine, surface, WIDTH, HEIGHT, ground, handed, within.as_ptr());
        let read = read_out(gpu_engine_export_read(engine, shot, WIDTH, HEIGHT));
        assert_eq!(read, put(ours.and_then(|frame| frame.laid_rows(picture())), picture().rgba_bytes()));
        gpu_engine_export_shown_free(shot);
        gpu_engine_export_cover_free(handed);
        gpu_engine_surface_free(surface);
    }
}

// Each conversion's call is its pass on the frame of the same shot, and its
// five numbers go where each is named — the picture's sides each other's, a
// pass would read other rows.
#[test]
fn each_call_is_its_pass_on_the_frame_of_a_shot() {
    let (surface, Rig { engine, nv12, over_ground, clear, opaque, png, straight, .. }) = (filled(), rig());
    // SAFETY: `surface` is live, made on `engine`.
    let texture = unsafe { &(*surface).texture };
    let ours = export().shot.run(engine, texture, picture(), 0, (None, None)).expect("a shot");
    let frame = &ours;
    // SAFETY: all are live, made on `engine`.
    let shown = unsafe { shot_of(surface, WIDTH, HEIGHT) };
    assert_eq!(stands(shown), Ok(()));
    let words = [WIDTH, HEIGHT, 38, 22, 44];
    let shape = Nv12Shape { src_width: WIDTH, src_height: HEIGHT, width: 38, height: 22, y_stride: 44 };
    let rgb = over_ground.run(engine, frame, picture(), [5, 6, 7], None);
    // SAFETY: all are live, made on `engine`; `words` holds five.
    unsafe {
        let calls = [
            (gpu_engine_export_shown_nv12(export(), *engine, shown, words.as_ptr()), put(nv12.run(engine, frame, shape), shape.bytes())),
            (gpu_engine_export_shown_over_ground(export(), *engine, shown, WIDTH, HEIGHT, 0x07_0605, -1), put(rgb, picture().rgb_bytes())),
            (gpu_engine_export_shown_over_ground(export(), *engine, shown, WIDTH, HEIGHT, 0x07_0605, 131), put(over_ground.run(engine, frame, picture(), [5, 6, 7], Some(131)), picture().rgb_bytes())),
            (gpu_engine_export_shown_clear(export(), *engine, shown, WIDTH, HEIGHT, 131), put(clear.run(engine, frame, picture(), 131), picture().clear_bytes())),
            (gpu_engine_export_shown_opaque(export(), *engine, shown, WIDTH, HEIGHT), put(opaque.run(engine, frame, picture()), 4)),
            (gpu_engine_export_shown_png_rgba(export(), *engine, shown, WIDTH, HEIGHT), put(png.rgba(engine, frame, picture()), picture().png_bytes(4))),
            (gpu_engine_export_shown_straight(export(), *engine, shown, WIDTH, HEIGHT), put(straight.run(engine, frame, picture()), picture().rgba_bytes())),
        ];
        for (index, (readout, want)) in calls.into_iter().enumerate() {
            assert_eq!(read_out(readout), want, "call {index}");
        }
        gpu_engine_export_shown_free(shown);
        gpu_engine_surface_free(surface);
    }
}

#[test]
fn a_picture_past_its_surface_is_no_frame() {
    let surface = filled();
    // SAFETY: all are live, made on `engine`.
    unsafe {
        let past = shot_of(surface, WIDTH + 4, HEIGHT);
        assert_eq!(stands(past), Err("a 41x21 picture is not in a 40x24 surface".to_owned()));
        gpu_engine_export_shown_free(past);
        gpu_engine_surface_free(surface);
    }
}

// ---- No verb waits ----

// 🚨The engine's thread stands still while a whole frame is asked — its
// ground, a picture and a cover, two lays, two conversions, the frees —
// and each call has returned; let go, the thread makes them in the order
// they were asked, and what was freed behind them was read first.
#[test]
fn a_frame_is_asked_laid_converted_and_freed_while_the_engines_thread_stands() {
    let (surface, engine, export) = (filled(), rig().engine, export());
    let (cover, picture) = ([0u8, 128, 255, 255], [0xffu8; 16]);
    // SAFETY: all are live, made on `engine`; the frees are each one's
    // last call.
    unsafe {
        let asked = || {
            let frame = ground(export, engine, 2, 2, 0xff00_00ff);
            let shown = shot_of(surface, 2, 2);
            let laid = gpu_engine_export_upload(engine, picture.as_ptr(), 16, 2, 2);
            let covering = gpu_engine_export_cover(engine, cover.as_ptr(), 4, 2, 2);
            gpu_engine_export_lay(export, engine, frame, shown, 0, 0, 9000, std::ptr::null(), std::ptr::null());
            gpu_engine_export_lay(export, engine, frame, laid, 0, 0, u16::MAX, covering, [1, 0, 2, 2].as_ptr());
            let frame = {
                let (both, strengths) = ([frame.cast_const(), laid.cast_const()], [u16::MAX, 30_000]);
                let (both, strengths) = (both.as_ptr(), strengths.as_ptr());
                let stacked = gpu_engine_export_stack(export, engine, 2, 2, 0x4000_ff00, both, strengths, 2);
                gpu_engine_export_shown_free(frame);
                stacked
            };
            let rgb = gpu_engine_export_shown_over_ground(export, engine, frame, 2, 2, 0, -1);
            let out = [
                gpu_engine_export_read(engine, frame, 2, 2),
                gpu_engine_export_shown_straight(export, engine, frame, 2, 2),
                gpu_engine_export_shown_clear(export, engine, frame, 2, 2, 1),
                gpu_engine_export_shown_opaque(export, engine, frame, 2, 2),
                gpu_engine_export_shown_png_rgba(export, engine, frame, 2, 2),
                gpu_engine_export_png_of(export, engine, rgb, 2, 2, 3),
                gpu_engine_export_png_straight(export, engine, picture.as_ptr(), 16, 2, 2),
                gpu_engine_export_shown_nv12(export, engine, frame, [2, 2, 2, 2, 4].as_ptr()),
            ];
            for made in [frame, shown, laid] {
                gpu_engine_export_shown_free(made);
            }
            gpu_engine_export_cover_free(covering);
            gpu_engine_readout_free(rgb);
            out
        };
        let went = asked().map(read_out);

        let (go, stands) = std::sync::mpsc::channel::<()>();
        engine.posted(move || stands.recv().ok());
        let standing = asked();
        go.send(()).expect("its thread stood till now");

        assert_eq!(standing.map(read_out), went);
        gpu_engine_surface_free(surface);
    }
}

// What is refused is refused where it is read, by its own why — what was
// laid of it, and what is laid on that —, and the caller's next done is
// not failed by it.
#[test]
fn a_frame_laid_of_one_refused_is_refused_by_its_why() {
    let (engine, export) = (rig().engine, export());
    let short = "a 2x2 picture is 16 bytes, not 15";
    // SAFETY: all are live, made on `engine`.
    unsafe {
        let refused_picture = gpu_engine_export_upload(engine, [0u8; 15].as_ptr(), 15, 2, 2);
        let frame = ground(export, engine, 2, 2, 0);
        assert_eq!(stands(frame), Ok(()));
        gpu_engine_export_lay(export, engine, frame, refused_picture, 0, 0, u16::MAX, std::ptr::null(), std::ptr::null());
        let whole = ground(export, engine, 2, 2, 0);
        gpu_engine_export_lay(export, engine, frame, whole, 0, 0, u16::MAX, std::ptr::null(), std::ptr::null());
        let over = ground(export, engine, 2, 2, 0);
        gpu_engine_export_lay(export, engine, over, frame, 0, 0, u16::MAX, std::ptr::null(), std::ptr::null());
        let laid = [whole.cast_const(), frame.cast_const()];
        let stacked =
            gpu_engine_export_stack(export, engine, 2, 2, 0, laid.as_ptr(), [u16::MAX; 2].as_ptr(), 2);

        for made in [refused_picture, frame, over, stacked] {
            assert_eq!(stands(made), Err(short.to_owned()));
        }
        assert_eq!(refused(gpu_engine_export_read(engine, over, 2, 2)), short);
        assert_eq!(refused(gpu_engine_export_shown_straight(export, engine, over, 2, 2)), short);
        let rgb = gpu_engine_export_shown_over_ground(export, engine, over, 2, 2, 0, -1);
        assert_eq!(refused(gpu_engine_export_png_of(export, engine, rgb, 2, 2, 3)), short);
        gpu_engine_readout_free(rgb);
        let (tell, told) = std::sync::mpsc::channel();
        engine.done_then(move |done| drop(tell.send(done)));
        assert_eq!(told.recv(), Ok(Ok(())), "a done failed by what the export's frame was refused");

        let cover = gpu_engine_export_cover(engine, [0u8; 3].as_ptr(), 3, 2, 2);
        let covered = ground(export, engine, 2, 2, 0);
        gpu_engine_export_lay(export, engine, covered, whole, 0, 0, u16::MAX, cover, std::ptr::null());
        assert_eq!(stands(covered), Err("a 2x2 cover is 4 bytes, not 3".to_owned()));
        for made in [refused_picture, whole, frame, over, stacked, covered] {
            gpu_engine_export_shown_free(made);
        }
        gpu_engine_export_cover_free(cover);
    }
}
