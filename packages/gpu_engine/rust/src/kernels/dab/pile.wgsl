// The dab kernel's walk (dab.wgsl) over a stroke's tiles where they are
// kept, as the pool keeps a stored tile: a tile a slot of a page, its
// planes, its view and its second plane each on a page of their own, the
// three at the same k of a pass (shared/pages.rs; 캔버스 베이스 11-06
// 04:18, (가) the pool's form). A pass takes a run of the tiles.
//
// Needs dab.wgsl, then the pages named `planes`, `view` and `levels`
// (pages.rs's `Pages::named`), before it:
// - planes: a slot TILE_TEXELS pixels, two words a pixel — red and green,
//   then blue and alpha, the low half first;
// - view: their bytes (blend_pack8, dab_shown), a word a pixel — of a
//   mixing brush's stroke, how much its dabs have laid there and how much of
//   it shows, 16 bits each, the first lower: what its picture lands by
//   (mix_finish.wgsl);
// - levels: the second tip's plane, alpha alone, a word a pixel as the
//   view — where the stroke has a second tip; blank where it has none.

// The pass's run: where it starts among the plan's tiles, and where the
// plan holds each tile's k — its page's binding among the pass's.
@group(0) @binding(1) var<uniform> pile_run: vec4<u32>;

// What a stroke with a second tip shows where its first plane stands
// `first` high and its second `level` (`dualViewAlpha`, which has the
// law): the second blended over the first by the stroke's mode at its
// density — the second the source, the first the destination. Where the
// first tip laid nothing, nothing shows.
fn dab_shown(first: u32, level: u32) -> u32 {
  if (first == 0u) {
    return 0u;
  }
  let mode = plan[HEAD_SECOND];
  let density = plan[HEAD_SECOND_DENSITY];
  if (mode == BLEND_MULTIPLY) {
    // ⛔MULTIPLY KEEPS ITS OWN LINE (`dualViewLevel`): a·((1 − d) + d·s),
    // the default written plainly — the general form is the same number
    // and not the same rounding.
    return blend_mul(first, W_ONE - density + blend_mul(density, level));
  }
  // Never past W_ONE, which the C engine's double could round to: as
  // blend_mul only rises with what it multiplies, the two terms come to
  // at most W_ONE − density and density.
  return blend_mul(first, W_ONE - density) + blend_mul(density, blend_channel(mode, level, first));
}

// 🚨A TILE IS WALKED WHERE ITS DABS REACH (card push-every-hot-path-to-
// the-gpus-limit, 2026-12-18): a pass is dispatched over the most
// workgroups its run's tiles walk, and each walks its own from the first
// its record names (TILE_WALKED) — the rest stand. 🔬A tile walked whole
// was 0.29 ms of a stroke step's 0.47 of the GPU's (메인 PC, RTX 4080, a
// G pen's warm stroke) for the few pixels its dabs reach. What a pixel no
// dab reaches holds is what this walk wrote it last, under the same view
// (mod.rs `planned` has where a tile is still walked whole).
@compute @workgroup_size(8, 8)
fn walk(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_id) local: vec3<u32>,
) {
  let index = pile_run.x + group.z;
  let tile = plan[HEAD_TILES] + index * TILE_WORDS;
  let walked = plan[tile + TILE_WALKED];
  let gx = (walked & 0xffu) + group.x;
  let gy = ((walked >> 8u) & 0xffu) + group.y;
  if (gx >= ((walked >> 16u) & 0xffu) || gy >= (walked >> 24u)) {
    return;
  }
  let k = plan[pile_run.y + index];
  let lx = gx * 8u + local.x;
  let ly = gy * 8u + local.y;
  let x = bitcast<i32>(plan[tile + TILE_COLUMN]) * i32(TILE_SIDE) + i32(lx);
  let y = bitcast<i32>(plan[tile + TILE_ROW]) * i32(TILE_SIDE) + i32(ly);
  let texel = plan[tile + TILE_SLOT] * TILE_TEXELS + tile_texel(lx, ly);
  let low = texel * 2u;
  var pixel = blend_unpack16(vec2<u32>(planes_word(k, low), planes_word(k, low + 1u)));
  var paper = 0u;
  if (plan[HEAD_PAPER] != NO_TABLE) {
    paper = dab_paper(tile, lx, ly);
  }
  // A mixing brush's planes are the canvas, so what its dabs have laid is
  // kept beside them.
  let mixed = plan[HEAD_MIXED] != 0u;
  var laid = pixel.w;
  if (mixed) {
    laid = view_word(k, texel) & 0xffffu;
  }
  let shown = plan[HEAD_SECOND] != NO_TABLE;
  var level = 0u;
  if (shown) {
    level = levels_word(k, texel);
  }
  let first = plan[tile + TILE_FIRST];
  let count = plan[tile + TILE_COUNT];
  // 🚨WHAT IS SHOWN AHEAD IS NO PART OF THE STROKE (mod.rs's `Ahead`): the
  // planes keep the pixel as the last dab that stays left it, and the view
  // shows it with the rest laid over.
  let kept = plan[tile + TILE_KEPT];
  var stays = pixel;
  var stays_level = level;
  for (var each = 0u; each < count; each = each + 1u) {
    if (each == kept) {
      stays = pixel;
      stays_level = level;
    }
    let at = plan[first + each];
    let second = (plan[at + DAB_FLAGS] & DAB_SECOND) != 0u;
    let source = dab_source(at, x, y, select(laid, level, second), paper);
    if (source == NOTHING) {
      continue;
    }
    if (second) {
      // A second tip's dab piles its plane as any dab piles its alpha. On a
      // stroke with no second plane it lays nothing.
      level = blend_alpha_over(source, level);
    } else if (mixed) {
      pixel = dab_moved(at, source, pixel);
      laid = blend_alpha_over(source, laid);
    } else {
      pixel = dab_laid(at, source, pixel);
      laid = pixel.w;
    }
  }
  if (kept == count) {
    stays = pixel;
    stays_level = level;
  }
  let pair = blend_pack16(stays);
  planes_put(k, low, pair.x);
  planes_put(k, low + 1u, pair.y);
  var high = stroke_papered(laid, paper);
  if (shown) {
    levels_put(k, texel, stays_level);
    high = dab_shown(high, level);
  }
  view_put(k, texel, select(blend_pack8(vec4<u32>(pixel.xyz, high)), laid | (high << 16u), mixed));
}
