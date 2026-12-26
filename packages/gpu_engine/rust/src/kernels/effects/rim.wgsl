// fx Bevel Edges: the paper as a slab whose edges are cut away aslant, four
// slopes that meet along its corners' diagonals, each lit by how squarely it
// faces a light (Lambert's cosine law) — a pixel by how much of it each
// covers (Catmull, "A hidden-surface algorithm with anti-aliasing", 1978),
// its alpha kept.
//
// ⛔NO SLOPE IS DEFINED HERE — the app makes the words
// (`core/lit_rim.dart`, which runs the same steps over the one pixel the
// eyedropper reads). They are eleven, i32s, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0…3    the paper's left, top, right and bottom
//   4      how far in from its edges the slopes go, 1024 to the pixel
//   5…7    how much red, green and blue are lit on the right, of 65535 — on
//          the left as much darker
//   8…10   and at the bottom, on the top as much darker

fn rim_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// How much of a pixel `deep` pixels in from its side that side's slope
// covers, of 1024, across and down — on a diagonal half of what the two
// meeting there do, a square's corner `covers` wide.
fn rim_covers(deep: vec2<i32>, halved: bool) -> vec2<i32> {
  let covers = clamp(rim_word(4u) - deep * 1024, vec2<i32>(0), vec2<i32>(1024));
  return select(covers, (covers * (2048 - covers)) >> vec2<u32>(11u), halved);
}

fn rim_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let first = vec2<i32>(rim_word(0u), rim_word(1u));
  let end = vec2<i32>(rim_word(2u), rim_word(3u));
  if (any(at < first) | any(at >= end)) {
    return pixel;
  }
  let near = at - first;
  let far = end - 1 - at;
  let deep = min(near, far);
  // What the right's and the bottom's cover, less the left's and the top's:
  // in the middle of an odd paper the two may meet.
  let halved = deep.x == deep.y;
  let most = rim_covers(far, halved) - rim_covers(near, halved);
  let faces = select(most, vec2<i32>(0), deep > deep.yx);
  // At most 65535 · 2048 either way: an i32.
  let across = vec3<i32>(rim_word(5u), rim_word(6u), rim_word(7u));
  let down = vec3<i32>(rim_word(8u), rim_word(9u), rim_word(10u));
  let lit = (across * faces.x + down * faces.y + 512) >> vec3<u32>(10u);
  return vec4<u32>(vec3<u32>(clamp(vec3<i32>(pixel.xyz) + lit, vec3<i32>(0), vec3<i32>(65535))), pixel.w);
}
