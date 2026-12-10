// The fold (F-610, 2026-11-19 — 🗣️유저, F-610-Q5: 「압축은 … 결국은 3번대로
// 하자. 결과가 제일 좋으니까」): a stored tile written folded, as
// stored.wgsl reads one — a table of a word for each of its 8 × 8 blocks
// and, after it, the words of the blocks that are not of one colour, each
// in the least of the forms: a palette of its colours under each pixel's
// index, or its 64 words as they are.
//
// A tile is a workgroup and a pixel a lane: the workgroup folds four
// blocks at a time, its blocks in their order, a lane reading its pixel of
// one of the four. A pixel's index among its block's colours is the count
// of colours first met before the pixel its colour was first met at; the
// block's colours are those first met, in that order. Each block's words
// go where the blocks before it end, and the tile folds to the words of
// them all — past FOLD_MOST, it is no folded tile: its words here are no
// tile's, and it stays as it is.
//
// 🔬A LANE A PIXEL, NOT A LANE A BLOCK (card
// the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-12-11): a lane that
// held its block's colours and indices in arrays of its own took the
// Galaxy Tab S9's Adreno 740 1.34 ms a tile of one colour and 1.50 of 16
// colours a block (`cost.rs`) — 1024 tiles 1.4 s of its GPU, against
// 0.003–0.010 ms a tile on the devices F-610 timed; with those arrays left
// unwritten for a block of one colour, 0.015. ↩️A lane a block, each with
// two arrays of 64 words.
//
// Folds any tile stored_word reads, a folded one too: the words it writes
// are the tile's alone, whatever they were read from.
//
// ⚠️Compiled with its workgroup memory left as the device hands it
// (`pipeline_unzeroed`): each word of it is written before a barrier and
// read only after it.
//
// Needs shared/tile.wgsl, shared/pages.wgsl (with its bindings) and
// shared/stored.wgsl before it.

// The most words a folded tile takes (fold/mod.rs's MOST_FOLDED_BYTES):
// half a tile's as it is.
const FOLD_MOST: u32 = 8192u;
// The colours past which a block of a palette under a byte a pixel takes
// no fewer words than as it is: its colours and 16 words of indices.
const FOLD_MOST_COLOURS: u32 = 47u;

// x: the pass's first tile among all the fold is given.
@group(0) @binding(0) var<uniform> folding: vec4<u32>;
// Each of the pass's tiles: the binding of its page among the pass's, and
// its slot.
@group(0) @binding(1) var<storage, read> given: array<u32>;
// The pass's tiles folded, FOLD_MOST words each.
@group(0) @binding(2) var<storage, read_write> folded: array<u32>;
// A word a tile: the words it folds to.
@group(0) @binding(3) var<storage, read_write> sizes: array<u32>;

// The lanes of a workgroup, and the blocks it folds at a time: a lane a
// pixel of each.
const FOLD_LANES: u32 = 256u;
const FOLD_AT_A_TIME: u32 = 4u;

// Each lane's pixel; 1 where its colour is first met in its block there,
// else 0; and each pixel's index among its block's colours.
var<workgroup> fold_pixels: array<u32, FOLD_LANES>;
var<workgroup> fold_firsts: array<u32, FOLD_LANES>;
var<workgroup> fold_indices: array<u32, FOLD_LANES>;
// The colours of each of the blocks at hand, and the words each takes
// past the table.
var<workgroup> fold_counts: array<atomic<u32>, FOLD_AT_A_TIME>;
var<workgroup> fold_words: array<u32, FOLD_AT_A_TIME>;
// Where the first of the blocks at hand begins: past the table and the
// words of the blocks before it.
var<workgroup> fold_at: u32;

// The least form of a block of `count` colours, the first `first`: none
// where the table's word is the block — one colour, and one a table's
// word can be (stored.wgsl) —, else a palette under indices of as few
// bits as count its colours, else as it is. Its form, and the words it
// takes past the table.
fn fold_form(count: u32, first: u32) -> vec2<u32> {
  if (count == 1u && fold_is_colour(first)) {
    return vec2<u32>(FOLD_AS_IT_IS, 0u);
  }
  var form = FOLD_AS_IT_IS;
  if (count <= 2u) {
    form = 1u;
  } else if (count <= 4u) {
    form = 2u;
  } else if (count <= 16u) {
    form = 3u;
  } else if (count <= FOLD_MOST_COLOURS) {
    form = 4u;
  } else {
    return vec2<u32>(FOLD_AS_IT_IS, FOLD_PIXELS);
  }
  return vec2<u32>(form, count + FOLD_PIXELS * fold_index_bits(form) / 32u);
}

@compute @workgroup_size(256, 1, 1)
fn fold(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_index) lane: u32,
) {
  let tile = group.x;
  let k = given[tile * 2u];
  let slot = given[tile * 2u + 1u];
  let out = tile * FOLD_MOST;
  let pixel = lane % FOLD_PIXELS;
  let which = lane / FOLD_PIXELS;
  // The lane of the block's first pixel.
  let first_lane = which * FOLD_PIXELS;
  if (lane == 0u) {
    fold_at = FOLD_TABLE;
  }
  for (var block_at = 0u; block_at < FOLD_TABLE; block_at += FOLD_AT_A_TIME) {
    let block = block_at + which;
    if (pixel == 0u) {
      atomicStore(&fold_counts[which], 0u);
    }
    let left = (block % FOLD_ACROSS) * FOLD_BLOCK;
    let top = (block / FOLD_ACROSS) * FOLD_BLOCK;
    let word = stored_word(k, slot, (top + pixel / FOLD_BLOCK) * TILE_SIDE + left + pixel % FOLD_BLOCK);
    fold_pixels[lane] = word;
    workgroupBarrier();
    // The pixel its colour is first met at: this one's at the latest.
    var met = 0u;
    while (fold_pixels[first_lane + met] != word) {
      met++;
    }
    let first_met = met == pixel;
    fold_firsts[lane] = u32(first_met);
    if (first_met) {
      atomicAdd(&fold_counts[which], 1u);
    }
    workgroupBarrier();
    let count = atomicLoad(&fold_counts[which]);
    let form_words = fold_form(count, fold_pixels[first_lane]);
    let form = form_words.x;
    let words = form_words.y;
    var index = 0u;
    for (var before = 0u; before < met; before++) {
      index += fold_firsts[first_lane + before];
    }
    fold_indices[lane] = index;
    if (pixel == 0u) {
      fold_words[which] = words;
    }
    workgroupBarrier();
    var at = fold_at;
    for (var before = 0u; before < which; before++) {
      at += fold_words[before];
    }
    let one = words == 0u;
    let bits = fold_index_bits(form);
    let a_word = 32u / max(bits, 1u);
    if (one) {
      if (pixel == 0u) {
        folded[out + block] = word;
      }
    } else if (at + words <= FOLD_MOST) {
      // Past the most a folded tile takes, the tile is none: nothing of
      // the block is written past its tile's words.
      if (form == FOLD_AS_IT_IS) {
        if (pixel == 0u) {
          folded[out + block] = at;
        }
        folded[out + at + pixel] = word;
      } else {
        if (pixel == 0u) {
          folded[out + block] = at | (form << FOLD_FORM_SHIFT) | ((count - 1u) << FOLD_COUNT_SHIFT);
        }
        if (first_met) {
          folded[out + at + index] = word;
        }
        if (pixel < FOLD_PIXELS / a_word) {
          var packed = 0u;
          for (var each = 0u; each < a_word; each++) {
            packed |= fold_indices[first_lane + pixel * a_word + each] << (each * bits);
          }
          folded[out + at + count + pixel] = packed;
        }
      }
    }
    workgroupBarrier();
    if (lane == 0u) {
      fold_at += fold_words[0] + fold_words[1] + fold_words[2] + fold_words[3];
    }
  }
  workgroupBarrier();
  if (lane == 0u) {
    sizes[folding.x + tile] = fold_at;
  }
}
