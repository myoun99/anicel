// What a law that makes a pixel of the ones round it reads them by: fx
// Sharpen (sharpen.wgsl), Find Edges (edges.wgsl), Emboss and Color Emboss
// (emboss.wgsl).
//
// Needs held.wgsl before it, and colour.wgsl's words of the law.

// The picture's pixel at `at`, premultiplied on the 16-bit scale — nothing
// past the tiles handed in, which hold all there is of it.
fn round_read(at: vec2<i32>) -> vec4<u32> {
  if (held_tile_word(at.x, at.y) < 0) {
    return vec4<u32>(0u);
  }
  return held_read(at.x, at.y);
}

// And the one `there` as it is seen from `at`, whose pixel the law makes: on
// the paper the paper's edge stands in for what lies past it — After Effects'
// layer ends there, and holds —; past it the picture is as it lies. The paper
// is the law's first four words.
fn round_seen(there: vec2<i32>, at: vec2<i32>) -> vec4<u32> {
  if (on_the_paper(0u, at)) {
    let paper = vec4<i32>(colour_words[0]);
    return round_read(clamp(there, paper.xy, paper.zw - 1));
  }
  return round_read(there);
}

// `share` — of 4096 — times how far two are `apart`: under 2^32 for a share
// and an `apart` whose product is under 2^40.
fn round_times(apart: vec4<i32>, share: u32) -> vec4<i32> {
  let far = vec4<u32>(abs(apart));
  let times = (far >> vec4<u32>(8u)) * share + (((far & vec4<u32>(255u)) * share) >> vec4<u32>(8u));
  return sign(apart) * vec4<i32>((times + 8u) >> vec4<u32>(4u));
}

// `laid` of 65536 of `made` over what `was`.
fn round_laid(was: vec3<u32>, made: vec3<u32>, laid: u32) -> vec3<u32> {
  return (was * (65536u - laid) + made * laid + 32768u) >> vec3<u32>(16u);
}
