//! The buffers an export makes its frames in, puts what it makes of them
//! in and reads them back through (kernels/composite/spares.rs,
//! `Engine::exported` and `Engine::read_back`), on an engine of the test's
//! own: taken again frame after frame, holding nothing of the one before,
//! and let go of as the hand rests.

use super::tests::{ground, read_out_on};
use super::*;
use crate::kernels::composite::abi::{
    gpu_engine_pictures_give_back, gpu_engine_pictures_idle_bytes, gpu_engine_pictures_rest,
};
use crate::kernels::export::shot_tests::{surface, ways};
use crate::kernels::export::tests::premultiplied;
use crate::kernels::pool::folded_tests::{numbered, told};
use crate::platform::{
    gpu_engine_surface_free, gpu_engine_surface_handle, gpu_engine_surface_of_a_shot, gpu_engine_surface_texture,
};
use crate::testing::{an_engine_of_its_own, last_error};

const MIB: u64 = 1 << 20;

/// An export on an engine of its own.
struct Own {
    engine: Engine,
    export: *mut Export,
}

impl Own {
    fn new() -> Self {
        let engine = an_engine_of_its_own();
        // SAFETY: the engine is live, and outlives the export.
        let export = unsafe { gpu_engine_export_new(&engine) };
        Self { engine, export }
    }

    /// What every conversion puts of two frames of `width` x `height` — one
    /// the export makes, a picture laid over a part of it and the rest left
    /// clear, and one it makes of a shot —, and the first read back as it
    /// lies.
    fn frames(&self, width: u32, height: u32) -> Vec<Vec<u8>> {
        let (engine, export) = (&self.engine, self.export);
        let pixel = premultiplied(5);
        let part: Vec<u8> = (0..height / 2)
            .flat_map(|y| (0..width / 2).map(move |x| (x, y)))
            .flat_map(|(x, y)| pixel(x, y).to_le_bytes())
            .collect();
        let shot = surface(engine, Picture { width, height }, ways(engine).any(|bgra| bgra), &pixel);
        // SAFETY: the export is live.
        let passes = unsafe { &*export };
        let shown = passes.shot.run(engine, &shot, Picture { width, height }, 0, (None, None)).expect("a shot");
        let shown = engine.hands(ToCome { made: OnceLock::from(shown), refused: OnceLock::new() });
        let mut put = Vec::new();
        // SAFETY: all are live, made on `engine`, and let go of once.
        unsafe {
            let made = ground(export, engine, width, height, 0);
            let picture = gpu_engine_export_upload(engine, part.as_ptr(), part.len(), width / 2, height / 2);
            let none = (std::ptr::null(), std::ptr::null());
            gpu_engine_export_lay(export, engine, made, picture, 3, 2, u16::MAX, none.0, none.1);
            put.push(read_out_on(engine, gpu_engine_export_read(engine, made, width, height)));
            for frame in [made, shown] {
                // A film's frame past the picture both ways, its rows
                // further apart than it is wide.
                let (film_width, film_height) = (width.next_multiple_of(2) + 6, height.next_multiple_of(2) + 4);
                let shape = [width, height, film_width, film_height, film_width.next_multiple_of(4) + 8];
                let rgb = gpu_engine_export_shown_over_ground(export, engine, frame, width, height, 0x07_0605, -1);
                for readout in [
                    gpu_engine_export_shown_nv12(export, engine, frame, shape.as_ptr()),
                    gpu_engine_export_shown_clear(export, engine, frame, width, height, 128),
                    gpu_engine_export_shown_opaque(export, engine, frame, width, height),
                    gpu_engine_export_shown_straight(export, engine, frame, width, height),
                    gpu_engine_export_shown_png_rgba(export, engine, frame, width, height),
                    gpu_engine_export_png_of(export, engine, rgb, width, height, 3),
                    rgb,
                ] {
                    put.push(read_out_on(engine, readout));
                }
            }
            for frame in [made, picture, shown] {
                gpu_engine_export_shown_free(frame);
            }
        }
        // Every one freed is home as this body runs.
        engine.on_thread(|| ());
        put
    }

    /// How many buffers it has made, its frames' and what they were read
    /// back through.
    fn made(&self) -> (u64, u64) {
        (self.engine.exported.made(), self.engine.read_back.made())
    }

    fn kept(&self) -> (u64, u64) {
        (self.engine.exported.bytes(), self.engine.read_back.bytes())
    }

    /// A surface of a shot made and let go of, and the texture it was.
    fn shot(&self, width: u32, height: u32, bgra: bool) -> wgpu::Texture {
        // SAFETY: the engine is live; the surface is let go of once, and its
        // texture is read before.
        let texture = unsafe {
            let surface = gpu_engine_surface_of_a_shot(&self.engine, width, height, bgra);
            assert!(!surface.is_null(), "{}", last_error());
            assert!(gpu_engine_surface_handle(surface).is_null(), "nothing shows it");
            let texture = (*gpu_engine_surface_texture(surface)).clone();
            gpu_engine_surface_free(surface);
            texture
        };
        self.engine.on_thread(|| ());
        texture
    }
}

impl Drop for Own {
    fn drop(&mut self) {
        // SAFETY: made in [`Own::new`], and let go of once.
        unsafe { gpu_engine_export_free(self.export) };
    }
}

// A run's frames make their buffers once, and each frame puts what one in
// buffers made new put, whatever the last left there: the ground left
// clear, the words past a picture's last byte, all of it.
#[test]
fn a_runs_frames_are_made_in_the_buffers_of_the_first_and_hold_nothing_of_it() {
    let own = Own::new();
    let new = own.frames(37, 21);
    assert!(new.iter().any(|put| put.iter().any(|&byte| byte != 0)), "the premise: the frames hold a picture");
    own.frames(37, 21);
    let made = own.made();
    assert!(made.0 > 0 && made.1 > 0, "the premise: both kinds are spares");
    for _ in 0..3 {
        own.engine.exported.scribble(&own.engine);
        own.engine.read_back.scribble(&own.engine);
        for (at, (put, new)) in own.frames(37, 21).iter().zip(&new).enumerate() {
            assert!(put == new, "put {at}");
        }
    }
    assert_eq!(own.made(), made, "each took its buffers again");
}

// What a conversion puts lies in a spare as the frame it reads does: made
// anew it would be a frame's bytes from the device again, each frame.
#[test]
fn what_a_conversion_puts_is_a_spare_as_its_frame_is() {
    let own = Own::new();
    let (engine, export) = (&own.engine, own.export);
    // SAFETY: all are live, made on `engine`, and let go of once.
    unsafe {
        let frame = ground(export, engine, 37, 21, 0);
        engine.on_thread(|| ());
        assert_eq!(engine.exported.made(), 1, "the premise: the frame is one");
        read_out_on(engine, gpu_engine_export_shown_straight(export, engine, frame, 37, 21));
        assert_eq!(engine.exported.made(), 2, "and what was put of it");
        gpu_engine_export_shown_free(frame);
    }
}

// A PNG is packed of the bytes its picture's pass put, not of all its
// buffer has room for: a buffer kept from a larger frame holds that
// frame's past them.
#[test]
fn a_png_of_more_than_its_colours_put_is_refused_in_a_larger_frames_buffer() {
    let own = Own::new();
    let (engine, export) = (&own.engine, own.export);
    own.frames(64, 64);
    // SAFETY: all are live, made on `engine`, and let go of once.
    unsafe {
        let frame = ground(export, engine, 2, 2, 0);
        let made = own.made();
        let rgb = gpu_engine_export_shown_over_ground(export, engine, frame, 2, 2, 0, -1);
        engine.on_thread(|| ());
        assert_eq!(own.made(), made, "the premise: in a larger frame's buffer");
        let readout = gpu_engine_export_png_of(export, engine, rgb, 4, 4, 3);
        assert!(!gpu_engine_readout_map(engine, readout), "nothing was put");
        assert_eq!(last_error(), "its bytes take 48; the buffer has 12");
        gpu_engine_readout_free(readout);
        gpu_engine_readout_free(rgb);
        gpu_engine_export_shown_free(frame);
    }
}

// A frame none kept holds lets go of them all, and one smaller is made in
// what a larger left: cels each cut to its own box leave no buffer of
// every size there was.
#[test]
fn a_frame_none_kept_holds_lets_go_of_the_smaller_ones() {
    let engine = an_engine_of_its_own();
    let frame = |bytes| drop(engine.exported.of_a_frame(&engine, bytes));
    let read = |bytes| engine.read_back.given(engine.read_back.to_read(&engine, bytes));
    for bytes in [MIB, 2 * MIB, 4 * MIB] {
        frame(bytes);
        read(bytes);
        assert_eq!((engine.exported.bytes(), engine.read_back.bytes()), (bytes, bytes), "{bytes}: of this one alone");
    }
    frame(MIB);
    read(MIB);
    assert_eq!((engine.exported.made(), engine.read_back.made()), (3, 3), "the smaller made in the larger's");
    assert_eq!((engine.exported.bytes(), engine.read_back.bytes()), (4 * MIB, 4 * MIB));
}

// What was read back through a buffer the CPU mapped is kept once it is
// mapped no more, and mapped again for the next; one whose map was
// refused, or that was never mapped, is let go of: it may be the CPU's
// still, and the device refuses a copy into it.
#[test]
fn only_a_copy_that_was_mapped_is_kept_for_the_next() {
    let engine = an_engine_of_its_own();
    let of = |word: u32| {
        let out = engine.exported.of_a_frame(&engine, 64);
        engine.queue.write_buffer(out.buffer(), 0, &word.to_le_bytes());
        Readout { out: Some(out), bytes: 64, home: None, mapped: None }
    };
    let read = |readout: &Readout| {
        let mut word = [0u8; 4];
        let rows = Rows { offset: 0, stride: 4, row_bytes: 4, rows: 1 };
        // SAFETY: `word` holds the row.
        unsafe { readout.rows(rows, word.as_mut_ptr(), 4) }.expect("read");
        u32::from_le_bytes(word)
    };
    engine.on_thread(|| {
        for word in [7, 8, 9] {
            let mut readout = of(word);
            readout.map(&engine).unwrap_or_else(|| panic!("mapped: {}", last_error()));
            assert_eq!(read(&readout), word);
            assert_eq!(engine.read_back.bytes(), 0, "its own while it is read");
            drop(readout);
            assert_eq!((engine.read_back.made(), engine.read_back.bytes()), (1, 64), "kept, and taken again");
        }
        for ended in [None, Some(Err("the device is lost".to_owned()))] {
            let mut readout = of(1);
            readout.staged(&engine).expect("a copy");
            readout.mapped = ended;
            drop(readout);
            assert_eq!(engine.read_back.bytes(), 0, "not mapped: let go of");
        }
    });
    engine.wait().expect("the device refused nothing");
}

// 🗣️유저 2026-11-20 (spares.rs): 「손을 떼면 바로 놓는다」 — an export's
// buffers are let go of at the hand's rest as a walk's are, one that comes
// home after it too, counted among the bytes kept for no picture, and
// given back where memory is asked for.
#[test]
fn an_exports_buffers_are_let_go_of_at_a_rest_and_given_back_with_the_idle_bytes() {
    let own = Own::new();
    let engine = &own.engine;
    // SAFETY: the engine is live through every call; a rest is waited for.
    let idle = || unsafe { gpu_engine_pictures_idle_bytes(engine) };
    let rest = || {
        unsafe { gpu_engine_pictures_rest(engine, Listener::of(told), numbered()) };
        engine.on_thread(|| ());
    };
    let before = idle();
    own.frames(37, 21);
    own.shot(37, 21, false);
    let kept = own.kept();
    assert!(kept.0 > 0 && kept.1 > 0, "the premise: both kept past the frame");
    assert_eq!(engine.shots.bytes(), 37 * 21 * 4, "and the surface it was shot on");
    let all = kept.0 + kept.1 + engine.shots.bytes();
    assert_eq!(idle(), before + all, "counted among the bytes kept for no picture");
    let held = engine.exported.of_a_frame(engine, 64);
    let read = engine.read_back.to_read(engine, 64);
    rest();
    assert_eq!(own.kept(), (0, 0), "let go of at the rest");
    assert_eq!(engine.shots.bytes(), 0);
    drop(held);
    engine.read_back.given(read);
    assert_eq!(own.kept(), (0, 0), "and what comes home after it");
    own.frames(37, 21);
    own.shot(37, 21, false);
    assert_ne!(own.kept(), (0, 0), "a frame is a hand at work: kept");
    assert_ne!(engine.shots.bytes(), 0);
    // SAFETY: as above.
    unsafe { gpu_engine_pictures_give_back(engine, 0) };
    assert_eq!(own.kept(), (0, 0), "given back where memory is asked for");
    assert_eq!(engine.shots.bytes(), 0);
}

// A run's shots are shown on one surface: the next takes the last's, just
// its size and its texels' order, and one of another lets go of it. What no
// device makes is refused, and says why.
#[test]
fn a_shot_is_shown_on_the_surface_of_the_last_of_its_size() {
    let own = Own::new();
    let shots = &own.engine.shots;
    let first = own.shot(37, 21, false);
    assert_eq!((first.width(), first.height(), first.format()), (37, 21, wgpu::TextureFormat::Rgba8Unorm));
    assert!(own.shot(37, 21, false) == first, "the last one's");
    assert_eq!(shots.made(), 1);
    // SAFETY: the engine is live; each surface is let go of once, and its
    // texture is read before.
    let [one, other] = unsafe {
        let both = [(); 2].map(|()| gpu_engine_surface_of_a_shot(&own.engine, 37, 21, false));
        let textures = both.map(|surface| (*gpu_engine_surface_texture(surface)).clone());
        for surface in both {
            gpu_engine_surface_free(surface);
        }
        textures
    };
    own.engine.on_thread(|| ());
    assert!(one == first && other != first, "one in hand is no one else's");
    let made = shots.made();
    assert_eq!(made, 2);
    let others = [(21, 37, false), (20, 37, false), (20, 37, true)];
    let others = others.into_iter().filter(|(.., bgra)| ways(&own.engine).any(|way| way == *bgra));
    for (at, (width, height, bgra)) in others.enumerate() {
        let shot = own.shot(width, height, bgra);
        assert_eq!((shot.width(), shot.height()), (width, height));
        assert_eq!(shot.format(), crate::platform::surface_format(bgra));
        assert_eq!(shots.made(), made + at as u64 + 1, "{width} x {height}, bgra {bgra}: one of its own");
        assert_eq!(shots.bytes(), u64::from(width * height) * 4, "the one before let go of");
    }
    let most = own.engine.device().limits().max_texture_dimension_2d;
    for (width, height, why) in [
        (0, 4, "a 0 × 4 surface".to_owned()),
        (4, most + 1, format!("a 4 × {} surface, past the device's {most} texels a side", most + 1)),
    ] {
        // SAFETY: the engine is live.
        assert!(unsafe { gpu_engine_surface_of_a_shot(&own.engine, width, height, false) }.is_null());
        assert_eq!(last_error(), why);
    }
}

// Let go of with no one waiting for it, an export's buffers are dropped on
// the engine's thread for pages, as a walk's are (spares.rs: the driver's
// letting go of one stood 48 to 62 ms on the Surface).
#[test]
fn an_exports_buffers_drop_on_the_engines_thread_for_pages() {
    let engine = an_engine_of_its_own();
    let pages = engine.on_pages_thread(|| std::thread::current().id());
    assert_ne!(pages, engine.on_thread(|| std::thread::current().id()), "the premise: not the bodies' thread");
    let (tell, told) = std::sync::mpsc::channel();
    let telling = || {
        let tell = tell.clone();
        move || drop(tell.send(std::thread::current().id()))
    };
    engine.exported.unwaited(telling());
    engine.read_back.unwaited(telling());
    engine.shots.unwaited(telling());
    for _ in 0..3 {
        assert_eq!(told.recv_timeout(std::time::Duration::from_secs(20)), Ok(pages));
    }
}
