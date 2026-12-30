//! One folder per area's kernels, and each area's session writes only its
//! own: the shaders, the driver with the C ABI it exports, and `tests.rs`,
//! which runs them on a real GPU.
//!
//! A kernel's C ABI takes the texture it writes — a surface's
//! (`gpu_engine_surface_texture`), on every platform.
//!
//! ⛔NO CPU COPY OF A KERNEL'S FORMULA, NOT EVEN AS THE TESTS' ORACLE
//! (관제's ruling on gpu-engine-skeleton, 2026-11-05). The same algorithm
//! written for the CPU and for the GPU is a copy however different the text
//! (CLAUDE.md, absolute rule 1), and brush/rendering dropped its CPU
//! reference for the same reason. A kernel is checked three ways instead:
//! the ledger `test/fixtures/fingerprints.json` — pinned once on the first
//! device that ran it, reproduced by every other —, cases worked out by
//! hand from the formula, and mutation.
//!
//! 🗣️ONE EXCEPTION, THE USER'S (2026-11-26, card a-fast-vertical-timeline-
//! scroll-paints-row-pictures-a-notch-behind-their-labels Q2 = 「합성을 CPU 에
//! 한 벌 더 두고, GPU 와 같은 바이트로 핀을 건다」, then Q3 = 「타일은 GPU
//! 셰이더로 되돌리고, CPU 판은 그 프레임에 그려야 하는 것(대신 그리기 · 손잡이)만
//! — 두 쪽을 같은 바이트로 핀」 once the CPU tile kept the UI waiting 20-30x
//! longer): the frame grid's op stream has a CPU raster
//! (`timeline/grid/cpu.rs`) beside `grid.wgsl`, for what a frame must show
//! before a tile is up — the stand-in and the grips. Its normal composite and
//! integer root are spelled beside `blend.wgsl`'s and `isqrt.wgsl`'s, and it
//! is held to the pass's bytes over 600 random tiles. No other kernel takes
//! one.

pub mod blend;
pub mod cel_pixel;
pub mod chain;
pub mod composite;
pub mod dab;
pub mod effects;
pub mod export;
pub mod fill;
pub mod flood;
pub mod fold;
pub mod letters;
pub mod mask;
pub mod mesh;
pub mod plugin;
pub mod pool;
pub mod shared;
pub mod timeline;
pub mod warp;
pub mod write;

#[cfg(test)]
mod same_floats_pass;
#[cfg(test)]
mod same_floats_probe;
