// Blink — from a time on, hides the picture for the first frames of every
// beat. It shows the moment a frame is drawn at: its number, its time and
// the frames a second. A frame keeps nothing from the one before — frames
// are drawn in any order, as often as they are asked for — so each works
// out whether it is hidden from its moment alone.
//
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 PARK GUNWOO — the Anicel fx plugin SDK's LICENSE.

// A Q.16 number, whole, rounded half up.
fn whole(q16: i32) -> i32 {
  return (q16 + 32768) >> 16u;
}

// A beat — value 1, in Q.16 seconds — in whole frames: times the frames a
// second (Q.16), each cut to 8 fraction bits so the product fits an i32 for
// a beat up to 60 seconds at up to 120 frames a second. One frame at least.
fn beat_frames() -> i32 {
  return max(whole((anicel_value(1, 0) >> 8u) * (anicel_rate() >> 8u)), 1);
}

@compute @workgroup_size(16, 16)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  let own = anicel_in(here.x, here.y);
  // Its time against value 0, both Q.16 seconds; then where its number
  // falls in a beat, counted from frame 0 — the same whichever frame was
  // drawn before it.
  let blinking = anicel_time() >= anicel_value(0, 0);
  let hidden = blinking && anicel_frame() % beat_frames() < whole(anicel_value(2, 0));
  anicel_out(select(own, 0u, hidden));
}

// Each pixel reads its own place alone.
fn anicel_reach() -> u32 {
  return 0u;
}
