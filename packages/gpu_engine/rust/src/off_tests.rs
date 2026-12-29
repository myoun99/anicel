//! What the app compiles ahead, made off its isolates.

use std::sync::Arc;
use std::time::Duration;

use super::{Bundle, gpu_engine_made_off, gpu_engine_made_off_free, gpu_engine_made_off_made};
use crate::device::{gpu_engine_close, gpu_engine_stand_hold, gpu_engine_stand_let};
use crate::kernels::dab::abi::{gpu_engine_blurs_free, gpu_engine_stroke_bytes, gpu_engine_stroke_free};
use crate::kernels::flood::abi::gpu_engine_floods_free;
use crate::kernels::mask::abi::gpu_engine_selection_masks_free;
use crate::kernels::pool::folded_tests::{numbered, told, told_within};
use crate::testing::{an_abi_engine_of_its_own, an_engine_of_its_own, first_engine, last_error};
use crate::told::Listener;

/// As long as a telling is waited for before its test fails.
const LONG: Duration = Duration::from_secs(120);

// 🔬The first stroke of a launch made its pages at its first pen-down, and
// that screen took 61 ms on the Surface (검증/서피스 2026-12-16): the
// stroke the app compiles ahead holds its first page — of the planes, 16
// MiB, and of the view, 8 — before any pen is down.
#[test]
fn the_stroke_compiled_ahead_holds_its_first_page() {
    let bundle = Bundle::named("stroke").expect("the app's name of it");
    // SAFETY: the engine is the tests' own, alive for the whole run.
    let (made, ok) = unsafe { bundle.made(first_engine(), std::ptr::null_mut(), false, &[]) };
    assert!(ok, "{}", last_error());
    let stroke = made.cast();
    // SAFETY: a stroke just made, no pile of it on its way; freed here.
    unsafe {
        assert_eq!(gpu_engine_stroke_bytes(stroke), 24 << 20);
        gpu_engine_stroke_free(stroke);
    }
}

// 🚨An app whose GPU did not answer closes its engine for another, whatever
// is still being made on it (card the-android-app-died-as-it-made-its-fill-
// kernels): each thread making a bundle holds the engine till it is through.
// The three that were on their way there, both times it was seen.
#[test]
fn an_engine_closed_as_bundles_are_made_on_it_stands_till_they_are() {
    let engine = an_abi_engine_of_its_own();
    // Every clone of the engine's has these ([`crate::device::Engine`]).
    // SAFETY: the engine is live.
    let stands = Arc::downgrade(unsafe { &(*engine).compiles });
    let making: Vec<_> = ["floods", "selectionMasks", "blurs"]
        .into_iter()
        .map(|name| {
            let number = numbered();
            // SAFETY: the engine is live as the bundle is asked for.
            let off = unsafe {
                gpu_engine_made_off(
                    engine,
                    name.as_ptr(),
                    name.len(),
                    std::ptr::null_mut(),
                    false,
                    std::ptr::null(),
                    0,
                    Listener::of(told),
                    number,
                )
            };
            assert!(!off.is_null(), "{}", last_error());
            (name, off, number)
        })
        .collect();
    // SAFETY: closed once, and asked nothing after.
    unsafe { gpu_engine_close(engine) };
    for (name, off, number) in making {
        assert_eq!(told_within(number, LONG), Some(true), "{name}");
        // SAFETY: what each made is its own kind, freed once, and what
        // handed it over after it was told.
        unsafe {
            let made = gpu_engine_made_off_made(off);
            match name {
                "floods" => gpu_engine_floods_free(made.cast()),
                "selectionMasks" => gpu_engine_selection_masks_free(made.cast()),
                _ => gpu_engine_blurs_free(made.cast()),
            }
            gpu_engine_made_off_free(off);
        }
    }
    goes(&stands);
}

/// Waits till what `of` is a hold of goes, as nobody holds it any more.
fn goes<T>(of: &std::sync::Weak<T>) {
    let since = std::time::Instant::now();
    while of.strong_count() > 0 {
        assert!(since.elapsed() < LONG, "still held");
        std::thread::sleep(Duration::from_millis(5));
    }
}

// The last of an engine goes on its own thread, whatever thread held it: a
// thread that is through with it waits for nothing.
#[test]
fn an_engine_held_apart_is_let_go_of_on_its_own_thread() {
    let engine = an_engine_of_its_own();
    let stands = Arc::downgrade(&engine.compiles);
    let held = engine.held_apart();
    // SAFETY: the engine is live; the stand is let go of once.
    let stand = unsafe { gpu_engine_stand_hold(&engine) };
    drop(engine);
    drop(held);
    assert!(stands.strong_count() > 0, "let go of on this thread");
    // SAFETY: as above.
    assert!(unsafe { gpu_engine_stand_let(stand) }, "it stood");
    goes(&stands);
}
