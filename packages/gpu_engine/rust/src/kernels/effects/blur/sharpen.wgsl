// fx Sharpen (colour.rs): a pixel taken from the four beside it, by as many
// times what it is apart from them. Straight, the alpha as the three colours
// — a clear pixel beside it is black and clear —, as After Effects' is (검증
// 2026-12-23, on what-reads-round-a-pixel-joins-the-fx-list): to 0.1 of 255.
//
// Its word: how many times, of 4096.
//
// Needs round.wgsl before it.

// The straight pixel at `at`; one that is clear holds no colour, and past
// the tiles there is none — by the first line, which no test here tells from
// its absence (held.wgsl's `held_read` has why).
fn sharpen_beside(at: vec2<i32>) -> vec4<i32> {
  if (held_tile_word(at.x, at.y) < 0) {
    return vec4<i32>(0);
  }
  let pixel = held_straight(at.x, at.y);
  return select(vec4<i32>(pixel), vec4<i32>(0), pixel.w == 0u);
}

fn sharpen_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let own = vec4<i32>(pixel);
  let beside = sharpen_beside(at - vec2<i32>(1, 0)) + sharpen_beside(at + vec2<i32>(1, 0))
      + sharpen_beside(at - vec2<i32>(0, 1)) + sharpen_beside(at + vec2<i32>(0, 1));
  let made = own + round_times(own * 4 - beside, law_word(0u));
  return vec4<u32>(clamp(made, vec4<i32>(0), vec4<i32>(65535)));
}
