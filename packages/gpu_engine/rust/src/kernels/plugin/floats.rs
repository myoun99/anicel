//! Whether the engine's device works a float out as every other does: asked
//! of it once a run, before the first plugin that holds one is opened on it
//! (`Plugin::open`).
//!
//! 🚨WHY A DEVICE IS ASKED: a plugin's floats are answered by the host's own
//! (fx_wgsl's same.rs), and those stand on a device's sum and product being
//! the nearest float. 📐No specification says they are: D3D 11 lets a device
//! cut the rest off, Metal's (8.2) lets one round toward zero, and Vulkan's
//! leaves it to each. Every device met takes the nearest, but one that did
//! not — or a driver taken newer that stopped — would draw another picture
//! of the same project and say nothing.
//!
//! 🗣️유저 2026-12-30: 「전플랫폼 동일결과는 지켜지는거지? 그거만 지켜지면 뭘
//! 하든 상관없어」, and 관제's question of the same day, whether it still is
//! once a driver or an OS has changed (card a-plugin-may-draw-with-floats-
//! and-the-devices-limits). So such a plugin is refused there, with why, and
//! one of integers is opened as ever.

use fx_wgsl::{Kernel, open};

use super::Plugin;
use super::pace::{Batches, square};
use crate::device::Engine;
use crate::kernels::shared::kept_or_made;
use crate::{fail, last_error};

/// What a plugin that holds floats is refused with on a device that works
/// them out another way.
pub(super) const UNLIKE: &str =
    "this device rounds floats otherwise than the rest do, so a picture drawn with them would differ on it";

/// The side of the picture a device is asked for.
pub(super) const SIDE: usize = 40;

/// Five questions, a row each in turn, over two numbers of a pixel's own —
/// from one to two and from a quarter to a half, so that the true sum and
/// the true product of nearly any two lie between two floats: a sum, a
/// product, one after the other, a quotient and a root. All else a plugin
/// does with floats is made of these.
pub(super) const ASKED: &str = "@compute @workgroup_size(8, 8)\n\
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n\
  let here = anicel_here();\n\
  let word = anicel_in(here.x, here.y);\n\
  let a = bitcast<f32>(0x3f800000u | (word & 0x7fffffu));\n\
  let b = bitcast<f32>(0x3e800000u | ((word * 2654435761u) >> 9u));\n\
  let row = here.y % 5;\n\
  var made = a + b;\n\
  if (row == 1) { made = a * b; }\n\
  if (row == 2) { made = a * b + a; }\n\
  if (row == 3) { made = a / b; }\n\
  if (row == 4) { made = sqrt(a); }\n\
  anicel_out(bitcast<u32>(made));\n\
}\n\
fn anicel_reach() -> u32 { return 0u; }\n";

/// The words the numbers are made of.
pub(super) fn words() -> Vec<u32> {
    (0..(SIDE * SIDE) as u32).map(|at| at.wrapping_mul(2654435761).rotate_left(at % 31) ^ at).collect()
}

/// Nothing where the engine's device answers as every other does, or why no
/// plugin that holds floats is opened on it.
pub(super) fn answered_alike(engine: &Engine) -> Result<(), String> {
    let kernel = || open(ASKED).unwrap_or_else(|refusal| panic!("the host's sums: {refusal}"));
    let alike = match engine.plugin_floats.get() {
        Some(&alike) => alike,
        None => {
            let alike = draws(engine, kernel(), &by_the_cpu(&kernel())).ok_or_else(last_error)?;
            *kept_or_made(&engine.plugin_floats, || alike)
        }
    };
    if alike { Ok(()) } else { Err(UNLIKE.into()) }
}

/// The picture every device is to draw of `kernel`'s questions.
pub(super) fn by_the_cpu(kernel: &Kernel) -> Vec<u32> {
    let input = words();
    let mut right = vec![0; input.len()];
    kernel.render(&square(SIDE, &input, &[]), &mut right).expect("its rows have no loop to be cut in");
    right
}

/// Whether the engine's device draws `right` of `kernel` — none where it
/// fails (the last error says why).
pub(super) fn draws(engine: &Engine, kernel: Kernel, right: &[u32]) -> Option<bool> {
    let plugin = Plugin::compiled(engine, kernel).map_or_else(fail, Some)?;
    let input = words();
    let mut drawn = vec![0; input.len()];
    match plugin.run(engine, &square(SIDE, &input, &[]), &mut drawn, u64::MAX, Batches::default())? {
        Ok(_) => Some(drawn == right),
        Err(_) => fail("the host's sums were cut"),
    }
}
