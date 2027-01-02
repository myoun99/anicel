// The row composite (gpu-canonical-store 2단계 ②③, round E1): one thread
// holds one output pixel and walks the plan's steps bottom to top, a stack
// of buffers in its registers — rows, folders and clipping groups, every
// one composited by the blend family on the 16-bit scale, with no rounding
// between rows. The pixel is rounded to a byte once, at the end.
//
// A walk the pages cannot all be bound for, or nested deeper than the
// registers hold, is cut into passes (mod.rs); between them the stack goes
// to `work` as it is, 16 bits a channel, so where the cuts fall changes no
// value. A pass holds the levels from its base up; the ones under it wait
// in `work`.
//
// The last pass puts each pixel by `put` — to_tiles.wgsl's, into output
// tiles, or to_surface.wgsl's, onto a surface — and only those inside the
// output's pixels as they are.
//
// Needs shared/isqrt.wgsl, blend/blend.wgsl, shared/wide.wgsl,
// shared/resample.wgsl, shared/tile.wgsl, effects/key.wgsl,
// effects/matrix.wgsl, shared/premultiply.wgsl and mask/byte.wgsl before
// it; defines byte.wgsl's `mask_word`.

const NO_TILE: u32 = 0xffffffffu;
// The stack levels a pass holds: as many as its plan's passes reach
// (mod.rs `Compiled`), as a pass pays for the levels compiled into it
// whether it reaches them or not.
const DEPTH: u32 = __DEPTH__u;
const STEP_WORDS: u32 = 14u;
// A row's matrix place where it runs none (mod.rs's NO_MATRIX).
const NO_MATRIX: u32 = 0xffffffffu;

const STEP_ROW: u32 = 0u;
const STEP_OPEN: u32 = 1u;
const STEP_OPEN_OPAQUE: u32 = 2u;
const STEP_CLOSE: u32 = 3u;
const STEP_CLOSE_ATOP: u32 = 4u;
const STEP_SOLID: u32 = 5u;
const STEP_MARK: u32 = 6u;
const STEP_CLOSE_IN_PLACE: u32 = 7u;
const STEP_QUAD: u32 = 8u;
const STEP_WITHIN: u32 = 9u;
const STEP_CLOSE_MATTE: u32 = 10u;
const STEP_STILL: u32 = 11u;
const STEP_OPEN_COPY: u32 = 12u;
const STEP_CLOSE_MIXED: u32 = 13u;

// One pass: the steps it runs, the stack depth it takes, the output tiles
// it covers and the words each takes in the plan, where in the plan its
// first output tile's place is (to_tiles.wgsl), where its table of pages
// is — which binding holds each page
// of the pool (shared/pages.rs's NO_PAGE where it binds none) — the lowest stack
// level it holds, the output's pixels, [left, right) × [top, bottom), and
// the rows of the plan's mask its output tiles lie on: where in `work`
// they start, its box's pixels across, the rows there, a row's words, and
// the canvas pixel the first of them starts at.
struct Pass {
  step_begin: u32,
  step_end: u32,
  depth_in: u32,
  first: u32,
  last: u32,
  tiles_at: u32,
  tile_words: u32,
  tile_count: u32,
  places_at: u32,
  pages_at: u32,
  base: u32,
  left: i32,
  top: i32,
  right: i32,
  bottom: i32,
  mask_at: u32,
  mask_width: u32,
  mask_height: u32,
  mask_stride: u32,
  mask_left: i32,
  mask_top: i32,
}

@group(0) @binding(0) var<uniform> pass_: Pass;
// Steps (STEP_WORDS each), then the rows' tile maps, their key chains and
// colour matrices,
// their R1 maps, each pass's table of pages, the output tiles, and where
// each is put.
@group(0) @binding(1) var<storage, read> plan: array<u32>;
// The stack between passes, two words a level, then the pass's rows of
// the mask.
@group(0) @binding(2) var<storage, read_write> work: array<u32>;
// The pages, stored_word, and the pages a pass puts on come before this
// (shared/pages.wgsl, shared/stored.wgsl and shared/page_put.wgsl).
//__OUTPUT__

// byte.wgsl's host: the pass's rows of the mask are in `work`.
fn mask_word(at: u32) -> u32 {
  return work[at];
}

// key.wgsl's host: a chain's runs are in the plan.
fn key_word(at: u32) -> u32 {
  return plan[at];
}

// matrix.wgsl's host: a row's matrix is in the plan.
fn matrix_word(at: u32) -> u32 {
  return plan[at];
}

// The keys of the row of step `at` over its stored `word`: each run of its
// chain in order, every one against the word's own alpha.
fn row_keyed(at: u32, word: u32) -> u32 {
  let chain = plan[at + 11u];
  let original = word >> 24u;
  var keyed = word;
  for (var run = 0u; run < plan[chain]; run++) {
    keyed = key_rgba8(plan[chain + 1u + run], keyed, original);
  }
  return keyed;
}

// R1's source: the stored word of the row of step `at` at its own (x, y),
// keyed — nothing where it has no tile, where the tile's page is outside
// the step's, or where this pass binds no such page. At `at | MASK_SOURCE`
// it is the plan's mask as a picture instead: its byte at (x, y) the
// word's alpha, nothing past the box (step_sampled) — but whole there as
// far as a range mark's words 3 to 6 say (mod.rs's Step::Mark).
//
// A step: kind, mode, opacity, the first and last page it lays tiles from,
// map_at, the map's first tile column and row, its columns and rows, where
// its R1 map is, where its key chain's list is, whether the plan's mask
// covers it, and where its colour matrix is. A close: kind, mode, opacity,
// then nothing up to the last word: where the matrix it closes through is.
//
// What the workgroup put in the window of step `at` is read from there
// (stage_row): the word stored_texel gives, read once for all of them.
//
// ⛔NO TAP IS ASKED WHETHER IT FALLS IN THE BOX: every one does
// (stage_box_of). Asked, a box that missed some would read them as before
// and only be slower, which no byte pin sees; unasked, it reads wrong
// words, which the pins do (2026-11-24: the box's place moved off its
// taps passed every pin while the question stood).
fn resample_texel(at: u32, x: i32, y: i32) -> u32 {
  if (at == stage_at) {
    let across = u32(x - stage_box.x);
    let down = u32(y - stage_box.y);
    return stage_words[down * u32(stage_box.z) + across];
  }
  return stored_texel(at, x, y);
}

fn stored_texel(at: u32, x: i32, y: i32) -> u32 {
  if (composite_with_mask && (at & MASK_SOURCE) != 0u) {
    let mask = MaskPlane(pass_.mask_at, pass_.mask_width, pass_.mask_height, pass_.mask_stride);
    let byte = mask_byte_of(mask, u32(x - pass_.mask_left), u32(y - pass_.mask_top));
    // 🚨THE BIT IS TURNED OFF BY ^, NEVER BY & ~ (board
    // a-held-fill-shows-its-checker-on-the-canvas-alone-on-the-galaxy,
    // 검증/메인PC 12-25): by `at & ~MASK_SOURCE` the Galaxy Tab's Adreno
    // found no mark at the step, and a held fill's checker lay nowhere past
    // the tiles that are drawn on. The `if` above holds the bit set, so
    // the two are one number. `tests.rs` reads this function for the other.
    return select(byte, 255u, mark_past(at ^ MASK_SOURCE, x, y)) << 24u;
  }
  let entry = tile_entry(at, x, y);
  if (entry == NO_TILE) {
    return 0u;
  }
  // A page the pass binds none of is NO_PAGE, no case of page_word's.
  let k = plan[pass_.pages_at + (entry >> 16u)];
  return row_keyed(at, stored_word(k, entry & 0xffffu, tile_texel(u32(x), u32(y))));
}

// Whether step `at` is a range mark that lies whole at (x, y), past its
// mask's box. ⚠️A row this pass was given none of the mask's bytes for is
// past the box: it is given every row its steps read (mod.rs's read_band).
fn mark_past(at: u32, x: i32, y: i32) -> bool {
  if (plan[at] != STEP_MARK) {
    return false;
  }
  let first = bitcast<vec2<i32>>(vec2<u32>(plan[at + 3u], plan[at + 4u]));
  let end = bitcast<vec2<i32>>(vec2<u32>(plan[at + 5u], plan[at + 6u]));
  let here = vec2<i32>(x, y);
  // A pixel past the box's left or top wraps past its width or height.
  let column = u32(x - pass_.mask_left);
  let row = u32(y - pass_.mask_top);
  return all(here >= first) && all(here < end) && (column >= pass_.mask_width || row >= pass_.mask_height);
}

// Where the tile set of step `at` has its tile under its own pixel (x, y):
// the page over the slot, as its map holds it — NO_TILE where it has none
// there, or one on a page outside the step's.
fn tile_entry(at: u32, x: i32, y: i32) -> u32 {
  let column = (x >> 7u) - bitcast<i32>(plan[at + 6u]);
  let row = (y >> 7u) - bitcast<i32>(plan[at + 7u]);
  let columns = plan[at + 8u];
  if (column < 0 || row < 0 || u32(column) >= columns || u32(row) >= plan[at + 9u]) {
    return NO_TILE;
  }
  let entry = plan[plan[at + 5u] + u32(row) * columns + u32(column)];
  let page = entry >> 16u;
  if (page < plan[at + 3u] || page > plan[at + 4u]) {
    return NO_TILE;
  }
  return entry;
}

// What the row of step `at` shows of the `word` R1 laid for it, straight
// on the 16-bit scale: the word through the row's colour matrix, where it
// runs one (step_sampled).
fn row_shown(at: u32, word: u32) -> vec4<u32> {
  var shown = word;
  let matrix = plan[at + 13u];
  if (matrix != NO_MATRIX) {
    shown = matrix_rgba8(matrix, word);
  }
  return blend_unpack8(shown);
}

// The map of step `at` — a row's, or a range mark's.
fn step_map(at: u32) -> ResampleMap {
  let m = plan[at + 10u];
  return resample_map(array<u32, RESAMPLE_MAP_WORDS>(
    plan[m], plan[m + 1u], plan[m + 2u], plan[m + 3u], plan[m + 4u], plan[m + 5u], plan[m + 6u],
    plan[m + 7u], plan[m + 8u], plan[m + 9u], plan[m + 10u], plan[m + 11u], plan[m + 12u],
    plan[m + 13u], plan[m + 14u], plan[m + 15u],
  ));
}

// resample_texel's source for the plan's mask, above step `at`'s own: no
// binding holds 2^31 words of plan.
const MASK_SOURCE: u32 = 0x80000000u;

// Whether a pass meets a step under the plan's mask, fixed when its
// pipeline is made as R1's modes are (mod.rs's Compiled): a pass with none
// has the mask's source and the mark compiled out. No byte changes — a
// pass meets only the steps it was compiled for — but time: holding them,
// a pass for sixteen turned Pick rows and no mask took 34.0 ms over 1024²
// where it takes 32.6, as before they were (RTX 4080, DX12, 2026-11-06).
// No test here can see it.
override composite_with_mask: bool = true;

// Whether the pass reads what a workgroup's tents read of a row once, into
// its window (stage_row) — the composite's switch, off till it is thrown
// (mod.rs's `Composite::window`; 유저 2026-11-25 Q15).
override composite_with_window: bool = false;

// Whether every step the pass meets lays in normal — a row, a close and a
// close in place, the steps that lay in a mode of their own (mod.rs's
// `laid_in_normal`): the pass is then compiled with the one mode where it
// held thirty, as R1's modes are. No byte changes — a pass meets only the
// plans it was compiled for — but time: 🔬the Surface's Arc 140V took 42–44%
// less of the GPU over the same rows with the modes left out, the RTX 4080
// 11–13% (picture_cost's variant 5, card a-transform-drag-over-folder-rows-
// draws-a-frame-in-a-third-of-a-second, 2026-12-09) — the blend's modes, not
// its sums, held most of what a row cost a Surface.
override composite_normal_only: bool = false;

// Whether a step the pass meets reads an outline's cover — a
// quadrilateral, a cut to one (mod.rs's `outlined`): a pass with none has
// outline_cover compiled out. No byte changes, but time: 🔬the Galaxy Tab
// S9 took a plan of a row and its paper 11.7–11.9 ms with the cover in and
// 12.3–12.4 once it told the pixels it covers whole (card playback-over-
// green-frames-is-slow-on-the-tab, 2026-12-13).
override composite_with_outlines: bool = true;

// Whether a step the pass meets closes a buffer as few plans do — it cuts
// one by a matte's picture, or mixes one with what it was opened on
// (mod.rs's `matted`): a pass with none has the two compiled out, as an
// outline's cover is.
override composite_with_mattes: bool = true;

// Whether a step the pass meets lays what stands still of its plan, laid
// once before (still.wgsl; mod.rs's `Step::Still`): a pass with none has the
// read of it compiled out. No byte changes, but time — as the outlines.
override composite_with_still: bool = false;

// 🔬The composite variant a picture's pass is made under (mod.rs's
// `Plan::variant`; 🗣️유저 2026-11-26, card
// a-warm-picture-composites-six-times-slower-on-the-galaxy-tab-Q1): 0,
// every pixel as its plan lays it; for the debug window's measurement
// alone, a part of the pass left out and its pixels wrong — what a GPU
// takes its time on is what leaving that part out gives back. No blend:
// what a step lays is put on the stack's top as it is. One row: of a
// tile's rows the first alone is sampled. No read: no step is walked and
// nothing loaded, each pixel put as nothing. The stored word: a row's
// pixel is its stored tile's word under it, read with no R1. Normal only:
// every step laid in normal, whatever its mode — the pass the compiler
// writes with one mode where it wrote thirty (its pixels right where every
// row is normal). Float division: the blend's divisions taken through the
// float unit (blend.wgsl's blend_divides_by_float, which mod.rs throws for
// it) — its pixels right, the same quotients (card a-transform-drag-over-
// folder-rows-draws-a-frame-in-a-third-of-a-second, 2026-12-09: which of
// the blend's parts a Surface takes its time on).
override composite_variant: u32 = 0u;
const VARIANT_NO_BLEND: u32 = 1u;
const VARIANT_ONE_ROW: u32 = 2u;
const VARIANT_NO_READ: u32 = 3u;
const VARIANT_STORED_WORD: u32 = 4u;
const VARIANT_NORMAL_ONLY: u32 = 5u;
const VARIANT_FLOAT_DIVISION: u32 = 6u;

// What step `at` lays at canvas pixel (x, y): what its row shows — nothing
// where it is no row sampled here (`rowed`) — and the coverage it is laid
// by, for a row that shows something there and for a range mark
// (`marked`).
struct StepSample {
  shown: vec4<u32>,
  cover: u32,
}

// ⭐THE ONE PLACE A ROW IS SAMPLED: R1 (gpu-int-spec-canvas) for every
// pose, a whole-pixel move being its copy — then the row's colour matrix,
// where it runs one, on what R1 lays (row_shown): the app folds a row's
// colour effects into its paint's filter, which runs on what is drawn
// (resolveCompositeEffectPaint; 캔버스 베이스 11-06 07:48).
//
// ⚠️ONE CALL OF R1, FOR THE ROW AND THEN ITS MASK — and one of blend_laid
// in `composite`: the shader compiler writes every call out whole, with
// every mode R1 and the blend have, and the pass every plan takes (every
// mode, masked) held R1 three times and blend_laid four. DXC took 2.2 s
// over that pass on a Surface Pro 11 and takes 1.1 s over it with one of
// each, and the app's 「앱 준비」 window waits for two such passes (card
// the-wait-window-stands-seven-seconds-on-the-surface, 2026-11-13). No
// byte changes, only the compile's time; tests.rs pins the one call of
// each.
fn step_sampled(at: u32, x: i32, y: i32, rowed: bool, marked: bool) -> StepSample {
  var sampled = StepSample(vec4<u32>(0u), 255u);
  // 0 the row, 1 the plan's mask under it.
  var source = select(1u, 0u, rowed);
  let end = select(1u, 2u, rowed || marked);
  loop {
    if (source >= end) {
      break;
    }
    // The coverage step `at` is laid by at canvas pixel (x, y): the plan's
    // mask read as the step's pixels are, through its own map by R1 in its
    // mode. The mask is a plane in the step's own space — a posed row
    // reads its selection in its own artwork, as the app cuts a dab by it
    // there (piece_landing.dart `regionInArtworkSpace`, 09-25
    // a-marquee-on-a-posed-row) — and its edge is resampled as what lands
    // under it will be, so what shows while a stroke is drawn is what
    // landing it shows (「보이는 중이랑 결과랑」): exactly for a copy. A
    // step under no mask takes 255 without a second R1 for every row, so
    // it is laid at its opacity by the same multiply (R28,
    // gpu-canonical-store 11-06 06:51). A row is read under its mask only
    // where it shows something.
    let unmasked = !composite_with_mask || plan[at + 12u] == 0u;
    if (source == 1u && (unmasked || (rowed && sampled.shown.w == 0u))) {
      break;
    }
    var word: u32;
    if (composite_variant == VARIANT_STORED_WORD && source == 0u) {
      word = stored_texel(at, x, y);
    } else {
      word = resample(step_map(at), select(at, at | MASK_SOURCE, source == 1u), x, y);
    }
    if (source == 0u) {
      sampled.shown = row_shown(at, word);
    } else {
      sampled.cover = word >> 24u;
    }
    source += 1u;
  }
  return sampled;
}

// A range mark's cell along one side (fill_range_mark.dart): floor((p −
// shift) / MARK_CELL), p being whole + (rest + 2^15) / 2^16 and the shift
// Q.16 — worked on whole pixels and their rest apart, so no product of a
// far pixel's position passes an i32.
const MARK_CELL: i32 = 8;
const MARK_WHITE: u32 = 0x80ffffffu;
const MARK_BLACK: u32 = 0x80000000u;

fn mark_cell(whole: i32, rest: i32, shift: i32) -> i32 {
  let n = whole - (shift >> 16u);
  let r = rest + 32768 - (shift & 0xffff);
  let k = (n & (MARK_CELL - 1)) * 65536 + r;
  let one = MARK_CELL * 65536;
  // MARK_CELL is 2^3.
  return (n >> 3u) + select(0, -1, k < 0) + select(0, 1, k >= one);
}

// The colour range mark `at` lays at canvas pixel (x, y): where the pixel's
// centre lands in the row's space by its map — p less a half on R1's Q.16,
// as whole pixels and the rest, exact for a copy however far it moves — in
// cells pushed the way the press moved: white where their column + row is
// even, black where odd, each at half alpha (「밑 색이 살짝 보임」). Asked
// only where the mark's cover is not 0, so where the centre lands.
fn mark_colour(at: u32, x: i32, y: i32) -> vec4<u32> {
  let map = step_map(at);
  var whole: vec2<i32>;
  var rest = vec2<i32>(0);
  if (map.mode == RESAMPLE_COPY) {
    let sx = wide_add(wide(x), wide_shr(map.c, 20u));
    let sy = wide_add(wide(y), wide_shr(map.f, 20u));
    whole = vec2<i32>(bitcast<i32>(sx.x), bitcast<i32>(sy.x));
  } else if (resample_with_locate()) {
    var point: ResamplePoint;
    _ = resample_locate(map, x, y, &point);
    let u = vec2<i32>(point.u, point.v);
    whole = u >> vec2<u32>(16u);
    rest = u & vec2<i32>(0xffff);
  }
  let column = mark_cell(whole.x, rest.x, bitcast<i32>(plan[at + 1u]));
  let row = mark_cell(whole.y, rest.y, bitcast<i32>(plan[at + 2u]));
  return blend_unpack8(select(MARK_BLACK, MARK_WHITE, ((column + row) & 1) == 0));
}

// 🚨WHAT A WORKGROUP'S BLEND READS OF A ROW IT READS ONCE, INTO A WINDOW
// IT SHARES (card the-galaxy-tab-canvas-went-slow-on-build-1095,
// 2026-11-24): a pixel's tent reads every source pixel within its reach,
// and the pixels beside it read most of the same ones — each read through
// the row's tile map, its page and its keys (stored_texel). Now the
// workgroup reads the box its pixels' taps fall in once, a thread a word
// at a time, and each tap reads it from there. The words are
// stored_texel's, so no byte changes.
//
// ⛔THE WINDOW IS 1600 WORDS, 40 × 40: a block of 16 shown at 50%
// reaches 35 a side; a row whose box is past the window, under about
// 1/2.25 on a floor of 1, is read as before, every tap through
// stored_texel (screen_tests.rs pins both sides of that edge).
const STAGE_WORDS: u32 = 1600u;
const STAGE_THREADS: u32 = 256u;
const NO_STAGE: u32 = 0xffffffffu;
var<workgroup> stage_words: array<u32, STAGE_WORDS>;
// The step whose row the window holds — NO_STAGE, none — and its box:
// the first source pixel and the pixels across and down.
var<private> stage_at: u32 = NO_STAGE;
var<private> stage_box: vec4<i32>;

// The box round every tap the 16 × 16 pixels from `block` read of a
// row through `map`, an affine tent (resample_tented): the corners' centres bound all of
// theirs — a pixel's position is linear in it, and rounded it still runs
// one way along each side —, and a tap is at most the reach past its
// centre (resample_blend, and resample_flat inside it). Empty where a
// corner lands outside the source — the pixels between them land inside
// — or the box holds more than the window.
fn stage_box_of(map: ResampleMap, block: vec2<i32>) -> vec4<i32> {
  var low = vec2<i32>(0x7fffffff);
  var high = -low;
  var point: ResamplePoint;
  for (var corner = 0u; corner < 4u; corner++) {
    let x = block.x + select(0, 15, (corner & 1u) != 0u);
    let y = block.y + select(0, 15, (corner & 2u) != 0u);
    if (!resample_locate(map, x, y, &point)) {
      return vec4<i32>(0);
    }
    low = min(low, resample_centre(point));
    high = max(high, resample_centre(point));
  }
  // An affine map's extent is the same at every pixel.
  let reach = resample_reach(resample_blend_radius(map, point));
  let size = high - low + 1 + 2 * reach;
  if (u32(size.x) * u32(size.y) > STAGE_WORDS) {
    return vec4<i32>(0);
  }
  return vec4<i32>(low - reach, size);
}

// Puts what the workgroup's pixels read of step `at`'s row into the window,
// where it is a row sampled here (`rowed`) through an affine tent, and
// lets go of the row there before. Every thread of the workgroup runs it
// at every step, with the same values — the barriers wait for them all.
fn stage_row(at: u32, rowed: bool, block: vec2<i32>, thread: u32) {
  if (stage_at != NO_STAGE) {
    // The last row's taps are read before this one's words go in.
    // ⚠️No pin of what is laid sees it gone (2026-11-24): the race it
    // closes did not open on the RTX 4080 in any scene here, but a Mali or
    // an Adreno may run a workgroup's threads further apart — tests.rs
    // reads the code for it (관제 11-24 22:3x).
    workgroupBarrier();
    stage_at = NO_STAGE;
  }
  if (!rowed || !resample_with_blend || !composite_with_window) {
    return;
  }
  let map = step_map(at);
  if (!resample_tented(map) || !resample_affine(map)) {
    return;
  }
  let box = stage_box_of(map, block);
  let words = u32(box.z * box.w);
  if (words == 0u) {
    return;
  }
  for (var k = thread; k < words; k += STAGE_THREADS) {
    let across = i32(k % u32(box.z));
    let down = i32(k / u32(box.z));
    stage_words[k] = stored_texel(at, box.x + across, box.y + down);
  }
  workgroupBarrier();
  stage_box = box;
  stage_at = at;
}

fn level_at(level: u32, tile: u32, texel: u32) -> u32 {
  return ((level * pass_.tile_count + tile) * TILE_TEXELS + texel) * 2u;
}

fn load(level: u32, tile: u32, texel: u32) -> vec4<u32> {
  let at = level_at(level, tile, texel);
  return blend_unpack16(vec2<u32>(work[at], work[at + 1u]));
}

fn save(level: u32, tile: u32, texel: u32, pixel: vec4<u32>) {
  let at = level_at(level, tile, texel);
  let pair = blend_pack16(pixel);
  work[at] = pair.x;
  work[at + 1u] = pair.y;
}

// The first step from `start` on, under `end`, that the pixels of the output
// tile at `entry` walk — its bit there (mod.rs's plan_words) — or `end`.
fn next_walked(entry: u32, start: u32, end: u32) -> u32 {
  if (start >= end) {
    return end;
  }
  var word = start / 32u;
  var bits = plan[entry + 2u + word] & (0xffffffffu << (start % 32u));
  while (bits == 0u) {
    word++;
    if (word * 32u >= end) {
      return end;
    }
    bits = plan[entry + 2u + word];
  }
  return min(word * 32u + countTrailingZeros(bits), end);
}

// Whether the output tile at `entry` is one the buffer step `at` closes
// where it is lays its row on: one of the row's own, the tile rect in the
// step's words (mod.rs's holds). A tile left of the rect or above it is
// past any count across or down: the difference wraps.
fn step_holds(at: u32, entry: u32) -> bool {
  return plan[entry] - plan[at + 3u] < plan[at + 5u]
    && plan[entry + 1u] - plan[at + 4u] < plan[at + 6u];
}


@compute @workgroup_size(16, 16, 1)
fn composite(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_id) local: vec3<u32>,
  @builtin(local_invocation_index) thread: u32,
) {
  let tile = group.z;
  if (tile >= pass_.tile_count) {
    return;
  }
  let entry = pass_.tiles_at + tile * pass_.tile_words;
  // The workgroup's first pixel.
  let block = vec2<i32>(
    bitcast<i32>(plan[entry]) * i32(TILE_SIDE) + i32(group.x * 16u),
    bitcast<i32>(plan[entry + 1u]) * i32(TILE_SIDE) + i32(group.y * 16u),
  );
  let texel = tile_texel(group.x * 16u + local.x, group.y * 16u + local.y);
  let x = block.x + i32(local.x);
  let y = block.y + i32(local.y);

  // `head` is the level a step lays on, base + top — `top` the walk's
  // depth less the base —, and stack[i] level base + i under it.
  //
  // 🔬THE LEVEL EVERY STEP LAYS ON IS A VALUE OF ITS OWN, NOT A PLACE IN
  // THE STACK: indexed by `top`, the stack is an array a lane indexes as
  // it walks, and every row laid read and wrote it there, where only an
  // open and a close need the levels under. An RTX 4080 took 68 rows of a
  // sixth of the canvas each 2.52–2.61 ms where it took 2.65–2.73, and
  // with three of them in a hand 2.70–2.77 where it took 2.83–2.92
  // (picture_cost.rs, each scene by its own pass, the two binaries run in
  // turn three times; card a-transform-drag-over-folder-rows-draws-a-frame-
  // in-a-third-of-a-second, 2026-12-17).
  var stack: array<vec4<u32>, DEPTH>;
  var head = vec4<u32>(0u);
  var top = pass_.depth_in - pass_.base;
  let reads = composite_variant != VARIANT_NO_READ;
  if (pass_.first != 1u && reads) {
    for (var i = 0u; i < top; i++) {
      stack[i] = load(pass_.base + i, tile, texel);
    }
    head = load(pass_.base + top, tile, texel);
  }
  var rows_sampled = 0u;
  let step_end = select(pass_.step_begin, pass_.step_end, reads);
  // 🚨A TILE'S PIXELS WALK THE STEPS LIVE ON IT, AND NO OTHER (card
  // a-transform-drag-over-folder-rows-draws-a-frame-in-a-third-of-a-
  // second, 2026-11-30): a row is live where it reads a stored tile, a
  // buffer closed where it is where it lays something, any other step
  // everywhere (mod.rs's lay and spared). ↩️Every pixel ran every step and
  // asked each row's bit there: 🔬the fullest cels of S5_BA cut 352's 68
  // rows hold 2,651 tiles, of the 16,320 that 68 rows over the canvas's
  // 240 are (the main PC, 2026-11-30).
  //
  // A step's own bit is asked where the walk stands — what a pixel paid a
  // step before —, and the steps after a dead one are passed over in one
  // go (next_walked).
  //
  // 🔬What it bought (picture_cost.rs on the GPU's clock, the RTX 4080,
  // a binary of each side run in turn four times over, 2026-12-01): a
  // picture of 68 rows of a sixth of the canvas each 4.8–5.1 ms → 3.4–3.6,
  // with three of them under a hand 4.9–5.6 → 3.9–4.1; five canvas-wide
  // rows, cut 346 and a screen drawn whole (show_cost.rs) as they were,
  // within what the runs spread over.
  // ⚠️NOT EXPLAINED: the transform probe's show — one row, live nearly
  // everywhere — read a third slower with the walk three times that day
  // (at its fastest 8.7 → 11.9 ms over a drag's 60 frames, some 140 tiles
  // a frame), whether a live step was found through next_walked or as it
  // is now, and show_cost.rs sees none of it. Weigh it on a device before
  // taking it for the walk's.
  for (var step = pass_.step_begin; step < step_end; step++) {
    if (((plan[entry + 2u + step / 32u] >> (step % 32u)) & 1u) == 0u) {
      // The next live one, less the one the loop steps by.
      step = next_walked(entry, step + 1u, step_end) - 1u;
      continue;
    }
    let at = step * STEP_WORDS;
    let kind = plan[at];
    var rowed = kind == STEP_ROW;
    if (composite_variant == VARIANT_ONE_ROW && rowed) {
      rowed = rows_sampled == 0u;
      rows_sampled += 1u;
    }
    stage_row(at, rowed, block, thread);
    let sampled = step_sampled(at, x, y, rowed, kind == STEP_MARK);
    // What the step lays on the stack's top, by the pass's one call of
    // blend_laid (⚠️ above step_sampled).
    var lays = false;
    var mode = BLEND_NORMAL;
    var opacity = W_ONE;
    var cover = 255u;
    var laid = vec4<u32>(0u);
    // What an outline leaves the pixel, for the two steps cut to one — by
    // one call, as blend_laid's (⚠️ above step_sampled: the compiler writes
    // each call out whole).
    var outlined = 0u;
    if (composite_with_outlines && (kind == STEP_QUAD || kind == STEP_WITHIN)) {
      outlined = outline_cover(plan[at + 6u], x, y) ^ plan[at + 7u];
    }
    switch (kind) {
      case STEP_ROW: {
        if (sampled.shown.w != 0u) {
          mode = plan[at + 1u];
          opacity = plan[at + 2u];
          cover = sampled.cover;
          laid = sampled.shown;
          lays = true;
        }
      }
      case STEP_OPEN: {
        stack[top] = head;
        top += 1u;
        head = vec4<u32>(0u);
      }
      // The clip's base under it, its alpha made whole: where the base is
      // not, its colour is nothing — black (drawOpaque).
      case STEP_OPEN_OPAQUE: {
        stack[top] = head;
        top += 1u;
        head = vec4<u32>(head.xyz, W_ONE);
      }
      // What lies under it, which the steps after are laid over.
      case STEP_OPEN_COPY: {
        stack[top] = head;
        top += 1u;
      }
      // A buffer through its matrix runs on its bytes, rounded as a stored
      // pixel is (mod.rs's Step::Close).
      //
      // One closed where it is as the row it is the picture of (mod.rs's
      // Step::CloseInPlace) is rounded so whether it runs a matrix or not
      // — the word its picture composited alone would be stored as — and
      // laid as that row is: on the output tiles the row holds
      // (step_holds), and where it shows something.
      case STEP_CLOSE, STEP_CLOSE_IN_PLACE: {
        let as_a_row = kind == STEP_CLOSE_IN_PLACE;
        var closed = head;
        let matrix = plan[at + 13u];
        if (as_a_row || matrix != NO_MATRIX) {
          var word = blend_pack8(closed);
          if (matrix != NO_MATRIX) {
            word = matrix_rgba8(matrix, word);
          }
          closed = blend_unpack8(word);
        }
        top -= 1u;
        head = stack[top];
        mode = plan[at + 1u];
        opacity = plan[at + 2u];
        laid = closed;
        lays = !as_a_row || (step_holds(at, entry) && closed.w != 0u);
      }
      case STEP_CLOSE_ATOP: {
        let closed = head;
        top -= 1u;
        head = blend_atop(closed, stack[top]);
      }
      // A matte's picture closed onto what it cuts, whose alpha stays where
      // the matte leaves it: at the matte's own alpha or at how bright it
      // is there — as bright as it is strong, so nothing where nothing is
      // drawn —, or at what either leaves of whole (mod.rs's
      // Step::CloseMatte). Straight on the stack, so the colour stays.
      case STEP_CLOSE_MATTE: {
        if (composite_with_mattes) {
          var left = head.w;
          if (plan[at + 1u] == 1u) {
            left = blend_mul(left, luma(head.xyz));
          }
          if (plan[at + 2u] == 1u) {
            left = W_ONE - left;
          }
          top -= 1u;
          let cut = stack[top];
          head = blend_settled(cut.xyz, blend_mul(cut.w, left));
        }
      }
      // What a passing folder holds, laid over what lies below it, in place
      // of that at its strength (mod.rs's Step::CloseMixed).
      case STEP_CLOSE_MIXED: {
        if (composite_with_mattes) {
          top -= 1u;
          head = blend_mixed(head, stack[top], plan[at + 2u]);
        }
      }
      // A colour over its rect, laid as a row of it is (mod.rs's
      // Step::Solid).
      case STEP_SOLID: {
        let x0 = bitcast<i32>(plan[at + 2u]);
        let y0 = bitcast<i32>(plan[at + 3u]);
        let x1 = bitcast<i32>(plan[at + 4u]);
        let y1 = bitcast<i32>(plan[at + 5u]);
        if (x >= x0 && x < x1 && y >= y0 && y < y1) {
          laid = blend_unpack8(plan[at + 1u]);
          lays = true;
        }
      }
      // A range mark's checker under the range (mod.rs's Step::Mark).
      case STEP_MARK: {
        if (composite_with_mask && sampled.cover != 0u) {
          cover = sampled.cover;
          laid = mark_colour(at, x, y);
          lays = true;
        }
      }
      // A colour or a checker over an outline, laid as a row is at the
      // coverage the outline leaves (mod.rs's Step::Quad).
      case STEP_QUAD: {
        cover = outlined;
        if (cover != 0u) {
          laid = quad_colour(at, x, y);
          lays = true;
        }
      }
      // The buffer on top cut to an outline, its alpha at the coverage
      // left — straight on the stack, so the colour stays where any alpha
      // does (mod.rs's Step::Within).
      case STEP_WITHIN: {
        let alpha = blend_cover(head.w, outlined);
        head = blend_settled(head.xyz, alpha);
      }
      // What other steps of the plan laid once, on nothing, kept on the
      // 16-bit scale and laid whole in normal (mod.rs's Step::Still).
      case STEP_STILL: {
        if (composite_with_still) {
          laid = still_pixel(at, x, y);
          lays = laid.w != 0u;
        }
      }
      default: {}
    }
    // Normal only by the mode handed in, not by a call of its own: one
    // call of blend_laid here (⚠️ above step_sampled).
    let normal = composite_normal_only || composite_variant == VARIANT_NORMAL_ONLY;
    let laid_in = select(mode, BLEND_NORMAL, normal);
    if (lays && composite_variant == VARIANT_NO_BLEND) {
      head = laid;
    } else if (lays) {
      head = blend_laid(laid_in, opacity, cover, laid, head);
    }
  }
  if (pass_.last == 1u) {
    let inside = x >= pass_.left && x < pass_.right && y >= pass_.top && y < pass_.bottom;
    put(tile, texel, x, y, inside, blend_pack8(select(stack[0], head, top == 0u)));
  } else {
    for (var i = 0u; i < top; i++) {
      save(pass_.base + i, tile, texel, stack[i]);
    }
    save(pass_.base + top, tile, texel, head);
  }
}
