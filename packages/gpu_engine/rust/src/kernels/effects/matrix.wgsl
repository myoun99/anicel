// A colour matrix over one straight pixel (gpu-canonical-store ⑥): fx
// Brightness & Contrast and Hue/Saturation and an onion skin's tint, which
// the app folds into one 4×5 matrix (`core/color_matrix.dart`) and Flutter's
// `ColorFilter.matrix` runs in floating point. Each channel is its row of
// the matrix over the pixel's four bytes plus the row's translation,
// clamped to a byte. The pixel is straight, so Impeller's unpremultiply
// before and premultiply after fall away; a pixel the matrix leaves no
// alpha keeps the colour its rows give, as a key leaves one (key.wgsl) —
// what lays it premultiplies.
//
// ⛔NO MATRIX IS DEFINED HERE — the app makes it from its effects; this
// runs it. A matrix is twenty words its host reads through
//   fn matrix_word(at: u32) -> u32
// row after row as `ColorFilter.matrix` lists them: a row's four
// multipliers, then its translation in 0…255 units, each q(·, 16) as an
// i32's bits and below 2^15 in magnitude (effects/mod.rs's `matrix_words`).
//
// A channel is clamp(rnd(Σ M·c + T, 16), 0, 255), exact in i32 alone (the
// integer spec, gpu-canonical-store 11-06 07:31): with M = H·2^16 + L, H the
// arithmetic shift and L the low half in [0, 2^16), the sum is
// 2^16·(Σ H·c + T_H) + (Σ L·c + T_L), so its rnd is
// (Σ H·c + T_H) + ((Σ L·c + T_L + 2^15) >> 16) — each sum below 2^26,
// where the products whole would pass 2^31.

const MATRIX_ROW_WORDS: u32 = 5u;

// A row's two sums above over four bytes, its translation left out: the
// arithmetic high halves' and the low halves' — each below 2^26 in
// magnitude. ⛔THE ONE PLACE A ROW WEIGHS ITS CHANNELS: a byte word's matrix
// takes it once (matrix_rgba8), a pixel on the 16-bit scale twice, over
// its high bytes and its low ones (matrix_16).
//
// ⛔NO ARRAY THE LOOP INDEXES: a row is the two sums as dot products over
// the pixel's bytes as a vec4, its translation's halves added beside. The
// array this replaced, read at the column's loop variable, cost a 1080p
// row through a matrix 62.5 µs over one through none; this costs it 22.6
// (RTX 4080, DX12, GPU timestamps, 11-06; 캔버스 베이스 ·
// 브러시/렌더링 on gpu-canonical-store). The bytes are the same and only the
// time differs, so no test sees it.
struct MatrixSums {
  whole: i32,
  part: u32,
}

fn matrix_sums(first: u32, bytes: vec4<u32>) -> MatrixSums {
  let m = vec4<u32>(
    matrix_word(first),
    matrix_word(first + 1u),
    matrix_word(first + 2u),
    matrix_word(first + 3u),
  );
  let high = bitcast<vec4<i32>>(m) >> vec4<u32>(16u);
  return MatrixSums(dot(high, vec4<i32>(bytes)), dot(m & vec4<u32>(0xffffu), bytes));
}

// The matrix at `at` over a straight RGBA8 word (A<<24|B<<16|G<<8|R).
fn matrix_rgba8(at: u32, texel: u32) -> u32 {
  let bytes = vec4<u32>(
    texel & 0xffu, (texel >> 8u) & 0xffu, (texel >> 16u) & 0xffu, texel >> 24u,
  );
  var word = 0u;
  for (var row = 0u; row < 4u; row += 1u) {
    let first = at + row * MATRIX_ROW_WORDS;
    let t = matrix_word(first + 4u);
    let sums = matrix_sums(first, bytes);
    let whole = sums.whole + (bitcast<i32>(t) >> 16u);
    let part = sums.part + (t & 0xffffu);
    let channel = clamp(whole + i32((part + 0x8000u) >> 16u), 0, 255);
    word |= u32(channel) << (row * 8u);
  }
  return word;
}

// The matrix at `at` over a straight pixel on the 16-bit scale (65535 at
// one) — between two of a chain's ops, no byte rounded (I-226 ①, 🗣️유저
// 2026-12-16 「공통 바닥부터」 — fx 사이 16bit 이상). A channel is
// clamp(rnd(Σ M·c + 257·T, 16), 0, 65535), the byte's at 257 times the
// scale, as a byte b is 257·b here. With c = 256·h + l, its high byte and
// its low, the sum is 2^16·(256·Σ H·h + Σ H·l + 257·T_H) + (256·Σ L·h +
// Σ L·l + 257·T_L): the byte's two sums over the high bytes and over the
// low (matrix_sums). Exact in i32: the high bytes' whole at 2^22 or past
// it in magnitude decides the sign over all the rest — 256 · 2^22 is 2^30,
// the rest below 2^26 — and so the clamp; below it the whole stays under
// 2^31, the high bytes' part 256 times over carrying what passes 2^16 into
// it.
//
// 🚨A BYTE b GIVEN AS 257·b IS THE BYTE'S MATRIX: its high and low bytes
// are both b, the sum 257 times the byte's, and that rounded to a byte
// (blend_to8) is the byte's channel — the two round up where the same
// part reaches 2^15 (matrix_tests.rs holds it over the ledger's cases).
fn matrix_16(at: u32, pixel: vec4<u32>) -> vec4<u32> {
  let high = pixel >> vec4<u32>(8u);
  let low = pixel & vec4<u32>(0xffu);
  return vec4<u32>(
    matrix_16_row(at, high, low),
    matrix_16_row(at + MATRIX_ROW_WORDS, high, low),
    matrix_16_row(at + 2u * MATRIX_ROW_WORDS, high, low),
    matrix_16_row(at + 3u * MATRIX_ROW_WORDS, high, low),
  );
}

// matrix_16's channel of the row at `first`.
fn matrix_16_row(first: u32, high: vec4<u32>, low: vec4<u32>) -> u32 {
  let t = matrix_word(first + 4u);
  let over_high = matrix_sums(first, high);
  if (abs(over_high.whole) >= 0x400000) {
    return select(0u, 65535u, over_high.whole > 0);
  }
  let over_low = matrix_sums(first, low);
  let whole = 256 * over_high.whole + over_low.whole + 257 * (bitcast<i32>(t) >> 16u)
    + 256 * i32(over_high.part >> 16u);
  let part = 256u * (over_high.part & 0xffffu) + over_low.part + 257u * (t & 0xffffu);
  return u32(clamp(whole + i32((part + 0x8000u) >> 16u), 0, 65535));
}
