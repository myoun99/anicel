//! What the app compiles ahead, made off its isolates.

use super::Bundle;
use crate::kernels::dab::abi::{gpu_engine_stroke_bytes, gpu_engine_stroke_free};
use crate::testing::first_engine;

// 🔬The first stroke of a launch made its pages at its first pen-down, and
// that screen took 61 ms on the Surface (검증/서피스 2026-12-16): the
// stroke the app compiles ahead holds its first page — of the planes, 16
// MiB, and of the view, 8 — before any pen is down.
#[test]
fn the_stroke_compiled_ahead_holds_its_first_page() {
    let bundle = Bundle::named("stroke").expect("the app's name of it");
    // SAFETY: the engine is the tests' own, alive for the whole run.
    let (made, ok) = unsafe { bundle.made(first_engine(), std::ptr::null_mut(), false, &[]) };
    assert!(ok, "{}", crate::testing::last_error());
    let stroke = made.cast();
    // SAFETY: a stroke just made, no pile of it on its way; freed here.
    unsafe {
        assert_eq!(gpu_engine_stroke_bytes(stroke), 24 << 20);
        gpu_engine_stroke_free(stroke);
    }
}
