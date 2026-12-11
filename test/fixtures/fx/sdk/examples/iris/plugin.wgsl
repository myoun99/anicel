// Iris — the picture seen through a shape, as an iris in or out: inside a
// circle, a square or a diamond about a point, the picture; outside it, a
// layer laid over the picture, or a color where no layer is named. It shows
// the kinds of value the other examples do not — a point, a menu, an angle
// and a checkbox — and how to turn by an angle in integers alone.
//
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 PARK GUNWOO — the Anicel fx plugin SDK's LICENSE.

// Q.16 canvas pixels — a point's place, a number's length — in whole output
// pixels: times the canvas's scale (Q.16), rounded half up, as Shadow moves
// by. Each is cut to 8 fraction bits first, so the product fits an i32 for
// a place within 8000 canvas pixels at a scale up to 4.
fn output_pixels(canvas: i32) -> i32 {
  return ((canvas >> 8u) * (anicel_scale() >> 8u) + 32768) >> 16u;
}

// The sine of an angle in Q.16 degrees, in Q.14 — Bhaskara I's fraction,
// within 0.002 of the sine at every angle:
//   sin x° ≈ 4x(180 − x) / (40500 − x(180 − x)), for x from 0 to 180.
// The angle is cut to Q.8 degrees, so x(180 − x) — then Q.16 — fits a u32.
fn sine(degrees: i32) -> i32 {
  let turn = 360 << 8u;
  let x = ((degrees >> 8u) % turn + turn) % turn;
  let half = u32(x % (180 << 8u));
  let p = half * ((180u << 8u) - half);
  let s = i32(4u * p / (((40500u << 16u) - p) >> 16u)) >> 2u;
  return select(s, -s, x >= (180 << 8u));
}

fn cosine(degrees: i32) -> i32 {
  return sine(degrees + (90 << 16u));
}

// Whether `d`, a place from the center in output pixels, is within the
// shape value 2 picks at `radius`, turned by the angle value 3 holds.
fn within(d: vec2<i32>, radius: i32) -> bool {
  let c = cosine(anicel_value(3, 0));
  let s = sine(anicel_value(3, 0));
  // `d` turned back by the angle, in whole output pixels. The sine is Q.14,
  // so each product fits an i32 for a place within 32767 output pixels.
  let u = (d.x * c + d.y * s + 8192) >> 14u;
  let v = (d.y * c - d.x * s + 8192) >> 14u;
  let square = max(abs(u), abs(v)) <= radius;
  let shape = anicel_value(2, 0);
  if (shape == 1) {
    return square;
  }
  if (shape == 2) {
    return abs(u) + abs(v) <= radius;
  }
  // Within the square first, so the squares below fit an i32.
  return square && u * u + v * v <= radius * radius;
}

// Channel `k` of value `i`, a color (16 bits a channel), as a byte.
fn byte_of(i: i32, k: i32) -> u32 {
  return (u32(anicel_value(i, k)) * 255u + 32767u) / 65535u;
}

// `top` laid over `bottom`, both straight: each color weighed by how much
// of it shows, out of 255 × 255 — as Shadow lays the picture over its
// shadow.
fn over(top: vec4<u32>, bottom: vec4<u32>) -> u32 {
  let behind = bottom.w * (255u - top.w);
  let weight = top.w * 255u + behind;
  if (weight == 0u) {
    return 0u;
  }
  let color = (top.xyz * top.w * 255u + bottom.xyz * behind + vec3<u32>(weight / 2u)) / weight;
  return pack4xU8(vec4<u32>(color, (weight + 127u) / 255u));
}

@compute @workgroup_size(16, 16)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  let own = anicel_in(here.x, here.y);
  // A point is two words, its place across and down.
  let center = vec2<i32>(output_pixels(anicel_value(0, 0)), output_pixels(anicel_value(0, 1)));
  let inside = within(here - center, output_pixels(anicel_value(1, 0)));
  // The checkbox, 0 or 1, turns which side the picture shows on.
  if (inside != (anicel_value(6, 0) == 1)) {
    anicel_out(own);
    return;
  }
  // The layer value 5 names, or the color value 4 holds where it names
  // none (-1).
  let through = anicel_value(5, 0);
  var top = vec4<u32>(byte_of(4, 0), byte_of(4, 1), byte_of(4, 2), byte_of(4, 3));
  if (through >= 0) {
    top = unpack4xU8(anicel_row(through, here.x, here.y));
  }
  anicel_out(over(top, unpack4xU8(own)));
}

// Each pixel reads its own place alone.
fn anicel_reach() -> u32 {
  return 0u;
}
