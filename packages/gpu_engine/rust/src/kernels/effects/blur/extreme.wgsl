// fx Minimax, a way a pass or more (extreme.rs): each pixel the most — or
// the least — of what lies about it, a channel at a time, straight, the
// alpha as the colours; past what is drawn it is clear and black: a grey
// picture's dilation and erosion by a square, and by one and then the other
// its opening and closing (Serra, "Image Analysis and Mathematical
// Morphology", 1982).
//
// ↩️Till 2026-12-26 it was 「After Effects' own, bit for bit (검증 2026-12-23,
// on what-reads-round-a-pixel-joins-the-fx-list)」 — what is past what is
// drawn, and what a clear pixel hands on, among it —, and the sums are the
// same still; what they stand on is told anew since (유저: our own, on
// published formulas — card effects-made-our-own-way).
//
// The most of the most is the most, so where a way goes in passes what each
// put is the next one's to read — straight between them, for a pixel that is
// clear itself may hold what lies about it for the pass after it.
//
// Its own word: whether it is the most (1) or the least (0), and which
// channels change (2, 4, 8 and 16, red's to alpha's) — the rest a pixel's
// own.
//
// Needs way.wgsl before it.

// The straight pixel the pass reads at `p` along `line`: one that is clear
// holds no colour, handed in.
fn extreme_tap(line: i32, p: i32) -> vec4<u32> {
  if ((way_.ends & 1u) == 0u) {
    return way_tap(line, p);
  }
  let place = way_place(line, p);
  let pixel = held_straight(place.x, place.y);
  return select(vec4<u32>(0u), pixel, way_reads(line, p) & (pixel.w != 0u));
}

@compute @workgroup_size(8, 8, 1)
fn extreme_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let id = held_id(here);
  let p = way_.first + i32(id.x);
  let line = way_.line_first + i32(id.y);
  if (p >= way_.end || line >= way_.line_end) {
    return;
  }
  // The least is the most of what each falls short of the whole by: a
  // number's every bit turned.
  let turned = vec4<u32>(select(65535u, 0u, (way_.own & 1u) == 1u));
  let own = extreme_tap(line, p);
  var most = own ^ turned;
  for (var i = 1; i <= i32(way_.each_side); i++) {
    let on = i * i32(way_.stride);
    most = max(most, max(extreme_tap(line, p - on) ^ turned, extreme_tap(line, p + on) ^ turned));
  }
  let changes = (vec4<u32>(way_.own) & vec4<u32>(2u, 4u, 8u, 16u)) != vec4<u32>(0u);
  var made = select(own, most ^ turned, changes);
  if ((way_.ends & 2u) != 0u) {
    made = blend_premultiplied(made);
  }
  way_put(line, p, made);
}
