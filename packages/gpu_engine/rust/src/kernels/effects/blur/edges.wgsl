// fx Find Edges (colour.rs): how steep a picture is at each pixel, across
// and down, by the eight round it (Sobel and Feldman, "A 3×3 isotropic
// gradient operator for image processing", 1968) — dark lines on white, or
// light ones on black. Premultiplied, so where a drawing ends there is an
// edge, a colour that does not show has none, and none is more than a pixel
// holds. The alpha is kept.
//
// ↩️Till 2026-12-26 it said 「Premultiplied, so what is clear beside a colour
// is an edge of it, and never more than a pixel holds: as After Effects' is
// (검증 2026-12-23, on what-reads-round-a-pixel-joins-the-fx-list), to 0.03
// of 255」, and the sums are the same still; what they stand on is told anew
// since (유저: our own, on published formulas — card effects-made-our-own-
// way). ⚠️The source has the eight and their weights; that they are read
// premultiplied and held to the alpha is by the reasons above alone.
//
// Its words: the paper's left, top, right and bottom; whether the lines are
// light; how much of it lies over the picture, of 65536.
//
// Needs round.wgsl before it.

// √(across² + down²), or white where it is steeper.
fn edges_steep(across: i32, down: i32) -> u32 {
  let x = min(u32(abs(across)), 65535u);
  let y = min(u32(abs(down)), 65535u);
  if (y * y >= 65535u * 65535u - x * x) {
    return 65535u;
  }
  return isqrt_round(x * x + y * y);
}

fn edges_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  // A clear pixel shows no line: what follows gives it the same (a mutant,
  // 12-23), and is spared — with a division by no alpha.
  if (pixel.w == 0u) {
    return vec4<u32>(0u);
  }
  var across = vec3<i32>(0);
  var down = vec3<i32>(0);
  for (var y = -1; y <= 1; y++) {
    for (var x = -1; x <= 1; x++) {
      let beside = vec3<i32>(round_seen(at + vec2<i32>(x, y), at).xyz);
      across += beside * x * (2 - abs(y));
      down += beside * y * (2 - abs(x));
    }
  }
  let whole = vec3<u32>(pixel.w);
  let steep = min(whole, vec3<u32>(
    edges_steep(across.x, down.x),
    edges_steep(across.y, down.y),
    edges_steep(across.z, down.z),
  ));
  let shown = select(whole - steep, steep, law_word(4u) == 1u);
  let made = held_apart(vec4<u32>(shown, pixel.w)).xyz;
  return vec4<u32>(round_laid(pixel.xyz, made, law_word(5u)), pixel.w);
}
