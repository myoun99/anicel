// A stroke's dabs piled on its 16-bit plane — 3단계's dab kernel
// (gpu-canonical-store ⑥, 1a (3/3 보탬)). A thread holds one pixel of a
// stroke tile and walks the dabs that reach the tile in the stroke's order:
// a dab reads what the ones before it left, so the order is the law. The
// pixel is read once, piled in registers, and written back with its bytes.
// The walk is pile.wgsl's, over the pages the stroke's tiles are kept on;
// this file has what a dab lays, which the blur brush's dab reads too
// (blur.wgsl).
//
// 🚨A STROKE PILES UP ON A 16-BIT PLANE (ABI 40; board
// `one-pixel-steps-change-a-brush-with-its-size` Q2, 유저 2026-10-01 「a는
// 제안한대로 16비트?」). Every dab rounded what it left to a byte and the
// next dab read that byte back, so a soft tail laying under half a level a
// dab never piled up at all, and the rest piled up one rounding a dab — 10
// levels off a float pile at flow 3%, size 160 (measured). The bytes are
// the plane's view (blend_pack8). ↩️The law's text stood beside the Dart
// reference's `StrokePixel` till 2026-11-14, which went with the commit
// off the engine's grid.
//
// Integers only, every intermediate inside u32 or i32, as blend.wgsl — a
// picture tip's box past them on wide.wgsl's words (`dab_tip_boxed`). A dab
// comes as integers — mod.rs turns the app's numbers into them, the one
// place a float becomes one —: its centre in 1/256 px, its tables on the
// 16-bit scale. How a dab lays what it lays is the blend family's: over is
// blend_composite's normal, the one over the engine has, and erase is
// blend_erase.
//
// Needs shared/isqrt.wgsl, shared/wide.wgsl, blend/blend.wgsl and
// shared/tile.wgsl before it.

// The plan: its head; the textures, kept from pile to pile; then the
// pile's own — the stroke tiles, TILE_WORDS each; the lists of the dabs
// that reach each, a dab's record's place a word; the records, DAB_WORDS
// each; the tables, an entry a word. Every place is a word of the plan.
@group(0) @binding(0) var<storage, read> plan: array<u32>;

// The head: where the tiles start; the stroke's paper — its texture's
// place, NO_TABLE for none; its side; a pixel's step across it in 1/65536
// texel; and 1 where its height cuts (高さ) —; and the view of its second
// tip — the mode, NO_TABLE for none, and the density.
const HEAD_TILES: u32 = 0u;
const HEAD_PAPER: u32 = 1u;
const HEAD_PAPER_SIDE: u32 = 2u;
const HEAD_PAPER_STEP: u32 = 3u;
const HEAD_PAPER_HEIGHT: u32 = 4u;
const HEAD_SECOND: u32 = 5u;
const HEAD_SECOND_DENSITY: u32 = 6u;

// A stroke tile: its column and row on the canvas's grid, its slot, where
// its list starts and how long it is, where on the paper its first column
// and row lie, in 1/65536 texel, and the workgroups a pile walks on it —
// the first across and down, and the end of each, a byte each, lowest
// first (pile.wgsl).
const TILE_COLUMN: u32 = 0u;
const TILE_ROW: u32 = 1u;
const TILE_SLOT: u32 = 2u;
const TILE_FIRST: u32 = 3u;
const TILE_COUNT: u32 = 4u;
const TILE_PAPER_ACROSS: u32 = 5u;
const TILE_PAPER_DOWN: u32 = 6u;
const TILE_WALKED: u32 = 7u;
const TILE_WORDS: u32 = 8u;

// A dab's record. The centre is in 1/256 px; the region, the pixels it may
// touch, [left, right) by [top, bottom). The colour is its three bytes,
// red lowest; norm, opacity and flow are on the 16-bit scale, the contrast
// in 1/256. A table's place is NO_TABLE where it has none.
const DAB_CX: u32 = 0u;
const DAB_CY: u32 = 1u;
const DAB_LEFT: u32 = 2u;
const DAB_TOP: u32 = 3u;
const DAB_RIGHT: u32 = 4u;
const DAB_BOTTOM: u32 = 5u;
const DAB_FLAGS: u32 = 6u;
const DAB_COLOUR: u32 = 7u;
const DAB_NORM: u32 = 8u;
const DAB_OPACITY: u32 = 9u;
const DAB_FLOW: u32 = 10u;
const DAB_CONTRAST: u32 = 11u;
const DAB_EVENING: u32 = 12u;
// A round tip's or a bitmap tip's, distances in units of the shift they
// are taken at (1a 보탬 기하): the shift; the guard, at or past which along
// either axis nothing is laid; the turn's cosine and sine in Q15 and the
// roundness's inverse in Q16; the most the major axis and the minor —
// before it is stretched — reach, the major's being a round tip's reach
// and a bitmap's radius.
const DAB_SHIFT: u32 = 13u;
const DAB_GUARD: u32 = 14u;
const DAB_COS: u32 = 15u;
const DAB_SIN: u32 = 16u;
const DAB_INVERSE: u32 = 17u;
const DAB_MAJOR: u32 = 18u;
const DAB_MINOR: u32 = 19u;
// A round tip's: its inner radius — signed, under 0 where it has none —,
// the tables' entries per unit of a distance in Q(DAB_POINT), the entries a
// row holds where the tables are square (0 where they run along the
// radius), and the two tables.
const DAB_INNER: u32 = 20u;
const DAB_SCALE: u32 = 21u;
const DAB_POINT: u32 = 22u;
const DAB_ROW: u32 = 23u;
const DAB_COVERAGE: u32 = 24u;
const DAB_PILE: u32 = 25u;
// A bitmap tip's: its texels, a side's worth a row, NO_TABLE for any other
// dab — or, where it has a box, its summed table —, and its side.
const DAB_TIP: u32 = 26u;
const DAB_SIDE: u32 = 27u;
// How much of the paper it takes, on the 16-bit scale — NO_TABLE where it
// takes none.
const DAB_DENSITY: u32 = 28u;
// A bitmap tip's box: half its width along the tip's rows and half down its
// columns, in 2^-15 texel — 0 for none —, and its area, their product four
// times over, low word then high.
const DAB_HALF_ACROSS: u32 = 29u;
const DAB_HALF_DOWN: u32 = 30u;
const DAB_AREA: u32 = 31u;

// A dab's flags, the ones this kernel reads (mod.rs's, beside `Dab`; the
// numbers were the C dab kernel's QA_DAB_FLAG_* and outlived it).
const DAB_ERASE: u32 = 1u;
const DAB_ROUND: u32 = 2u;
const DAB_THRESHOLD: u32 = 32u;
const DAB_EDGE_HELD: u32 = 128u;
const DAB_SECOND: u32 = 256u;

const NO_TABLE: u32 = 0xffffffffu;
// What dab_source gives where a dab lays nothing: no alpha is as high.
const NOTHING: u32 = 0xffffffffu;

// low to high by f15/32768, rounded — every table read's last step. Signed:
// a table may fall. |high - low|·32767 stays under 2^31.
fn dab_lerp(low: u32, high: u32, f15: u32) -> u32 {
  let rise = (i32(high) - i32(low)) * i32(f15);
  return u32(i32(low) + ((rise + 16384) >> 15u));
}

// The table at entry `index` and f15/32768 of the way to the next.
fn dab_between(index: u32, f15: u32) -> u32 {
  return dab_lerp(plan[index], plan[index + 1u], f15);
}

// d rounded to `shift` fewer bits, a half going up.
fn dab_shrunk(d: i32, shift: u32) -> i32 {
  if (shift == 0u) {
    return d;
  }
  return (d + (1 << (shift - 1u))) >> shift;
}

// Where a distance lands in the dab's tables: the entry, and the next 15
// bits of the way to the one after, cut. The distance is under 2^15 and the
// scale under 2^17, so their product stays in u32; the point is 15 or more
// (mod.rs refuses a table finer than that).
fn dab_entry(at: u32, distance: u32) -> vec2<u32> {
  let position = distance * plan[at + DAB_SCALE];
  let point = plan[at + DAB_POINT];
  return vec2<u32>(position >> point, (position >> (point - 15u)) & 0x7fffu);
}

// A square table at (across, down): along the row, then down.
fn dab_square(table: u32, row: u32, across: vec2<u32>, down: vec2<u32>) -> u32 {
  let above = table + down.x * row + across.x;
  return dab_lerp(
    dab_between(above, across.y),
    dab_between(above + row, across.y),
    down.y,
  );
}

// (dx, dy) in the tip's own frame: turned, its minor axis stretched to the
// major — or nothing past the tip: either axis past the major's reach. The minor is first held to its own reach,
// which keeps the stretch's product in u32. |dx|, |dy| are under the guard,
// under 2^15, so each product of the turn stays under 2^30. A circle turns
// by nothing and stretches by 1 (cos 32768, sin 0, inverse 65536), and
// comes out as it went in, to the bit.
fn dab_turned(at: u32, dx: i32, dy: i32) -> vec3<i32> {
  let cos = bitcast<i32>(plan[at + DAB_COS]);
  let sin = bitcast<i32>(plan[at + DAB_SIN]);
  let u = (dx * cos - dy * sin + 16384) >> 15u;
  let v = (dx * sin + dy * cos + 16384) >> 15u;
  let major = plan[at + DAB_MAJOR];
  if (u32(abs(u)) > major || u32(abs(v)) > plan[at + DAB_MINOR]) {
    return vec3<i32>(0, 0, 0);
  }
  let stretched = (u32(abs(v)) * plan[at + DAB_INVERSE] + 32768u) >> 16u;
  if (stretched > major) {
    return vec3<i32>(0, 0, 0);
  }
  return vec3<i32>(u, select(i32(stretched), -i32(stretched), v < 0), 1);
}

// Where u lands on a bitmap tip of `side` texels over [-radius, radius]:
// one past its texel — t = 2(u + radius)·side − 2·radius over 4·radius
// texels (1a 보탬), a texel on so that it is never under 0 —, and the next
// 15 bits of the way to the one after, cut. 4·radius is under 2^17 and the
// side at most 16384, so t and the remainder's shift stay in u32.
fn dab_texel(u: i32, radius: u32, side: u32) -> vec2<u32> {
  let span = 4u * radius;
  let t = 2u * u32(u + i32(radius)) * side + 2u * radius;
  return vec2<u32>(t / span, ((t % span) << 15u) / span);
}

// The tip's texel one past (column, row) — 0 off the tip, as the C engine
// reads one.
fn dab_tip_texel(tip: u32, side: u32, column: u32, row: u32) -> u32 {
  if (column == 0u || row == 0u || column > side || row > side) {
    return 0u;
  }
  return plan[tip + (row - 1u) * side + column - 1u];
}

// What a bitmap tip lays at (u, v), between its four nearest texels: along
// the row, then down — or over its box. ↩️The app's Dart read it so too
// (`sampleBrushTipMaskCoverage` · `sampleBrushTipMaskBoxed`) till
// 2026-12-17.
fn dab_tip(at: u32, tip: u32, u: i32, v: i32) -> u32 {
  if (plan[at + DAB_HALF_ACROSS] != 0u) {
    return dab_tip_boxed(at, tip, u, v);
  }
  let radius = plan[at + DAB_MAJOR];
  let side = plan[at + DAB_SIDE];
  let x = dab_texel(u, radius, side);
  let y = dab_texel(v, radius, side);
  let top = dab_lerp(
    dab_tip_texel(tip, side, x.x, y.x),
    dab_tip_texel(tip, side, x.x + 1u, y.x),
    x.y,
  );
  let bottom = dab_lerp(
    dab_tip_texel(tip, side, x.x, y.x + 1u),
    dab_tip_texel(tip, side, x.x + 1u, y.x + 1u),
    x.y,
  );
  return dab_lerp(top, bottom, y.y);
}

// 🚨★★★A PICTURE TIP'S STEP SMOOTHS IT WHERE IT IS READ (H60, 유저 I-86
// 2026-11-15 「팁이 소재면 aa off하면 소재 팁 그대로인거고 거기서 aa추가하면
// 추가로 aa 적용되는거고」 · H60-Q2 (a) 「연산은 하나, 자리는 클튜대로」): what
// it lays at (u, v) is the picture as dab_tip reads it — linear between
// texels, nothing past its square — averaged over a box DAB_HALF_ACROSS each
// way along its rows and DAB_HALF_DOWN down its columns about the pixel's
// centre (the app's `brushTipBoxCoverage`). The tip comes as its summed
// table (mod.rs `Texture::summed`), so any box is a few of its words, and
// a dab of any size reads the one table.
// ↩️Till 2026-12-14 the app smoothed the picture itself before it came
// here, one bake on the CPU and one texture for each width a dab asked
// (`brushTipMaskSmoothedCached`, 16 kept a tip): a pressure stroke of a
// pencil met 80 widths and the iPad stalled half a second at its end on
// the bakes (board a-stroke-end-stalls-half-a-second-on-ipad, 유저 「근본/
// 구조적으로 해결. 급하게 땜빵하지않고」).
//
// The sum is exact — the takes 2^-31 a unit, their products on wide.wgsl's
// words — and rounds once, as it is shared over the box's area.
fn dab_tip_boxed(at: u32, table: u32, u: i32, v: i32) -> u32 {
  let radius = plan[at + DAB_MAJOR];
  let side = plan[at + DAB_SIDE];
  let half_across = plan[at + DAB_HALF_ACROSS];
  let half_down = plan[at + DAB_HALF_DOWN];
  let across = dab_axis(dab_texel(u, radius, side), half_across, side);
  let down = dab_axis(dab_texel(v, radius, side), half_down, side);
  var sum: Wide128;
  if (max(half_across, half_down) < 32768u) {
    sum = dab_near_sum(table, side, across, down);
  } else {
    sum = dab_box_sum(table, side, across, down);
  }
  // The sum is 2^-62 alpha-texel² a unit, under 2^94, and the area 2^-30
  // texel² a unit: a level's 257 of the sum over 2^32 of the area. The 32
  // bits dropped move it under 257 / area of a unit, the area never under
  // 64² (mod.rs `box_half`).
  let area = Wide(plan[at + DAB_AREA], plan[at + DAB_AREA + 1u]);
  return wide128_divr(wide_times_u32(sum.yz, 257u), area, 16u).x;
}

// What a box takes of the tip, 2^-62 a unit: each row part's take of what
// the box's width takes of it (`dab_taken`).
fn dab_box_sum(table: u32, side: u32, across: DabAxis, down: DabAxis) -> Wide128 {
  let row0 = dab_parts(table, side, across, down.ends_low.x);
  let row1 = dab_parts(table, side, across, down.ends_low.y);
  let row2 = dab_parts(table, side, across, down.ends_low.z);
  let row3 = dab_parts(table, side, across, down.ends_high.x);
  let row4 = dab_parts(table, side, across, down.ends_high.y);
  let row5 = dab_parts(table, side, across, down.ends_high.z);
  // The whole rows take all of theirs, 2^31; each end row its share.
  let whole = dab_taken(across.takes, dab_parts_between(row3, row2));
  var sum = Wide128(whole.x << 31u, (whole.x >> 1u) | (whole.y << 31u), whole.y >> 1u, 0u);
  let first = dab_taken(across.takes, dab_parts_between(row1, row0));
  let second = dab_taken(across.takes, dab_parts_between(row2, row1));
  let last_but_one = dab_taken(across.takes, dab_parts_between(row4, row3));
  let last = dab_taken(across.takes, dab_parts_between(row5, row4));
  sum = wide128_add(sum, wide_times_u32(first, down.takes.x));
  sum = wide128_add(sum, wide_times_u32(second, down.takes.y));
  sum = wide128_add(sum, wide_times_u32(last_but_one, down.takes.z));
  return wide128_add(sum, wide_times_u32(last, down.takes.w));
}

// dab_box_sum of a box under two texels each way — a big dab's: the box is
// its step's width in pixels a texel's share of them, so a tip 256 texels
// a side is read here from 384 px across at 3단계's 3 px and from 128 at
// 1단계's 1 —, the same sum read cheaper: such a box
// ends at most two texels past the one it starts in, so it reaches four
// texels each way, no whole one between, and each holds a byte. They are
// read as bytes, from the picture beside the table (mod.rs
// `Texture::summed`), two words a row; each product of a take and a byte is
// split at 2^16 to stay in u32. The sum is the one dab_box_sum makes of the
// table, to the bit: each part the table gives such a box is one texel, or
// none where the box's end is held to the tip — and there the picture
// holds a 0 about its edge.
// 🔬The RTX 4080, 6000 dabs 400 px across over 16 tiles, the dab pass end
// to end, medians of nine (one run each, the machine busy — ±10%): the read
// between texels 783 ms, a box of 0.63 texels over 36 words of the table
// 1031 ms, over its 16 for three texels each way 922 ms, as bytes 958 ms.
fn dab_near_sum(table: u32, side: u32, across: DabAxis, down: DabAxis) -> Wide128 {
  let picture = table + (side + 1u) * (side + 1u);
  let width = side + 5u;
  let at = down.start * width + across.start;
  let first = dab_near_taken(across.near, dab_near_texels(picture, at));
  let second = dab_near_taken(across.near, dab_near_texels(picture, at + width));
  let third = dab_near_taken(across.near, dab_near_texels(picture, at + 2u * width));
  let fourth = dab_near_taken(across.near, dab_near_texels(picture, at + 3u * width));
  var sum = wide_times_u32(first, down.near.x);
  sum = wide128_add(sum, wide_times_u32(second, down.near.y));
  sum = wide128_add(sum, wide_times_u32(third, down.near.z));
  return wide128_add(sum, wide_times_u32(fourth, down.near.w));
}

// The four bytes of the picture from its byte `at`, four a word: of the
// word it is in and the next. A shift of 32 is one of 0 in WGSL, the next
// word's whole then — and none of it is taken.
fn dab_near_texels(picture: u32, at: u32) -> vec4<u32> {
  let word = picture + (at >> 2u);
  let shift = (at & 3u) * 8u;
  let next = select(plan[word + 1u] << (32u - shift), 0u, shift == 0u);
  let bytes = (plan[word] >> shift) | next;
  return (vec4<u32>(bytes) >> vec4<u32>(0u, 8u, 16u, 24u)) & vec4<u32>(255u);
}

// What a near box's width takes of a row's four texels, 2^-31 a unit:
// dab_taken of those parts, each take split at 2^16 — its top under 2^15,
// a byte by four of either under 2^26.
fn dab_near_taken(takes: vec4<u32>, texels: vec4<u32>) -> Wide {
  let high = dot(takes >> vec4<u32>(16u), texels);
  let low = dot(takes & vec4<u32>(0xffffu), texels);
  return wide_add(Wide(high << 16u, high >> 16u), Wide(low, 0u));
}

// One way of a tip's box: where its five parts end on the summed table — a
// word k sums the texels before k, so an end is a texel on —: the texel the
// box starts in, the one after it, the whole ones between, the texel it
// ends in and the one after that; and what the box takes of each end
// texel, 2^-31 a unit — the integral over the box of the tent that texel
// is read by. A whole texel's tent lies in the box, all of it taken. Where
// the box ends in the texel it starts in or the next, the parts past it
// are empty and the texels it reaches take what both its ends give them.
struct DabAxis {
  ends_low: vec3<u32>,
  ends_high: vec3<u32>,
  takes: vec4<u32>,
  // A box under two texels' four texels from the one before its first:
  // where the picture beside the table has the first (dab_near_sum), and
  // what the box takes of each.
  start: u32,
  near: vec4<u32>,
}

// The box half `half` each way of `centre` — dab_texel's place, a texel on
// and 15 bits of the way to the next — on a tip of `side`: its ends a
// texel and a fraction f, each tent read to an end giving 1 - (1 - f)²/2
// of its texel and the next tent f²/2.
// 🚨THE TAKES ARE CHOSEN BY SELECT, NOT BY IF (board
// a-big-picture-tips-box-lays-other-bytes-each-time-on-the-galaxy,
// 브러시/렌더링 12-15): the Galaxy Tab's Adreno laid other bytes each time
// where the pixels of a wave took the branches apart — a box under two
// texels whose ends fall on both sides of a texel's edge —, a tenth of the
// pixels up to 8% over, and the same bytes each time once the three were
// worked out for every pixel and selected. `boxed_tests.rs` reads this
// function for an if.
fn dab_axis(centre: vec2<u32>, half: u32, side: u32) -> DabAxis {
  let at = i32((centre.x << 15u) | centre.y);
  let low = at - i32(half);
  let high = at + i32(half);
  let first = low >> 15u;
  let last = high >> 15u;
  let f_low = u32(low & 0x7fff);
  let f_high = u32(high & 0x7fff);
  let g_low = 32768u - f_low;
  let g_high = 32768u - f_high;
  let whole = 0x80000000u;
  // A box ending two texels or more past its first; one; none — each
  // worked out, the ones not taken wrapping in u32 unread.
  let apart = vec4<u32>(
    g_low * g_low,
    whole - f_low * f_low,
    whole - g_high * g_high,
    f_high * f_high,
  );
  let next = vec4<u32>(apart.x, whole - g_high * g_high - f_low * f_low, 0u, apart.w);
  let within = vec4<u32>(g_low * g_low - g_high * g_high, f_high * f_high - f_low * f_low, 0u, 0u);
  let takes = select(select(apart, next, last - first == 1), within, last == first);
  let between = max(last - 1, first + 1);
  let end = max(last, between);
  let top = vec3<i32>(i32(side));
  // A box ending a texel or none past its first leaves the parts after
  // its second empty but its last: that texel's take is the last.
  let near = select(vec4<u32>(takes.xy, takes.w, 0u), takes, last - first == 2);
  return DabAxis(
    vec3<u32>(clamp(vec3<i32>(first - 1, first, first + 1), vec3<i32>(0), top)),
    vec3<u32>(clamp(vec3<i32>(between, end, max(last + 1, end)), vec3<i32>(0), top)),
    takes,
    u32(first + 1),
    near,
  );
}

// What each part of a box's width holds of some rows: its four end texels'
// columns, then its whole ones'.
struct DabParts {
  ends: vec4<u32>,
  between: u32,
}

// The parts of `across` summed over the table's rows before `row`.
fn dab_parts(table: u32, side: u32, across: DabAxis, row: u32) -> DabParts {
  let at = table + row * (side + 1u);
  let low = vec3<u32>(
    plan[at + across.ends_low.x],
    plan[at + across.ends_low.y],
    plan[at + across.ends_low.z],
  );
  let high = vec3<u32>(
    plan[at + across.ends_high.x],
    plan[at + across.ends_high.y],
    plan[at + across.ends_high.z],
  );
  return DabParts(
    vec4<u32>(low.y - low.x, low.z - low.y, high.y - high.x, high.z - high.y),
    high.x - low.z,
  );
}

// The parts over the rows from `above`'s row to `below`'s — wrapped in
// u32, each a true sum under 2^32.
fn dab_parts_between(below: DabParts, above: DabParts) -> DabParts {
  return DabParts(below.ends - above.ends, below.between - above.between);
}

// What a box's width takes of `parts`, 2^-31 a unit: each end texel's
// column by its take, the whole ones' all — under 2^63, as every part
// holds under 2^32 together.
fn dab_taken(takes: vec4<u32>, parts: DabParts) -> Wide {
  var sum = Wide(parts.between << 31u, parts.between >> 1u);
  sum = wide_add(sum, wide_mul_u32(takes.x, parts.ends.x));
  sum = wide_add(sum, wide_mul_u32(takes.y, parts.ends.y));
  sum = wide_add(sum, wide_mul_u32(takes.z, parts.ends.z));
  return wide_add(sum, wide_mul_u32(takes.w, parts.ends.w));
}

// Pixel `local` of a tile on the paper, along one axis: the texel before
// its centre, and the next 15 bits of the way to the one after, cut. The
// tile's first pixel lies at `phase`; each pixel on is a step further —
// c(x) = ((2x + 1)·step >> 1) mod side·2^16 (mod.rs's paper_at). The step
// is taken a texel and a fraction apart, the texels wrapped by the side,
// so every term stays in u32: the phase, the texels and the texel added
// to keep half a texel back above 0 each under side·2^16 ≤ 2^30, the
// fraction's product under 2^23. What a whole number of sides more adds
// the side wraps away when read.
fn dab_paper_along(phase: u32, local: u32, side: u32) -> vec2<u32> {
  let step = plan[HEAD_PAPER_STEP];
  let texels = (local * (step >> 16u)) % side;
  let at = phase + (texels << 16u) + local * (step & 0xffffu);
  let before = at + (side << 16u) - 32768u;
  return vec2<u32>((before >> 16u) % side, (before & 0xffffu) >> 1u);
}

// What the paper stands at pixel (lx, ly) of the tile at `tile`: between
// its four nearest texels, along the row, then down, wrapping as it tiles
// the canvas (↩️the Dart dab loop held it in a lattice per axis till
// 2026-11-14, the app's Dart `sampleBrushTipMaskTiledCoverage` till
// 2026-12-17). Every dab on the pixel
// meets the same paper, so it is read once, before the walk.
fn dab_paper(tile: u32, lx: u32, ly: u32) -> u32 {
  let paper = plan[HEAD_PAPER];
  let side = plan[HEAD_PAPER_SIDE];
  let x = dab_paper_along(plan[tile + TILE_PAPER_ACROSS], lx, side);
  let y = dab_paper_along(plan[tile + TILE_PAPER_DOWN], ly, side);
  let next = (x.x + 1u) % side;
  let row = paper + y.x * side;
  let below = paper + ((y.x + 1u) % side) * side;
  return dab_lerp(
    dab_lerp(plan[row + x.x], plan[row + next], x.y),
    dab_lerp(plan[below + x.x], plan[below + next], x.y),
    y.y,
  );
}

// What a round tip lays at (u, v) and what of it piles — the pile read
// only where the tip holds an edge (DAB_EDGE_HELD), and 0 elsewhere, as
// the C engine leaves it.
fn dab_round(at: u32, flags: u32, u: i32, v: i32) -> vec2<u32> {
  let reach = plan[at + DAB_MAJOR];
  let across = u32(abs(u));
  let down = u32(abs(v));
  let held = (flags & DAB_EDGE_HELD) != 0u;
  let row = plan[at + DAB_ROW];
  if (row != 0u) {
    // A small circle, read by its square's whole area at (|dx|, |dy|).
    let i = dab_entry(at, across);
    let j = dab_entry(at, down);
    var pile = 0u;
    if (held) {
      pile = dab_square(plan[at + DAB_PILE], row, i, j);
    }
    return vec2<u32>(dab_square(plan[at + DAB_COVERAGE], row, i, j), pile);
  }
  // round(√n) >= reach exactly when n + reach > reach², so a pixel past
  // the reach takes no root.
  let n = across * across + down * down;
  if (n + reach > reach * reach) {
    return vec2<u32>(0u);
  }
  let distance = isqrt_round(n);
  if (i32(distance) <= bitcast<i32>(plan[at + DAB_INNER])) {
    return vec2<u32>(W_ONE, W_ONE);
  }
  let entry = dab_entry(at, distance);
  var pile = 0u;
  if (held) {
    pile = dab_between(plan[at + DAB_PILE] + entry.x, entry.y);
  }
  return vec2<u32>(dab_between(plan[at + DAB_COVERAGE] + entry.x, entry.y), pile);
}

// The brush's own EDGE on a coverage, before anything tiles over it (유저
// 확정): a cut at half, or a contrast about half — 256, a contrast of 1,
// gives the coverage back. ⚠️Laid here and nowhere else: ahead of the
// second tip and the paper (`dab_source`), so tightening the edge hardens
// the SILHOUETTE and leaves the texture inside it soft. Behind them it
// would binarize a textured brush whole, which is a different brush.
// ↩️The law's text stood in the app's Dart tile kernel
// (`blendDabTilesDart`) till 2026-11-14, when that kernel went.
fn dab_edge(at: u32, flags: u32, cover: u32) -> u32 {
  if ((flags & DAB_THRESHOLD) != 0u) {
    return select(0u, W_ONE, cover >= 32768u);
  }
  let spread = (i32(cover) - 32768) * i32(plan[at + DAB_CONTRAST]);
  return u32(clamp(((spread + 128) >> 8u) + 32768, 0, i32(W_ONE)));
}

// What a dab would lay whole, through its share (`evenedLaid`): the table's
// 1025 entries span 0..=1, and a 1026th repeats the last, so `whole` at 1
// reads its pair like any other.
fn dab_even(at: u32, whole: u32) -> u32 {
  let table = plan[at + DAB_EVENING];
  if (table == NO_TABLE) {
    return whole;
  }
  let scaled = whole * 1024u;
  let index = scaled / W_ONE;
  let f15 = ((scaled - index * W_ONE) * 32768u) / W_ONE;
  return dab_between(table + index, f15);
}

// Whether the dab erases: a second tip's dab piles on its plane as any dab
// piles over its alpha — over, never an erase — and the view shows it.
fn dab_erases(flags: u32) -> bool {
  return (flags & (DAB_ERASE | DAB_SECOND)) == DAB_ERASE;
}

// What the dab whose record is at `at` lays at the pixel (x, y) over a
// stroke standing `under` high there: its source alpha, or NOTHING.
fn dab_source(at: u32, x: i32, y: i32, under: u32, paper: u32) -> u32 {
  if (x < bitcast<i32>(plan[at + DAB_LEFT]) || x >= bitcast<i32>(plan[at + DAB_RIGHT])
      || y < bitcast<i32>(plan[at + DAB_TOP]) || y >= bitcast<i32>(plan[at + DAB_BOTTOM])) {
    return NOTHING;
  }
  let flags = plan[at + DAB_FLAGS];
  // A square dab covers its region whole.
  var cover = W_ONE;
  var pile = 0u;
  let tip = plan[at + DAB_TIP];
  if ((flags & DAB_ROUND) != 0u || tip != NO_TABLE) {
    // The pixel's centre from the dab's, in 1/256 px, then shifted.
    let shift = plan[at + DAB_SHIFT];
    let dx = dab_shrunk(x * 256 + 128 - bitcast<i32>(plan[at + DAB_CX]), shift);
    let dy = dab_shrunk(y * 256 + 128 - bitcast<i32>(plan[at + DAB_CY]), shift);
    // Nothing at or past the guard along either axis — and so nothing
    // below overflows, however far the region runs.
    let guard = plan[at + DAB_GUARD];
    if (u32(abs(dx)) >= guard || u32(abs(dy)) >= guard) {
      return NOTHING;
    }
    let turned = dab_turned(at, dx, dy);
    if (turned.z == 0) {
      return NOTHING;
    }
    if (tip != NO_TABLE) {
      cover = dab_tip(at, tip, turned.x, turned.y);
    } else {
      let laid = dab_round(at, flags, turned.x, turned.y);
      cover = laid.x;
      pile = laid.y;
    }
    if (cover == 0u) {
      return NOTHING;
    }
  }
  cover = dab_edge(at, flags, cover);
  if (cover == 0u) {
    return NOTHING;
  }
  // 🚨★★★THE EDGE DOES NOT PILE (board a-one-pixel-dab-drops-out-by-
  // where-it-lies Q4, 유저 2026-10-25 「AA 가장자리는 쌓이지 않는다」;
  // ↩️the app's Dart `edgeCeiling` till 2026-12-17): of what the tip
  // covers here only its PILE adds up where dabs overlap; the rest is its
  // edge, and sets how high the stroke may come here — this share of the
  // dab's opacity. Over nothing a dab lays its coverage, as it always did;
  // a line's cross-section is one dab's.
  var ceiling = W_ONE;
  if ((flags & DAB_EDGE_HELD) != 0u && pile > cover) {
    ceiling = blend_div(cover, pile);
  }
  // The paper, after the edge and its ceiling (`dab_edge` has why): it
  // takes from what the dab covers, not from how high the stroke may come.
  let density = plan[at + DAB_DENSITY];
  if (plan[HEAD_PAPER] != NO_TABLE && density != NO_TABLE) {
    if (plan[HEAD_PAPER_HEIGHT] != 0u) {
      // 高さ: the coverage times the density is how deep the dab reaches
      // into the paper, and it touches where the paper rises above that
      // floor — fully a quarter above it: narrow, so the dab's edge is the
      // paper's edge, a grain one texel across one texel and not a soft
      // blur of it. ↩️The app's Dart held the law too (`paperHeightCoverage`,
      // its band `paperHeightBand`) till 2026-12-17.
      let touched = (i32(paper) + i32(blend_mul(density, cover)) - 65535) * 4;
      cover = u32(clamp(touched, 0, 65535));
    } else {
      cover = blend_mul(cover, W_ONE - density + blend_mul(density, paper));
    }
  }
  let opacity = plan[at + DAB_OPACITY];
  let effective = blend_mul(opacity, cover);
  if (effective == 0u) {
    return NOTHING;
  }
  let norm = plan[at + DAB_NORM];
  let flow = plan[at + DAB_FLOW];
  if (dab_erases(flags) || (opacity == W_ONE && ceiling == W_ONE)) {
    return dab_even(at, blend_mul(blend_mul(norm, effective), flow));
  }
  // 🚨A DAB'S OPACITY IS THE LEVEL IT SETTLES AT (`GpuDab.opacity`): it
  // raises the stroke towards it, never past.
  let settle = blend_mul(opacity, ceiling);
  if (under >= settle) {
    return NOTHING;
  }
  var share = W_ONE;
  if (cover < ceiling) {
    share = blend_div(cover, ceiling);
  }
  let whole = dab_even(at, blend_mul(blend_mul(norm, share), flow));
  return blend_mul(whole, blend_div(settle - under, W_ONE - under));
}

// The first tip's dab whose record is at `at` laid on `under`, the pixel at
// (x, y).
fn dab_lay(at: u32, x: i32, y: i32, under: vec4<u32>, paper: u32) -> vec4<u32> {
  let source = dab_source(at, x, y, under.w, paper);
  if (source == NOTHING) {
    return under;
  }
  if (dab_erases(plan[at + DAB_FLAGS])) {
    return blend_erase(source, under);
  }
  let colour = plan[at + DAB_COLOUR];
  let laid = vec4<u32>(colour & 0xffu, (colour >> 8u) & 0xffu, (colour >> 16u) & 0xffu, 0u) * 257u;
  return blend_composite(BLEND_NORMAL, vec4<u32>(laid.xyz, source), under);
}
