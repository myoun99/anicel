// Shared box blur — draws what Box blur draws, but a group of 16 × 16
// pixels reads the input once between them: each keeps its own pixel in
// the group's memory, waits at a barrier till every one has, then reads its
// neighbours there. It shows what a group may share, and how.
//
// Where the groups fall on the canvas is the host's to choose, run by run,
// so what a group shares speeds a pixel up and never changes it: a
// neighbour outside the group is read from the input, as Box blur reads
// every one.
//
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 PARK GUNWOO — the Anicel fx plugin SDK's LICENSE.

// The group's pixels, one cell each, by its invocation's index. A plain
// store goes to the invocation's own cell alone, and the cells are read
// only after the barrier — what lets every device draw the same.
var<workgroup> pixels: array<u32, 256>;

// The radius in output pixels, as Box blur has it: times the canvas's
// scale (Q.16), in whole pixels cut down, at most 64.
fn radius() -> i32 {
  let canvas = clamp(anicel_value(0, 0), 0, 64 << 16u);
  return min(((canvas >> 8u) * (anicel_scale() >> 8u)) >> 16u, 64);
}

@compute @workgroup_size(16, 16)
fn anicel_render(
  @builtin(global_invocation_id) at: vec3<u32>,
  @builtin(local_invocation_id) own: vec3<u32>,
  @builtin(local_invocation_index) cell: u32,
) {
  let here = anicel_here();
  pixels[cell] = anicel_in(here.x, here.y);
  workgroupBarrier();
  let r = radius();
  var sum = vec4<u32>(0u);
  for (var dy = -r; dy <= r; dy++) {
    for (var dx = -r; dx <= r; dx++) {
      // The neighbour's place in the group, or past its edge.
      let x = i32(own.x) + dx;
      let y = i32(own.y) + dy;
      var word = 0u;
      if (x >= 0 && x < 16 && y >= 0 && y < 16) {
        word = pixels[y * 16 + x];
      } else {
        word = anicel_in(here.x + dx, here.y + dy);
      }
      sum += unpack4xU8(word);
    }
  }
  let n = u32((2 * r + 1) * (2 * r + 1));
  anicel_out(pack4xU8((sum + vec4<u32>(n / 2u)) / n));
}

fn anicel_reach() -> u32 {
  return u32(radius());
}

// What a pixel spends at the most, as Box blur says it: twice what its
// loops' turns come to.
fn anicel_spends() -> u32 {
  let side = u32(2 * radius() + 1);
  return side * (30u + side * 340u);
}
