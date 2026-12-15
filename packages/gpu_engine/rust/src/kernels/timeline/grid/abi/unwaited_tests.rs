//! The trips a grid screen's present makes to the engine — its tiles'
//! pictures made, its batch drawn, its tiles laid — asked while the
//! engine's thread stands still, on a device of the test's own: each
//! returns without waiting for a turn of that thread, and what it asked is
//! done in turn once the thread goes on (card a-grid-screen-present-blocks-
//! the-ui-thread: 🔬12-08, the Surface Pro 11, the user's OP file, a zoom
//! step in the conte panel — the first of them waited 168–214 ms behind a
//! frame's compose the frame picture store had handed over, the UI's
//! thread with it). And a batch handed after one that failed, under the
//! same letters, draws nothing: its words may be ones that one was to put.

use std::time::Duration;

use super::*;
use crate::device::{gpu_engine_close, gpu_engine_stand_hold, gpu_engine_stand_let};
use crate::kernels::pool::folded_tests::{numbered, told, told_within};
use crate::kernels::timeline::wave::abi::{gpu_engine_wave_free, gpu_engine_wave_new};
use crate::testing::{an_abi_engine_of_its_own, done_here, last_error};

const FILL_RECT: i32 = 1;
const GLYPH: i32 = 4;

/// As long as a batch's word is waited for before its test fails.
const LONG: Duration = Duration::from_secs(120);

/// An RGBA word, as the grids pack one.
fn rgba(r: u32, g: u32, b: u32, a: u32) -> i32 {
    (r | g << 8 | b << 16 | a << 24) as i32
}

/// A red-and-green stream for a 2 × 1 tile.
fn red_and_green() -> Vec<i32> {
    [[FILL_RECT, 0, 0, 1, 1, rgba(255, 0, 0, 255)], [FILL_RECT, 1, 0, 1, 1, rgba(0, 255, 0, 255)]].concat()
}

/// An engine of the test's own, beside the one the tests share, with a
/// grid's pass, a sound's and a screen's lay on it.
struct Own {
    engine: *mut Engine,
    grid: *mut GridPass,
    wave: *mut Held<WaveTile>,
    lay: *mut Held<GridLay>,
}

impl Own {
    fn open() -> Self {
        let engine = an_abi_engine_of_its_own();
        assert!(!engine.is_null(), "{}", last_error());
        // SAFETY: the engine is live.
        unsafe {
            Self {
                engine,
                grid: gpu_engine_grid_new(engine),
                wave: gpu_engine_wave_new(engine),
                lay: gpu_engine_grid_lay_new(engine),
            }
        }
    }

    fn engine(&self) -> &Engine {
        // SAFETY: live till closed.
        unsafe { &*self.engine }
    }

    /// `count` 2 × 1 pictures handed out through the ABI.
    fn pictures(&self, count: usize) -> Vec<*mut GridPicture> {
        let sizes: Vec<u32> = [2, 1].repeat(count);
        let mut made = vec![std::ptr::null_mut(); count];
        // SAFETY: the engine is live, and each holds its count.
        unsafe { gpu_engine_grid_pictures_new(self.engine, sizes.as_ptr(), count, made.as_mut_ptr()) };
        made
    }

    /// `ops` drawn into `tile` in a batch of `letters` and no sound, under
    /// the atlas started over `under` times, handed over: the number it is
    /// told by.
    fn handed(&self, under: u64, letters: &[([u32; 4], &[u8])], tile: *mut GridPicture, ops: &[i32]) -> u64 {
        let puts: Vec<u32> = letters.iter().flat_map(|(at, _)| *at).collect();
        let bytes: Vec<u8> = letters.iter().flat_map(|(_, bytes)| bytes.iter().copied()).collect();
        let (tiles, ends, number) = ([tile.cast_const()], [ops.len() as u32], numbered());
        // SAFETY: every pointer is live and holds what it is said to.
        let handed = unsafe {
            gpu_engine_grid_flush(
                self.grid,
                self.wave,
                self.engine,
                puts.as_ptr(),
                letters.len(),
                bytes.as_ptr(),
                tiles.as_ptr(),
                ends.as_ptr(),
                1,
                ops.as_ptr(),
                std::ptr::null(),
                std::ptr::null(),
                std::ptr::null(),
                0,
                under,
                Listener::of(told),
                number,
            )
        };
        assert!(handed, "{}", last_error());
        number
    }

    /// `ops` drawn into `tile` under the first atlas: whether it drew.
    fn flushed(&self, tile: *mut GridPicture, ops: &[i32]) -> bool {
        told_within(self.handed(1, &[], tile, ops), LONG).expect("told")
    }

    /// `tile`'s right half laid onto `screen`'s top-left pixel, the rest of
    /// its 3 × 2 clear, handed over.
    fn lay_on(&self, screen: &wgpu::Texture, tile: *mut GridPicture) {
        let (rect, tiles, boxes) = ([0u32, 0, 3, 2], [tile.cast_const()], [1.0, 0.0, 2.0, 1.0, 0.0, 0.0, 1.0, 1.0]);
        // SAFETY: every pointer is live, made on the engine.
        unsafe { gpu_engine_grid_lay(self.lay, self.engine, screen, rect.as_ptr(), tiles.as_ptr(), boxes.as_ptr(), 1) }
    }

    /// A 3 × 2 screen to lay on.
    fn screen(&self) -> wgpu::Texture {
        crate::device::storage_texture(self.engine().device(), 3, 2, wgpu::TextureFormat::Rgba8Unorm)
    }

    /// What `screen` holds once its work is done.
    fn read(&self, screen: &wgpu::Texture) -> Vec<u8> {
        self.engine().read_texture(screen).expect("read back")
    }

    /// The passes compiled and a picture made, drawn and laid — the work
    /// of the engine's thread a test's trips would otherwise wait for
    /// first, done before it stands still.
    fn warmed(&self) {
        let tile = self.pictures(1)[0];
        assert!(self.flushed(tile, &red_and_green()));
        let screen = self.screen();
        self.lay_on(&screen, tile);
        assert_eq!(done_here(self.engine()), Ok(()));
        let _ = self.read(&screen);
        // SAFETY: it came from its new, let go of once.
        unsafe { gpu_engine_grid_picture_free(tile) };
    }

    /// # Safety
    /// Nothing names what it holds after.
    unsafe fn close(self) {
        // SAFETY: each came from its new, let go of once; the engine last.
        unsafe {
            gpu_engine_grid_lay_free(self.lay);
            gpu_engine_grid_free(self.grid);
            gpu_engine_wave_free(self.wave);
            gpu_engine_close(self.engine);
        }
    }
}

/// The pixels a 3 × 2 screen holds with a red-and-green tile's right half
/// laid on its top-left one.
fn green_at_the_corner() -> Vec<u8> {
    let mut want = vec![0; 4 * 6];
    want[..4].copy_from_slice(&[0, 255, 0, 255]);
    want
}

/// 🚨Made while the thread stands: the call hands its pictures back at
/// once, and what is drawn into them and laid after them, once the thread
/// goes on, finds them made.
#[test]
fn tiles_asked_for_while_the_engine_s_thread_stands_wait_for_no_turn() {
    let own = Own::open();
    own.warmed();
    // SAFETY: the engine is live.
    let stand = unsafe { gpu_engine_stand_hold(own.engine) };
    let tile = own.pictures(1)[0];
    // SAFETY: it came from its hold, let go of once.
    assert!(unsafe { gpu_engine_stand_let(stand) }, "waited for the engine's thread");
    assert!(own.flushed(tile, &red_and_green()));
    let screen = own.screen();
    own.lay_on(&screen, tile);
    assert_eq!(done_here(own.engine()), Ok(()));
    assert_eq!(own.read(&screen), green_at_the_corner());
    // SAFETY: each came from its new, let go of once; nothing after.
    unsafe {
        gpu_engine_grid_picture_free(tile);
        own.close();
    }
}

/// 🚨Drawn while the thread stands: the batch is handed over at once,
/// told once the thread goes on, and the tile laid after it holds what it
/// drew.
#[test]
fn a_batch_flushed_while_the_engine_s_thread_stands_waits_for_no_turn() {
    let own = Own::open();
    own.warmed();
    let tile = own.pictures(1)[0];
    // SAFETY: the engine is live.
    let stand = unsafe { gpu_engine_stand_hold(own.engine) };
    let number = own.handed(1, &[], tile, &red_and_green());
    let so_far = told_within(number, Duration::ZERO);
    // SAFETY: it came from its hold, let go of once.
    assert!(unsafe { gpu_engine_stand_let(stand) }, "waited for the engine's thread");
    assert_eq!(so_far, None, "not told while the thread stands");
    assert_eq!(told_within(number, LONG), Some(true));
    let screen = own.screen();
    own.lay_on(&screen, tile);
    assert_eq!(done_here(own.engine()), Ok(()));
    assert_eq!(own.read(&screen), green_at_the_corner());
    // SAFETY: each came from its new, let go of once; nothing after.
    unsafe {
        gpu_engine_grid_picture_free(tile);
        own.close();
    }
}

/// 🚨Laid while the thread stands: the lay is handed over at once, and
/// the screen, once the thread goes on, holds it.
#[test]
fn tiles_laid_while_the_engine_s_thread_stands_wait_for_no_turn() {
    let own = Own::open();
    own.warmed();
    let tile = own.pictures(1)[0];
    assert!(own.flushed(tile, &red_and_green()));
    let screen = own.screen();
    // SAFETY: the engine is live.
    let stand = unsafe { gpu_engine_stand_hold(own.engine) };
    own.lay_on(&screen, tile);
    // SAFETY: it came from its hold, let go of once.
    assert!(unsafe { gpu_engine_stand_let(stand) }, "waited for the engine's thread");
    assert_eq!(done_here(own.engine()), Ok(()));
    assert_eq!(own.read(&screen), green_at_the_corner());
    // SAFETY: each came from its new, let go of once; nothing after.
    unsafe {
        gpu_engine_grid_picture_free(tile);
        own.close();
    }
}

/// 🚨A batch handed after one that failed, under the same letters, draws
/// nothing and is told so — it may read words that one was to put —; one
/// under the atlas started over draws. Handed while the thread stands, as
/// a present's batches come: the second goes before its caller could have
/// heard of the first.
#[test]
fn a_batch_under_the_letters_of_one_that_failed_draws_nothing() {
    let own = Own::open();
    own.warmed();
    let tiles = own.pictures(3);
    let white = rgba(255, 255, 255, 255);
    let word: &[([u32; 4], &[u8])] = &[([0, 0, 1, 1], &[255])];
    // SAFETY: the engine is live.
    let stand = unsafe { gpu_engine_stand_hold(own.engine) };
    // Its word at the atlas's edge and past it: refused, so none is put.
    let side = crate::kernels::timeline::grid::ATLAS_SIDE;
    let failed = own.handed(2, &[([side, 0, 1, 1], &[255])], tiles[0], &[FILL_RECT, 0, 0, 1, 1, white]);
    let after = own.handed(2, word, tiles[1], &[GLYPH, 0, 0, 0, 0, 1, 1, white]);
    // SAFETY: it came from its hold, let go of once.
    assert!(unsafe { gpu_engine_stand_let(stand) }, "waited for the engine's thread");
    assert_eq!(told_within(failed, LONG), Some(false));
    assert_eq!(told_within(after, LONG), Some(false), "under the letters of one that failed");
    assert!(done_here(own.engine()).is_err(), "the next done is told of them");
    let over = own.handed(3, word, tiles[2], &[GLYPH, 0, 0, 0, 0, 1, 1, white]);
    assert_eq!(told_within(over, LONG), Some(true), "under the atlas started over");
    let mut bytes = [0u8; 8];
    // SAFETY: as above; `bytes` holds the tile's eight.
    assert!(unsafe { gpu_engine_grid_picture_read(own.engine, tiles[2], bytes.as_mut_ptr(), 8) });
    assert_eq!(bytes[..4], [255; 4], "its word drawn");
    // SAFETY: each came from its new, let go of once; nothing after.
    unsafe {
        tiles.into_iter().for_each(|tile| gpu_engine_grid_picture_free(tile));
        own.close();
    }
}

/// 🚨Let go of in its turn: memory running short asks a lay to let go of
/// what it keeps behind the lays handed before — which, run after, would
/// make its records again and keep them. 🔬검증/메인PC 12-15 (card
/// a-screen-lay-keeps-its-records): let go of at once on the caller's
/// thread, every lay test stayed green and 256 bytes were kept after.
#[test]
fn a_lay_lets_go_of_what_it_keeps_behind_the_lays_handed_before() {
    let own = Own::open();
    own.warmed();
    // SAFETY: the lay is live till closed.
    let kept = || unsafe { gpu_engine_grid_lay_kept_bytes(own.lay) };
    assert!(kept() > 0, "⛔premise: the records of the lay that warmed it");
    let tile = own.pictures(1)[0];
    assert!(own.flushed(tile, &red_and_green()));
    let screen = own.screen();
    let in_time = |what: &str, till: &dyn Fn() -> bool| {
        let deadline = std::time::Instant::now() + LONG;
        while !till() {
            assert!(std::time::Instant::now() < deadline, "{what}");
            std::thread::yield_now();
        }
    };
    // SAFETY: the engine is live.
    let stand = unsafe { gpu_engine_stand_hold(own.engine) };
    in_time("the thread never stood", &|| own.engine().jobs_handed_not_taken() == 0);
    own.lay_on(&screen, tile);
    let (lay, engine) = (own.lay as usize, own.engine as usize);
    std::thread::scope(|scope| {
        let letting_go = scope.spawn(move || {
            // SAFETY: both are live till closed, after this thread ends.
            unsafe { gpu_engine_grid_lay_let_go_kept(lay as *const Held<GridLay>, engine as *const Engine) }
        });
        // Handed behind the lay, or through already.
        let behind = || letting_go.is_finished() || own.engine().jobs_handed_not_taken() >= 2;
        in_time("the let go was neither handed nor through", &behind);
        // SAFETY: it came from its hold, let go of once.
        assert!(unsafe { gpu_engine_stand_let(stand) }, "⛔premise: the lay had not run");
    });
    assert_eq!(done_here(own.engine()), Ok(()));
    assert_eq!(kept(), 0, "let go of after the lay handed before it");
    // SAFETY: each came from its new, let go of once; nothing after.
    unsafe {
        gpu_engine_grid_picture_free(tile);
        own.close();
    }
}
